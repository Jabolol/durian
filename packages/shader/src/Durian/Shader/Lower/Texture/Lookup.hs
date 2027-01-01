module Durian.Shader.Lower.Texture.Lookup where

import Control.Applicative (empty)
import Control.Monad (guard)
import Control.Monad.Trans.Maybe (MaybeT (..), hoistMaybe)
import Data.Map.Strict qualified as Map
import Durian.Shader.Environment (Environment (..), TextureKind (..))
import Durian.Shader.Ir.Operands
import Durian.Shader.Lower.Common

data Surface = Surface
  { kind :: !Dimension,
    layers :: !Bool
  }

perform ::
  (Staged) => Surface -> Query -> Value -> Operands [Value] -> Build Value
perform surface wanted handle operands = do
  (actual, texel) <- resolved handle surface
  fold
    (Texture Sampling {shape = shapeOf actual, query = wanted, ..})
    (handle : concat operands)
  where
    shapeOf dimension =
      Shape
        { layered = layers surface,
          shadow = not (null (reference operands)),
          ..
        }
    clamped = not (null (limit operands))
    shift = case length (offsets operands) of
      0 -> Centered
      8 -> Scattered
      _ -> Moved

resolved :: (Staged) => Value -> Surface -> Build (Dimension, Component)
resolved handle (Surface kind layers) =
  maybe (kind, FloatComponent) actual <$> kindOf handle
  where
    actual (TextureKind found arrayed component)
      | arrayed == layers,
        coordinates found == coordinates kind =
          (found, component)
      | otherwise = (kind, component)

components :: Bool -> [Int] -> Value -> Build [Value]
components isShadow wanted value = for wanted \index ->
  if isShadow
    then pure (if index == 3 then float 1 else value)
    else unary (Extract index) value

storeMasked :: (Decoded) => Bool -> Value -> Build ()
storeMasked isShadow result =
  components isShadow (maskAt 31) result >>= setRegisters target

maskAt :: (Decoded) => Int -> [Int]
maskAt start = filter (testBit (field start 4)) [0 .. 3]

surfaceOf :: (Decoded) => Surface
surfaceOf = Surface shape (code `elem` [1, 3, 7])
  where
    code = field 28 3
    shape = case code of
      (0; 1) -> Line
      (2; 3) -> Plane
      (4; 5) -> Volume
      _ -> Cube

located :: (Decoded) => Build (Operands [Value])
located = do
  layer <- whenever layers (halfOf (getRegisterAt registerA 0))
  place <-
    traverse
      (getRegisterAt registerA . (+ fromEnum layers))
      [0 .. coordinates kind - 1]
  pure none {place, layer}
  where
    Surface {..} = surfaceOf

smallOffsets :: Word32 -> Word32 -> Int -> Value -> Build [Value]
smallOffsets start stride count value =
  for (take count [start, start + stride ..]) \place ->
    slice Signed place (if stride == 8 then 6 else 4) value

type Spot = (Word8, Word32)

reach :: (Decoded, Staged) => Bool -> Int -> Build Value
reach bindless register
  | bindless = getRegister register >>= freeHandle
  | otherwise = boundHandle

boundHandle :: (Decoded, Staged) => Build Value
boundHandle = handleAt Nothing (slot, offset)
  where
    slot = ask (textureSlot . environment . plan)
    offset = fromIntegral (field 36 13 * 4)

handleAt :: Maybe SamplerPlace -> Spot -> Build Value
handleAt sampler (slot, offset) =
  nullary (Bound (TextureHandle slot offset sampler))

freeHandle :: Value -> Build Value
freeHandle value =
  runMaybeT (whole <|> split)
    >>= maybe (unsupported "a texture without a slot") pure
  where
    whole = spotOf value >>= lift . handleAt Nothing
    split =
      made value >>= \case
        Node Or [a, b] -> paired a b <|> paired b a
        Node InsertBits [a, b, Word 20, Word 12] -> paired a b
        _ -> empty

paired :: Value -> Value -> MaybeT Build Value
paired image sampler = do
  place <- maskedSpot 0xfffff image
  (slot, offset, start) <- shifted <|> raised
  lift (handleAt (Just (SamplerPlace slot offset start)) place)
  where
    shifted = do
      Node ShiftLeft [inner, Word 20] <- made sampler
      (slot, offset) <- maskedSpot 0xfff inner
      pure (slot, offset, 0)
    raised = do
      (slot, offset) <- maskedSpot 0xfff00000 sampler
      pure (slot, offset, 20)

maskedSpot :: Word32 -> Value -> MaybeT Build Spot
maskedSpot kept value = masked <|> spotOf value
  where
    masked = do
      Node And [inner, Word mask] <- made value
      guard (mask == kept)
      spotOf inner

spotOf :: Value -> MaybeT Build Spot
spotOf value = do
  Node (Constant slot index) _ <- made value
  pure (fromIntegral slot, fromIntegral index * 4)

kindOf :: (Staged) => Value -> Build (Maybe TextureKind)
kindOf reached = runMaybeT do
  Node (Bound bound) _ <- made reached
  hoistMaybe (Map.lookup bound (ask (textures . environment . plan)))

made :: Value -> MaybeT Build Node
made = MaybeT . nodeOf
