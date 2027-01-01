module Durian.Shader.Lower.Attribute where

import Data.IntSet qualified as IntSet
import Durian.Shader.Guest.Header (interpolationOf)
import Durian.Shader.Lower.Common

readAttribute :: (Staged) => Int -> Build Value
readAttribute place
  | inStage FragmentStage = fragmentInput Center place
  | IntSet.member slot (ask carried),
    not (ask leading) =
      readVariable (carriedVariable slot)
  | place == 0x2f8 = input InstanceIndex
  | place == 0x2fc = input VertexIndex
  | isGeneric place =
      input (VertexAttribute (locationOf place) (slot `rem` 4))
  | otherwise = pure zero
  where
    slot = place `div` 4

readIndexed :: (Staged) => Value -> Build Value
readIndexed (Word place) = readAttribute (fromIntegral place)
readIndexed offset
  | inStage VertexStage = unary AttributeAt (offset .>>. Word 2)
  | otherwise = unsupported "indexed attribute load"

interpolationAt :: (Staged) => Int -> Int -> Interpolation
interpolationAt = interpolationOf (ask (header . plan))

isGeneric :: Int -> Bool
isGeneric place = place >= 0x80 && place < 0x280

locationOf :: Int -> Int
locationOf place = (place - 0x80) `div` 16

fragmentInput :: (Staged) => Placement -> Int -> Build Value
fragmentInput placement place
  | place == 0x60 = input PrimitiveIndex
  | place == 0x64 = input LayerIndex
  | place == 0x68 = input ViewportIndex
  | place >= 0x70 && place < 0x80 = input (FragmentPosition component)
  | isGeneric place = input (Varying slot interpolation placement)
  | place == 0x2e0 = input (PointCoordinate 0)
  | place == 0x2e4 = input (PointCoordinate 1)
  | place == 0x3fc = select (input FrontFacing) allOnes zero
  | place >= 0x280 && place < 0x3a0 =
      input (Varying slot Perspective placement)
  | otherwise = pure zero
  where
    slot = place `div` 4
    component = slot `rem` 4
    interpolation = interpolationAt (locationOf place) component

eachPlace :: (Decoded) => (Int -> Int -> Build ()) -> Build ()
eachPlace act =
  for_ [0 .. field 47 2] \index ->
    act (target + index) (field 20 10 + 4 * index)

loadAttributes :: (Decoded, Staged) => Build ()
loadAttributes
  | registerA == 255 =
      traverse readAttribute [start, start + 4 .. start + 4 * field 47 2]
        >>= setRegisters target
  | otherwise = do
      base <- operandA
      eachPlace \register place ->
        base .+. number place >>= readIndexed >>= setRegister register
  where
    start = field 20 10

storeAttributes :: (Decoded, Staged) => Build ()
storeAttributes
  | registerA == 255 =
      eachPlace \register place ->
        getRegister register >>= writeAttribute place
  | otherwise = do
      base <- operandA
      eachPlace \register place -> do
        offset <- base .+. number place
        getRegister register >>= writeIndexed offset

writeAttribute :: (Staged) => Int -> Value -> Build ()
writeAttribute place value
  | ask leading = setVariable (carriedVariable slot) value
  | ask indirectOutputs = emit StoreOutputAt [number slot, value]
  | otherwise = setVariable (outputVariable slot) value
  where
    slot = place `div` 4

writeIndexed :: (Staged) => Value -> Value -> Build ()
writeIndexed (Word place) value = writeAttribute (fromIntegral place) value
writeIndexed offset value = do
  slot <- offset .>>. Word 2
  emit StoreOutputAt [slot, value]

interpolate :: (Decoded, Staged) => Build ()
interpolate = do
  raw <- reached kind generic
  perspective <-
    if generic && kind == Perspective
      then binary Multiply raw (input (FragmentPosition 3))
      else pure raw
  scaled <-
    if mode == 1 && (generic || origin < 0x280 || origin >= 0x3a0)
      then binary Multiply perspective (getRegister registerB)
      else pure perspective
  applyIf (on 51) Saturate scaled >>= store
  where
    generic = indexed || isGeneric origin
    location = min 31 (max 0 (locationOf origin))
    kind
      | mode == 2 = Flat
      | indexed && origin < 0x80 = Perspective
      | otherwise = interpolationAt location (origin `div` 4 `rem` 4)

origin, mode :: (Decoded) => Int
origin = field 28 10
mode = field 54 2

indexed :: (Decoded) => Bool
indexed = on 38 && registerA < 255

reached :: (Decoded, Staged) => Interpolation -> Bool -> Build Value
reached kind generic
  | indexed = unary (InputAt kind) (getRegister registerA .>>. Word 2)
  | field 52 2 == 2,
    generic,
    kind /= Flat = do
      offsets <- getRegister registerC
      binary
        (InputOffset slot kind)
        (slice Signed 0 16 offsets)
        (slice Signed 16 16 offsets)
  | mode == 2, generic = input (Varying slot Flat Center)
  | otherwise =
      fragmentInput (if field 52 2 == 1 then Centroid else Center) origin
  where
    slot = origin `div` 4
