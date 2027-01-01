module Durian.Shader.Guest.Header where

import Data.Bits (shiftL, (.&.), (.|.))
import Data.ByteString qualified as BS
import Data.ByteString.Unsafe (unsafeIndex)
import Durian.Shader.Environment (Attempt, ShaderError (..))
import Durian.Shader.Guest.Decode (bits)
import Durian.Shader.Ir (Interpolation (..))

data Header = Header
  { stageNumber :: !Int,
    localBytes :: !Int,
    inputMap :: !ByteString,
    targetWord :: !Word32,
    writesCoverage :: !Bool,
    writesDepth :: !Bool
  }

headerSize :: Int
headerSize = 0x50

codeWord :: ByteString -> Int -> Word64
codeWord code place = foldr join 0 [0 .. 7]
  where
    join index rest =
      rest `shiftL` 8 .|. fromIntegral (unsafeIndex code (place + index))

parseHeader :: ByteString -> Attempt Header
parseHeader code
  | BS.length code < headerSize = Left (BadHeader "the header is cut off")
  | otherwise =
      Right
        Header
          { stageNumber = field 0 10 4,
            localBytes = field 1 0 24 + field 2 0 24,
            inputMap = BS.take 32 (BS.drop 24 code),
            targetWord = fromIntegral (field 18 0 32),
            writesCoverage = field 19 0 1 == 1,
            writesDepth = field 19 1 1 == 1
          }
  where
    field index start size =
      bits
        (start + 32 * (index .&. 1))
        size
        (codeWord code (index `unsafeShiftR` 1 * 8))

inputCode :: Header -> Int -> Int -> Word8
inputCode header location component =
  (BS.index (inputMap header) location `unsafeShiftR` (component * 2)) .&. 3

usesInput :: Header -> Int -> Int -> Bool
usesInput header location component = inputCode header location component /= 0

interpolationOf :: Header -> Int -> Int -> Interpolation
interpolationOf header location component =
  case inputCode header location component of
    1 -> Flat
    3 -> Linear
    _ -> Perspective
