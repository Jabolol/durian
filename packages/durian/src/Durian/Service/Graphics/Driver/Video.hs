module Durian.Service.Graphics.Driver.Video (openVideoFile) where

import Control.Monad (replicateM)
import Control.Monad.Trans.State.Strict (modify')
import Durian.Native.Gpu.Driver (reserveSyncpoint)
import Durian.Native.Gpu.Video
import Durian.Service.Common
import Durian.Service.Graphics.Driver.Device
import Durian.Service.Graphics.Driver.Memory

data Submission = Submission
  { pieces :: [(Word32, Pair)],
    increments :: [Pair],
    fences :: Int
  }

instance Parameter Request Submission where
  parameter = do
    commands <- count
    relocations <- count
    increments <- count
    fences <- count
    Submission
      <$> replicateM commands parameter
      <* skip (0x14 * relocations)
      <*> replicateM increments (parameter <* skip 0xc)
      <*> pure fences
    where
      count = fromIntegral @Word32 <$> parameter
      skip size = modify' \request -> seek (request.offset + size) request

openVideoFile :: Memory -> Word32 -> IO File
openVideoFile memory syncpoint = do
  video <- openVideo
  let file =
        device
          [ 0x01 ~> submit video,
            0x02 ~> At @4 syncpoint,
            0x03 ~> At @4 (word32 0),
            0x09 ~> pin,
            [0x07, 0x0a, 0x4801, 0x4803] ~>> ()
          ]
  pure file {shut = closeVideo video}
  where
    submit video Submission {..} = do
      values <- traverse (uncurry reserveSyncpoint) increments
      for_ pieces \(handle, (offset, size)) ->
        allocation memory handle >>= traverse_ \found ->
          submitVideo video (found.address + fromIntegral offset) size
      pure (take fences values)
    pin count (At entries :: At 0xc [Pair]) =
      At @0xc
        <$> traverse place (take (fromIntegral (word32 count)) entries)
    place (handle, old) =
      (handle,) . maybe old fromIntegral <$> pinned memory handle
