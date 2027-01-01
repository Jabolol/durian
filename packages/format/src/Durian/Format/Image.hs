module Durian.Format.Image
  ( AddOn (..),
    Game (..),
    openImage,
  )
where

import Control.Monad.Reader (asks, lift)
import Data.ByteString qualified as BS
import Data.ByteString.Builder (byteStringHex, toLazyByteString)
import Data.ByteString.Char8 qualified as Char8
import Data.Foldable (toList)
import Data.List (find)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe, mapMaybe)
import Durian.Format.Control (Control, readControl)
import Durian.Format.Image.Content
import Durian.Format.Image.Title
import Durian.Format.Parser
import Durian.Format.Program
import Durian.Format.RomFs (RomFs, openRomFs)

data AddOn = AddOn {addOnId :: Word64, addOnFiles :: RomFs}

data Game = Game
  { titleId :: Word64,
    control :: Control,
    process :: Process,
    modules :: [Program],
    romFs :: RomFs,
    addOns :: [AddOn]
  }

openImage :: ByteString -> Either String Game
openImage image = parse image do
  store <- openStore
  titles <-
    traverse readTitle . Map.elems $ Map.filterWithKey isTitle store
  application <- required "application" (newest Application titles)
  let extras = filter ((== AddedContent) . (.kind)) titles
      related = filter ((== application.identity) . (.related)) titles
      owners = toList (newest Update related) <> [application]
      sectionsOf kind = concat <$> traverse (openContent store kind) owners
  original <- openContent store ProgramContent application
  programs <- sectionsOf ProgramContent
  controls <- sectionsOf ControlContent
  exeFs <- sectionWith PartitionFileSystem programs >>= readPartition
  process <- required "process metadata" (Map.lookup "main.npdm" exeFs)
  Game application.identity
    <$> (openRom Nothing controls >>= lift . readControl)
    <*> inside process parseProcess
    <*> traverse (`inside` parseNso) (inLoadOrder exeFs)
    <*> openRom (find isRom original) programs
    <*> traverse (openAddOn store) extras
  where
    isRom = (== RomFileSystem) . (.fileSystem)
    isTitle file _ = ".cnmt.nca" `BS.isSuffixOf` file
    openRom base found =
      sectionWith RomFileSystem found >>= openRomFs image base
    openAddOn store title' =
      AddOn title'.identity
        <$> (openContent store DataContent title' >>= openRom Nothing)

openStore :: Parser Partition
openStore = do
  signature <- slice "image signature" 0x100 4
  when (signature.bytes == "HEAD") $ encrypted "image"
  magic "image signature" "DXCI" 0x100
  start <- word64 "root partition offset" 0x130
  size <- asks (BS.length . bytes)
  root <- slice "root partition" start (fromIntegral size - start)
  partitions <- inside root gamecard
  secure <- required "secure partition" (Map.lookup "secure" partitions)
  inside secure gamecard
  where
    gamecard = partition "HFS0" 0x40

readTitle :: Region -> Parser Title
readTitle archive = do
  section <- inside archive sections >>= sectionWith PartitionFileSystem
  entries <- readPartition section
  file <- required "title metadata" (listToMaybe (Map.elems entries))
  inside file title

readPartition :: Section -> Parser Partition
readPartition section =
  wholeSection section >>= (`inside` partition "PFS0" 0x18)

openContent :: Partition -> Word8 -> Title -> Parser [Section]
openContent store kind owner = case lookup kind owner.contents of
  Nothing -> pure []
  Just identifier -> do
    let file = hexadecimal identifier <> ".nca"
    archive <- required (Char8.unpack file) (Map.lookup file store)
    inside archive sections

hexadecimal :: ByteString -> ByteString
hexadecimal = BS.toStrict . toLazyByteString . byteStringHex

inLoadOrder :: Partition -> [Region]
inLoadOrder exeFs = mapMaybe (`Map.lookup` exeFs) order
  where
    order = ["rtld", "main"] <> map subsdk ['0' .. '9'] <> ["sdk"]
    subsdk = Char8.snoc "subsdk"
