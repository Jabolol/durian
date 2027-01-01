module Durian.Native.Gpu.Display
  ( Surface (..),
    dequeueBuffer,
    openDisplay,
    queueBuffer,
    resetDisplay,
    setBuffer,
    startInput,
    waitBuffer,
  )
where

import Durian.Native.System.Kernel (Object)
import Foreign

#include <durian/gpu/gpu.h>
#let at field = "%zu", offsetof(struct durian_surface, field)

data Surface = Surface
  { address :: Word64,
    width :: Word32,
    height :: Word32,
    stride :: Word32,
    format :: Word32,
    blockHeight :: Word32,
    transform :: Word32,
    crop :: (Int32, Int32, Int32, Int32),
    fences :: [(Word32, Word32)],
    swapInterval :: Word32
  }

foreign import ccall unsafe "durian_input_create"
  startInput :: Ptr Word8 -> IO ()

foreign import ccall unsafe "durian_display_create"
  openDisplay :: Ptr Object -> Ptr Object -> IO ()

foreign import ccall safe "durian_display_set_buffer"
  setBuffer :: Word32 -> Bool -> IO ()

foreign import ccall safe "durian_display_dequeue"
  c_dequeue :: Bool -> IO Int32

foreign import ccall safe "durian_display_queue"
  c_queue :: Word32 -> Ptr () -> IO Word32

foreign import ccall safe "durian_display_reset"
  resetDisplay :: IO ()

dequeueBuffer :: IO (Maybe Word32)
dequeueBuffer = check <$> c_dequeue False
  where
    check slot = if slot < 0 then Nothing else Just (fromIntegral slot)

waitBuffer :: IO Word32
waitBuffer = fromIntegral <$> c_dequeue True

queueBuffer :: Word32 -> Surface -> IO Word32
queueBuffer slot Surface {..} = allocaBytes size \surface -> do
  let put :: (Storable a) => Int -> a -> IO ()
      put = pokeByteOff surface
  fillBytes surface 0 size
  put #{at guest_address} address
  put #{at width} width
  put #{at height} height
  put #{at stride} stride
  put #{at format} format
  put #{at block_height_log2} blockHeight
  put #{at transform} transform
  put #{at crop_left} left
  put #{at crop_top} top
  put #{at crop_right} right
  put #{at crop_bottom} bottom
  pokeArray (surface `plusPtr` #{at fences}) $
    concat [[identity, value] | (identity, value) <- waited]
  put @Word32 #{at fence_count} (fromIntegral (length waited))
  put #{at swap_interval} swapInterval
  c_queue slot surface
  where
    size = #{size struct durian_surface}
    (left, top, right, bottom) = crop
    waited = take #{const DURIAN_FENCE_LIMIT} fences
