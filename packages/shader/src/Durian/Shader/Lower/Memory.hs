module Durian.Shader.Lower.Memory where

import Data.Bits (countTrailingZeros)
import Data.Bits qualified as Bits
import Durian.Shader.Guest.Decode (extend)
import Durian.Shader.Lower.Common

load, keep :: (Decoded) => Space -> Int -> [Value] -> Build ()
load space sizeAt place = do
  value <- fold (Load space width) place
  case wordCount width of
    1 -> store value
    count ->
      traverse (\index -> unary (Extract index) value) [0 .. count - 1]
        >>= setRegisters target
  where
    width = widthOf (field sizeAt 3)
keep space sizeAt place = do
  values <- traverse (getRegisterAt target) [0 .. wordCount width - 1]
  emit (Store space width) (place ++ values)
  where
    width = widthOf (field sizeAt 3)

loadLocal, keepLocal :: (Decoded, Staged) => Build ()
loadLocal
  | ask promoted =
      forSpilled \register slot -> readVariable slot >>= setRegister register
  | otherwise = localAddress >>= load Local 48
keepLocal
  | ask promoted =
      forSpilled \register slot -> getRegister register >>= setVariable slot
  | otherwise = localAddress >>= keep Local 48

forSpilled :: (Decoded) => (Int -> Int -> Build ()) -> Build ()
forSpilled act =
  for_ [0 .. wordCount (widthOf (field 48 3)) - 1] \index ->
    act (target + index) (spillVariable (signedField 20 24 `div` 4 + index))

localAddress :: (Decoded) => Build [Value]
localAddress = pure <$> operandA .+. number (signedField 20 24)

globalAddress :: (Decoded) => Int -> Int -> Int -> Build [Value]
globalAddress start size wideAt = do
  low <- operandA
  high <- if on wideAt then getRegisterAt registerA 1 else pure zero
  case signedField start size of
    0 -> pure [low, high]
    offset -> do
      result <- low .+. number offset
      carry <- result `lessThan` number offset
      extra <-
        if offset < 0
          then select carry zero allOnes
          else select carry (Word 1) zero
      upper <- high .+. extra
      pure [result, upper]

widthOf :: Int -> Width
widthOf = \case
  0 -> Byte Unsigned
  1 -> Byte Signed
  2 -> Short Unsigned
  3 -> Short Signed
  4 -> Single
  5 -> Double
  _ -> Quad

atomic, reduce, exchange :: (Decoded) => Build ()
atomic = do
  place <- globalAddress 28 20 48
  modify place (operationAt 52 4) (field 49 3) registerB
    >>= setRegisters target
reduce = do
  place <- globalAddress 28 20 48
  void (modify place (operationAt 23 3) (field 20 3) target)
exchange
  | on 49 = unsupported "64-bit compare and swap"
  | otherwise = do
      place <- globalAddress 28 20 48
      expected <- getRegisterAt registerB 0
      wanted <- getRegisterAt registerB 1
      fold (Atomically AtomicCompare Uint) (place ++ [expected, wanted])
        >>= store

operationAt :: (Decoded) => Int -> Int -> Atomic
operationAt start size = case field start size of
  code | code <= fromEnum AtomicExchange -> toEnum code
  _ -> AtomicAdd

modify :: [Value] -> Atomic -> Int -> Int -> Build [Value]
modify place operation kind register = case kind of
  0 -> single operation Uint
  1 -> single operation Sint
  3 -> single AtomicFloatAdd Float
  4 -> unsupported "atomic half addition"
  _
    | kind /= 5,
      operation `elem` [AtomicMin, AtomicMax] -> do
        value <-
          binary MakeLong (getRegisterAt register 0) (getRegisterAt register 1)
        result <- fold (AtomicLong operation) (place ++ [value])
        traverse (`unary` result) [LongLow, LongHigh]
    | otherwise -> unsupported "64-bit atomic"
  where
    single chosen element = do
      value <- getRegister register
      pure <$> fold (Atomically chosen element) (place ++ [value])

loadConstant :: (Decoded) => Build ()
loadConstant = do
  base <- operandA
  (bank, inside) <-
    if field 44 2 >= 2
      then do
        upper <- base .>>. Word 16
        lower <- halfOf base
        (,lower) <$> upper .+. number slot
      else pure (number slot, base)
  place <- inside .+. number (signedField 20 16)
  first <- constantWord bank place
  let part sign size kept =
        ternary
          (ExtractBits sign)
          first
          ((place .&. Word kept) .<<. Word 3)
          (Word size)
          >>= store
  case widthOf (field 48 3) of
    Byte sign -> part sign 8 3
    Short sign -> part sign 16 2
    Single -> store first
    Double -> do
      second <- place .+. Word 4 >>= constantWord bank
      setRegisters target [first, second]
    Quad -> unsupported "constant size"
  where
    slot = field 36 5

constantWord :: Value -> Value -> Build Value
constantWord (Word slot) (Word offset)
  | offset < 65536 =
      nullary
        (Constant (fromIntegral slot) (fromIntegral (offset `unsafeShiftR` 2)))
  | otherwise = pure zero
constantWord bank place = do
  (row, component) <- splitPlace place
  case bank of
    Word slot -> binary (ConstantAt (fromIntegral slot)) row component
    _ -> ternary ConstantAny bank row component

splitPlace :: Value -> Build (Value, Value)
splitPlace place = do
  (base, amount) <-
    nodeOf place >>= \case
      Just (Node IntAdd [base, Word amount]) -> pure (base, amount)
      _ -> pure (place, 0)
  aligned <- isAligned base
  if aligned
    then do
      row <- rowOf base .+. number (extend 32 (fromIntegral amount) `div` 16)
      pure (row, Word ((amount `unsafeShiftR` 2) Bits..&. 3))
    else do
      row <- place .>>. Word 4
      (row,) <$> slice Unsigned 2 2 place

rowOf :: Value -> Build Value
rowOf place =
  nodeOf place >>= \case
    Just (Node ShiftLeft [a, Word count])
      | count >= 4 -> a .<<. Word (count - 4)
    Just (Node IntMultiply [a, Word factor])
      | sixteens factor -> a .*. Word (factor `unsafeShiftR` 4)
    Just (Node IntAdd [a, b]) -> rowOf a .+. rowOf b
    _ -> place .>>. Word 4

isAligned :: Value -> Build Bool
isAligned (Word word) = pure (sixteens word)
isAligned place =
  nodeOf place >>= \case
    Just (Node ShiftLeft [_, Word count]) -> pure (count >= 4)
    Just (Node IntMultiply [_, Word factor]) -> pure (sixteens factor)
    Just (Node And [_, Word kept]) -> pure (sixteens kept)
    Just (Node IntAdd [a, b]) -> both a b
    Just (Node Select [_, a, b]) -> both a b
    _ -> pure False
  where
    both a b = (&&) <$> isAligned a <*> isAligned b

sixteens :: Word32 -> Bool
sixteens word = countTrailingZeros word >= 4
