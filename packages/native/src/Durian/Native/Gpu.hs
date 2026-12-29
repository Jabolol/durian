module Durian.Native.Gpu (probeGpu) where

import Foreign.C.String (CString, peekCString)
import Foreign.C.Types (CBool (..), CSize (..))
import Foreign.Marshal.Alloc (allocaBytes)

foreign import ccall safe "durian_probe_gpu"
  c_probeGpu :: CString -> CSize -> IO CBool

probeGpu :: IO (Maybe String)
probeGpu = allocaBytes size $ \buf -> do
  ok <- c_probeGpu buf (fromIntegral size)
  if ok /= 0 then Just <$> peekCString buf else pure Nothing
  where
    size = 256
