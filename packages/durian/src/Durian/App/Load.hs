module Durian.App.Load (Loaded (..), openLoaded, startLoaded) where

import Data.ByteString qualified as BS
import Data.ByteString.Builder
import Data.Foldable (foldlM)
import Durian.Common
import Durian.Emulator
import Durian.Format.Image (Game (..), openImage)
import Durian.Format.Parser (parse)
import Durian.Format.Program
import Durian.Format.RomFs (RomFs (extents))
import Durian.Kernel.Memory (Purpose (..), Range (Range))
import Durian.Native.System.Kernel (prepareKernel, startKernel)
import Durian.Native.System.Memory (writeGuest)
import Durian.Native.System.Storage (openStorage)
import System.Directory
import System.FilePath (takeFileName, (</>))

data Loaded = Homebrew Program Assets | Packaged Game

openLoaded :: ByteString -> Either String Loaded
openLoaded file
  | "NRO0" `BS.isPrefixOf` BS.drop 0x10 file =
      uncurry Homebrew <$> parse file parseNro
  | otherwise = Packaged <$> openImage file

startLoaded :: Emulator -> FilePath -> Loaded -> IO ()
startLoaded emulator image = \case
  Homebrew program _ -> do
    path <- makeAbsolute image
    startHomebrew emulator path program
  Packaged game -> do
    openStorage image game.romFs.extents
    startGame emulator game

startGame :: Emulator -> Game -> IO ()
startGame emulator Game {process = Process {..}, modules} = do
  void $ foldlM (loadProgram emulator) codeBase modules
  top <- mapStack emulator stackSize
  handle <- prepareKernel codeBase top priority core
  startKernel handle 0 (fromIntegral handle)

startHomebrew :: Emulator -> FilePath -> Program -> IO ()
startHomebrew emulator path program = do
  end <- loadProgram emulator codeBase program
  linkIntoCard emulator path
  let config = end + 0x10000
      arguments = config + 0x800
      trampoline = config + 0x1000
  mapFresh emulator config (Range 0x1000 Data ReadWrite)
  mapFresh emulator trampoline (Range 0x1000 Code ReadExecute)
  write trampoline (callThenExit trampoline codeBase)
  write arguments $
    "\"sdmc:/" <> string7 (takeFileName path) <> "\"" <> word8 0
  top <- mapStack emulator 0x100000
  handle <- prepareKernel trampoline top 0x2c 0
  write config (environment handle arguments)
  startKernel handle config maxBound
  where
    write address =
      void . writeGuest address . BS.toStrict . toLazyByteString

loadProgram :: Emulator -> Word64 -> Program -> IO Word64
loadProgram emulator base Program {..} = do
  mapFresh emulator base (Range size Data ReadWrite)
  for_ (zip segments ends) \(Segment {..}, end) -> do
    let start = base + offset
        purpose = if permission == ReadWrite then Data else Code
    void $ writeGuest start contents
    protectRange emulator start (Range (end - offset) purpose permission)
  pure (base + size)
  where
    size = roundUp 0x1000 (maximum (contentEnd <$> segments) + bssSize)
    contentEnd Segment {..} = offset + fromIntegral (BS.length contents)
    ends = drop 1 ((.offset) <$> segments) <> [size]

mapStack :: Emulator -> Word64 -> IO Word64
mapStack emulator size =
  (stackBase + size)
    <$ mapFresh emulator stackBase (Range size Stack ReadWrite)

environment :: Word32 -> Word64 -> Builder
environment handle arguments =
  foldMap
    (foldMap word64LE)
    [ [1, fromIntegral handle, 0],
      [5, 0, arguments],
      [7, 0, 0],
      [16, 0x0b0000, 0],
      [0, 0, 0]
    ]

callThenExit :: Word64 -> Word64 -> Builder
callThenExit from to = word32LE branchWithLink <> word32LE exitProcess
  where
    branchWithLink = 0x94000000 .|. (distance .&. 0x3ffffff)
    distance = fromIntegral ((to - from) `shiftR` 2)
    exitProcess = 0xd40000e1

linkIntoCard :: Emulator -> FilePath -> IO ()
linkIntoCard emulator path = do
  createDirectoryIfMissing True card
  exists <- doesPathExist link
  when exists $ removeFile link
  createFileLink path link
  where
    card = emulator.dataFolder </> "card"
    link = card </> takeFileName path
