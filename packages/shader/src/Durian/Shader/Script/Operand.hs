module Durian.Shader.Script.Operand
  ( Operand (..),
    Operands,
    flagsOf,
    operandIn,
    operandsOf,
    vectorSize,
  )
where

import Data.Bits (complement, (.&.))
import Data.Vector (Vector)
import Data.Vector qualified as V
import Durian.Shader.Graph (Graph (..))
import Durian.Shader.Ir

data Operand
  = Item !Int !Int !Word32
  | Bank !Int !Int !Word32
  | Literal !Word32
  | Plain !Word32
  | Mark !(Int, Int)
  deriving (Eq, Show)

type Operands = Vector Operand

negative, unsigned' :: Word32
negative = bit 31
unsigned' = bit 30

flagsOf :: Operand -> Word32
flagsOf = \case
  Item _ _ flags -> flags
  Bank _ _ flags -> flags
  _ -> 0

changed :: (Word32 -> Word32) -> (Word32 -> Word32) -> Operand -> Operand
changed onFlags onBits = \case
  Item number part flags -> Item number part (onFlags flags)
  Bank bank index flags -> Bank bank index (onFlags flags)
  Literal value -> Literal (onBits value)
  other -> other

flipped, cleared :: Operand -> Operand
flipped = changed (`xor` negative) (`xor` negative)
cleared = changed (const unsigned') (.&. complement negative)

operandIn :: Operands -> Value -> Operand
operandIn found = \case
  Word value -> Literal value
  Truth holds -> Literal (if holds then 1 else 0)
  Ref number -> found V.! number

operandsOf :: (Int -> Int) -> Int -> Graph -> Operands
operandsOf bankOf support graph = found
  where
    found = V.imap resolve (nodes graph)
    operand = operandIn found
    resolve number (Node operation values) = case (operation, values) of
      (Alias, [value]) -> operand value
      (Negate, [value]) -> flipped (operand value)
      (Absolute, [value]) -> cleared (operand value)
      (Constant slot index, _) -> Bank (bankOf slot) index 0
      (Input VerticalDirection, _) -> Bank support 8 0
      (Input AlphaReference, _) -> Bank support 10 0
      (Extract part, [value]) -> extracted part (operand value)
      _ -> Item number 0 0
    extracted part = \case
      Item number _ flags
        | size <- vectorSize (op (nodes graph V.! number)),
          size > 1 ->
            Item number (min part (size - 1)) flags
      other -> other

vectorSize :: Op -> Int
vectorSize = \case
  Load _ Double -> 2
  operation | Vector _ <- resultType operation -> 4
  _ -> 1
