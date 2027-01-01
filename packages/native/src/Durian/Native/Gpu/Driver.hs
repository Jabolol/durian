module Durian.Native.Gpu.Driver
  ( cancelSyncpoint,
    createGpu,
    incrementGpu,
    incrementSyncpoint,
    mapGpu,
    notifySyncpoint,
    readSyncpoint,
    reserveSyncpoint,
    submitGpu,
    unmapGpu,
    waitGpu,
  )
where

import Data.Word (Word32, Word64)
import Durian.Native.System.Kernel (Object)
import Foreign (Ptr)

foreign import ccall unsafe "durian_gpu_create"
  createGpu :: Ptr () -> Bool -> IO ()

foreign import ccall safe "durian_gpu_map"
  mapGpu :: Word64 -> Word64 -> Word64 -> IO ()

foreign import ccall safe "durian_gpu_unmap"
  unmapGpu :: Word64 -> Word64 -> IO ()

foreign import ccall safe "durian_gpu_submit"
  submitGpu :: Word32 -> Ptr Word64 -> Word32 -> IO ()

foreign import ccall safe "durian_gpu_wait"
  waitGpu :: Word32 -> Word32 -> Word32 -> IO ()

foreign import ccall safe "durian_gpu_increment"
  incrementGpu :: Word32 -> Word32 -> IO ()

foreign import ccall unsafe "durian_syncpoint_read"
  readSyncpoint :: Word32 -> IO Word32

foreign import ccall unsafe "durian_syncpoint_reserve"
  reserveSyncpoint :: Word32 -> Word32 -> IO Word32

foreign import ccall unsafe "durian_syncpoint_increment"
  incrementSyncpoint :: Word32 -> IO ()

foreign import ccall unsafe "durian_syncpoint_notify"
  notifySyncpoint :: Word32 -> Word32 -> Ptr Object -> IO ()

foreign import ccall unsafe "durian_syncpoint_cancel"
  cancelSyncpoint :: Ptr Object -> IO ()
