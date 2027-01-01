module Durian.Shader.Lower.Common.Term where

import Durian.Shader.Environment (ShaderError (..))
import Durian.Shader.Graph.Build (Build, failWith)
import Durian.Shader.Graph.Fold (fold)
import Durian.Shader.Ir

infixl 8 .<<., .>>.

infixl 7 .*., .&.

infixl 6 .+., .-., .^.

infixl 5 .|.

infixl 3 .&&.

infixl 2 .||., .^^.

class Term term where
  term :: term -> Build Value

instance Term Value where
  term = pure

instance Term (Build Value) where
  term = id

nullary :: Op -> Build Value
nullary operation = fold operation []

input :: Source -> Build Value
input = nullary . Input

unary :: (Term a) => Op -> a -> Build Value
unary operation a = term a >>= \x -> fold operation [x]

binary :: (Term a, Term b) => Op -> a -> b -> Build Value
binary operation a b =
  term a >>= \x -> term b >>= \y -> fold operation [x, y]

ternary :: (Term a, Term b, Term c) => Op -> a -> b -> c -> Build Value
ternary operation a b c =
  term a >>= \x -> term b >>= \y -> term c >>= \z -> fold operation [x, y, z]

emit :: Op -> [Value] -> Build ()
emit operation = void . fold operation

applyIf :: (Term a) => Bool -> Op -> a -> Build Value
applyIf wanted operation = if wanted then unary operation else term

whenever :: Bool -> Build a -> Build [a]
whenever wanted act = if wanted then pure <$> act else pure []

number :: (Integral a) => a -> Value
number = Word . fromIntegral

allOnes :: Value
allOnes = Word 0xffffffff

(.+.),
  (.-.),
  (.*.),
  (.&.),
  (.|.),
  (.^.),
  (.<<.),
  (.>>.) ::
    (Term a, Term b) => a -> b -> Build Value
(.+.) = binary IntAdd
(.-.) = binary IntSubtract
(.*.) = binary IntMultiply
(.&.) = binary And
(.|.) = binary Or
(.^.) = binary Xor
(.<<.) = binary ShiftLeft
(.>>.) = binary (ShiftRight Unsigned)

(.&&.),
  (.||.),
  (.^^.),
  lessThan ::
    (Term a, Term b) => a -> b -> Build Value
(.&&.) = binary BoolAnd
(.||.) = binary BoolOr
(.^^.) = binary BoolXor
lessThan = binary (IntCompare Unsigned Less)

inverse, numbered, halfOf :: (Term a) => a -> Build Value
inverse = unary BoolNot
numbered truth = select truth (Word 1) zero
halfOf a = a .&. Word 0xffff

extended :: (Term a) => Bool -> Bool -> a -> Build Value
extended absolute negative =
  applyIf absolute Absolute >=> applyIf negative Negate

select :: (Term a, Term b, Term c) => a -> b -> c -> Build Value
select = ternary Select

slice :: (Term a) => Sign -> Word32 -> Word32 -> a -> Build Value
slice sign start size a =
  term a >>= \x -> fold (ExtractBits sign) [x, Word start, Word size]

insert :: Word32 -> Word32 -> Value -> Value -> Build Value
insert start size base part =
  fold InsertBits [base, part, Word start, Word size]

isZero, isNegative :: (Term a) => a -> Build Value
isZero a = binary (IntCompare Unsigned Equal) a zero
isNegative a = binary (IntCompare Signed Less) a zero

atMost, atLeast :: (Term a) => Sign -> Word32 -> a -> Build Value
atMost sign limit a = binary (IntMinimum sign) a (Word limit)
atLeast sign limit a = binary (IntMaximum sign) a (Word limit)

filling :: Sign -> Value -> Build Value
filling Unsigned _ = pure zero
filling Signed value = binary (ShiftRight Signed) value (Word 31)

clampTo :: Word32 -> Sign -> Sign -> Value -> Build Value
clampTo width to from value = case (to, from) of
  (Signed, Signed) -> atMost Signed highest (atLeast Signed lowest value)
  (Signed, Unsigned) -> atMost Unsigned highest value
  (Unsigned, Signed) -> atMost Unsigned whole (atLeast Signed 0 value)
  (Unsigned, Unsigned) -> atMost Unsigned whole value
  where
    highest = 2 ^ (width - 1) - 1
    lowest = negate (2 ^ (width - 1))
    whole = 2 ^ width - 1

unsupported :: String -> Build a
unsupported reason = failWith (`Unsupported` reason)
