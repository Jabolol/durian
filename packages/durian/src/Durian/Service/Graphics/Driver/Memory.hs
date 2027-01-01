module Durian.Service.Graphics.Driver.Memory
  ( Allocation (..),
    Memory,
    allocation,
    memoryFile,
    newMemory,
    pinned,
  )
where

import Durian.Kernel.Memory (Ranges, claim, removeRange)
import Durian.Kernel.Pool
import Durian.Native.Gpu.Video (mapVideo)
import Durian.Service.Common
import Durian.Service.Graphics.Driver.Device

data Allocation = Allocation
  { address, size, alignment :: Word64,
    videoAddress :: Maybe Word64
  }

data Memory = Memory
  { allocations :: Pool Allocation,
    videoSpace :: IORef Ranges
  }

newMemory :: IO Memory
newMemory = Memory <$> newPool <*> newIORef mempty

allocation :: Memory -> Word32 -> IO (Maybe Allocation)
allocation = find . allocations

memoryFile :: Memory -> File
memoryFile memory =
  device
    [ 0x01 ~> create,
      0x03 ~> word32,
      0x04 ~> place,
      0x05 ~> free memory,
      0x09 ~> describe,
      0x0e ~> \(At handle :: At 4 Word32) -> At @0 handle
    ]
  where
    create wanted = do
      let size = fromIntegral (word32 (roundUp 0x1000 wanted))
      add memory.allocations (Allocation 0 size 0x1000 Nothing)
    place
      handle
      (At wanted :: At 0x0c Word32)
      (At address :: At 0x18 Word64) =
        change memory.allocations handle \old ->
          old {address, alignment = max 0x1000 (fromIntegral wanted)}
    describe handle kind =
      maybe (Left badParameter) (Right . property (word32 kind))
        <$> allocation memory handle
    property kind found = case kind of
      1 -> word32 (fromIntegral found.size)
      2 -> fromIntegral found.alignment
      4 -> 0x40000000
      _ -> 0

free :: Memory -> Word32 -> IO (Word64, Pair)
free memory handle =
  remove memory.allocations handle >>= \case
    Nothing -> pure (0, (0, 0))
    Just old -> do
      for_ old.videoAddress \base ->
        modifyIORef' memory.videoSpace (removeRange base old.size)
      pure (old.address, (fromIntegral old.size, 0))

pinned :: Memory -> Word32 -> IO (Maybe Word64)
pinned memory handle =
  allocation memory handle >>= traverse \Allocation {..} -> do
    let pin = do
          base <- claim memory.videoSpace 0x100000 0x10000 size
          change memory.allocations handle \old ->
            old {videoAddress = Just base}
          base <$ mapVideo (fromIntegral base) address size
    maybe pin pure videoAddress
