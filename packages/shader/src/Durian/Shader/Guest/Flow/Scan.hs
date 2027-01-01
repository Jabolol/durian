module Durian.Shader.Guest.Flow.Scan
  ( Source (..),
    Key,
    scan,
    start,
    halted,
  )
where

import Data.ByteString qualified as BS
import Data.Set qualified as Set
import Durian.Shader.Environment (ShaderError (..))
import Durian.Shader.Guest.Decode
  ( Instruction (..),
    Opcode (..),
    bits,
    decode,
    extend,
  )
import Durian.Shader.Guest.Flow.Block (Guard (..), always, guardOf, never)
import Durian.Shader.Guest.Header (codeWord)
import Durian.Shader.Ir (Leave (..))

data Purpose = Join | Break | Continue | Return | Long | Leave
  deriving (Eq, Ord)

type Target = (Purpose, Int)

type Key = (Int, [Target])

data Source = Source
  { tables :: !ByteString,
    code :: !ByteString,
    push :: Target -> [Target] -> [Target]
  }

start, halted :: Key
start = (8, [])
halted = (-8, [])

normal :: Int -> Int
normal place
  | place `rem` 32 == 0 = place + 8
  | otherwise = place

pop :: Purpose -> [Target] -> Maybe Key
pop purpose stack = case dropWhile ((/= purpose) . fst) stack of
  (_, target) : rest -> Just (target, rest)
  [] -> Nothing

fetch :: ByteString -> Int -> Either ShaderError (Maybe Instruction)
fetch code place
  | place < 0 || place `rem` 8 /= 0 || place + 8 > BS.length code =
      Right Nothing
  | otherwise = maybe unknown (Right . Just) (decode place value)
  where
    value = codeWord code place
    unknown = Left (UnknownInstruction place value)

scan ::
  Source ->
  (Key -> Bool) ->
  Key ->
  Either ShaderError ([Instruction], Leave Guard Int Key)
scan source cut (begin, initial) = go [] (normal begin) initial
  where
    entry = (normal begin, initial)
    close done end = Right (reverse done, end)
    go done place stack
      | (place, stack) /= entry,
        cut (place, stack) =
          close done (Goto (place, stack))
      | otherwise =
          fetch (code source) place >>= \case
            Nothing -> close done Halt
            Just instruction -> case step source done stack instruction of
              Pass target -> go done after target
              Keep -> go (instruction : done) after stack
              End end -> close done end
              Fail problem -> Left problem
      where
        after = normal (place + 8)

data Step
  = Pass ![Target]
  | Keep
  | End !(Leave Guard Int Key)
  | Fail !ShaderError

step :: Source -> [Instruction] -> [Target] -> Instruction -> Step
step source done stack instruction = case opcode instruction of
  Ssy -> remember Join
  Pbk -> remember Break
  Pcnt -> remember Continue
  Pret -> remember Return
  Plongjmp -> remember Long
  Pexit -> remember Leave
  Sync -> leave (pop Join stack)
  Brk -> leave (pop Break stack)
  Cont -> leave (pop Continue stack)
  Ret -> leave (pop Return stack)
  Longjmp -> leave (pop Long stack)
  Exit -> leave (pop Leave stack)
  Bra | near -> leave (Just (target, stack))
  Cal | near -> End (Goto (target, (Return, after) : stack))
  Brx -> either Fail (End . Choose index . map choice) entries
  (Bra; Cal; Jcal; Jmp; Jmx; Rtt) ->
    Fail (Unsupported (address instruction) (show (opcode instruction)))
  _ -> Keep
  where
    near = not (testBit (word instruction) 5)
    target = normal (relative instruction)
    after = normal (address instruction + 8)
    remember purpose = Pass (push source (purpose, target) stack)
    index = register instruction
    entries = jumpEntries (tables source) instruction done
    choice (value, place) = (value, (normal place, stack))
    leave = branch condition (after, stack)
    condition =
      (guardOf instruction) {guardCondition = bits 0 5 (word instruction)}

branch :: Guard -> Key -> Maybe Key -> Step
branch guard' next@(_, stack) target
  | never guard' = Pass stack
  | guard' == always = End (maybe Halt Goto target)
  | target == Just next = End (Goto next)
  | otherwise = End (Fork guard' (fromMaybe halted target) next)

relative :: Instruction -> Int
relative instruction =
  address instruction + 8 + extend 24 (bits 20 24 (word instruction))

jumpEntries ::
  ByteString ->
  Instruction ->
  [Instruction] ->
  Either ShaderError [(Word32, Int)]
jumpEntries tables jump before =
  case dropWhile (not . writes (register jump)) before of
    earlier@(loading : _)
      | opcode loading == Ldc,
        entries@(_ : _) <- map (entryAt tables) (places loading earlier) ->
          Right (map (\entry -> (entry, target entry)) (unique entries))
    _ -> Left (MissingJumpTable (address jump))
  where
    unique = Set.toAscList . Set.fromList
    target entry = relative jump + extend 32 (fromIntegral entry)
    places loading earlier =
      takeWhile
        (\place -> place >= 0 && place + 4 <= BS.length tables)
        [base, base + 4 .. base + 4 * largest (register loading) earlier]
      where
        base = extend 16 (bits 20 16 (word loading))

entryAt :: ByteString -> Int -> Word32
entryAt tables place =
  BS.foldr
    (\byte rest -> rest * 256 + fromIntegral byte)
    0
    (BS.take 4 (BS.drop place tables))

register :: Instruction -> Int
register = bits 8 8 . word

writes :: Int -> Instruction -> Bool
writes wanted instruction = bits 0 8 (word instruction) == wanted && stores
  where
    stores = case opcode instruction of
      (Isetp; Fsetp; Stg; Stl; Ast; Kil; Nop) -> False
      _ -> True

largest :: Int -> [Instruction] -> Int
largest wanted before = case dropWhile (not . writes wanted) before of
  instruction : rest -> case opcode instruction of
    Imnmx -> bits 20 19 (word instruction)
    (Shl; ShfLeft; Iadd) -> largest (register instruction) rest
    Mov -> largest (bits 20 8 (word instruction)) rest
    _ -> 255
  [] -> 255
