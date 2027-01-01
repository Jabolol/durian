module Durian.Shader.Lower.Common.Result where

import Durian.Shader.Graph.Build (Build)
import Durian.Shader.Ir
import Durian.Shader.Lower.Common.Instruction
import Durian.Shader.Lower.Common.Term
import Durian.Shader.Lower.Common.Variable

store,
  storeInteger,
  storeFloat,
  storeLong,
  storeDouble ::
    (Decoded) => Value -> Build ()
store = setRegister target
storeInteger result =
  resultFlags False (Truth False) (Truth False) result >> store result
storeFloat result = floatFlags result >> store result
storeLong long =
  traverse (`unary` long) [LongLow, LongHigh] >>= setRegisters target
storeDouble result =
  floatFlags result >> unary FloatToDouble result >>= storeLong

floatFlags :: (Decoded) => Value -> Build ()
floatFlags result = when writesFlags do
  empty <- binary (Compare EqualOrUnordered) result zero
  negative <- binary (Compare LessOrUnordered) result zero
  setFlags [empty, negative, Truth False, Truth False]

resultFlags :: (Decoded) => Bool -> Value -> Value -> Value -> Build ()
resultFlags chained carry overflow result = when writesFlags do
  empty <- isZero result
  whole <- if chained then empty .&&. getFlag ZeroFlag else pure empty
  negative <- isNegative result
  setFlags [whole, negative, carry, overflow]

combine :: Int -> Value -> Value -> Build Value
combine operation a b = case operation of
  0 -> a .&&. b
  1 -> a .||. b
  2 -> a .^^. b
  _ -> pure a

setPredicates :: (Decoded) => Value -> Value -> Value -> Build ()
setPredicates other first second = do
  one <- combine (field 45 2) first other
  two <- combine (field 45 2) second other
  setPredicate (field 3 3) one
  setPredicate (field 0 3) two

storePredicates :: (Decoded) => Value -> Build ()
storePredicates result = do
  other <- predicateC
  inverse result >>= setPredicates other result

joined :: (Decoded) => Value -> Build Value
joined test = predicateC >>= combine (field 45 2) test

maskOf :: (Decoded) => Int -> Value -> Build Value
maskOf asFloat test =
  select (joined test) (if on asFloat then float 1 else allOnes) zero

leastOrMost ::
  (Decoded) => Op -> Op -> Build Value -> Build Value -> Build Value
leastOrMost least most first second = do
  a <- first
  b <- second
  select predicateC (binary least a b) (binary most a b)

chooseBySign :: (Decoded) => Op -> Build Value -> Build ()
chooseBySign relation second = do
  a <- operandA
  b <- second
  c <- operandC
  select (binary relation c zero) a b >>= store
