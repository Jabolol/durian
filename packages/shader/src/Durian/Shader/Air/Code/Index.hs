{-# LANGUAGE LinearTypes #-}
{-# LANGUAGE MagicHash #-}
{-# LANGUAGE QualifiedDo #-}

module Durian.Shader.Air.Code.Index where

import Control.Functor.Linear qualified as Control
import Control.Monad.Borrow.Pure
import Data.Bits ((.&.))
import Data.ByteString qualified as BS
import Data.Vector qualified as V
import Data.Vector.Generic.Mutable.Growable.Linear.Borrow.Unrestricted qualified as Growing
import Data.Vector.Generic.Mutable.Linear.Borrow.Unrestricted qualified as Fixed
import Data.Vector.Unboxed qualified as U
import Durian.Shader.Air.Code.Syntax
import Durian.Shader.Borrow (growing)
import GHC.Exts (Int (I#), dataToTag#)
import Prelude.Linear (lseq)

type Table v entry = Growing.GrowableVector v entry

data Index α key value where
  Index ::
    Mut α (Table V.Vector (key, value)) %1 ->
    Mut α (Table U.Vector Int) %1 ->
    Mut α (Fixed.Vector U.Vector Int) %1 ->
    Index α key value

instance Consumable (Index α key value) where
  consume (Index entries chain buckets) =
    entries `lseq` chain `lseq` consume buckets

newIndex :: BO α (Index α key value, After α (Ur (V.Vector (key, value))))
newIndex = Control.do
  (entries, found) <- growing 64
  (chain, lentChain) <- borrowLinearlyM (Growing.withCapacity 64)
  (buckets, lentBuckets) <- borrowLinearlyM (Fixed.constant bucketCount (-1))
  Control.pure
    ( Index entries chain buckets,
      After case found of
        After entries' ->
          reclaim lentChain `lseq` reclaim lentBuckets `lseq` entries'
    )

bucketCount :: Int
bucketCount = 256

bucketOf :: (Key key) => key -> Int
bucketOf entry = key entry .&. (bucketCount - 1)

sought ::
  (Key key) =>
  key -> Index α key value %1 -> BO α (Ur Int, Index α key value)
sought !wanted (Index entries chain buckets) = Control.do
  (Ur first, buckets') <- Fixed.unsafeGet (bucketOf wanted) buckets
  search buckets' first entries chain
  where
    search buckets' place entries' chain'
      | place < 0 = Control.pure (Ur place, Index entries' chain' buckets')
      | otherwise = Control.do
          (Ur (known, _), same) <- Growing.unsafeGet place entries'
          if known == wanted
            then Control.pure (Ur place, Index same chain' buckets')
            else Control.do
              (Ur next, rest) <- Growing.unsafeGet place chain'
              search buckets' next same rest
{-# INLINE sought #-}

valueAt ::
  Int -> Index α key value %1 -> BO α (Ur value, Index α key value)
valueAt place (Index entries chain buckets) =
  Growing.unsafeGet place entries Control.<&> \(Ur (_, value), entries') ->
    (Ur value, Index entries' chain buckets)
{-# INLINE valueAt #-}

added ::
  (Key key) =>
  key -> value -> Index α key value %1 -> BO α (Ur Int, Index α key value)
added !wanted !value (Index entries chain buckets) = Control.do
  (Ur place, grown) <- Growing.size entries
  entries' <- Growing.push (wanted, value) grown
  (Ur first, buckets') <- Fixed.unsafeSet (bucketOf wanted) place buckets
  chain' <- Growing.push first chain
  Control.pure (Ur place, Index entries' chain' buckets')
{-# INLINE added #-}

class (Eq entry) => Key entry where
  key :: entry -> Int

mixed :: Int -> Int -> Int
mixed one two = product' `xor` (product' `unsafeShiftR` 29)
  where
    product' = (one `xor` two) * 0x2545f4914f6cdd1d
{-# INLINE mixed #-}

instance Key ByteString where
  key = BS.foldl' (\seen -> mixed seen . fromIntegral) 0

instance Key Kind where
  key = \case
    Many count kind -> mixed (8 + count) (key kind)
    Array count kind -> mixed (24 + count) (key kind)
    Tuple _ members -> foldl' (\seen -> mixed seen . key) 9 members
    Handle name -> key name
    Pointer space kind -> mixed (16 + space) (key kind)
    Procedure result taken ->
      foldl' (\seen -> mixed seen . key) 10 (result : taken)
    plain -> I# (dataToTag# plain)

instance Key (Int, Literal) where
  key (kind, literal) = mixed kind case literal of
    Whole value -> value + 2
    Real bits -> fromIntegral bits
    Zero -> 0
    Undefined -> 1

instance Key Row where
  key = \case
    Row code fields -> foldl' mixed code fields
    Valued kind value -> mixed kind case value of
      Constant place -> place
      _ -> -1
    Opaque name -> key name
    Phrase content -> key content
