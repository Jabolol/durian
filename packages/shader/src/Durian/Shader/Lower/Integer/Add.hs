module Durian.Shader.Lower.Integer.Add where

import Durian.Shader.Lower.Common

data Sum = Sum
  { negateA :: !Bool,
    negateB :: !Bool,
    carryIn :: !Bool,
    withFlags :: !Bool
  }

plain :: Sum
plain = Sum False False False False

sumOf :: (Decoded) => Sum -> Value -> Value -> Build Value
sumOf Sum {..} a b
  | withFlags || carryIn = do
      x <- applyIf subtractA Not a
      y <- applyIf subtractB Not b
      extra <- entering
      partial <- x .+. y
      result <- partial .+. extra
      when withFlags do
        carry <- (partial `lessThan` x) .||. (result `lessThan` extra)
        overflow <- overflowed x y result
        resultFlags carryIn carry overflow result
      pure result
  | plusOne = (a .+. b) .+. Word 1
  | otherwise =
      applyIf subtractA IntNegate a .+. applyIf subtractB IntNegate b
  where
    plusOne = negateA && negateB
    subtractA = negateA && not plusOne
    subtractB = negateB && not plusOne
    entering
      | carryIn = numbered (getFlag CarryFlag)
      | negateA || negateB = pure (Word 1)
      | otherwise = pure zero

overflowed :: Value -> Value -> Value -> Build Value
overflowed a b result = isNegative ((a .^. result) .&. (b .^. result))

add :: (Decoded) => Build ()
add = do
  (a, b) <- operandsAB
  result <- sumOf options a b
  if not isWide && on 50
    then saturated a b result >>= store
    else store result
  where
    options
      | isWide = Sum (on 56) (on 55) (on 53) writesFlags
      | otherwise = Sum (on 49) (on 48) (on 43) writesFlags

saturated :: Value -> Value -> Value -> Build Value
saturated a b result = do
  overflow <- overflowed a b result
  limit <- select (isNegative a) (Word 0x80000000) (Word 0x7fffffff)
  select overflow limit result

addThree :: (Decoded) => Build ()
addThree = do
  a <- operandA >>= halfAt 35 >>= applyIf (on 51) IntNegate
  b <- integerB >>= halfAt 33 >>= applyIf (on 50) IntNegate
  c <- operandC >>= halfAt 31 >>= applyIf (on 49) IntNegate
  partial <- sumOf plain {carryIn = on 48} a b
  moved <- case selector 37 of
    1 -> do
      carry <- partial `lessThan` a
      (partial .>>. Word 16) .+. select carry (Word 0x10000) zero
    2 -> partial .<<. Word 16
    _ -> pure partial
  sumOf plain {withFlags = writesFlags} moved c >>= store
  where
    selector start = if fromRegisters then field start 2 else 0
    halfAt start value = case selector start of
      1 -> halfOf value
      2 -> value .>>. Word 16
      _ -> pure value

scaledAdd :: (Decoded) => Build ()
scaledAdd = do
  (a, b) <- operandsAB
  moved <- a .<<. number (field (wideOr 53 39) 5)
  sumOf (Sum (narrow 49) (narrow 48) False writesFlags) moved b >>= store
  where
    narrow place = not isWide && on place

loadAddress :: (Decoded) => Build ()
loadAddress = do
  a <- applyIf (on 45) IntNegate operandA
  b <- integerB
  moved <- a .<<. number (field 39 5)
  result <- sumOf plain {carryIn = on 46, withFlags = writesFlags} moved b
  when (field 48 3 /= 7) $
    (result `lessThan` moved) >>= setPredicate (field 48 3)
  store result

loadAddressHigh :: (Decoded) => Build ()
loadAddressHigh = do
  (a, b, c) <- operandsABC
  whole <- applyIf negative LongNegate (binary MakeLong a c)
  upper <- case amount of
    0 -> unary LongHigh whole
    _ ->
      unary
        LongLow
        (binary (LongShiftRight Unsigned) whole (number (32 - amount)))
  sumOf plain {carryIn = carry, withFlags = writesFlags} upper b >>= store
  where
    (amount, negative, carry) = case encoding of
      Constants -> (field 51 5, on 56, on 57)
      _ -> (field 28 5, on 37, on 38)
