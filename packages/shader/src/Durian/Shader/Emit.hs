module Durian.Shader.Emit (Names (..), Hooks (..), Outcome, emitGraph) where

import Control.Monad (foldM_)
import Data.Function (on)
import Data.IntMap.Strict qualified as IntMap
import Data.List (nubBy)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Vector qualified as V
import Data.Vector.Unboxed qualified as U
import Durian.Shader.Emit.Node
import Durian.Shader.Emit.Value
import Durian.Shader.Graph hiding (order)
import Durian.Shader.Graph qualified as Graph
import Durian.Shader.Graph.Typing

emitGraph :: Names -> Types -> Graph -> Emit ()
emitGraph names types graph = case blockOrder (Graph.order graph) of
  [] -> quit
  root : rest -> do
    place <- if Set.null angles then pure Nothing else Just <$> cell F32
    enters <- if isLoop (Graph.order graph) root then restarted else here
    others <- traverse (\block -> (block,) <$> newLabel) rest
    let labels = IntMap.fromList ((root, enters) : others)
        circle value = if Set.member value angles then place else Nothing
        site = Site {known = IntMap.empty, ..}
        visit (known, recalls) block = do
          unless (block == root) (begin (labels IntMap.! block))
          let above = parent (Graph.order graph) U.! block
              before = IntMap.findWithDefault Map.empty above recalls
          (known', after) <-
            recollecting before (emitBlock site {known} block)
          pure (known', IntMap.insert block after recalls)
    foldM_ visit (IntMap.empty, IntMap.empty) (root : rest)
  where
    restarted = newLabel >>= \label -> label <$ jump label <* begin label
    angles = Set.intersection (turned Sine) (turned Cosine)
    turned way =
      Set.fromList
        [value | Node (Curve kind) [value] <- toList (nodes graph), kind == way]

emitBlock :: Site -> Int -> Emit (IntMap Held)
emitBlock before block = do
  opened <- foldM joint before (phis body)
  site <- foldM node opened (code body)
  arrivals site block
  known site <$ depart site (labels site IntMap.!) (leave body)
  where
    body = bodies before.graph V.! block
    item = (nodes before.graph V.!)
    typed = (before.types V.!)
    holding site number value =
      site {known = IntMap.insert number value (known site)}
    joint site number =
      holding site number . (`Held` typed number)
        <$> join number (kindOf (typed number))
    node site number =
      maybe site (holding site number)
        <$> emitNode site (typed number) (item number)

arrivals :: Site -> Int -> Emit ()
arrivals site block = do
  label <- here
  for_ (IntMap.toList edges) \(to, count) ->
    for_ (copiesBetween site.graph block to) \(number, value) -> do
      incoming <- valueAs site (typed number) value
      arrive number (replicate count (label, incoming))
  where
    typed = (site.types V.!)
    edges =
      IntMap.fromListWith
        (+)
        (map (,1) (exits (leave (bodies site.graph V.! block))))

exits :: Exit -> [Int]
exits = \case
  Fork _ one two | one == two -> [one]
  Choose _ choices ->
    let (cases, other) = distinct choices in map snd cases <> [other]
  end -> toList end

distinct :: (Eq value) => [(value, Int)] -> ([(value, Int)], Int)
distinct choices =
  (nubBy ((==) `on` fst) (init choices), snd (last choices))

depart :: Site -> (Int -> Label) -> Exit -> Emit ()
depart site at = \case
  Halt -> pure ()
  Goto next -> jump (at next)
  Fork chosen one two ->
    valueAs site Bool chosen >>= \holds -> branch holds (at one) (at two)
  Choose value choices -> do
    chosen <- valueAs site Uint value
    let (cases, other) = distinct choices
    targets <-
      traverse (\(wanted, to) -> (,at to) <$> whole (fromIntegral wanted)) cases
    choose chosen (at other) targets

copiesBetween :: Graph -> Int -> Int -> [(Int, Value)]
copiesBetween graph from to =
  [ (number, value)
  | number <- phis (bodies graph V.! to),
    (before, value) <- zip into (arguments (nodes graph V.! number)),
    before == from
  ]
  where
    into = predecessors (Graph.order graph) V.! to
