module Durian.Native.Gpu.Shader.Script (withScript) where

import Control.Monad (zipWithM_)
import Data.Bits (setBit)
import Data.ByteString.Unsafe (unsafeUseAsCStringLen)
import Data.Word (Word32, Word8)
import Durian.Native.Gpu.Shader.Texture (pokeEnum, pokePlace, textureSize)
import Durian.Shader
import Foreign (Ptr, plusPtr, pokeByteOff)

#include <durian/gpu/shader.h>
#let at field = "%zu", offsetof(struct durian_shader_function, field)

withScript :: Ptr a -> Maybe Script -> IO () -> IO ()
withScript function found next = case found of
  Nothing -> next
  Just Script {..} -> do
    pokeByteOff @Word8 function #{at targets} (painted resultPlaces)
    pokeEnum function #{at depth} (depthPlace `elem` resultPlaces)
    pokeEnum function #{at discards} discards
    zipWithM_
      (pokePlace . plusPtr function)
      [#{at textures}, #{at textures} + textureSize ..]
      picturePlaces
    unsafeUseAsCStringLen words' \(bytes, size) -> do
      pokeByteOff function #{at script} bytes
      pokeByteOff @Word32 function #{at script_size} (fromIntegral size)
      next
  where
    depthPlace = 32
    painted places =
      foldl' setBit 0 [place `div` 4 | place <- places, place < depthPlace]
