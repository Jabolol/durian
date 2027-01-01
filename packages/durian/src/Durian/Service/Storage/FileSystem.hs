module Durian.Service.Storage.FileSystem
  ( addOnContent,
    fileSystemProxy,
  )
where

import Control.Applicative ((<|>))
import Data.ByteString qualified as BS
import Data.List (find)
import Durian.Emulator (Emulator (..))
import Durian.Format.Image (AddOn (..), Game (..))
import Durian.Format.RomFs (RomFs (..), readRomFs)
import Durian.Native.System.Storage (readStorage)
import Durian.Service.Avatar.Archive (systemArchive)
import Durian.Service.Common
import Durian.Service.Storage.Folder
import Numeric (showHex)
import System.Directory (createDirectoryIfMissing)
import System.FilePath ((</>))

fileSystemProxy :: Emulator -> Service
fileSystemProxy emulator =
  service
    "fsp-srv"
    [ [1, 22, 23, 1003, 1006] ~>> (),
      [7, 8, 203] ~>> pathNotFound,
      18 ~> folder "card",
      [51, 53] ~>> saveData,
      52 ~> folder "system",
      [60, 61, 62] ~>> service "save reader" [0 ~> word64 0],
      [200, 201, 205] ~>> rom,
      202 ~> dataArchive emulator,
      1005 ~> word32 0,
      1011 ~> (word32 0, word32 1)
    ]
  where
    rom =
      maybe
        (Left pathNotFound)
        (Right . romStorage . (.romFs.romSize))
        emulator.game
    saveData (At kind :: At 0x28 Word8) =
      folder ((if kind == 3 then "device" else "save") </> emulator.identity)
    folder name = do
      let root = emulator.dataFolder </> name
      fileSystem root <$ createDirectoryIfMissing True root

dataArchive :: Emulator -> At 8 Word64 -> Attempt Service
dataArchive emulator (At identity) =
  case addOn <|> systemArchive identity of
    Just contents -> pure (Right (memoryStorage contents))
    Nothing ->
      Left (Failure 0x7d402)
        <$ warn ("no system archive " <> showHex identity "")
  where
    addOn = do
      loaded <- emulator.game
      AddOn _ files <- find ((== identity) . addOnId) loaded.addOns
      either (const Nothing) Just $
        readRomFs "add-on" 0 files.romSize files

addOnContent :: Maybe Game -> Event -> Service
addOnContent game event =
  service
    "aoc"
    [ 2 ~> count indices,
      3 ~> \start room ->
        list (take (whole room) (drop (whole start) indices)),
      5 ~> base,
      7 ~> (),
      [8, 10] ~>> event,
      [100, 101] ~>> purchases
    ]
  where
    base = maybe 0 ((+ 0x1000) . titleId) game
    indices = subtract base . addOnId <$> foldMap addOns game
    count = word32 . fromIntegral . length
    whole = fromIntegral . word32
    list found = filling (pack (foldMap entry found)) (count found)
    entry = word32LE . fromIntegral
    purchases =
      service
        "purchases"
        [[0, 1] ~>> (), 2 ~> event, 3 ~> Failure 0x100]

romStorage :: Word64 -> Service
romStorage whole = service "rom storage" [0 ~> readRom, 4 ~> whole]
  where
    readRom offset size (Output (Buffer target room)) =
      deferred . readStorage offset target $
        minimum [size, room, whole - min offset whole]

memoryStorage :: ByteString -> Service
memoryStorage contents =
  service
    "memory storage"
    [0 ~> readMemory, 4 ~> word64 (fromIntegral (BS.length contents))]
  where
    readMemory offset size (Output to) =
      fill to . BS.take (fromIntegral (word64 size)) $
        BS.drop (fromIntegral (word64 offset)) contents
