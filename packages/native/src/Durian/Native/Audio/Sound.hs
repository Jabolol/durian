module Durian.Native.Audio.Sound
  ( Output,
    Player,
    appendOutput,
    createOutput,
    createPlayer,
    destroyOutput,
    destroyPlayer,
    flushOutput,
    outputContains,
    outputPending,
    outputPlayed,
    outputVolume,
    playerMemory,
    playerSupported,
    releaseOutput,
    runOutput,
    runPlayer,
    soundVolume,
    updatePlayer,
  )
where

import Control.Monad (mfilter)
import Data.Word (Word32, Word64, Word8)
import Durian.Native.System.Kernel (Object)
import Foreign (Ptr, allocaArray, nullPtr, peekArray, toBool)
import Foreign.C (CBool (..))

data Player

data Output

foreign import ccall unsafe "durian_sound_set_volume"
  c_setVolume :: Float -> IO ()

foreign import ccall unsafe "durian_renderer_supported"
  c_supported :: Ptr Word8 -> IO CBool

foreign import ccall unsafe "durian_renderer_work_buffer_size"
  playerMemory :: Ptr Word8 -> IO Word64

foreign import ccall safe "durian_player_create"
  createPlayer :: Ptr Word8 -> Ptr Object -> IO (Ptr Player)

foreign import ccall unsafe "durian_player_destroy"
  destroyPlayer :: Ptr Player -> IO ()

foreign import ccall unsafe "durian_player_run"
  runPlayer :: Ptr Player -> Bool -> IO ()

foreign import ccall unsafe "durian_renderer_update"
  c_update ::
    Ptr Player ->
    Ptr Word8 ->
    Word64 ->
    Ptr Word8 ->
    Word64 ->
    Ptr Word8 ->
    Word64 ->
    IO Word32

foreign import ccall safe "durian_output_create"
  c_createOutput :: Word32 -> Ptr Object -> IO (Ptr Output)

foreign import ccall unsafe "durian_output_destroy"
  destroyOutput :: Ptr Output -> IO ()

foreign import ccall unsafe "durian_output_run"
  runOutput :: Ptr Output -> Bool -> IO ()

foreign import ccall unsafe "durian_output_append"
  c_append :: Ptr Output -> Word64 -> Word64 -> Word64 -> IO CBool

foreign import ccall unsafe "durian_output_release"
  c_release :: Ptr Output -> Ptr Word64 -> Word32 -> IO Word32

foreign import ccall unsafe "durian_output_pending"
  outputPending :: Ptr Output -> IO Word32

foreign import ccall unsafe "durian_output_contains"
  c_contains :: Ptr Output -> Word64 -> IO CBool

foreign import ccall unsafe "durian_output_flush"
  flushOutput :: Ptr Output -> IO ()

foreign import ccall unsafe "durian_output_set_volume"
  outputVolume :: Ptr Output -> Float -> IO ()

foreign import ccall unsafe "durian_output_played"
  outputPlayed :: Ptr Output -> IO Word64

soundVolume :: Word32 -> IO ()
soundVolume percent = c_setVolume (fromIntegral percent / 100)

playerSupported :: Ptr Word8 -> IO Bool
playerSupported = fmap toBool . c_supported

updatePlayer ::
  Ptr Player ->
  (Ptr Word8, Word64) ->
  (Ptr Word8, Word64) ->
  (Ptr Word8, Word64) ->
  IO Word32
updatePlayer player (from, fromSize) (to, toSize) (times, timesSize) =
  c_update player from fromSize to toSize times timesSize

createOutput :: Word32 -> Ptr Object -> IO (Maybe (Ptr Output))
createOutput channels event =
  mfilter (/= nullPtr) . Just <$> c_createOutput channels event

appendOutput :: Ptr Output -> Word64 -> Word64 -> Word64 -> IO Bool
appendOutput made tag address = fmap toBool . c_append made tag address

outputContains :: Ptr Output -> Word64 -> IO Bool
outputContains made = fmap toBool . c_contains made

releaseOutput :: Ptr Output -> Int -> IO [Word64]
releaseOutput made capacity = allocaArray capacity $ \tags -> do
  count <- c_release made tags (fromIntegral capacity)
  peekArray (fromIntegral count) tags
