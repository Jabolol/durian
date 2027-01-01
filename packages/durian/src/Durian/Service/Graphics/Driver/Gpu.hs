module Durian.Service.Graphics.Driver.Gpu (channelFile, gpuFile) where

import Control.Monad (replicateM_)
import Data.ByteString.Unsafe (unsafeUseAsCString)
import Durian.Native.Gpu.Driver
import Durian.Service.Common
import Durian.Service.Graphics.Driver.Device

gpuFile :: File
gpuFile =
  device
    [ 0x01 ~> word32 1,
      0x02 ~> word32 <$> cullLimits,
      [0x03, 0x04] ~>> (),
      0x05 ~> (word64 0xa0, described),
      0x06 ~> (At @0x10 (word32 3), Inline "\3\0\0\0"),
      0x14 ~> (word32 7, word32 1),
      0x1c ~> nanoseconds <$> guestTicks
    ]
  where
    described = (At @0x10 characteristics, Inline characteristics)
    nanoseconds ticks = (ticks * 625 `div` 12, word64 0)
    cullLimits =
      [0x20, 0x20, 0x400, 0x800, 0x20, 0x20, 0xc0, 0x20, 0x40, 0x10]

characteristics :: ByteString
characteristics =
  pack $
    foldMap word32LE [0x120, 0xb, 0xa1, 1]
      <> foldMap word64LE [0x40000, 0]
      <> foldMap word32LE [2, 0x20, 0x20000, 0x20000, 0x1b, 0x30000]
      <> foldMap word32LE [1, 0x503, 0x503, 0x80, 0x28, 0]
      <> word64LE 0x55
      <> foldMap word32LE [0x902d, 0xb197, 0xb1c0, 0xb06f, 0xa140, 0xb0b5]
      <> foldMap word32LE [1, 0, 2, 1, 0, 1, 0x21d70, 0]
      <> foldMap word64LE [0x6230326d67, 0]

channelFile :: Word32 -> File
channelFile channel =
  device
    [ 0x4808 ~> submit channel,
      0x481b ~> \count flags fence (Inline entries) ->
        submit channel count flags fence entries,
      0x481a ~> At @0xc . (sync,) <$> reserveSyncpoint sync 0,
      0x4809 ~> At @8 (word64 0),
      [0x4816, 0x4817, 0x4818] ~>> (),
      [0x01, 0x03, 0x0b, 0x0c, 0x0d, 0x14, 0x15, 0x1d] ~>> ()
    ]
  where
    sync = channel + 8

submit ::
  Word32 ->
  At 8 Word32 ->
  Word32 ->
  Pair ->
  ByteString ->
  IO (At 0xc (Word32, Pair))
submit channel (At count) flags (identity, threshold) entries = do
  when (testBit flags 0) $ waitGpu channel identity threshold
  value <- reserveSyncpoint sync (extra + if increments then 2 else 0)
  unsafeUseAsCString entries \pointer ->
    submitGpu channel (castPtr pointer) count
  when increments $ replicateM_ 2 (incrementGpu channel sync)
  pure (At (0, (sync, value)))
  where
    sync = channel + 8
    increments = testBit flags 1
    extra = if testBit flags 8 then threshold else 0
