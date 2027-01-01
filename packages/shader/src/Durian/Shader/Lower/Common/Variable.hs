module Durian.Shader.Lower.Common.Variable where

import Durian.Shader.Graph.Build
  ( Build,
    activeGuard,
    readVariable,
    writeVariable,
  )
import Durian.Shader.Ir
import Durian.Shader.Lower.Common.Term

data Flag = ZeroFlag | SignFlag | CarryFlag | OverflowFlag
  deriving (Enum)

predicateVariable,
  outputVariable,
  carriedVariable,
  spillVariable ::
    Int -> Int
predicateVariable = (+ 256)
outputVariable = (+ 1024)
carriedVariable = (+ 1536)
spillVariable = (+ 2048)

setVariable :: Int -> Value -> Build ()
setVariable variable value =
  activeGuard >>= \case
    Truth True -> writeVariable variable value
    chosen ->
      select chosen value (readVariable variable) >>= writeVariable variable

getTruth :: Int -> Build Value
getTruth variable =
  readVariable variable >>= \case
    Word word -> pure (Truth (word /= 0))
    value -> pure value

getRegister :: Int -> Build Value
getRegister register
  | register >= 255 = pure zero
  | otherwise = readVariable register

getRegisterAt :: Int -> Int -> Build Value
getRegisterAt base index
  | base >= 255 = pure zero
  | otherwise = getRegister (base + index)

setRegister :: Int -> Value -> Build ()
setRegister register value =
  unless (register >= 255) (setVariable register value)

setRegisters :: Int -> [Value] -> Build ()
setRegisters register = zipWithM_ setRegister [register ..]

getPredicate :: Int -> Bool -> Build Value
getPredicate 7 inverted = pure (Truth (not inverted))
getPredicate predicate inverted =
  applyIf inverted BoolNot (getTruth (predicateVariable predicate))

setPredicate :: Int -> Value -> Build ()
setPredicate predicate value =
  unless (predicate == 7) (setVariable (predicateVariable predicate) value)

getFlag :: Flag -> Build Value
getFlag = getTruth . (+ 264) . fromEnum

setFlags :: [Value] -> Build ()
setFlags = zipWithM_ setVariable [264 ..]

condition :: Int -> Build Value
condition code = case code of
  0 -> pure (Truth False)
  1 -> (sign .&&. inverse empty) .^^. overflow
  2 -> empty .&&. inverse sign
  3 -> sign .^^. (empty .||. overflow)
  4 -> inverse less .&&. inverse empty
  5 -> inverse empty
  6 -> inverse less
  7 -> inverse (sign .&&. empty)
  8 -> sign .&&. empty
  9 -> less
  10 -> empty
  11 -> less .||. empty
  12 -> inverse sign .^^. (empty .||. overflow)
  13 -> sign .||. inverse empty
  14 -> inverse less .||. empty
  15 -> pure (Truth True)
  16 -> inverse overflow
  17 -> inverse carry
  18 -> inverse sign
  19 -> empty .||. inverse carry
  20 -> carry .&&. inverse empty
  21 -> sign
  22 -> carry
  23 -> overflow
  30 -> sign .||. empty
  31 -> inverse (sign .||. empty)
  _ -> unsupported ("condition code " ++ show code)
  where
    less = sign .^^. overflow
    empty = getFlag ZeroFlag
    sign = getFlag SignFlag
    carry = getFlag CarryFlag
    overflow = getFlag OverflowFlag
