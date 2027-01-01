module Durian.Shader.Air.Module.Table where

import Data.Bits ((.|.))
import Data.IntMap.Strict qualified as IntMap
import Data.Map.Strict qualified as Map
import Data.Vector qualified as V
import Data.Vector.Unboxed qualified as U
import Durian.Shader.Air.Bitstream
import Durian.Shader.Air.Code

data Places = Places
  { firstConstant :: !Int,
    firstArgument :: !Int,
    firstLocal :: !Int
  }

placesOf :: Code -> Places
placesOf code = Places {..}
  where
    firstConstant = 1 + V.length (routines code)
    firstArgument = firstConstant + V.length (literals code)
    firstLocal = firstArgument + Map.size (given (finish code))

placeOf :: Places -> Operand -> Int
placeOf Places {..} = \case
  Callee index -> index
  Constant index -> firstConstant + index
  Argument index -> firstArgument + index
  Local index -> firstLocal + index

kindTable :: Places -> Code -> Bits
kindTable places code =
  record 1 [fromIntegral (V.length (kinds code))]
    <> foldMap (row places . snd) (kinds code)

noteTable :: Places -> Code -> [(ByteString, [Int])] -> Bits
noteTable places code chapters =
  foldMap (row places . fst) (notes code) <> foldMap chapter chapters
  where
    chapter (name, members) = text 4 name <> recordOf fromIntegral 10 members

row :: Places -> Row -> Bits
row places = \case
  Row number fields -> recordOf fromIntegral number fields
  Opaque name -> text 19 name <> record 6 [0]
  Phrase content -> text 1 content
  Valued kind value -> recordOf fromIntegral 2 [kind, placeOf places value]

constantTable :: Code -> Bits
constantTable code = snd (V.foldl' constant (-1, mempty) (literals code))
  where
    constant (before, done) ((kind, value), ())
      | before == kind = (kind, done <> valued value)
      | otherwise =
          (kind, done <> record 1 [fromIntegral kind] <> valued value)
    valued = \case
      Undefined -> record 3 []
      Zero; Whole 0; Real 0 -> record 2 []
      Real bits -> record 6 [fromIntegral bits]
      Whole bits -> record 4 [signed bits]

definition :: Places -> Code -> Bits
definition places code =
  record 1 [fromIntegral (begun (finish code))]
    <> body 0 (V.toList (steps code))
  where
    body !count = \case
      [] -> mempty
      Yield number fields : rest ->
        recordOf (field count) number fields <> body (count + 1) rest
      Act number fields : rest ->
        recordOf (field count) number fields <> body count rest
      Join joint kind : rest ->
        record 16 (fromIntegral kind : arrivals count joint)
          <> body (count + 1) rest
    arrivals count joint =
      concat
        [ [signed (relative count operand), blockAt label]
        | (label, operand) <-
            IntMap.findWithDefault [] joint (joined (finish code))
        ]
    field count = \case
      Plain value -> fromIntegral value
      Use operand -> fromIntegral (relative count operand)
      Exact operand -> fromIntegral (placeOf places operand)
      To label -> blockAt label
    relative count operand = firstLocal places + count - placeOf places operand
    blockAt label = fromIntegral (blocks code U.! label)

signed :: Int -> Word64
signed value
  | value >= 0 = fromIntegral value `unsafeShiftL` 1
  | otherwise = fromIntegral (negate value) `unsafeShiftL` 1 .|. 1
