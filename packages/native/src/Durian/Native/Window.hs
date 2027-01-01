module Durian.Native.Window
  ( bindKey,
    closeWindow,
    createWindow,
    keepPicture,
    runWindow,
    setFullScreen,
    setHud,
    setWidth,
    settleWindow,
  )
where

import Data.Word (Word16, Word32)
import Foreign (Ptr)
import Foreign.C (CString, withCString)

foreign import ccall unsafe "durian_window_create"
  c_create :: CString -> CString -> Word32 -> Word32 -> IO (Ptr ())

foreign import ccall unsafe "durian_window_set_width"
  setWidth :: Word32 -> IO ()

foreign import ccall unsafe "durian_window_set_full_screen"
  setFullScreen :: Bool -> IO ()

foreign import ccall safe "durian_window_settle"
  settleWindow :: IO ()

foreign import ccall unsafe "durian_window_set_hud"
  setHud :: Bool -> IO ()

foreign import ccall safe "durian_window_run"
  runWindow :: IO ()

foreign import ccall unsafe "durian_window_close"
  closeWindow :: IO ()

foreign import ccall unsafe "durian_album_keep"
  c_keep :: CString -> IO ()

foreign import ccall unsafe "durian_input_bind"
  bindKey :: Word32 -> Word16 -> IO ()

createWindow :: String -> FilePath -> Word32 -> Word32 -> IO (Ptr ())
createWindow title config width rate =
  withCString title \name ->
    withCString config \file -> c_create name file width rate

keepPicture :: FilePath -> IO ()
keepPicture path = withCString path c_keep
