module Durian.Format.RomFs
  ( Extent (..),
    RomFs (..),
    openRomFs,
    readRomFs,
    rootFiles,
  )
where

import Control.Monad (zipWithM, zipWithM_)
import Data.ByteString.Char8 qualified as Char8
import Data.Map (Map)
import Data.Map qualified as Map
import Data.Maybe (mapMaybe)
import Data.Vector.Storable (Vector)
import Data.Vector.Storable qualified as Vector
import Durian.Format.Image.Content
import Durian.Format.Parser
import Foreign.Storable (Storable (..))

data Extent = Extent {start, source, size :: !Word64}

instance Storable Extent where
  sizeOf _ = 24
  alignment _ = 8
  peek pointer = Extent <$> at 0 <*> at 8 <*> at 16
    where
      at = peekByteOff pointer
  poke pointer Extent {..} =
    zipWithM_ (pokeByteOff pointer) [0, 8, 16] [start, source, size]

data RomFs = RomFs
  { image :: ByteString,
    romSize :: Word64,
    extents :: Vector Extent
  }

openRomFs :: ByteString -> Maybe Section -> Section -> Parser RomFs
openRomFs image base section = do
  pieces <- case (section.patchTable, base) of
    (Nothing, _) -> do
      place <- wholeSection section
      pure [Extent 0 place.position romSize]
    (Just table, Just original) ->
      window section.start romSize
        <$> patchedExtents original.body section.body table
    (Just _, Nothing) -> required "base of the update" Nothing
  unless (sum (map (.size) pieces) == romSize) $ damaged "patched romfs"
  pure RomFs {extents = Vector.fromList (merge pieces), ..}
  where
    romSize = section.size

merge :: [Extent] -> [Extent]
merge (Extent start source size : next : rest)
  | source + size == next.source =
      merge (Extent start source (size + next.size) : rest)
merge (piece : rest) = piece : merge rest
merge [] = []

window :: Word64 -> Word64 -> [Extent] -> [Extent]
window from count = mapMaybe \Extent {..} ->
  let low = max from start
      high = min (from + count) (start + size)
   in if low < high
        then Just (Extent (low - from) (source + low - start) (high - low))
        else Nothing

nodeSize, entrySize, entriesPerNode, childrenPerNode :: Word64
nodeSize = 0x4000
entrySize = 0x14
entriesPerNode = (nodeSize - 0x10) `div` entrySize
childrenPerNode = (nodeSize - 0x10) `div` 8

patchedExtents :: Region -> Region -> PatchTable -> Parser [Extent]
patchedExtents base new table = do
  count <- inside table.header do
    magic "patch table signature" "BKTR" 0
    word32 "patch entry count" 8
  tree <- inside new (slice "patch table" table.start table.size)
  inside tree do
    end <- word64 "patched size" 8
    relocations <- readTree count
    let starts = map (\(target, _, _) -> target) relocations
    unless (take 1 starts == [0]) $ damaged "patch table"
    zipWithM piece relocations (drop 1 starts <> [end])
  where
    piece (target, source, storage) end = do
      when (end <= target) $ damaged "patch table"
      let origin = if storage == 0 then base else new
      moved <- inside origin (slice "relocated data" source (end - target))
      pure (Extent target moved.position (end - target))

readTree :: Word64 -> Parser [(Word64, Word64, Word32)]
readTree count = do
  when (nodes > childrenPerNode) $ unsupported "deep patch table"
  entries <- concat <$> traverse readNode [1 .. nodes]
  unless (fromIntegral (length entries) == count) $ damaged "patch table"
  pure entries
  where
    nodes = (count + entriesPerNode - 1) `div` entriesPerNode
    readNode index = do
      node <- slice "patch node" (index * nodeSize) nodeSize
      inside node do
        size <- word32 "patch node count" 4
        traverse relocation (take size [0x10, 0x10 + entrySize ..])
    relocation start =
      (,,)
        <$> word64 "relocation target" start
        <*> word64 "relocation source" (start + 8)
        <*> word32 "relocation origin" (start + 0x10)

readRomFs ::
  String -> Word64 -> Word64 -> RomFs -> Either String ByteString
readRomFs name start size RomFs {..} = do
  pieces <-
    parse image . traverse piece $
      window start size (Vector.toList extents)
  bytes <$> parse (foldMap (.bytes) pieces) (slice name 0 size)
  where
    piece extent' = slice name extent'.source extent'.size

type Files = Map ByteString (Either String ByteString)

rootFiles :: RomFs -> Either String Files
rootFiles romFs = do
  header <- readRomFs "romfs header" 0 0x50 romFs
  directories <- table header "directory table" 0x18
  files <- table header "file table" 0x38
  dataStart <- parse header (word64 "romfs data offset" 0x48)
  first <- parse directories (word32 "first file" 0x0c)
  Map.fromList <$> parse files (chain (file dataStart) first)
  where
    table header name at = do
      (start, size) <- parse header (extent name at)
      readRomFs name start size romFs
    file dataStart entry = do
      (start, size) <- extent "file" (entry + 0x08)
      nameSize <- word32 "entry name size" (entry + 0x1c)
      name <- bytes <$> slice "entry name" (entry + 0x20) nameSize
      let contents = readRomFs (Char8.unpack name) (dataStart + start) size
      pure (name, contents romFs)

chain :: (Word64 -> Parser a) -> Word32 -> Parser [a]
chain readEntry start
  | start == maxBound = pure []
  | otherwise = do
      next <- word32 "next entry" (fromIntegral start + 0x04)
      when (next <= start) $ damaged "romfs tables"
      (:) <$> readEntry (fromIntegral start) <*> chain readEntry next
