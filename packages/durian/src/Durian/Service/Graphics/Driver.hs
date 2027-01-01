module Durian.Service.Graphics.Driver (driver) where

import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as Char8
import Durian.Kernel.Pool
import Durian.Service.Common
import Durian.Service.Graphics.Driver.Device
import Durian.Service.Graphics.Driver.Gpu
import Durian.Service.Graphics.Driver.Memory
import Durian.Service.Graphics.Driver.Space
import Durian.Service.Graphics.Driver.Sync (openSync)
import Durian.Service.Graphics.Driver.Video (openVideoFile)
import Numeric (showHex)

driver :: Bool -> Memory -> IO Service
driver traced memory = do
  files <- newPool
  devices <- newDevices memory
  quiet <- createEvent
  let open name =
        devices (terminated name) >>= \case
          Just opened -> (,0) <$> add files opened
          Nothing ->
            (0, word32 0xf)
              <$ warn ("no device " <> show (terminated name))
      query file identity = do
        opened <- find files file
        event <- maybe (pure Nothing) (`eventAt` slot identity) opened
        pure (word32 0, fromMaybe quiet event)
      control file code sent inline (Output main) (Output side) =
        find files file >>= maybe (pure 4) \opened -> do
          let size = fromIntegral (code `shiftR` 16 .&. 0x3fff)
              before = field size sent
          (status, after, extra) <- perform opened code before inline
          when traced (report file code status before after)
          fill main after
          status <$ fill side extra
  pure $
    service
      "nvdrv"
      [ 0 ~> open,
        [1, 11, 12] ~>> control,
        2 ~> \file ->
          word32 0 <$ (remove files file >>= traverse_ (.shut)),
        [3, 5, 7, 8, 10] ~>> word32 0,
        4 ~> query,
        6 ~> BS.replicate 0x24 0,
        [9, 13] ~>> ()
      ]
  where
    slot identity =
      identity .&. if testBit identity 28 then 0xffff else 0xff

newDevices :: Memory -> IO (ByteString -> IO (Maybe File))
newDevices memory = do
  space <- newSpace memory
  channels <- newIORef 1
  pure \case
    "/dev/nvmap" -> pure (Just (memoryFile memory))
    "/dev/nvhost-ctrl" -> Just <$> openSync
    "/dev/nvhost-ctrl-gpu" -> pure (Just gpuFile)
    "/dev/nvhost-as-gpu" -> pure (Just (spaceFile space))
    "/dev/nvhost-gpu" ->
      Just . channelFile
        <$> atomicModifyIORef' channels \next -> (next + 1, next)
    "/dev/nvhost-nvdec" -> video 48
    "/dev/nvhost-vic" -> video 49
    "/dev/nvhost-nvjpg" -> video 50
    _ -> pure Nothing
  where
    video = fmap Just . openVideoFile memory

report :: Word32 -> Word32 -> Word32 -> ByteString -> ByteString -> IO ()
report file code status before after =
  warn . unwords $
    ["ioctl", show file, number, show status, hex before, hex after]
  where
    number = showHex (code .&. 0xffff) ""
    hex = Char8.unpack . pack . byteStringHex . BS.take 0x40
