module Durian.Shader.Guest.Flow
  ( module Durian.Shader.Guest.Flow,
    module Durian.Shader.Guest.Flow.Block,
  )
where

import Data.IntMap.Strict qualified as IntMap
import Data.List (mapAccumL)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Durian.Shader.Environment (ShaderError (..))
import Durian.Shader.Guest.Flow.Block
import Durian.Shader.Guest.Flow.Scan
import Durian.Shader.Ir (Leave (..))

readFlow :: ByteString -> ByteString -> Either ShaderError Flow
readFlow tables code = case attempt Source {push = plain, ..} of
  Left TooComplex -> attempt Source {push = tidy, ..}
  result -> result
  where
    plain target stack = target : stack
    tidy target stack
      | target `elem` stack = dropWhile (/= target) stack
      | otherwise = target : stack

attempt :: Source -> Either ShaderError Flow
attempt source = do
  keys <- discover source [start] (Set.singleton start)
  let numbers = Map.fromDistinctAscList (zip (Set.toAscList keys) [1 ..])
      scanned key number
        | key == halted = Right (number, Block [] Halt)
        | otherwise = do
            (body, end) <- scan source (`Map.member` numbers) key
            Right (number, Block body ((numbers Map.!) <$> end))
  found <- Map.elems <$> Map.traverseWithKey scanned numbers
  let entry = (0, Block [] (Goto (numbers Map.! start)))
      (_, blocks) = mapAccumL split (Map.size numbers + 1) (entry : found)
  Right (Flow (IntMap.fromList (concat blocks)))

discover :: Source -> [Key] -> Set Key -> Either ShaderError (Set Key)
discover _ [] seen = Right seen
discover source (key : rest) seen
  | Set.size seen > 4096 = Left TooComplex
  | otherwise = do
      (_, end) <- scan source (const False) key
      let fresh = Set.fromList (toList end) Set.\\ seen
      discover source (Set.toAscList fresh ++ rest) (Set.union seen fresh)

blockCount :: Flow -> Int
blockCount = maybe 0 ((+ 1) . fst) . IntMap.lookupMax . blocks

joinFlows :: Flow -> Flow -> Flow
joinFlows (Flow first) (Flow second) =
  Flow (IntMap.union (IntMap.map continued first) moved)
  where
    offset = blockCount (Flow first)
    moved = IntMap.map shifted (IntMap.mapKeysMonotonic (+ offset) second)
    continued block = case exit block of
      Halt -> block {exit = Goto offset}
      _ -> block
    shifted block = block {exit = (+ offset) <$> exit block}
