module Durian.Shader.Graph.Build
  ( module Durian.Shader.Graph.Build,
    module Durian.Shader.Graph.Build.Tables,
  )
where

import Data.IntMap.Strict qualified as IntMap
import Data.IntSet qualified as IntSet
import Data.Vector qualified as V
import Durian.Shader.Borrow (cursor, moving)
import Durian.Shader.Graph (Order (..), dominates)
import Durian.Shader.Graph.Build.Tables
import Durian.Shader.Ir

beginInstruction :: Int -> Value -> Build ()
beginInstruction position condition =
  moving \now -> now {place = position, active = condition}

activeGuard :: Build Value
activeGuard = active <$> cursor

nodeOf :: Value -> Build (Maybe Node)
nodeOf (Ref number) = Just <$> nodeAt number
nodeOf _ = pure Nothing

resolve :: Value -> Build Value
resolve value =
  nodeOf value >>= \case
    Just (Node Alias [target]) -> resolve target
    _ -> pure value

effect :: Op -> [Value] -> Build Value
effect operation values = Ref <$> (traverse resolve values >>= append . Node operation)

make :: Op -> [Value] -> Build Value
make operation values
  | isVolatile operation = effect operation values
  | otherwise = do
      node <- Node operation <$> traverse resolve values
      now <- cursor
      recall node (\owner -> dominates (layout now) owner (here now)) >>= \case
        Just number -> pure (Ref number)
        Nothing -> do
          number <- append node
          Ref number <$ remember number node

append :: Node -> Build Int
append node = do
  block <- here <$> cursor
  number <- addNode block node
  redraft block \draft -> draft {listing = number : listing draft}
  pure number

placePhi :: Int -> Build Int
placePhi block = do
  number <- addNode block (Node (Phi block) [])
  number <$ redraft block \draft -> draft {joints = number : joints draft}

completePhi :: Int -> [Value] -> Build ()
completePhi number values = do
  settled <- traverse resolve values
  node <- nodeAt number
  settleNode number $
    fromMaybe node {arguments = settled} (collapsed number settled)

collapsed :: Int -> [Value] -> Maybe Node
collapsed number values = case nub (filter (/= Ref number) values) of
  [] -> Just (Node Alias [zero])
  [single] -> Just (Node Alias [single])
  _ -> Nothing

writeVariable :: Int -> Value -> Build ()
writeVariable variable value =
  cursor >>= \now -> writeAt (here now) variable value

readVariable :: Int -> Build Value
readVariable variable =
  cursor >>= \now -> readAt variable (here now) >>= resolve

writeAt :: Int -> Int -> Value -> Build ()
writeAt block variable value = redraft block \draft ->
  draft {definitions = IntMap.insert variable value (definitions draft)}

readAt :: Int -> Int -> Build Value
readAt variable block = do
  draft <- draftOf block
  case IntMap.lookup variable (definitions draft) of
    Just value -> resolve value
    Nothing -> do
      value <- incoming variable block
      value <$ writeAt block variable value

incoming :: Int -> Int -> Build Value
incoming variable block = do
  now <- cursor
  let before = predecessors (layout now) V.! block
      ready = all (`IntSet.member` filled now) before
  case before of
    [] -> pure zero
    [single] | ready -> readAt variable single
    _ -> do
      number <- placePhi block
      writeAt block variable (Ref number)
      if ready
        then joinAt block (variable, number)
        else moving \later ->
          later
            { waiting = IntMap.insertWith (++) block [(variable, number)] (waiting later)
            }
      resolve (Ref number)

joinAt :: Int -> (Int, Int) -> Build ()
joinAt block (variable, number) = do
  now <- cursor
  traverse (readAt variable) (predecessors (layout now) V.! block)
    >>= completePhi number

fill :: Int -> Build Exit -> Build ()
fill block build = do
  moving \now -> now {here = block}
  leaving <- build
  redraft block \draft -> draft {end = leaving}
  moving \now -> now {filled = IntSet.insert block (filled now)}
  settleWaiting

settleWaiting :: Build ()
settleWaiting = do
  now <- cursor
  let ready block _ =
        all (`IntSet.member` filled now) (predecessors (layout now) V.! block)
      (settled, later) = IntMap.partitionWithKey ready (waiting now)
  unless (IntMap.null settled) do
    moving \changed -> changed {waiting = later}
    for_ (IntMap.toList settled) \(block, entries) ->
      for_ (reverse entries) (joinAt block)
    settleWaiting
