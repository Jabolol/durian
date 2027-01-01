{-# LANGUAGE PatternSynonyms #-}

module Durian.Kernel.Memory
  ( Purpose (.., Alias, Code, Data, Free, Heap, Shared, Stack, ThreadLocal),
    Range (..),
    Ranges,
    claim,
    findRange,
    insertRange,
    occupy,
    removeRange,
  )
where

import Data.Map.Strict qualified as Map
import Durian.Common
import Durian.Format.Program (Permission (..))

newtype Purpose = Purpose Word64 deriving newtype (Eq)

pattern
  Free,
  Code,
  Data,
  Heap,
  Shared,
  Alias,
  Stack,
  ThreadLocal ::
    Purpose
pattern Free = Purpose 0
pattern Code = Purpose 3
pattern Data = Purpose 4
pattern Heap = Purpose 5
pattern Shared = Purpose 6
pattern Alias = Purpose 7
pattern Stack = Purpose 0xb
pattern ThreadLocal = Purpose 0xc

data Range = Range
  { size :: Word64,
    purpose :: Purpose,
    permission :: Permission
  }

type Ranges = Map Word64 Range

cutAt :: Word64 -> Ranges -> Ranges
cutAt address ranges = case Map.lookupLT address ranges of
  Just (start, range)
    | start + range.size > address ->
        Map.insert address range {size = start + range.size - address} $
          Map.insert start range {size = address - start} ranges
  _ -> ranges

removeRange :: Word64 -> Word64 -> Ranges -> Ranges
removeRange start len ranges = below <> above
  where
    (below, inside) = Map.spanAntitone (< start) (cut ranges)
    above = Map.dropWhileAntitone (< start + len) inside
    cut = cutAt (start + len) . cutAt start

insertRange :: Word64 -> Range -> Ranges -> Ranges
insertRange start range =
  Map.insert start range . removeRange start range.size

findRange :: Word64 -> Ranges -> (Word64, Range)
findRange address ranges = case Map.lookupLE address ranges of
  Just found@(start, range) | start + range.size > address -> found
  before -> (gapStart, Range (gapEnd - gapStart) Free NoAccess)
    where
      gapStart = maybe 0 (\(start, range) -> start + range.size) before
      gapEnd = maybe addressSpaceEnd fst (Map.lookupGT address ranges)
      addressSpaceEnd = 0x8000000000

claim :: IORef Ranges -> Word64 -> Word64 -> Word64 -> IO Word64
claim ranges from alignment len = atomicModifyIORef' ranges \used ->
  let start = findGap from alignment len used
   in (occupy start len used, start)

occupy :: Word64 -> Word64 -> Ranges -> Ranges
occupy start len = insertRange start (Range len Data NoAccess)

findGap :: Word64 -> Word64 -> Word64 -> Ranges -> Word64
findGap from alignment len ranges
  | range.purpose == Free && aligned + len <= end = aligned
  | otherwise = findGap end alignment len ranges
  where
    (start, range) = findRange from ranges
    end = start + range.size
    aligned = roundUp alignment (max from start)
