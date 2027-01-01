module Durian.Native.Gpu.Shader.Texture
  ( peekEnum,
    peekTexture,
    pokeEnum,
    pokePlace,
    pokeTexture,
    textureSize,
  )
where

import Data.Foldable (for_)
import Data.Word (Word8)
import Durian.Shader
import Foreign (Ptr, Storable, peekByteOff, pokeByteOff)

#include <durian/gpu/shader.h>
#let at field = "%zu", offsetof(struct durian_shader_texture, field)

peekEnum :: (Enum a) => Ptr b -> Int -> IO a
peekEnum pointer offset =
  toEnum . fromIntegral @Word8 <$> peekByteOff pointer offset

pokeEnum :: (Enum a) => Ptr b -> Int -> a -> IO ()
pokeEnum pointer offset =
  pokeByteOff @Word8 pointer offset . fromIntegral . fromEnum

pokePlace :: Ptr a -> Int -> IO ()
pokePlace texture = pokeByteOff @Word8 texture #{at place} . fromIntegral

textureSize :: Int
textureSize = #{size struct durian_shader_texture}

peekTexture :: Ptr a -> IO (TextureHandle, TextureKind)
peekTexture texture = do
  handleSlot <- peekByteOff texture #{at slot}
  handleOffset <- peekByteOff texture #{at offset}
  samplerSlot <- peekByteOff texture #{at sampler_slot}
  samplerBit <- peekByteOff texture #{at sampler_bit}
  samplerOffset <- peekByteOff texture #{at sampler_offset}
  isSeparate <- peekEnum texture #{at separate}
  kindDimension <- peekEnum texture #{at dimension}
  kindLayered <- peekEnum texture #{at layered}
  kindComponent <- peekEnum texture #{at component}
  let samplerPlace = if isSeparate then Just SamplerPlace {..} else Nothing
  pure (TextureHandle {..}, TextureKind {..})

pokeTexture :: Ptr a -> TextureUse -> IO ()
pokeTexture texture (TextureUse TextureHandle {..} kind access) = do
  put #{at slot} handleSlot
  put #{at offset} handleOffset
  for_ samplerPlace \SamplerPlace {..} -> do
    put #{at sampler_slot} samplerSlot
    put #{at sampler_bit} samplerBit
    put #{at sampler_offset} samplerOffset
    pokeEnum texture #{at separate} True
  pokeEnum texture #{at dimension} (dimension shape)
  pokeEnum texture #{at layered} (layered shape)
  pokeEnum texture #{at shadow} (shadow shape)
  pokeEnum texture #{at component} (textureComponent kind)
  pokeEnum texture #{at access} access
  where
    shape = textureShape kind
    put :: (Storable a) => Int -> a -> IO ()
    put = pokeByteOff texture
