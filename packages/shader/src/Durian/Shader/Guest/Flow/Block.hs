module Durian.Shader.Guest.Flow.Block where

import Data.Bits (complement, (.&.), (.|.))
import Durian.Shader.Guest.Decode (Instruction (..), Opcode (..), bits)
import Durian.Shader.Ir (Leave (..))

data Guard = Guard
  { guardPredicate :: !Int,
    guardInverted :: !Bool,
    guardCondition :: !Int
  }
  deriving (Eq)

data Block = Block
  { instructions :: ![Instruction],
    exit :: !(Leave Guard Int Int)
  }

newtype Flow = Flow {blocks :: IntMap Block}

always :: Guard
always = Guard 7 False 15

never :: Guard -> Bool
never guard' =
  guardCondition guard' == 0
    || (guardPredicate guard' == 7 && guardInverted guard')

guardOf :: Instruction -> Guard
guardOf instruction =
  always
    { guardPredicate = bits 16 3 (word instruction),
      guardInverted = testBit (word instruction) 19
    }

split :: Int -> (Int, Block) -> (Int, [(Int, Block)])
split fresh (number, Block body end) = case break needsBranch body of
  (_, []) -> (fresh, [(number, Block body end)])
  (before, guarded@(first : _)) ->
    ( final,
      (number, Block before (Fork (guardOf first) fresh (fresh + 1)))
        : (fresh, Block (map unguarded inside) (Goto (fresh + 1)))
        : others
    )
    where
      (inside, rest) = splitAt (steady (guardOf first) guarded) guarded
      (final, others) = split (fresh + 2) (fresh + 1, Block rest end)

steady :: Guard -> [Instruction] -> Int
steady guard' = go 0
  where
    go count instructions = case instructions of
      instruction : rest
        | guardOf instruction /= guard' -> count
        | clobbers (guardPredicate guard') instruction -> count + 1
        | otherwise -> go (count + 1) rest
      [] -> count

clobbers :: Int -> Instruction -> Bool
clobbers predicate Instruction {opcode, word} = case opcode of
  (Isetp; Fsetp; Dsetp; Hsetp2; Psetp; Csetp; Vsetp) ->
    predicate == bits 0 3 word || predicate == bits 3 3 word
  R2p -> True
  _ -> False

unguarded :: Instruction -> Instruction
unguarded instruction =
  instruction
    { word = (word instruction .&. complement 0xf0000) .|. 0x70000
    }

needsBranch :: Instruction -> Bool
needsBranch instruction =
  bits 16 3 (word instruction) /= 7
    && heavy (opcode instruction)
    && not (differentiates instruction)

differentiates :: Instruction -> Bool
differentiates Instruction {opcode, word} = case opcode of
  Tex -> bits 55 3 word `elem` [0, 2, 6]
  TexBindless -> bits 37 3 word `elem` [0, 2, 6]
  Texs -> bits 53 4 word `elem` [1, 4, 7, 10, 12]
  (Tmml; TmmlBindless) -> True
  _ -> False

heavy :: Opcode -> Bool
heavy name = case name of
  (Tex; TexBindless; Texs; Tld; TldBindless; Tlds) -> True
  (Tld4; Tld4Bindless; Tld4s; Txd; TxdBindless) -> True
  (Suld; Sust; Sured; Suatom; SuatomCas) -> True
  (Atom; AtomCas; Red) -> True
  (Ldg; Stg; Ld; St; Ldl; Stl) -> True
  (Membar; Ast) -> True
  _ -> False
