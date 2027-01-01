module Durian.Shader.Lower.Common.Instruction where

import Durian.Shader.Environment (Environment)
import Durian.Shader.Graph.Build (Build)
import Durian.Shader.Guest.Decode
  ( Form (..),
    Instruction (..),
    bits,
    extend,
  )
import Durian.Shader.Guest.Flow.Block (Flow)
import Durian.Shader.Guest.Header (Header)
import Durian.Shader.Ir
import Durian.Shader.Lower.Common.Term
import Durian.Shader.Lower.Common.Variable

data Plan = Plan
  { planStage :: !Stage,
    environment :: !Environment,
    header :: !Header,
    flow :: !Flow,
    leadingFlow :: !(Maybe Flow),
    finalVariables :: ![Int],
    alphaVariable :: !(Maybe Int)
  }

data Context = Context
  { plan :: !Plan,
    carried :: !IntSet,
    leading :: !Bool,
    promoted :: !Bool,
    indirectOutputs :: !Bool
  }

type Staged = (?context :: Context)

type Decoded = (?instruction :: Instruction)

ask :: (Staged) => (Context -> a) -> a
ask part = part ?context

inStage :: (Staged) => Stage -> Bool
inStage = (== ask (planStage . plan))

encoding :: (Decoded) => Form
encoding = form ?instruction

field, signedField :: (Decoded) => Int -> Int -> Int
field start size = bits start size (word ?instruction)
signedField start size = extend size (field start size)

choice :: (Decoded, Enum a) => Int -> Int -> a
choice start size = toEnum (field start size)

on :: (Decoded) => Int -> Bool
on = testBit (word ?instruction)

signAt :: (Decoded) => Int -> Sign
signAt place = if on place then Signed else Unsigned

isWide, fromRegisters, writesFlags :: (Decoded) => Bool
isWide = encoding == Wide
fromRegisters = encoding == Registers
writesFlags = on (wideOr 52 47)

wideOr :: (Decoded) => a -> a -> a
wideOr wide narrow = if isWide then wide else narrow

target, registerA, registerB, registerC :: (Decoded) => Int
target = field 0 8
registerA = field 8 8
registerB = field 20 8
registerC = field 39 8

refuse :: (Decoded) => Build a
refuse = unsupported (show (opcode ?instruction))

operandA, operandC, integerB, floatB :: (Decoded) => Build Value
operandA = getRegister registerA
operandC = case encoding of
  Swapped -> constantB 0
  _ -> getRegister registerC
integerB = operandB (number (extend 20 shortImmediate))
floatB = operandB (number (shortImmediate `unsafeShiftL` 12))

operandsAB :: (Decoded) => Build (Value, Value)
operandsAB = (,) <$> operandA <*> integerB

operandsABC :: (Decoded) => Build (Value, Value, Value)
operandsABC = (,,) <$> operandA <*> integerB <*> operandC

constantB :: (Decoded) => Int -> Build Value
constantB index = nullary (Constant (field 34 5) (field 20 14 + index))

shortImmediate :: (Decoded) => Int
shortImmediate = field 20 19 + field 56 1 `unsafeShiftL` 19

operandB :: (Decoded) => Value -> Build Value
operandB immediate = case encoding of
  Immediate -> pure immediate
  Constants -> constantB 0
  Swapped -> getRegister registerC
  Wide -> pure (number (field 20 32))
  _ -> getRegister registerB

immediateOr :: (Decoded) => Value -> Build Value -> Build Value
immediateOr immediate other =
  if encoding == Immediate then pure immediate else other

immediateAt :: (Decoded) => Int -> Int -> Int -> Int -> Build Value
immediateAt place start size register
  | on place = pure (number (field start size))
  | otherwise = getRegister (field register 8)

doubleAt :: Int -> Build Value
doubleAt register =
  binary DoubleToFloat (getRegister register) (getRegister (register + 1))

doubleConstant, doubleA, doubleB, doubleC :: (Decoded) => Build Value
doubleConstant = binary DoubleToFloat (constantB 0) (constantB 1)
doubleA = doubleAt registerA
doubleB = case encoding of
  Immediate ->
    binary DoubleToFloat zero (number (shortImmediate `unsafeShiftL` 12))
  Constants -> doubleConstant
  Swapped -> doubleAt registerC
  _ -> doubleAt registerB
doubleC = case encoding of
  Swapped -> doubleConstant
  _ -> doubleAt registerC

signedA, signedB :: (Decoded) => Build Value -> Build Value
signedA = extended (on 46) (on 48)
signedB = extended (on 49) (on 45)

predicateAt :: (Decoded) => Int -> Int -> Build Value
predicateAt start inverted = getPredicate (field start 3) (on inverted)

predicateC :: (Decoded) => Build Value
predicateC = predicateAt 39 42
