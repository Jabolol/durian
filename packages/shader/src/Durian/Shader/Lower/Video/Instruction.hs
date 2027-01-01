module Durian.Shader.Lower.Video.Instruction where

import Durian.Shader.Lower.Common
import Durian.Shader.Lower.Video.Operand

multiplyAdd :: (Decoded) => Build ()
multiplyAdd = do
  (a, b) <- signedOperands
  c <- getRegister registerC
  raw <- binary (LongMultiply (sign a) (sign b)) (value a) (value b)
  left <- negated (mode == 2) raw
  right <- spreadSigned whole c >>= negated (mode == 1)
  total <- binary LongAdd left right >>= increased (mode == 3)
  moved <- case field 51 2 of
    1 -> binary (LongShiftRight whole) total (Word 7)
    2 -> binary (LongShiftRight whole) total (Word 15)
    _ -> pure total
  (if on 55 then saturated whole whole 32 moved else unary LongLow moved)
    >>= storeInteger
  where
    mode = field 53 2
    whole
      | on 48 || on 49 || mode == 1 || mode == 2 = Signed
      | otherwise = Unsigned

add :: (Decoded) => Build ()
add = do
  (a, b) <- signedOperands
  x <- spread a >>= negated (mode == 2)
  y <- spread b >>= negated (mode == 1)
  binary LongAdd x y >>= increased (mode == 3) >>= settled
  where
    mode = field 56 2

minimumMaximum :: (Decoded) => Build ()
minimumMaximum = do
  (a, b) <- signedOperands
  less <- below a b
  let (first, second) = if on 56 then (b, a) else (a, b)
      kind
        | sign a == sign b = sign a
        | otherwise = if on 56 then Unsigned else Signed
  select less (value first) (value second) >>= spreadSigned kind >>= settled

difference :: (Decoded) => Build ()
difference = signedOperands >>= uncurry distance >>= settled

differences :: (Decoded) => Build ()
differences = do
  (a, b) <- operandsAB
  parts <- for [0 .. 3] \index -> do
    x <- lane (signAt 48) (index * 8) 8 a
    y <- lane (signAt 49) (index * 8) 8 b
    less <- below x y
    select less (value y .-. value x) (value x .-. value y)
  whole <-
    if field 53 2 == 1
      then getRegister registerC >>= \c -> foldM (.+.) c parts
      else foldM placed zero (zip [0 ..] parts)
  store whole
  where
    placed whole (index, part) = insert (index * 8) 8 whole part

compareToRegister :: (Decoded) => Build ()
compareToRegister = do
  (a, b) <- signedOperands
  numbered (related (field 54 3) a b) >>= accumulate Unsigned

compareToPredicates :: (Decoded) => Build ()
compareToPredicates = do
  (a, b) <- signedOperands
  related (field 47 1 * 4 + field 43 2) a b >>= storePredicates

shiftBy :: (Decoded) => Op -> Build ()
shiftBy operation = do
  (a, b) <- operands Unsigned
  amount <-
    if on 49
      then value b .&. Word 31
      else atMost Unsigned 32 (value b)
  long <- spread a
  binary operation long amount >>= settled

settled :: (Decoded) => Value -> Build ()
settled total
  | on 55 =
      saturated Signed (signAt 54) size total >>= accumulate (signAt 54)
  | otherwise = unary LongLow total >>= accumulate (signAt 54)
  where
    size = case field 51 3 of
      (0; 1) -> 16
      (2; 3) -> 8
      _ -> 32

accumulate :: (Decoded) => Sign -> Value -> Build ()
accumulate kind part = do
  c <- getRegister registerC
  result <- case field 51 3 of
    0 -> insert 16 16 c part
    1 -> insert 0 16 c part
    2 -> insert 0 8 c part
    3 -> insert 16 8 c part
    4 -> part .+. c
    5 -> binary (IntMinimum kind) part c
    6 -> binary (IntMaximum kind) part c
    _ -> pure part
  storeInteger result
