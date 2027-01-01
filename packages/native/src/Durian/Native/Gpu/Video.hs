module Durian.Native.Gpu.Video
  ( Video,
    closeVideo,
    mapVideo,
    openVideo,
    submitVideo,
  )
where

import Data.Word (Word32, Word64)
import Foreign (Ptr)

data Video

foreign import ccall unsafe "durian_video_open"
  openVideo :: IO (Ptr Video)

foreign import ccall safe "durian_video_close"
  closeVideo :: Ptr Video -> IO ()

foreign import ccall unsafe "durian_video_map"
  mapVideo :: Word32 -> Word64 -> Word64 -> IO ()

foreign import ccall safe "durian_video_submit"
  submitVideo :: Ptr Video -> Word64 -> Word32 -> IO ()
