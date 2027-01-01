module Durian.Shader.Script.Register
  ( Section (..),
    Access (..),
    assign,
  )
where

import Data.IntMap.Strict qualified as IntMap
import Data.IntSet qualified as IntSet
import Data.List (find, partition, sortOn)

data Access = Access
  { reading :: ![Int],
    writing :: !(Maybe (Int, Int))
  }

data Section = Section
  { joined :: ![Int],
    following :: ![Int],
    steps :: ![Access]
  }

type Span = (Int, Int)

assign :: Int -> [(Int, Section)] -> Maybe (IntMap Int)
assign limit sections = place limit (sortOn (fst . fst) spans)
  where
    spans =
      [ (span', (item, IntMap.findWithDefault 1 item sizes))
      | (item, span') <- IntMap.toList (spansOf sections)
      ]
    sizes =
      IntMap.fromList
        [size | (_, section) <- sections, Access _ (Just size) <- steps section]

livingOf :: [(Int, Section)] -> IntMap IntSet
livingOf sections = settle IntMap.empty
  where
    facts = [(block, section, known section) | (block, section) <- reverse sections]
    known Section {..} =
      ( IntSet.fromList (concatMap reading steps),
        IntSet.fromList (joined <> [item | Access _ (Just (item, _)) <- steps])
      )
    settle before
      | after == before = after
      | otherwise = settle after
      where
        after = foldl' arriving before facts
    arriving living (block, section, (used, made)) =
      IntMap.insert
        block
        (IntSet.difference (used <> leaving living section) (local section made))
        living
    local section made = IntSet.difference made (IntSet.fromList (handed section))
    handed section =
      [ item
      | next <- following section,
        Just other <- [lookup next sections],
        item <- joined other,
        item `notElem` joined section
      ]

leaving :: IntMap IntSet -> Section -> IntSet
leaving living section =
  foldMap
    (\next -> IntMap.findWithDefault mempty next living)
    (following section)

spansOf :: [(Int, Section)] -> IntMap Span
spansOf sections =
  IntMap.fromListWith wider (concat (zipWith found starts sections))
  where
    living = livingOf sections
    starts = scanl (+) 0 (map (length . steps . snd) sections)
    wider (one, two) (three, four) = (min one three, max two four)
    found start (block, section) =
      concat (zipWith access [start ..] (steps section))
        <> [at (2 * start) item | item <- joined section]
        <> [at (2 * start) item | item <- IntSet.toList (living IntMap.! block)]
        <> [at (2 * end) item | item <- IntSet.toList (leaving living section)]
      where
        end = start + length (steps section)
    at moment item = (item, (moment, moment))
    access index Access {..} =
      map (at (2 * index)) reading
        <> [at (2 * index + 1) item | Just (item, _) <- [writing]]

place :: Int -> [(Span, (Int, Int))] -> Maybe (IntMap Int)
place limit = go (IntSet.fromDistinctAscList [0 .. limit - 1]) [] IntMap.empty
  where
    go _ _ done [] = Just done
    go free active done (((start, end), (item, size)) : rest) = do
      register <- find (fits size) (IntSet.toAscList open)
      let taken = [register .. register + size - 1]
      go
        (IntSet.difference open (IntSet.fromDistinctAscList taken))
        ((end, taken) : staying)
        (IntMap.insert item register done)
        rest
      where
        (ended, staying) = partition ((< start) . fst) active
        open = foldl' (flip IntSet.insert) free (concatMap snd ended)
        fits count register =
          all (`IntSet.member` open) [register + 1 .. register + count - 1]
