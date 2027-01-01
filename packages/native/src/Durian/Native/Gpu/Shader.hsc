module Durian.Native.Gpu.Shader
  ( Request (..),
    failShader,
    finishShader,
    nextRequest,
  )
where

import Control.Monad (zipWithM_)
import Data.ByteString.Char8 qualified as Char8
import Data.ByteString.Unsafe (unsafeUseAsCStringLen)
import Data.Foldable (for_)
import Data.List (genericLength)
import Durian.Native.Gpu.Shader.Request (Request (..), nextRequest)
import Durian.Native.Gpu.Shader.Script (withScript)
import Durian.Native.Gpu.Shader.Texture (pokeEnum, pokeTexture, textureSize)
import Durian.Shader
import Foreign

#include <durian/gpu/shader.h>
#let at field = "%zu", offsetof(struct durian_shader_function, field)

foreign import ccall safe "durian_shader_finish"
  c_finish :: Word64 -> Ptr Word8 -> Word32 -> Ptr () -> Word32 -> IO ()

foreign import ccall safe "durian_shader_fail"
  c_fail :: Word64 -> Ptr Word8 -> Word32 -> Bool -> IO ()

finishShader :: Word64 -> Translation -> IO ()
finishShader number Translation {..} =
  unsafeUseAsCStringLen library \(bytes, size) ->
    allocaBytes room \table -> do
      fillBytes table 0 room
      zipWithM_ (pokeFunction . plusPtr table) [0, each ..] functions
      foldr
        (uncurry (withScript . plusPtr table))
        (c_finish number (castPtr bytes) (fromIntegral size) table count)
        (zip [0, each ..] (map script functions))
  where
    each = #{size struct durian_shader_function}
    room = length functions * each
    count = genericLength functions

failShader :: Word64 -> Bool -> String -> IO ()
failShader number needsTable reason =
  unsafeUseAsCStringLen (Char8.pack reason) \(text, size) ->
    c_fail number (castPtr text) (fromIntegral size) needsTable

pokeFunction :: Ptr () -> Function -> IO ()
pokeFunction function Function {..} = do
  pokeEnum function #{at role} stage
  pokeEnum function #{at kind} aim
  put @Word8 #{at constant_count} (genericLength constantBuffers)
  put @Word8 #{at texture_count} (genericLength functionTextures)
  put @Word32 #{at attributes} (foldl' setBit 0 attributesRead)
  fillBytes
    helpers
    #{const DURIAN_SHADER_UNUSED}
    #{const DURIAN_SHADER_HELPERS}
  for_ helperBuffers \(binding, index) ->
    pokeElemOff @Word8 helpers (fromEnum binding) (fromIntegral index)
  pokeArray (function `plusPtr` #{at constants}) $
    concat
      [ [fromIntegral constantSlot, constantSize]
      | ConstantUse {..} <- constantBuffers
      ]
  zipWithM_
    (pokeTexture . plusPtr function)
    [#{at textures}, #{at textures} + textureSize ..]
    functionTextures
  where
    helpers = function `plusPtr` #{at helpers}
    put :: (Storable a) => Int -> a -> IO ()
    put = pokeByteOff function
