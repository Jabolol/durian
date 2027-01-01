module Durian.Shader.Lower.Float.Convert where

import Durian.Shader.Lower.Common

sizeAfter, sizeBefore :: (Decoded) => Int
sizeAfter = field 8 2
sizeBefore = field 10 2

source :: (Decoded) => Build Value
source = signedB case sizeBefore of
  1 ->
    unary
      (HalfToFloat (field 41 1))
      (immediateOr (number (field 20 16 * 0x10001)) integerB)
  3 -> doubleB
  _ -> floatB

storeSized :: (Decoded) => Value -> Build ()
storeSized result = do
  floatFlags result
  case sizeAfter of
    1 -> binary PackHalves result zero >>= store
    3 -> unary FloatToDouble result >>= storeLong
    _ -> store result

floatToFloat :: (Decoded) => Build ()
floatToFloat =
  applyIf (on 50) Saturate (applyIf rounds (Round (choice 39 2)) source)
    >>= storeSized
  where
    rounds = sizeAfter == sizeBefore && on 42

floatToInteger :: (Decoded) => Build ()
floatToInteger = do
  value <- unary (Round (choice 39 2)) source
  case sizeAfter of
    3 -> unary (FloatToLong sign) value >>= storeLong
    1 -> do
      raised <- binary Maximum value (float lowest)
      unary (FloatToInt sign) (binary Minimum raised (float highest))
        >>= storeInteger
    _ -> unary (FloatToInt sign) value >>= storeInteger
  where
    sign = signAt 12
    (lowest, highest) = if on 12 then (-32768, 32767) else (0, 65535)

integerToFloat :: (Decoded) => Build ()
integerToFloat = applyIf (on 45) Negate converted >>= storeSized
  where
    absolute = on 49
    converted = case sizeBefore of
      3 ->
        applyIf absolute Absolute . unary (LongToFloat (signAt 13)) $
          binary MakeLong integerB upperB
      size -> do
        part <- integerB >>= slice (signAt 13) (place size) (8 * 2 ^ size)
        unary
          (IntToFloat (if absolute then Unsigned else signAt 13))
          (applyIf (absolute && on 13) IntAbsolute part)
    place size = if size == 2 then 0 else fromIntegral (field 41 2 * 8)

upperB :: (Decoded) => Build Value
upperB = case encoding of
  Constants -> constantB 1
  Immediate -> pure (if on 56 then allOnes else zero)
  _ -> getRegister (registerB + 1)
