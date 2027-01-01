module Durian.Shader.Lower.Float.Arithmetic where

import Durian.Shader.Lower.Common

times, fused :: Int -> Op
times mode = if mode == 2 then MultiplyZero else Multiply
fused mode = if mode == 2 then FusedZero else Fused

saturated :: (Decoded) => Build Value -> Build ()
saturated value = applyIf (on (wideOr 55 50)) Saturate value >>= storeFloat

add :: (Decoded) => Build ()
add
  | isWide =
      binary
        Add
        (extended (on 54) (on 56) operandA)
        (extended (on 57) (on 53) floatB)
        >>= storeFloat
  | otherwise = saturated (binary Add (signedA operandA) (signedB floatB))

multiply :: (Decoded) => Build ()
multiply
  | isWide = saturated (binary (times (field 53 2)) operandA floatB)
  | otherwise =
      saturated
        ( binary
            (times (field 44 2))
            (operandA >>= scaled (field 41 3))
            (applyIf (on 48) Negate floatB)
        )

scaled :: Int -> Value -> Build Value
scaled amount value
  | amount `elem` [0, 7] = pure value
  | otherwise = binary Multiply value (float factor)
  where
    factor = 2 ^^ (if amount > 3 then 7 - amount else negate amount)

fusedAdd :: (Decoded) => Build ()
fusedAdd
  | isWide =
      combined
        (applyIf (on 56) Negate operandA)
        floatB
        (applyIf (on 57) Negate (getRegister target))
  | otherwise =
      combined
        operandA
        (applyIf (on 48) Negate floatB)
        (applyIf (on 49) Negate operandC)
  where
    combined a b c = saturated (ternary (fused (field 53 2)) a b c)

fusedAddDouble :: (Decoded) => Build ()
fusedAddDouble =
  ternary
    Fused
    doubleA
    (applyIf (on 48) Negate doubleB)
    (applyIf (on 49) Negate doubleC)
    >>= storeDouble

swizzledAdd :: (Decoded) => Build ()
swizzledAdd =
  binary (SwizzledAdd (field 28 8)) operandA floatB >>= storeFloat

curve :: (Decoded) => Build ()
curve = do
  a <- signedA operandA
  result <- case field 20 4 of
    6 -> highWord Reciprocal a
    7 -> highWord InverseRoot a
    8 -> unary (Curve Root) a
    code
      | code < 6 -> unary (Curve (toEnum code)) a
      | otherwise -> refuse
  applyIf (on 50) Saturate result >>= store

highWord :: Curve -> Value -> Build Value
highWord kind a =
  unary LongHigh . unary FloatToDouble . unary (Curve kind) $
    binary DoubleToFloat zero a

compareToMask :: (Decoded) => Build Value -> Build Value -> Build Value
compareToMask a b =
  binary
    relation
    (extended (on 54) (on 43) a)
    (extended (on 44) (on 53) b)
    >>= maskOf 52

compareToPredicates :: (Decoded) => Build Value -> Build Value -> Build ()
compareToPredicates a b =
  binary
    relation
    (extended (on 7) (on 43) a)
    (extended (on 44) (on 6) b)
    >>= storePredicates

relation :: (Decoded) => Op
relation = Compare (choice 48 4)

checkDivision :: (Decoded) => Build ()
checkDivision = do
  a <- signedA operandA
  b <- signedB floatB
  binary (Compare Equal) b zero .||. binary (Compare Unordered) a a
    >>= setPredicate (field 3 3)
