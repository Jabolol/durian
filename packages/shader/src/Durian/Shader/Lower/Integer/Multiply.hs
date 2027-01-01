module Durian.Shader.Lower.Integer.Multiply where

import Durian.Shader.Lower.Common
import Durian.Shader.Lower.Integer.Add (Sum (..), plain, sumOf)

multiplied :: Bool -> Sign -> Sign -> Value -> Value -> Build Value
multiplied high signA signB a b
  | not high = a .*. b
  | signA == signB = binary (IntMultiplyHigh signA) a b
  | otherwise = unary LongHigh (binary (LongMultiply signA signB) a b)

multiply :: (Decoded) => Build ()
multiply = do
  (a, b) <- operandsAB
  multiplied (on start) (signAt (start + 1)) (signAt (start + 2)) a b
    >>= storeInteger
  where
    start = wideOr 53 39

multiplyAdd :: (Decoded) => Build ()
multiplyAdd = do
  (a, b) <- operandsAB
  c <- if isWide then getRegister target else operandC
  raw <-
    multiplied
      (on (wideOr 53 54))
      (signAt (wideOr 54 48))
      (signAt (wideOr 57 53))
      a
      b
  sumOf options raw c >>= store
  where
    mode = field (wideOr 55 51) 2
    options =
      Sum
        { negateA = mode == 2,
          negateB = mode == 1,
          carryIn = not isWide && on 49,
          withFlags = writesFlags
        }

multiplyParts :: (Decoded) => Build ()
multiplyParts = do
  a <- operandA >>= part (field 48 3)
  b <- integerB >>= part (field 53 2 + 2)
  c <- operandC >>= part (field 51 2 * 2 + field 48 1)
  (a .*. b) .+. c >>= store
  where
    part code value = case code of
      2 -> value .&. Word 0xffffff
      3 -> slice Signed 0 24 value
      4 -> halfOf value
      5 -> slice Signed 0 16 value
      6 -> value .>>. Word 16
      7 -> binary (ShiftRight Signed) value (Word 16)
      _ -> pure value

multiplyShort :: (Decoded) => Build ()
multiplyShort = do
  a <- operandA
  b <- immediateOr (number (field 20 16)) integerB
  c <- operandC
  x <- half (on 53) (signAt 48) a
  y <- half upperB (signAt 49) b
  raw <- applyShift (x .*. y)
  result <- case mode of
    1 -> half False Unsigned c >>= plus raw
    2 -> half True Unsigned c >>= plus raw
    3 -> do
      first <- signBit x
      second <- signBit y
      ((c .-. first) .-. second) >>= plus raw
    4 -> plus raw c .+. (b .<<. Word 16)
    _ -> plus raw c
  if merges then binary Merge result b >>= store else store result
  where
    kind = encoding
    short = kind == Registers || kind == Immediate
    upperB = if short then kind == Registers && on 35 else on 52
    applyShift value
      | if short then on 36 else kind == Constants && on 55 =
          value .<<. Word 16
      | otherwise = value
    merges = if short then on 37 else kind == Constants && on 56
    mode = field 50 (if short then 3 else 2)
    plus =
      sumOf
        plain
          { carryIn = on (if short then 38 else 54),
            withFlags = writesFlags
          }
    half upper sign = slice sign (if upper then 16 else 0) 16
    signBit value = (value .>>. Word 31) .<<. Word 16

dotProduct :: (Decoded) => Build ()
dotProduct = do
  (a, b, c) <- operandsABC
  let scaled lane =
        slice (signAt 49) (lane * width) width a
          .*. slice (signAt 47) (lane * width) width b
  terms <- traverse scaled lanes
  foldM (.+.) c terms >>= store
  where
    width = if on 48 then 16 else 8 :: Word32
    lanes = if on 48 then [0, 1] else [0 .. 3]
