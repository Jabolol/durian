{-# LANGUAGE LinearTypes #-}
{-# LANGUAGE QualifiedDo #-}

module Durian.Shader.Graph where

import Control.Functor.Linear qualified as Control
import Control.Monad.Borrow.Pure
import Data.IntSet qualified as IntSet
import Data.List (sortOn)
import Data.Ord (Down (..))
import Data.Vector (Vector)
import Data.Vector qualified as V
import Data.Vector.Generic.Mutable.Linear.Borrow.Unrestricted qualified as Fixed
import Data.Vector.Unboxed qualified as U
import Durian.Shader.Borrow (inPlace)
import Durian.Shader.Ir (Exit, Node)

data Body = Body
  { phis :: ![Int],
    code :: ![Int],
    leave :: !Exit
  }

data Graph = Graph
  { order :: !Order,
    bodies :: !(Vector Body),
    nodes :: !(Vector Node)
  }

data Order = Order
  { blockOrder :: ![Int],
    rank :: !(U.Vector Int),
    predecessors :: !(V.Vector [Int]),
    parent :: !(U.Vector Int)
  }

orderOf :: Int -> (Int -> [Int]) -> Order
orderOf count successors =
  Order
    { blockOrder = blocks,
      rank = ranks,
      predecessors = before,
      parent = dominators ranks before (drop 1 blocks)
    }
  where
    blocks = postorder successors 0
    ranks = U.replicate count (-1) U.// zip blocks [0 ..]
    before =
      V.accum
        (flip (:))
        (V.replicate count [])
        [ (next, block)
        | block <- sortOn Down blocks,
          next <- nub (successors block)
        ]

postorder :: (Int -> [Int]) -> Int -> [Int]
postorder successors start = snd (visit start (IntSet.empty, []))
  where
    visit block (seen, done)
      | IntSet.member block seen = (seen, done)
      | otherwise =
          (block :)
            <$> foldr visit (IntSet.insert block seen, done) (successors block)

type Tree = Fixed.Vector U.Vector Int

dominators :: U.Vector Int -> V.Vector [Int] -> [Int] -> U.Vector Int
dominators ranks before blocks = inPlace start settle
  where
    start = U.replicate (U.length ranks) (-1) U.// [(0, 0)]

    settle :: Mut α Tree %1 -> BO α (Mut α Tree)
    settle tree = Control.do
      (Ur changed, tree') <- pass False blocks tree
      if changed then settle tree' else Control.pure tree'

    pass :: Bool -> [Int] -> Mut α Tree %1 -> BO α (Ur Bool, Mut α Tree)
    pass changed [] tree = Control.pure (Ur changed, tree)
    pass changed (block : rest) tree = Control.do
      (Ur above, tree') <- meeting (-1) (before V.! block) tree
      (Ur old, tree'') <- Fixed.set block above tree'
      pass (changed || old /= above) rest tree''

    meeting :: Int -> [Int] -> Mut α Tree %1 -> BO α (Ur Int, Mut α Tree)
    meeting above [] tree = Control.pure (Ur above, tree)
    meeting above (block : rest) tree = Control.do
      (Ur known, tree') <- Fixed.get block tree
      if known < 0
        then meeting above rest tree'
        else Control.do
          (Ur common, tree'') <-
            if above < 0
              then Control.pure (Ur block, tree')
              else meet above block tree'
          meeting common rest tree''

    meet :: Int -> Int -> Mut α Tree %1 -> BO α (Ur Int, Mut α Tree)
    meet one two tree
      | one == two = Control.pure (Ur one, tree)
      | ranks U.! one > ranks U.! two = Control.do
          (Ur above, tree') <- Fixed.get one tree
          meet above two tree'
      | otherwise = Control.do
          (Ur above, tree') <- Fixed.get two tree
          meet one above tree'

dominates :: Order -> Int -> Int -> Bool
dominates order above = go
  where
    height = rank order U.! above
    go below =
      below == above
        || (rank order U.! below > height && go (parent order U.! below))

isLoop :: Order -> Int -> Bool
isLoop order block =
  any
    (\from -> rank order U.! from >= rank order U.! block)
    (predecessors order V.! block)
