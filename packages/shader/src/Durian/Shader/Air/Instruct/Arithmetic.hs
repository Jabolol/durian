module Durian.Shader.Air.Instruct.Arithmetic
  ( (.+),
    (.-),
    (.*),
    (./),
    (.<<),
    (.>>),
    (.>>>),
    (.&),
    (.|),
    (.^),
    (.==),
    (./=),
    negated,
    shortened,
    widened,
    widenedSigned,
    widenedReal,
    reread,
    testReal,
    testWhole,
    select,
    paired,
  )
where

import Durian.Shader.Air.Code
import Durian.Shader.Air.Instruct.Term
import Durian.Shader.Ir.Type (Relation (..), Sign (..), includes)

infixl 8 .<<, .>>, .>>>

infixl 7 .*, ./, .&

infixl 6 .+, .-, .^

infixl 5 .|

infix 4 .==, ./=

type Binary =
  forall one two. (Term one, Term two) => one -> two -> Emit Operand

(.+), (.-), (.*), (./), (.<<), (.>>), (.>>>), (.&), (.|), (.^) :: Binary
(.+) = binary 0
(.-) = binary 1
(.*) = binary 2
(./) = binary 4
(.<<) = binary 7
(.>>) = binary 8
(.>>>) = binary 9
(.&) = binary 10
(.|) = binary 11
(.^) = binary 12

binary :: Int -> Binary
binary = coded 2

coded :: Int -> Int -> Binary
coded number code one two = do
  first <- operand one
  second <- operand two
  perform number [Use first, Use second, Plain code]

(.==), (./=) :: Binary
(.==) = testWhole Unsigned Equal
(./=) = testWhole Unsigned NotEqual

testReal :: Relation -> Binary
testReal relation =
  coded 28 (sum [code | (place, code) <- codes, includes relation place])
  where
    codes = [(0, 4), (1, 1), (2, 2), (3, 8)]

testWhole :: Sign -> Relation -> Binary
testWhole sign relation = coded 28 case relation of
  NotEqual -> 33
  Greater -> 34 + signs
  GreaterEqual -> 35 + signs
  Less -> 36 + signs
  LessEqual -> 37 + signs
  _ -> 32
  where
    signs = if sign == Signed then 4 else 0

negated :: Operand -> Emit Operand
negated value = perform 56 [Use value, Plain 0, Plain 88]

type Cast = forall term. (Term term) => Kind -> term -> Emit Operand

shortened, widened, widenedSigned, widenedReal, reread :: Cast
shortened = cast 0
widened = cast 1
widenedSigned = cast 2
widenedReal = cast 8
reread = cast 11

cast :: Int -> Cast
cast code kind term = do
  value <- operand term
  number <- kindNumber kind
  perform 3 [Use value, Plain number, Plain code]

select ::
  (Term one, Term two, Term three) => one -> two -> three -> Emit Operand
select one two three = do
  condition <- operand one
  yes <- operand two
  no <- operand three
  perform 29 [Use yes, Use no, Use condition]

paired :: (Term low, Term high) => low -> high -> Emit Operand
paired low high = do
  below <- widened I64 low
  above <- widened I64 high
  below .| (above .<< long 32)
