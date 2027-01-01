module Durian.Shader.Stage.Assemble.Layout where

import Data.IntMap.Strict qualified as IntMap
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Vector qualified as V
import Durian.Shader.Air.Module
import Durian.Shader.Emit
import Durian.Shader.Emit.Value
import Durian.Shader.Graph (Graph (..))
import Durian.Shader.Graph.Typing
import Durian.Shader.Lower.Common (Plan (..))
import Durian.Shader.Script (Script, Subject (..), scriptOf)
import Durian.Shader.Stage.Assemble.Parameter
import Durian.Shader.Translation

type Uses = (Op -> Bool) -> Bool

data Wrapper = Wrapper
  { plan :: !Plan,
    outputs :: ![Result],
    aim :: !Component,
    qualities :: ![Note],
    inputs :: Uses -> [Parameter],
    helpers :: ![Binding],
    attributesRead :: ![Int],
    attributeForms :: ![(ByteString, Int, Word8)],
    played :: !(Maybe (IntMap Int)),
    prologue :: Uses -> Emit Hooks
  }

data Layout = Layout
  { graph :: !Graph,
    types :: !Types,
    uses :: Uses,
    slots :: ![(Int, Word32, Type)],
    bindings :: ![(Binding, Int)],
    images :: ![((TextureHandle, TextureType), Access)]
  }

layoutOf :: Wrapper -> Graph -> Layout
layoutOf wrapper original =
  Layout {images = Map.toAscList (surfacesOf graph), ..}
  where
    graph = agreeOnSizes original
    types = typesOf graph
    uses matches = any (matches . op) (nodes graph)
    slots =
      [ (slot, size, if balance >= 0 then Float else Uint)
      | (slot, (size, balance)) <- IntMap.toAscList (constantsOf types graph)
      ]
    bindings = zip (Set.toAscList wanted) [length slots ..]
    wanted =
      Set.fromList $
        helpers wrapper
          <> [Support | uses supported]
          <> [Samplers | uses samples]
          <> concat [[Ram, Pages] | uses global]

samples, global, supported :: Op -> Bool
samples = \case
  Texture Sampling {query = (Sample _; Gather _; Lod)} -> True
  _ -> False
global = \case
  Load Global _; Store Global _; Atomically _ _; AtomicLong _ -> True
  _ -> False
supported = \case
  Input (VerticalDirection; AlphaReference; FragmentPosition (0; 1)) -> True
  _ -> False

entryFor :: Wrapper -> Layout -> Entry
entryFor Wrapper {..} Layout {..} =
  Entry
    { entryStage = planStage plan,
      parameters =
        zipWith constant [0 ..] slots
          <> [helper binding place | (binding, place) <- bindings]
          <> [ surfaceParameter place kind access
             | (place, ((_, kind), access)) <- zip [0 ..] images
             ]
          <> inputs uses
          <> laneInputs uses,
      ..
    }
  where
    constant place (slot, _, kind) =
      buffer
        ReadableBuffer
        (numbered "c" slot)
        16
        (Many 4 (kindOf kind))
        (form kind)
        place
    form kind = if kind == Float then "float4" else "uint4"

functionFor :: Wrapper -> Layout -> Function
functionFor Wrapper {..} Layout {..} =
  Function
    { stage = planStage plan,
      constantBuffers = [ConstantUse slot size | (slot, size, _) <- slots],
      helperBuffers = bindings,
      functionTextures =
        [TextureUse handle kind access | ((handle, kind), access) <- images],
      script = played >>= scriptFor Layout {..},
      ..
    }

scriptFor :: Layout -> IntMap Int -> Maybe Script
scriptFor Layout {..} results
  | any ((/= Sampled) . snd) images = Nothing
  | otherwise =
      scriptOf
        Subject
          { body = graph,
            kinds = types,
            banks = IntMap.fromList (zip [slot | (slot, _, _) <- slots] [0 ..]),
            surfaces = [textureShape kind | ((_, kind), _) <- images],
            surfaceOf = \node sampling ->
              places Map.! (textureKey graph node, textureTypeOf sampling),
            ..
          }
  where
    places =
      Map.fromList
        (zip [(Just handle, kind) | ((handle, kind), _) <- images] [0 ..])

textureTypeOf :: Sampling -> TextureType
textureTypeOf Sampling {shape, texel, query} =
  TextureType shape texel case query of
    ImageLoad format -> Just format
    ImageStore format -> Just format
    ImageAtomic _ _ -> Just (Raw Single)
    _ -> Nothing

accessOf :: Query -> Access
accessOf = \case
  ImageLoad _ -> ReadOnly
  ImageStore _ -> WriteOnly
  ImageAtomic _ _ -> ReadWrite
  _ -> Sampled

textureKey :: Graph -> Node -> Maybe TextureHandle
textureKey graph node = case arguments node of
  Ref number : _ | Bound handle <- op (nodes graph V.! number) -> Just handle
  _ -> Nothing

agreeOnSizes :: Graph -> Graph
agreeOnSizes graph
  | Map.null known = graph
  | otherwise = graph {nodes = V.map agree (nodes graph)}
  where
    agree node = case op node of
      Texture sampling@Sampling {query = (Size; Samples)}
        | Just handle <- textureKey graph node,
          Just (shape, texel) <- Map.lookup handle known ->
            node {op = Texture sampling {shape, texel}}
      _ -> node
    known =
      Map.fromList
        [ (handle, (shape, texel))
        | (handle, Sampling {..}) <- texturesIn graph,
          accessOf query == Sampled,
          query `notElem` [Size, Samples]
        ]

texturesIn :: Graph -> [(TextureHandle, Sampling)]
texturesIn graph =
  [ (handle, sampling)
  | node@(Node (Texture sampling) _) <- toList (nodes graph),
    Just handle <- [textureKey graph node]
  ]

constantsOf :: Types -> Graph -> IntMap (Word32, Int)
constantsOf types graph = V.ifoldl' counted IntMap.empty (nodes graph)
  where
    counted seen number node = case op node of
      Constant slot index ->
        used slot (fromIntegral (index `div` 4 + 1) * 16) seen
      ConstantAt slot -> used slot 65536 seen
      ConstantAny -> foldl' (\more slot -> used slot 65536 more) seen [0 .. 17]
      _ -> seen
      where
        used slot size = IntMap.insertWith merged slot (size, weight)
        weight = if types V.! number == Float then 1 else -1
    merged (!one, !two) (three, four) = (max one three, two + four)

surfacesOf :: Graph -> Map (TextureHandle, TextureType) Access
surfacesOf graph =
  Map.fromListWith
    (\one two -> if one == two then one else ReadWrite)
    [ ((handle, textureTypeOf sampling), accessOf (query sampling))
    | (handle, sampling) <- texturesIn graph
    ]
