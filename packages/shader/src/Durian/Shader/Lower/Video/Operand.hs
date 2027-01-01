module Durian.Shader.Lower.Video.Operand where

import Durian.Shader.Guest.Decode (extend)
import Durian.Shader.Lower.Common

data Operand = Operand
  { sign :: !Sign,
    small :: !Bool,
    value :: !Value
  }

signedOperands :: (Decoded) => Build (Operand, Operand)
signedOperands = operands (signAt 49)

operands :: (Decoded) => Sign -> Build (Operand, Operand)
operands signB = do
  a <- operandA >>= selected (signAt 48) (field 36 3)
  b <-
    if on 50
      then getRegister registerB >>= selected signB (field 28 3)
      else pure (Operand signB True (number immediate))
  pure (a, b)
  where
    immediate = case signB of
      Signed -> extend 16 (field 20 16)
      Unsigned -> field 20 16

selected :: Sign -> Int -> Value -> Build Operand
selected sign code source
  | code < 4 = lane sign (fromIntegral code * 8) 8 source
  | code < 6 = lane sign (fromIntegral (code - 4) * 16) 16 source
  | otherwise = pure (Operand sign False source)

lane :: Sign -> Word32 -> Word32 -> Value -> Build Operand
lane sign start size source = Operand sign True <$> slice sign start size source

below :: Operand -> Operand -> Build Value
below a b
  | sign a == sign b = compared (sign a)
  | fits a, fits b = compared Signed
  | sign a == Signed = isNegative (value a) .||. compared Unsigned
  | otherwise =
      binary (IntCompare Signed GreaterEqual) (value b) zero
        .&&. compared Unsigned
  where
    compared kind = binary (IntCompare kind Less) (value a) (value b)
    fits operand = sign operand == Signed || small operand

related :: Int -> Operand -> Operand -> Build Value
related code a b = case code of
  0 -> pure (Truth False)
  1 -> less
  2 -> inverse unequal
  3 -> inverse greater
  4 -> greater
  5 -> inverse (inverse unequal)
  6 -> inverse less
  _ -> pure (Truth True)
  where
    less = below a b
    greater = below b a
    unequal = less .||. greater

spread :: Operand -> Build Value
spread operand = spreadSigned (sign operand) (value operand)

spreadSigned :: Sign -> Value -> Build Value
spreadSigned kind low = binary MakeLong low (filling kind low)

negated :: (Term a) => Bool -> a -> Build Value
negated wanted = applyIf wanted LongNegate

increased :: Bool -> Value -> Build Value
increased wanted long
  | wanted = binary LongAdd long (binary MakeLong (Word 1) zero)
  | otherwise = pure long

distance :: Operand -> Operand -> Build Value
distance a b = do
  less <- below a b
  x <- spread a
  y <- spread b
  up <- binary LongAdd y (negated True x)
  down <- binary LongAdd x (negated True y)
  let half part = select less (unary part up) (unary part down)
  binary MakeLong (half LongLow) (half LongHigh)

saturated :: Sign -> Sign -> Word32 -> Value -> Build Value
saturated source kind size long = do
  low <- unary LongLow long
  high <- unary LongHigh long
  negative <- case source of
    Unsigned -> pure (Truth False)
    Signed -> isNegative high
  limit <- case kind of
    Unsigned -> select negative zero allOnes
    Signed -> select negative (Word 0x80000000) (Word 0x7fffffff)
  fits <- binary (IntCompare Unsigned Equal) high (filling kind low)
  whole <- select fits low limit
  if size == 32 then pure whole else clampTo size kind kind whole
