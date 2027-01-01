module Durian.Shader.Guest.Decode
  ( Form (..),
    Opcode (..),
    Instruction (..),
    bits,
    decode,
    extend,
  )
where

import Data.Array (Array, accumArray, (!))
import Data.Bits ((.&.))
import Durian.Shader.Guest.Decode.Encoding (Row (Row, digits), rows)
import Durian.Shader.Guest.Decode.Opcode (Form (..), Opcode (..))

data Instruction = Instruction
  { opcode :: !Opcode,
    form :: !Form,
    word :: !Word64,
    address :: !Int
  }
  deriving (Eq)

indexBits :: Int
indexBits = 13

indices :: String -> [Int]
indices = foldl' step [0] . take indexBits . (++ repeat 'x')
  where
    step prefixes digit =
      [prefix * 2 + place | prefix <- prefixes, place <- choices digit]
    choices '0' = [0]
    choices '1' = [1]
    choices _ = [0, 1]

table :: Array Int (Maybe Row)
table =
  accumArray
    closest
    Nothing
    (0, 2 ^ indexBits - 1)
    [(index, row) | row <- rows, index <- indices (digits row)]
  where
    closest (Just old) new | precision old > precision new = Just old
    closest _ new = Just new
    precision = length . filter (/= 'x') . digits

decode :: Int -> Word64 -> Maybe Instruction
decode place value = instruction <$> table ! index
  where
    index = fromIntegral (value `unsafeShiftR` (64 - indexBits))
    instruction (Row name kind _) = Instruction name kind value place

bits :: Int -> Int -> Word64 -> Int
bits start size word =
  fromIntegral
    ((word `unsafeShiftR` start) .&. ((1 `unsafeShiftL` size) - 1))

extend :: Int -> Int -> Int
extend size value
  | testBit value (size - 1) = value - (1 `unsafeShiftL` size)
  | otherwise = value
