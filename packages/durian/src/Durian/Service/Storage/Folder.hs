module Durian.Service.Storage.Folder (fileSystem, pathNotFound) where

import Control.Exception (try)
import Control.Monad (filterM, guard)
import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as Char8
import Data.List (sort)
import Durian.Native.System.Memory (guestPointer, touchGuest)
import Durian.Service.Common
import System.Directory
import System.FilePath (dropTrailingPathSeparator, (</>))
import System.IO (SeekMode (AbsoluteSeek))
import System.IO.Error (isAlreadyExistsError)
import System.Posix.Files (setFdSize)
import System.Posix.IO hiding (createFile)

pathNotFound :: Failure
pathNotFound = Failure 0x202

fileSystem :: FilePath -> Service
fileSystem root =
  service
    "file system"
    [ 0 ~> on . createFile,
      1 ~> on removeFile,
      2 ~> on createDirectory,
      3 ~> on removeDirectory,
      4 ~> on removeDirectoryRecursive,
      5 ~> onBoth renameFile,
      6 ~> onBoth renameDirectory,
      7 ~> on isFile,
      8 ~> on . openFile,
      9 ~> on . openDirectory,
      10 ~> (),
      11 ~> word64 0x400000000,
      12 ~> word64 0x800000000,
      13 ~> on \path ->
        removeDirectoryRecursive path >> createDirectory path,
      14 ~> BS.replicate 0x20 0
    ]
  where
    on :: forall a. (FilePath -> IO a) -> ByteString -> Attempt a
    on run = guarded . run . resolve root

    onBoth run from = on @() (run (resolve root from))

guarded :: IO a -> Attempt a
guarded action = first explain <$> try action
  where
    explain problem
      | isAlreadyExistsError problem = Failure 0x402
      | otherwise = pathNotFound

resolve :: FilePath -> ByteString -> FilePath
resolve root path =
  dropTrailingPathSeparator $
    foldl (</>) root (Char8.unpack <$> filter named parts)
  where
    parts = Char8.split '/' (terminated path)
    named = (`notElem` ["", ".", ".."])

createFile :: At 8 Word64 -> FilePath -> IO ()
createFile (At size) path = do
  file <- openFd path WriteOnly fresh
  setFdSize file (fromIntegral size)
  closeFd file
  where
    fresh = defaultFileFlags {creat = Just 0o644, exclusive = True}

isFile :: FilePath -> IO Bool
isFile path = do
  file <- doesFileExist path
  folder <- doesDirectoryExist path
  file <$ guard (file || folder)

openFile :: Word32 -> FilePath -> IO Service
openFile mode path = do
  isFile path >>= guard
  file <- openFd path access defaultFileFlags
  let opened =
        service
          "file"
          [ 0 ~> \(At offset :: At 8 Word64) size (Output to) ->
              transfer (readTouched file) file offset size to,
            1 ~> \(At offset :: At 8 Word64) size (Input from) ->
              void (transfer (fdWriteBuf file) file offset size from),
            2 ~> (),
            3 ~> setFdSize file . fromIntegral . word64,
            4 ~> word64 . fromIntegral <$> getFileSize path
          ]
  pure opened {close = closeFd file}
  where
    access = if testBit mode 1 then ReadWrite else ReadOnly
    readTouched file pointer room = do
      count <- fdReadBuf file pointer room
      count <$ touchGuest pointer (fromIntegral count)
    transfer run file offset wanted (Buffer at room) = do
      let size = min room wanted
      void $ fdSeek file AbsoluteSeek (fromIntegral offset)
      guestPointer at size >>= \case
        Just pointer
          | size > 0 -> fromIntegral <$> run pointer (fromIntegral size)
        _ -> pure (word64 0)

openDirectory :: Word32 -> FilePath -> IO Service
openDirectory filters path = do
  found <- listDirectory path >>= filterM wanted . sort
  remaining <- newIORef found
  let list (Output to) = do
        (now, later) <- splitAt (room to) <$> readIORef remaining
        writeIORef remaining later
        traverse entry now >>= fill to . BS.concat
        pure (word64 (fromIntegral (length now)))
  pure $
    service
      "directory"
      [ 0 ~> list,
        1 ~> word64 . fromIntegral . length <$> readIORef remaining
      ]
  where
    wanted name =
      testBit filters . fromEnum . not
        <$> doesDirectoryExist (path </> name)
    room to = fromIntegral to.size `div` 0x310
    entry name = do
      file <- doesFileExist (path </> name)
      size <- if file then getFileSize (path </> name) else pure 0
      let details =
            word32LE (fromIntegral (fromEnum file))
              <> word64LE (fromIntegral size)
      pure (field 0x304 (Char8.pack name) <> pack details)
