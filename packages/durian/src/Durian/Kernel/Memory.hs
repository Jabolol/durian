module Durian.Kernel.Memory
  ( Purpose (..),
    Range (..),
    Ranges,
    findRange,
    insertRange,
    removeRange,
  )
where

import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Word (Word64)
import Durian.Format.Program (Permission)

data Purpose = Free | Code | Data | Heap | Stack | ThreadLocal | Shared
  deriving (Eq, Show)

data Range = Range
  { size :: Word64,
    purpose :: Purpose,
    permission :: Maybe Permission
  }
  deriving (Eq, Show)

type Ranges = Map Word64 Range

cutAt :: Word64 -> Ranges -> Ranges
cutAt address ranges = case Map.lookupLT address ranges of
  Just (start, range)
    | start + size range > address ->
        Map.insert address range {size = start + size range - address} $
          Map.insert start range {size = address - start} ranges
  _ -> ranges

removeRange :: Word64 -> Word64 -> Ranges -> Ranges
removeRange start len ranges =
  Map.filterWithKey outside $ cutAt end $ cutAt start ranges
  where
    end = start + len
    outside key _ = key < start || key >= end

insertRange :: Word64 -> Range -> Ranges -> Ranges
insertRange start range =
  Map.insert start range . removeRange start (size range)

addressSpaceEnd :: Word64
addressSpaceEnd = 0x8000000000

findRange :: Word64 -> Ranges -> (Word64, Range)
findRange address ranges = case Map.lookupLE address ranges of
  Just (start, range)
    | start + size range > address -> (start, range)
  before -> (gapStart, Range (gapEnd - gapStart) Free Nothing)
    where
      gapStart = maybe 0 (\(start, range) -> start + size range) before
      gapEnd = maybe addressSpaceEnd fst (Map.lookupGT address ranges)
