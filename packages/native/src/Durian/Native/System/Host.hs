module Durian.Native.System.Host (followFile, spawn) where

import Control.Concurrent (forkOS)
import Control.Exception (bracket)
import Control.Monad (void)
import Foreign (FunPtr, freeHaskellFunPtr)
import Foreign.C (CString, withCString)

foreign import ccall unsafe "durian_host_thread"
  c_thread :: CString -> IO ()

foreign import ccall safe "durian_file_follow"
  c_follow :: CString -> FunPtr (IO ()) -> IO ()

foreign import ccall "wrapper"
  wrap :: IO () -> IO (FunPtr (IO ()))

spawn :: String -> IO () -> IO ()
spawn name action = void . forkOS $ withCString name c_thread >> action

followFile :: FilePath -> IO () -> IO ()
followFile path changed =
  withCString path $ bracket (wrap changed) freeHaskellFunPtr . c_follow
