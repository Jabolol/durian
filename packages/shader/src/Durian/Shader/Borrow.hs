{-# LANGUAGE LinearTypes #-}
{-# LANGUAGE QualifiedDo #-}
{-# LANGUAGE QuantifiedConstraints #-}

module Durian.Shader.Borrow where

import Control.Functor.Linear qualified as Control
import Control.Monad (ap, liftM)
import Control.Monad.Borrow.Pure
import Data.Vector.Generic qualified as G
import Data.Vector.Generic.Mutable.Growable.Linear.Borrow.Unrestricted qualified as Growing
import Data.Vector.Generic.Mutable.Linear.Borrow.Unrestricted qualified as Fixed
import GHC.Exts (oneShot)
import Prelude.Linear (lseq, unur)

newtype Craft answer tables state a
  = Craft (forall α. state -> tables α %1 -> BO α (answer (tables α) state a))

class Answer answer where
  done :: a -> state -> tables %1 -> answer tables state a
  proceed ::
    (a -> state -> tables %1 -> BO α (answer tables state b)) ->
    answer tables state a %1 ->
    BO α (answer tables state b)

data Sure tables state a where
  Sure :: a -> state -> tables %1 -> Sure tables state a

instance Answer Sure where
  done = Sure
  {-# INLINE done #-}
  proceed next (Sure !value now tables) = next value now tables
  {-# INLINE proceed #-}

data Risky problem tables state a where
  Done :: a -> state -> tables %1 -> Risky problem tables state a
  Failed :: !problem -> Risky problem tables state a

instance Answer (Risky problem) where
  done = Done
  {-# INLINE done #-}
  proceed next = \case
    Done !value now tables -> next value now tables
    Failed problem -> Control.pure (Failed problem)
  {-# INLINE proceed #-}

instance (Answer answer) => Functor (Craft answer tables state) where
  fmap = liftM
  {-# INLINE fmap #-}

instance (Answer answer) => Applicative (Craft answer tables state) where
  pure value = Craft \ !now !tables -> Control.pure (done value now tables)
  {-# INLINE pure #-}
  (<*>) = ap
  {-# INLINE (<*>) #-}

instance (Answer answer) => Monad (Craft answer tables state) where
  Craft first >>= next = Craft $ oneShot \ !now !tables ->
    first now tables Control.>>= proceed \value then' tables' ->
      case next value of Craft act -> act then' tables'
  {-# INLINE (>>=) #-}

cursor ::
  (Answer answer) => Craft answer tables state state
cursor = Craft \ !now !tables -> Control.pure (done now now tables)
{-# INLINE cursor #-}

moving ::
  (Answer answer) => (state -> state) -> Craft answer tables state ()
moving step = Craft \now !tables ->
  case step now of !next -> Control.pure (done () next tables)
{-# INLINE moving #-}

failing ::
  (forall α. Consumable (tables α)) =>
  (state -> problem) -> Craft (Risky problem) tables state a
failing problem = Craft \now tables ->
  tables `lseq` Control.pure (Failed (problem now))

using ::
  (Answer answer) =>
  (forall α. tables α %1 -> BO α (Ur a, tables α)) ->
  Craft answer tables state a
using act = Craft \ !now tables ->
  act tables Control.<&> \(Ur value, tables') -> done value now tables'
{-# INLINE using #-}

altering ::
  (Answer answer) =>
  (forall α. tables α %1 -> BO α (tables α)) -> Craft answer tables state ()
altering act = using \tables -> (Ur (),) Control.<$> act tables
{-# INLINE altering #-}

at ::
  Part whole part ->
  (part %1 -> BO α (Ur a, part)) ->
  whole %1 ->
  BO α (Ur a, whole)
at field act whole = case field whole of
  Focus part rest -> (rest Control.<$>) Control.<$> act part
{-# INLINE at #-}

data Focus whole part where
  Focus :: part %1 -> (part %1 -> whole) %1 -> Focus whole part

type Part whole part = whole %1 -> Focus whole part

on ::
  (Control.Functor f) =>
  Part whole part -> (part %1 -> f part) -> whole %1 -> f whole
on field act whole = case field whole of
  Focus part rest -> rest Control.<$> act part
{-# INLINE on #-}

crafted ::
  state ->
  Craft answer tables state a ->
  tables α %1 ->
  BO α (answer (tables α) state a)
crafted start (Craft act) = act start
{-# INLINE crafted #-}

sure :: (Consumable tables) => Sure tables state a %1 -> Ur (a, state)
sure (Sure value end tables) = tables `lseq` Ur (value, end)

risked ::
  (Consumable tables) =>
  Risky problem tables state a %1 -> Ur (Either problem (a, state))
risked = \case
  Done value end tables -> tables `lseq` Ur (Right (value, end))
  Failed problem -> Ur (Left problem)

type Table v entry = Growing.GrowableVector v entry

growing ::
  (G.Vector v entry) =>
  Int -> BO α (Mut α (Table v entry), After α (Ur (v entry)))
growing size =
  borrowLinearlyM (Growing.withCapacity size) Control.<&> \(table, lent) ->
    (table, After (Growing.toVector (reclaim lent)))

holding :: After α (Ur (a -> b)) %1 -> After α (Ur a) %1 -> After α (Ur b)
holding use value = applied Control.<$> use Control.<*> value
  where
    applied :: Ur (a -> b) %1 -> Ur a %1 -> Ur b
    applied (Ur act) (Ur given) = Ur (act given)

inPlace ::
  (G.Vector v entry) =>
  v entry ->
  ( forall α.
    Mut α (Fixed.Vector v entry) %1 -> BO α (Mut α (Fixed.Vector v entry))
  ) ->
  v entry
inPlace start act = unur (linearly changed)
  where
    changed linear =
      Fixed.toVector
        ( modifyLinearOnlyBO_
            (Fixed.fromVector start linear)
            (\vector -> consume Control.<$> act vector)
        )
{-# INLINE inPlace #-}
