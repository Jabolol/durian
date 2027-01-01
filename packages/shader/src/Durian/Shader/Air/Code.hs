module Durian.Shader.Air.Code
  ( module Durian.Shader.Air.Code,
    module Durian.Shader.Air.Code.Syntax,
    module Durian.Shader.Air.Code.Tables,
  )
where

import Data.IntMap.Strict qualified as IntMap
import Data.Map.Strict qualified as Map
import Durian.Shader.Air.Code.Syntax
import Durian.Shader.Air.Code.Tables
import Durian.Shader.Borrow (cursor, moving)

kindNumber :: Kind -> Emit Int
kindNumber kind = fst <$> interned kindSlot kind (kindRow kind)

kindRow :: Kind -> Emit Row
kindRow = \case
  Empty -> row 2 []
  F32 -> row 3 []
  F16 -> row 10 []
  I1 -> row 7 [1]
  I8 -> row 7 [8]
  I16 -> row 7 [16]
  I32 -> row 7 [32]
  I64 -> row 7 [64]
  Many count element -> kindNumber element >>= \at -> row 12 [count, at]
  Array count element -> kindNumber element >>= \at -> row 11 [count, at]
  Tuple packed members ->
    traverse kindNumber members >>= row 18 . (fromEnum packed :)
  Handle name -> pure (Opaque name)
  Pointer space target -> kindNumber target >>= \at -> row 8 [at, space]
  Procedure result taken ->
    traverse kindNumber (result : taken) >>= row 21 . (0 :)
  where
    row code = pure . Row code

literal :: Kind -> Literal -> Emit Operand
literal kind value =
  Constant
    <$> ( kindNumber kind >>= \number ->
            fst <$> interned literalSlot (number, value) (pure ())
        )

noteNumber :: Note -> Emit Int
noteNumber = \case
  Text content -> noteRow (Phrase content)
  Number value -> do
    place <- literal I32 (Whole value)
    number <- kindNumber I32
    noteRow (Valued number place)
  Entrance kind -> do
    number <- kindNumber (Pointer 0 kind)
    noteRow (Valued number (Callee 0))
  Notes members ->
    traverse noteNumber members >>= noteRow . Row 3 . map (+ 1)
  where
    noteRow row = fst <$> interned noteSlot row (pure ())

routine :: Family -> ByteString -> Kind -> [Kind] -> Emit (Int, Operand)
routine family name result taken = do
  (place, (number, _)) <- interned routineSlot name do
    number <- kindNumber (Procedure result taken)
    (number, family) <$ kindNumber (Pointer 0 (Procedure result taken))
  pure (number, Callee (place + 1))

argument :: ByteString -> Emit Operand
argument name = Argument . (Map.! name) . given <$> cursor

begin :: Label -> Emit ()
begin label = do
  place <- begun <$> cursor
  placeLabel label place
  moving \now -> now {begun = place + 1, current = label}

here :: Emit Label
here = current <$> cursor

perform :: Int -> [Field] -> Emit Operand
perform code fields = append (Yield code fields)

effect :: Int -> [Field] -> Emit ()
effect code fields = push (Act code fields)

append :: Step -> Emit Operand
append step = do
  push step
  place <- locals <$> cursor
  Local place <$ moving \now -> now {locals = place + 1}

newJoint :: Emit Joint
newJoint = negate . (+ 1) . locals <$> cursor

join :: Joint -> Kind -> Emit Operand
join place kind = kindNumber kind >>= append . Join place

arrive :: Joint -> [(Label, Operand)] -> Emit ()
arrive place incoming = moving \now ->
  now {joined = IntMap.insertWith (flip (<>)) place incoming (joined now)}

recalled :: [Operand] -> Emit Operand -> Emit Operand
recalled key act =
  cursor >>= maybe made pure . Map.lookup key . remembered
  where
    made = do
      value <- act
      value <$ moving \now ->
        now {remembered = Map.insert key value (remembered now)}

recollecting ::
  Map [Operand] Operand -> Emit value -> Emit (value, Map [Operand] Operand)
recollecting before act = do
  outside <- remembered <$> cursor
  moving \now -> now {remembered = before}
  value <- act
  inside <- remembered <$> cursor
  (value, inside) <$ moving \now -> now {remembered = outside}

aside :: Emit value -> Emit value
aside act =
  cursor >>= \now -> fst <$> recollecting (remembered now) act
