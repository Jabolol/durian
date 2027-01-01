module Durian.Shader.Air.Instruct.Memory where

import Durian.Shader.Air.Code
import Durian.Shader.Air.Instruct.Term

cell :: Kind -> Emit Operand
cell kind = do
  number <- kindNumber kind
  _ <- kindNumber (Pointer 0 kind)
  size <- kindNumber I32
  one <- whole 1
  perform
    19
    [Plain number, Plain size, Exact one, Plain (alignment kind + 64)]

alignment :: Kind -> Int
alignment = \case
  I1; I8 -> 1
  I16; F16 -> 2
  I64; Pointer _ _; Many 2 _ -> 4
  Many 3 _; Many 4 _ -> 5
  _ -> 3

load :: (Term term) => Kind -> Int -> term -> Emit Operand
load kind align term = do
  from <- operand term
  number <- kindNumber kind
  perform 20 [Use from, Plain number, Plain align, Plain 0]

loadWord :: (Term term) => term -> Emit Operand
loadWord = load I32 3

store :: (Term one, Term two) => Int -> one -> two -> Emit ()
store align one two = do
  to <- operand one
  value <- operand two
  effect 44 [Use to, Use value, Plain align, Plain 0]

storeWord :: (Term one, Term two) => one -> two -> Emit ()
storeWord = store 3

offset :: (Term one, Term two) => Kind -> one -> two -> Emit Operand
offset kind one two = do
  from <- operand one
  place <- operand two
  number <- kindNumber kind
  perform 43 [Plain 1, Plain number, Use from, Use place]

rowOf :: Kind -> Operand -> Operand -> Emit Operand
rowOf kind place number =
  recalled [place, number] $
    load (Many 4 kind) 5 (offset (Many 4 kind) place number)

several :: Int -> Kind -> Kind
several count kind = if count == 1 then kind else Many count kind

element :: (Term one, Term two) => one -> two -> Emit Operand
element one two = do
  vector <- operand one
  place <- operand two
  perform 6 [Use vector, Use place]

member :: Int -> Operand -> Emit Operand
member place value = perform 26 [Use value, Plain place]

gathered :: Kind -> [Operand] -> Emit Operand
gathered _ [value] = pure value
gathered kind values = filledBy insert (Many (length values) kind) values
  where
    insert vector place value = do
      at <- whole place
      perform 7 [Use vector, Use value, Use at]

built :: Kind -> [Operand] -> Emit Operand
built = filledBy \structure place value ->
  perform 27 [Use structure, Use value, Plain place]

filledBy ::
  (Operand -> Int -> Operand -> Emit Operand) ->
  Kind ->
  [Operand] ->
  Emit Operand
filledBy insert kind values = do
  start <- literal kind Undefined
  foldM (uncurry . insert) start (zip [0 ..] values)

spread :: Int -> Operand -> Emit [Operand]
spread 1 vector = pure [vector]
spread count vector = traverse (element vector) [0 .. count - 1]
