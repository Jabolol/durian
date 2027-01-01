module Durian.Emulator
  ( Emulator (..),
    allocate,
    codeBase,
    mapFresh,
    mapRange,
    newEmulator,
    newShare,
    protectRange,
    record,
    stackBase,
    unmapRange,
  )
where

import Durian.Common
import Durian.Format.Image (Game)
import Durian.Kernel.Memory
import Durian.Native.System.Kernel (Object, createShare)
import Durian.Native.System.Memory
  ( mapPages,
    protectPages,
    ramPointer,
    unmapPages,
  )

data Emulator = Emulator
  { game :: Maybe Game,
    dataFolder :: FilePath,
    identity :: FilePath,
    ranges :: IORef Ranges,
    physical :: IORef Ranges,
    heapSize :: IORef Word64
  }

codeBase, stackBase :: Word64
codeBase = 0x8000000
stackBase = 0x3000000000

newEmulator :: Maybe Game -> FilePath -> FilePath -> IO Emulator
newEmulator game folder identity =
  Emulator game folder identity
    <$> newIORef mempty
    <*> newIORef mempty
    <*> newIORef 0

allocate :: Emulator -> Word64 -> IO Word64
allocate emulator = claim emulator.physical 0 0x10000

record :: Emulator -> Word64 -> Range -> IO ()
record emulator address =
  modifyIORef' emulator.ranges . insertRange address

mapRange :: Emulator -> Word64 -> Word64 -> Range -> IO ()
mapRange emulator address offset range = do
  mapPages address offset range.size range.permission
  record emulator address range

protectRange :: Emulator -> Word64 -> Range -> IO ()
protectRange emulator address range = do
  protectPages address range.size range.permission
  record emulator address range

unmapRange :: Emulator -> Word64 -> Word64 -> IO ()
unmapRange emulator address len = do
  unmapPages address len
  modifyIORef' emulator.ranges (removeRange address len)

mapFresh :: Emulator -> Word64 -> Range -> IO ()
mapFresh emulator address range = do
  offset <- allocate emulator range.size
  mapRange emulator address offset range

newShare :: Emulator -> Word64 -> IO (Ptr Word8, Ptr Object)
newShare emulator len = do
  offset <- allocate emulator len
  (,) <$> ramPointer offset <*> createShare offset
