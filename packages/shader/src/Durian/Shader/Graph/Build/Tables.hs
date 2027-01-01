{-# LANGUAGE LinearTypes #-}
{-# LANGUAGE QualifiedDo #-}

module Durian.Shader.Graph.Build.Tables where

import Control.Functor.Linear qualified as Control
import Control.Monad.Borrow.Pure
import Data.Bits ((.&.))
import Data.IntMap.Strict qualified as IntMap
import Data.IntSet qualified as IntSet
import Data.Vector qualified as V
import Data.Vector.Generic.Mutable.Growable.Linear.Borrow.Unrestricted qualified as Growing
import Data.Vector.Generic.Mutable.Linear.Borrow.Unrestricted qualified as Fixed
import Data.Vector.Unboxed qualified as U
import Durian.Shader.Borrow
import Durian.Shader.Environment (ShaderError)
import Durian.Shader.Graph (Body (..), Graph (..), Order (..))
import Durian.Shader.Ir
import Prelude.Linear (lseq, unur)

data Cursor = Cursor
  { layout :: !Order,
    here :: !Int,
    place :: !Int,
    active :: !Value,
    filled :: !IntSet,
    waiting :: !(IntMap [(Int, Int)])
  }

data Draft = Draft
  { joints :: ![Int],
    listing :: ![Int],
    end :: !Exit,
    definitions :: !(IntMap Value)
  }

data Tables α
  = Tables
      (Mut α (Growing.GrowableVector V.Vector Node))
      (Mut α (Growing.GrowableVector U.Vector (Int, Int)))
      (Mut α (Fixed.Vector U.Vector Int))
      (Mut α (Fixed.Vector V.Vector Draft))
      (Mut α (Fixed.Vector V.Vector Value))

instance Consumable (Tables α) where
  consume (Tables nodes links buckets drafts names) =
    nodes `lseq` links `lseq` buckets `lseq` drafts `lseq` consume names

type Build = Craft (Risky ShaderError) Tables Cursor

type Slot α t = Part (Tables α) (Mut α t)

nodesPart :: Slot α (Growing.GrowableVector V.Vector Node)
nodesPart (Tables n l b d r) = Focus n \n' -> Tables n' l b d r

linksPart :: Slot α (Growing.GrowableVector U.Vector (Int, Int))
linksPart (Tables n l b d r) = Focus l \l' -> Tables n l' b d r

bucketsPart :: Slot α (Fixed.Vector U.Vector Int)
bucketsPart (Tables n l b d r) = Focus b \b' -> Tables n l b' d r

draftsPart :: Slot α (Fixed.Vector V.Vector Draft)
draftsPart (Tables n l b d r) = Focus d \d' -> Tables n l b d' r

namesPart :: Slot α (Fixed.Vector V.Vector Value)
namesPart (Tables n l b d r) = Focus r (Tables n l b d)

failWith :: (Int -> ShaderError) -> Build a
failWith problem = failing (problem . place)

nodeAt :: Int -> Build Node
nodeAt number = using (at nodesPart (Growing.unsafeGet number))

ownerOf :: Int -> Build Int
ownerOf number = fst <$> using (at linksPart (Growing.unsafeGet number))

addNode :: Int -> Node -> Build Int
addNode owner node = do
  number <- using $ at nodesPart \nodes -> Control.do
    (size, nodes') <- Growing.size nodes
    (size,) Control.<$> Growing.push node nodes'
  number <$ altering (on linksPart (Growing.push (owner, -1)))

settleNode :: Int -> Node -> Build ()
settleNode number !node = altering (on nodesPart (Growing.unsafeWrite number node))

draftOf :: Int -> Build Draft
draftOf block = using (at draftsPart (Fixed.unsafeGet block))

redraft :: Int -> (Draft -> Draft) -> Build ()
redraft block change = altering $ on draftsPart \drafts -> Control.do
  (Ur draft, drafts') <- Fixed.unsafeGet block drafts
  let !changed = change draft
  Fixed.unsafeWrite block changed drafts'

recall :: Node -> (Int -> Bool) -> Build (Maybe Int)
recall node wanted =
  using (at bucketsPart (Fixed.unsafeGet (bucket node))) >>= search
  where
    search number
      | number < 0 = pure Nothing
      | otherwise = do
          found <- nodeAt number
          (owner, next) <- using (at linksPart (Growing.unsafeGet number))
          if found == node && wanted owner
            then pure (Just number)
            else search next

remember :: Int -> Node -> Build ()
remember number node = do
  earlier <- using (at bucketsPart (Fixed.unsafeSet (bucket node) number))
  owner <- ownerOf number
  altering (on linksPart (Growing.unsafeWrite number (owner, earlier)))

bucket :: Node -> Int
bucket node = mixed .&. (bucketCount - 1)
  where
    hashed = key node
    mixed = hashed + hashed `div` 0x10000

bucketCount :: Int
bucketCount = 1024

renamed :: Int -> Build Value
renamed number = using (at namesPart (Fixed.unsafeGet number))

rename :: Int -> Value -> Build ()
rename number !value = altering (on namesPart (Fixed.unsafeWrite number value))

runBuild :: Order -> Int -> Build () -> Either ShaderError Graph
runBuild order names build = unur (linearly allocated)
  where
    allocated :: Linearly %1 -> Ur (Either ShaderError Graph)
    allocated linear = runBO linear Control.do
      (nodes, found) <- growing 512
      (links, others) <- growing 512
      (buckets, lentBuckets) <-
        borrowLinearlyM (Fixed.constant bucketCount (-1))
      (drafts, lentDrafts) <- borrowLinearlyM (Fixed.constant blocks blank)
      (titles, lentTitles) <- borrowLinearlyM (Fixed.constant names zero)
      Ur outcome <-
        risked
          Control.<$> crafted start build (Tables nodes links buckets drafts titles)
      Control.pure
        ( Control.pure
            (Ur \nodes' _ _ _ drafts' -> graphOf nodes' drafts' <$ outcome)
            `holding` found
            `holding` others
            `holding` After (Fixed.toVector (reclaim lentBuckets))
            `holding` After (Fixed.toVector (reclaim lentTitles))
            `holding` After (Fixed.toVector (reclaim lentDrafts))
        )

    blocks = V.length (predecessors order)
    blank = Draft [] [] Halt IntMap.empty
    start = Cursor order 0 0 (Truth True) IntSet.empty IntMap.empty

    graphOf found drafts = Graph order (V.map bodyOf drafts) found
    bodyOf draft =
      Body (reverse (joints draft)) (reverse (listing draft)) (end draft)
