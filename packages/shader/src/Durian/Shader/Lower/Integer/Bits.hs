module Durian.Shader.Lower.Integer.Bits where

import Durian.Shader.Lower.Common

data Range = Range
  { offset :: !Value,
    start :: !Value,
    count :: !Value
  }

rangeOf :: Value -> Build Range
rangeOf control = do
  offset <- control .&. Word 0xff
  size <- slice Unsigned 8 8 control
  start <- atMost Unsigned 31 offset
  count <- binary (IntMinimum Unsigned) size (Word 32 .-. start)
  pure Range {..}

extractField :: (Decoded) => Build ()
extractField = do
  a <- applyIf (on 40) ReverseBits operandA
  Range {..} <- integerB >>= rangeOf
  part <- ternary (ExtractBits (signAt 48)) a start count
  result <-
    if on 48 then pure part else select (offset `lessThan` Word 32) part zero
  storeInteger result

insertField :: (Decoded) => Build ()
insertField = do
  (a, b, c) <- operandsABC
  Range {..} <- rangeOf b
  whole <- fold InsertBits [c, a, start, count]
  select (offset `lessThan` Word 32) whole c >>= storeInteger

findLeading :: (Decoded) => Build ()
findLeading = do
  found <- unary (LeadingBit (signAt 48)) (applyIf (on 40) Not integerB)
  result <-
    if on 41
      then
        select
          (binary (IntCompare Unsigned Equal) found allOnes)
          found
          (found .^. Word 31)
      else pure found
  storeInteger result

permuteBytes :: (Decoded) => Build ()
permuteBytes
  | field 48 4 /= 0 = refuse
  | otherwise = do
      (a, b, c) <- operandsABC
      long <- binary MakeLong a c
      parts <- for [0 .. 3] \index ->
        permuted long b (index * 4) .<<. Word (index * 8)
      foldM (.|.) zero parts >>= store

permuted :: Value -> Value -> Word32 -> Build Value
permuted long controls place = do
  control <- slice Unsigned place 4 controls
  distance <- (control .&. Word 7) .<<. Word 3
  byte <- unary LongLow (binary (LongShiftRight Unsigned) long distance)
  plain <- byte .&. Word 0xff
  spread <- slice Signed 7 1 byte .&. Word 0xff
  select (binary (IntCompare Unsigned Greater) control (Word 7)) spread plain

convert :: (Decoded) => Build ()
convert = do
  part <- integerB >>= slice from (if width == 32 then 0 else place) width
  value <- applyIf (on 45) IntNegate (applyIf (on 49) IntAbsolute part)
  result <-
    if on 50
      then clampTo widthAfter to from value
      else slice to 0 widthAfter value
  storeInteger result
  where
    from = signAt 13
    to = signAt 12
    place = fromIntegral (field 41 2 * 8)
    width = 8 * 2 ^ field 10 2
    widthAfter = 8 * 2 ^ field 8 2

shiftLeft, shiftRight :: (Decoded) => Build ()
shiftLeft = do
  (a, b) <- operandsAB
  shifted ShiftLeft a b (pure zero)
shiftRight = do
  a <- applyIf (on 40) ReverseBits operandA
  b <- integerB
  shifted (ShiftRight (signAt 48)) a b (filling (signAt 48) a)

shifted :: (Decoded) => Op -> Value -> Value -> Build Value -> Build ()
shifted operation a b outside
  | on 39 = binary operation a (b .&. Word 31) >>= storeInteger
  | otherwise = do
      value <- binary operation a b
      select (b `lessThan` Word 32) value outside >>= storeInteger

funnelLeft, funnelRight :: (Decoded) => Build ()
funnelLeft = funnel LongShiftLeft LongHigh Unsigned
funnelRight = funnel (LongShiftRight sign) LongLow sign
  where
    sign = if field 37 2 == 3 then Signed else Unsigned

funnel :: (Decoded) => Op -> Op -> Sign -> Build ()
funnel operation part sign = do
  a <- operandA
  b <- immediateOr (number (field 20 6)) integerB
  c <- operandC
  amount <-
    if wraps then b .&. Word (limit - 1) else atMost Unsigned limit b
  value <- unary part (binary operation (binary MakeLong a c) amount)
  result <-
    if wraps || not long
      then pure value
      else select (amount `lessThan` Word limit) value (filling sign c)
  storeInteger result
  where
    wraps = on 50
    long = field 37 2 >= 2
    limit = if long then 64 else 32
