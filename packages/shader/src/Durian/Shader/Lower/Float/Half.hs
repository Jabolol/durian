module Durian.Shader.Lower.Float.Half where

import Durian.Shader.Lower.Common
import Durian.Shader.Lower.Float.Arithmetic (fused, times)

data Halves = Halves !Value !Value

both :: (Value -> Build Value) -> Halves -> Build Halves
both change (Halves low high) = Halves <$> change low <*> change high

paired :: Op -> Halves -> Halves -> Build Halves
paired operation (Halves a b) (Halves c d) =
  Halves <$> binary operation a c <*> binary operation b d

halvesOf :: Int -> Value -> Build Halves
halvesOf swizzle value = case swizzle of
  1 -> pure (Halves value value)
  2 -> twice <$> part 0
  3 -> twice <$> part 1
  _ -> Halves <$> part 0 <*> part 1
  where
    part index = unary (HalfToFloat index) value
    twice half = Halves half half

halvesA, halvesB :: (Decoded) => Build Halves
halvesA = operandA >>= halvesOf (field (wideOr 53 47) 2)
halvesB = immediateOr (number packed) integerB >>= halvesOf swizzle
  where
    packed =
      (field 20 9 `unsafeShiftL` 6)
        + (field 29 1 `unsafeShiftL` 15)
        + (field 30 9 `unsafeShiftL` 22)
        + (field 56 1 `unsafeShiftL` 31)
    swizzle = case encoding of
      Registers -> field 28 2
      Constants -> 1
      Swapped -> field 53 2
      _ -> 0

absoluteB, negativeB :: (Decoded) => Bool
absoluteB = case encoding of
  Registers -> on 30
  Constants -> on 54
  _ -> False
negativeB = case encoding of
  Registers -> on 31
  (Constants; Swapped) -> on 56
  _ -> False

registerOr :: (Decoded) => a -> a -> a
registerOr register other = if fromRegisters then register else other

narrowOn :: (Decoded) => Int -> Bool
narrowOn place = not isWide && on place

storeHalves :: (Decoded) => Bool -> Halves -> Build ()
storeHalves limited halves = do
  Halves low high <- both (applyIf limited Saturate) halves
  case if isWide then 0 else field 49 2 of
    0 -> binary PackHalves low high >>= store
    1 -> store low
    2 -> do
      old <- getRegister target
      packed <- binary PackHalves low zero
      binary Merge packed (old .>>. Word 16) >>= store
    _ -> do
      old <- getRegister target
      binary Merge old (binary PackHalves high zero) >>= store

add :: (Decoded) => Build ()
add = do
  a <- halvesA >>= both (extended (narrowOn 44) (on (wideOr 56 43)))
  b <- halvesB >>= both (extended absoluteB negativeB)
  paired Add a b >>= storeHalves (on (registerOr 32 52))

multiply :: (Decoded) => Build ()
multiply = do
  a <-
    halvesA >>= both (extended (narrowOn 44) (narrowOn (registerOr 31 43)))
  b <- halvesB >>= both (applyIf absoluteB Absolute)
  paired (times (field (wideOr 55 39) 2)) a b
    >>= storeHalves (on (registerOr 32 52))

fusedAdd :: (Decoded) => Build ()
fusedAdd = do
  Halves a b <- halvesA
  Halves c d <- halvesB >>= both (applyIf negativeB Negate)
  third <- if isWide then getRegister target else operandC
  Halves e f <- halvesOf swizzle third >>= both (applyIf negative Negate)
  low <- ternary (fused precision) a c e
  high <- ternary (fused precision) b d f
  storeHalves (narrowOn (registerOr 32 52)) (Halves low high)
  where
    (precision, negative, swizzle) = case encoding of
      Wide -> (field 55 2, on 52, 0)
      Registers -> (field 37 2, on 30, field 35 2)
      Swapped -> (field 57 2, on 51, 1)
      _ -> (field 57 2, on 51, field 53 2)

compared :: (Decoded) => Build Halves
compared = do
  a <- halvesA >>= both (extended (on 44) (on 43))
  b <- halvesB >>= both (extended absoluteB negativeB)
  paired (Compare (choice (registerOr 35 49) 4)) a b

compareToMask :: (Decoded) => Build ()
compareToMask = do
  Halves low high <- compared >>= both joined >>= both mask
  binary Merge low high >>= store
  where
    one = Word (if on (registerOr 49 53) then 0x3c00 else 0xffff)
    mask chosen = select chosen one zero

compareToPredicates :: (Decoded) => Build ()
compareToPredicates = do
  Halves low high <- compared
  other <- predicateC
  if on (registerOr 49 53)
    then do
      every <- low .&&. high
      inverse every >>= setPredicates other every
    else setPredicates other low high
