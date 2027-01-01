{-# LANGUAGE LinearTypes #-}
{-# LANGUAGE QualifiedDo #-}

module Durian.Shader.Air.Code.Tables where

import Control.Functor.Linear qualified as Control
import Control.Monad.Borrow.Pure
import Data.IntMap.Strict qualified as IntMap
import Data.Map.Strict qualified as Map
import Data.Vector qualified as V
import Data.Vector.Generic.Mutable.Growable.Linear.Borrow.Unrestricted qualified as Growing
import Data.Vector.Unboxed qualified as U
import Durian.Shader.Air.Code.Index
import Durian.Shader.Air.Code.Syntax
import Durian.Shader.Borrow
import Prelude.Linear (lseq, unur)

data Point = Point
  { given :: !(Map ByteString Int),
    locals :: !Int,
    begun :: !Int,
    current :: !Label,
    joined :: !(IntMap [(Label, Operand)]),
    remembered :: !(Map [Operand] Operand)
  }

data Code = Code
  { kinds :: !(V.Vector (Kind, Row)),
    literals :: !(V.Vector ((Int, Literal), ())),
    notes :: !(V.Vector (Row, ())),
    routines :: !(V.Vector (ByteString, (Int, Family))),
    steps :: !(V.Vector Step),
    blocks :: !(U.Vector Int),
    finish :: !Point
  }

data Tables α where
  Tables ::
    Index α Kind Row %1 ->
    Index α (Int, Literal) () %1 ->
    Index α Row () %1 ->
    Index α ByteString (Int, Family) %1 ->
    Mut α (Growing.GrowableVector V.Vector Step) %1 ->
    Mut α (Growing.GrowableVector U.Vector Int) %1 ->
    Tables α

instance Consumable (Tables α) where
  consume (Tables k l n r s b) =
    k `lseq` l `lseq` n `lseq` r `lseq` s `lseq` consume b

type Emit = Craft Sure Tables Point

type Slot key value =
  forall α. Part (Tables α) (Index α key value)

kindSlot :: Slot Kind Row
kindSlot (Tables k l n r s b) = Focus k \k' -> Tables k' l n r s b
{-# INLINE kindSlot #-}

literalSlot :: Slot (Int, Literal) ()
literalSlot (Tables k l n r s b) = Focus l \l' -> Tables k l' n r s b
{-# INLINE literalSlot #-}

noteSlot :: Slot Row ()
noteSlot (Tables k l n r s b) = Focus n \n' -> Tables k l n' r s b
{-# INLINE noteSlot #-}

routineSlot :: Slot ByteString (Int, Family)
routineSlot (Tables k l n r s b) = Focus r \r' -> Tables k l n r' s b
{-# INLINE routineSlot #-}

interned ::
  (Key key) => Slot key value -> key -> Emit value -> Emit (Int, value)
interned slot wanted make =
  using (at slot (sought wanted)) >>= \place ->
    if place >= 0
      then (place,) <$> using (at slot (valueAt place))
      else do
        value <- make
        (,value) <$> using (at slot (added wanted value))
{-# INLINE interned #-}

push :: Step -> Emit ()
push !step = using \(Tables k l n r s b) ->
  Growing.push step s Control.<&> \s' -> (Ur (), Tables k l n r s' b)

newLabel :: Emit Label
newLabel = using \(Tables k l n r s b) -> Control.do
  (label, b') <- Growing.size b
  Growing.push (-1) b' Control.<&> \b'' -> (label, Tables k l n r s b'')

placeLabel :: Label -> Int -> Emit ()
placeLabel label place = using \(Tables k l n r s b) ->
  Growing.unsafeWrite label place b Control.<&> \b' ->
    (Ur (), Tables k l n r s b')

runEmit :: [ByteString] -> Emit a -> (a, Code)
runEmit arguments build = unur (linearly allocated)
  where
    given = Map.fromList (zip arguments [0 ..])
    start = Point given 0 0 0 IntMap.empty Map.empty

    allocated linear = runBO linear Control.do
      (k, kinds) <- newIndex
      (l, literals) <- newIndex
      (n, notes) <- newIndex
      (r, routines) <- newIndex
      (s, steps) <- growing 256
      (b, blocks) <- growing 32
      Ur made <- sure Control.<$> crafted start build (Tables k l n r s b)
      Control.pure
        ( Control.pure (Ur \k' l' n' r' s' b' -> Code k' l' n' r' s' b' <$> made)
            `holding` kinds
            `holding` literals
            `holding` notes
            `holding` routines
            `holding` steps
            `holding` blocks
        )
