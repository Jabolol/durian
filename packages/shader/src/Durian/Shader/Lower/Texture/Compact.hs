module Durian.Shader.Lower.Texture.Compact where

import Durian.Shader.Ir.Operands
import Durian.Shader.Lower.Common
import Durian.Shader.Lower.Texture.Lookup
import Durian.Shader.Lower.Texture.Sample (levelOf)

coordinateRegisters :: (Decoded) => Build (Value, Value, Value, Value)
coordinateRegisters =
  (,,,)
    <$> getRegisterAt registerA 0
    <*> getRegisterAt registerA 1
    <*> getRegisterAt registerB 0
    <*> getRegisterAt registerB 1

second :: (Decoded) => Int
second = field 28 8

mask :: (Decoded) => [Int]
mask = (if second == 255 then few else many) !! field 50 3
  where
    few = [[0], [1], [2], [3], [0, 1], [0, 3], [1, 3], [2, 3]]
    many = [[0, 1, 2], [0, 1, 3], [0, 2, 3], [1, 2, 3]] <> repeat [0 .. 3]

storeCompact :: (Decoded) => Bool -> Bool -> [Int] -> Value -> Build ()
storeCompact full isShadow wanted result = do
  parts <- components isShadow wanted result
  if full
    then zipWithM_ setRegister [target, target + 1, second, second + 1] parts
    else packed parts >>= zipWithM_ setRegister [target, second]
  where
    packed = \case
      low : high : rest -> (:) <$> binary PackHalves low high <*> packed rest
      [low] -> pure <$> binary PackHalves low zero
      [] -> pure []

sampleCompact :: (Decoded, Staged) => Build ()
sampleCompact = do
  (a, nextA, b, nextB) <- coordinateRegisters
  index <- halfOf a
  let implicit = levelOf 0 []
      fixed = (Explicit, [zero])
      at amount = (Explicit, [amount])
      flat = Surface Plane False
      stacked = Surface Plane True
      (surface, place, (level, detail), reference) = case field 53 4 of
        0 -> (Surface Line False, [a], fixed, [])
        1 -> (flat, [a, b], implicit, [])
        2 -> (flat, [a, b], fixed, [])
        3 -> (flat, [a, nextA], at b, [])
        4 -> (flat, [a, nextA], implicit, [b])
        5 -> (flat, [a, nextA], at b, [nextB])
        6 -> (flat, [a, nextA], fixed, [b])
        7 -> (stacked, [nextA, b], implicit, [])
        8 -> (stacked, [nextA, b], fixed, [])
        9 -> (stacked, [nextA, b], fixed, [nextB])
        10 -> (Surface Volume False, [a, nextA, b], implicit, [])
        11 -> (Surface Volume False, [a, nextA, b], fixed, [])
        12 -> (Surface Cube False, [a, nextA, b], implicit, [])
        _ -> (Surface Cube False, [a, nextA, b], at nextB, [])
      layer = [index | layers surface]
  handle <- boundHandle
  perform
    surface
    (Sample level)
    handle
    none {place, layer, detail, reference}
    >>= storeCompact (on 59) (not (null reference)) mask

fetchCompact :: (Decoded, Staged) => Build ()
fetchCompact = do
  (a, nextA, b, nextB) <- coordinateRegisters
  index <- halfOf a
  near <- smallOffsets 0 4 2 b
  far <- smallOffsets 0 4 2 nextB
  let flat = Surface Plane False
      (surface, place, amount, offsets) = case field 53 4 of
        0 -> (Surface Texels False, [a], zero, [])
        1 -> (Surface Line False, [a], b, [])
        2 -> (flat, [a, b], zero, [])
        4 -> (flat, [a, nextA], zero, near)
        5 -> (flat, [a, nextA], b, [])
        6 -> (Surface Multisampled False, [a, nextA], b, [])
        7 -> (Surface Volume False, [a, nextA, b], zero, [])
        8 -> (Surface Plane True, [b, nextB], zero, [])
        _ -> (flat, [a, nextA], b, far)
      layer = [index | layers surface]
  handle <- boundHandle
  perform
    surface
    Fetch
    handle
    none {place, layer, detail = [amount], offsets}
    >>= storeCompact (on 59) False mask

gatherCompact :: (Decoded, Staged) => Build ()
gatherCompact = do
  (a, nextA, b, nextB) <- coordinateRegisters
  offsets <- if moved then smallOffsets 0 8 2 b else pure []
  handle <- boundHandle
  perform
    (Surface Plane False)
    (Gather (field 52 2))
    handle
    none
      { place = [a, if depth || moved then nextA else b],
        reference = [if moved then nextB else b | depth],
        offsets
      }
    >>= storeCompact (not (on 55)) False [0 .. 3]
  where
    depth = on 50
    moved = on 51
