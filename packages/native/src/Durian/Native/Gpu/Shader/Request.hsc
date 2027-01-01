module Durian.Native.Gpu.Shader.Request (Request (..), nextRequest) where

import Data.ByteString (ByteString)
import Data.ByteString.Unsafe (unsafePackCStringLen)
import Data.Foldable (fold)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes)
import Data.Word (Word32, Word64, Word8)
import Durian.Native.Gpu.Shader.Texture (peekEnum, peekTexture, textureSize)
import Durian.Shader
import Foreign
  ( Ptr,
    allocaBytes,
    nullPtr,
    peekByteOff,
    peekElemOff,
    plusPtr,
  )
import Foreign.C (CChar)

#include <durian/gpu/shader.h>
#let request field = "%zu", offsetof(struct durian_shader_request, field)
#let environment field = "%zu", \
  offsetof(struct durian_shader_environment, field)

data Request = Request
  { number :: Word64,
    stages :: Maybe Stages,
    environment :: Environment
  }

foreign import ccall safe "durian_shader_next"
  c_next :: Ptr () -> IO ()

nextRequest :: IO Request
nextRequest = allocaBytes #{size struct durian_shader_request} \request -> do
  c_next request
  number <- peekByteOff request #{request id}
  let codeAt =
        bytesAt
          (request `plusPtr` #{request stages})
          (request `plusPtr` #{request sizes})
      jumpTable =
        bytesAt
          (request `plusPtr` #{request jump_tables})
          (request `plusPtr` #{request jump_table_size})
          0
  codes <- traverse codeAt [0 .. #{const DURIAN_SHADER_STAGES} - 1]
  jumpTables <- fold <$> jumpTable
  textures <- Map.fromList <$> peekTextures request
  let settings = request `plusPtr` #{request environment}
  kind <- peekByteOff settings #{environment kind}
  environment <- peekEnvironment textures jumpTables settings
  pure Request {stages = chooseStages kind codes, ..}

bytesAt :: Ptr (Ptr CChar) -> Ptr Word32 -> Int -> IO (Maybe ByteString)
bytesAt starts sizes index = do
  start <- peekElemOff starts index
  size <- peekElemOff sizes index
  if start == nullPtr
    then pure Nothing
    else Just <$> unsafePackCStringLen (start, fromIntegral size)

peekTextures :: Ptr () -> IO [(TextureHandle, TextureKind)]
peekTextures request = do
  known <- peekByteOff request #{request textures}
  count <- peekByteOff request #{request texture_count}
  traverse
    (peekTexture . plusPtr known)
    (take (fromIntegral @Word32 count) [0, textureSize ..])

chooseStages :: Word8 -> [Maybe ByteString] -> Maybe Stages
chooseStages #{const DURIAN_SHADER_HALF} (Just code : _) = Just (Half code)
chooseStages _ codes = case codes of
  [vertexA, Just vertexB, control, evaluation, geometry, fragment] ->
    Just $
      Render
        Pipeline {others = catMaybes [control, evaluation, geometry], ..}
  _ -> Nothing

peekEnvironment ::
  Map TextureHandle TextureKind -> ByteString -> Ptr () -> IO Environment
peekEnvironment textures jumpTables settings = do
  textureSlot <- peekByteOff settings #{environment texture_slot}
  clipDistances <- peekByteOff settings #{environment clip_distances}
  depthRange <- peekEnum settings #{environment depth_range}
  points <- peekEnum settings #{environment points}
  earlyTests <- peekEnum settings #{environment early_tests}
  attributes <-
    list #{environment attributes} #{const DURIAN_SHADER_ATTRIBUTES}
  targets <- list #{environment targets} #{const DURIAN_SHADER_TARGETS}
  relation <- peekByteOff settings #{environment alpha_test}
  pure Environment {alphaTest = chooseTest relation, ..}
  where
    list :: (Enum a) => Int -> Int -> IO [a]
    list start count =
      traverse (peekEnum settings) [start .. start + count - 1]

chooseTest :: Word8 -> Maybe Relation
chooseTest #{const DURIAN_SHADER_UNUSED} = Nothing
chooseTest relation = Just (toEnum (fromIntegral relation))
