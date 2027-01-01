module Durian.Shader.Emit.Node
  ( Hooks (..),
    Names (..),
    Outcome,
    Site (..),
    emitNode,
    valueAs,
  )
where

import Data.IntMap.Strict qualified as IntMap
import Data.Vector qualified as V
import Durian.Shader.Emit.Memory
import Durian.Shader.Emit.Operation
import Durian.Shader.Emit.Texture
import Durian.Shader.Emit.Value
import Durian.Shader.Graph
import Durian.Shader.Graph.Typing (Types)

type Outcome = [(Int, Type -> Emit Operand)]

data Hooks = Hooks
  { sources :: Source -> Emit Held,
    finishing :: Outcome -> Emit (),
    indexed :: Operand -> Emit Operand,
    pulled :: Int -> Interpolation -> Operand -> Operand -> Emit Operand
  }

data Names = Names
  { constantPlaces :: !(IntMap Held),
    texturePlace :: Node -> Sampling -> Emit Place,
    memory :: !Memory,
    written :: !Operand,
    hooks :: !Hooks
  }

data Site = Site
  { names :: !Names,
    graph :: !Graph,
    types :: !Types,
    labels :: !(IntMap Label),
    circle :: Value -> Maybe Operand,
    known :: !(IntMap Held)
  }

valueAs :: Site -> Type -> Value -> Emit Operand
valueAs site wanted = \case
  Word bits -> constantAs wanted bits
  Truth holds ->
    constantAs
      (if wanted == Any then Bool else wanted)
      (if holds then 1 else 0)
  Ref number -> converted wanted (known site IntMap.! number)

emitNode :: Site -> Type -> Node -> Emit (Maybe Held)
emitNode site natural node = case op node of
  Bound _ -> pure Nothing
  Texture sampling -> Just <$> textured site natural node sampling
  operation
    | Signature wanted Void <- signature operation ->
        Nothing <$ leaving site operation wanted (arguments node)
    | otherwise -> Just <$> valued site natural node

leaving :: Site -> Op -> [Type] -> [Value] -> Emit ()
leaving site operation wanted values = case (operation, values) of
  (StoreOutputAt, [slot, value]) -> keep value =<< entry site slot
  (Store space width, _) ->
    zipWithM (valueAs site) wanted values
      >>= storeTo (memory site.names) space width
  (Discard, [Truth True]) -> discard
  (Discard, [condition]) ->
    valueAs site Bool condition >>= (`whenever` discard)
  (Fence, _) ->
    traverse (fmap (I32,) . whole) [7, 5, 2]
      >>= run Acting "air.atomic.fence"
  (Finish variables, _) -> finishing (hooks site.names) (outcome variables)
  _ -> pure ()
  where
    uint = valueAs site Uint
    keep value place = uint value >>= storeWord place
    discard = run Acting "air.discard_fragment" []
    outcome variables =
      zip variables (map (flip (valueAs site)) values)

entry :: Site -> Value -> Emit Operand
entry site slot =
  offset I32 (written site.names) (valueAs site Uint slot .& 255)

valued :: Site -> Type -> Node -> Emit Held
valued site natural (Node operation values) = case (operation, values) of
  (Input from, _) -> sources (hooks site.names) from
  (Constant slot index, _) -> do
    line <- whole (index `div` 4)
    whole (index `rem` 4)
      >>= constant (constantPlaces site.names IntMap.! slot) line
  (ConstantAt slot, [line, component]) -> do
    at <- uint line .& 4095
    uint component >>= constant (constantPlaces site.names IntMap.! slot) at
  (ConstantAny, [bank, line, component]) -> do
    base <- uint bank >>= bankPlace site
    at <- uint line .& 4095
    uint component >>= constant (Held base Uint) at
  (Extract component, [value]) -> extracted site natural component value
  (InputAt _, [slot]) -> inputAt slot
  (AttributeAt, [slot]) -> inputAt slot
  (InputOffset slot way, [x, y]) -> do
    across <- valueAs site Sint x
    down <- valueAs site Sint y
    held Float (pulled (hooks site.names) slot way across down)
  (OutputAt, [slot]) -> held Uint (loadWord (entry site slot))
  (Load space width, _) ->
    result (settled >>= loadFrom (memory site.names) space width natural)
  (Atomically action kind, _) ->
    result (settled >>= atomically (memory site.names) action kind)
  (AtomicLong action, _) -> result (settled >>= atomicLong action)
  (Curve kind, [value])
    | Just place <- circle site value -> result (circled site place kind value)
  (Alias, [value]) -> result (valueAs site natural value)
  _ -> result (settled >>= operate operation natural)
  where
    uint = valueAs site Uint
    inputAt slot = held Uint (uint slot >>= indexed (hooks site.names))
    result = held natural
    Signature wanted _ = signature operation
    settled =
      zipWithM
        (\need -> valueAs site (if need == Any then natural else need))
        wanted
        values

constant :: Held -> Operand -> Operand -> Emit Held
constant (Held place kind) line component =
  held kind (element (rowOf (kindOf kind) place line) component)

bankPlace :: Site -> Operand -> Emit Operand
bankPlace site bank =
  traverse (traverse wide) (IntMap.toAscList (constantPlaces site.names)) >>= \case
    [] -> nil row
    (_, final) : rest -> foldM pick final rest
  where
    row = Pointer 2 (Many 4 I32)
    wide (Held place kind) = if kind == Uint then pure place else reread row place
    pick other (slot, place) = do
      same <- bank .== slot
      select same place other

extracted :: Site -> Type -> Int -> Value -> Emit Held
extracted site natural component = \case
  Ref from -> case known site IntMap.! from of
    Held vector (Vector part) ->
      held (componentType part) (element vector (limited from))
    whole' -> pure whole'
  value -> held natural (valueAs site natural value)
  where
    limited from = case op (nodes (graph site) V.! from) of
      Load _ Double -> min 1 component
      _ -> component

textured :: Site -> Type -> Node -> Sampling -> Emit Held
textured site natural node sampling = case arguments node of
  _ : values -> do
    place <- texturePlace site.names node sampling
    held natural (texture (valueAs site) place sampling values)
  [] -> held natural (nil (kindOf natural))

circled :: Site -> Operand -> Curve -> Value -> Emit Operand
circled site place kind value = do
  angle <- valueAs site Float value
  sine <-
    recalled [angle] $
      call Acting "air.sincos.f32" F32 [(F32, angle), (Pointer 0 F32, place)]
  cosine <- recalled [angle, place] (load F32 3 place)
  pure (if kind == Sine then sine else cosine)
