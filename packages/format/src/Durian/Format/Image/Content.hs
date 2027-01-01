module Durian.Format.Image.Content
  ( FileSystem (..),
    Partition,
    PatchTable (..),
    Section (..),
    partition,
    sections,
    sectionWith,
    wholeSection,
  )
where

import Data.ByteString qualified as BS
import Data.List (find)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes)
import Durian.Format.Parser

type Partition = Map ByteString Region

partition :: ByteString -> Word64 -> Parser Partition
partition signature entrySize = do
  magic "partition signature" signature 0
  count <- word32 "partition entry count" 4
  namesSize <- word32 "partition names size" 8
  let namesStart = 0x10 + count * entrySize
      starts = takeWhile (< namesStart) [0x10, 0x10 + entrySize ..]
  names <- slice "partition names" namesStart namesSize
  Map.fromList
    <$> traverse (entry names.bytes (namesStart + namesSize)) starts
  where
    entry names dataStart start = do
      (offset, size) <- extent "partition entry" start
      nameStart <- word32 "partition entry name" (start + 0x10)
      contents <- slice "partition entry" (dataStart + offset) size
      pure (BS.takeWhile (/= 0) (BS.drop nameStart names), contents)

data FileSystem = RomFileSystem | PartitionFileSystem deriving (Eq, Show)

data PatchTable = PatchTable {start, size :: Word64, header :: Region}

data Section = Section
  { fileSystem :: FileSystem,
    start, size :: Word64,
    patchTable :: Maybe PatchTable,
    body :: Region
  }

sectionWith :: FileSystem -> [Section] -> Parser Section
sectionWith wanted =
  required (show wanted) . find ((== wanted) . (.fileSystem))

wholeSection :: Section -> Parser Region
wholeSection Section {..} = inside body (slice "file system" start size)

sections :: Parser [Section]
sections = do
  signature <- slice "archive signature" 0x200 4
  unless (signature.bytes == "DNCA") $ encrypted "content archive"
  catMaybes <$> traverse section [0 .. 3]

section :: Word64 -> Parser (Maybe Section)
section index = do
  start <- blocks "section start" entry
  end <- blocks "section end" (entry + 4)
  if end <= start
    then pure Nothing
    else do
      header <- slice "section header" (0x400 + index * 0x200) 0x200
      contents <- slice "section" start (end - start)
      Just <$> inside header (describedBy contents)
  where
    entry = 0x240 + index * 0x10
    blocks name = fmap (* 0x200) . word32 name

describedBy :: Region -> Parser Section
describedBy body = do
  encryption <- word8 @Word8 "section encryption" 4
  unless (encryption == 1) $ encrypted "section"
  refuseLayer "sparse storage" 0x150
  refuseLayer "compressed storage" 0x180
  fileSystem <-
    word8 "file system type" 2 >>= \case
      0 -> pure RomFileSystem
      1 -> pure PartitionFileSystem
      other -> unsupported ("file system type " <> show @Word8 other)
  layer <- word8 "hash type" 3 >>= lastLayer
  (start, size) <- extent "file system" layer
  patch <- extent "patch table" 0x100
  header <- slice "patch table header" 0x110 0x10
  let patchTable = case patch of
        (_, 0) -> Nothing
        (start', size') -> Just (PatchTable start' size' header)
  pure Section {..}
  where
    refuseLayer name at = do
      size <- word64 @Word64 (name <> " size") at
      when (size > 0) $ unsupported name

lastLayer :: Word8 -> Parser Word64
lastLayer = \case
  (2; 5) -> layerAt 0x2c 1 0x30 0x10
  (3; 6) -> layerAt 0x14 2 0x18 0x18
  other -> unsupported ("hash type " <> show other)
  where
    layerAt countAt skipped start size = do
      count <- word32 "layer count" countAt
      when (count < skipped) $ damaged "section layers"
      pure (start + (count - skipped) * size)
