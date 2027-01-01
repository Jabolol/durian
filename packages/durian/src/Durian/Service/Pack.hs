module Durian.Service.Pack
  ( field,
    pack,
    pokeBytes,
    readAt,
    terminated,
  )
where

import Data.ByteString qualified as BS
import Data.ByteString.Builder (Builder, toLazyByteString)
import Data.ByteString.Unsafe (unsafeUseAsCString, unsafeUseAsCStringLen)
import Durian.Common
import Foreign (Storable, sizeOf)
import System.IO.Unsafe (unsafeDupablePerformIO)

pack :: Builder -> ByteString
pack = BS.toStrict . toLazyByteString

field :: Int -> ByteString -> ByteString
field size text =
  BS.take size text <> BS.replicate (size - BS.length text) 0

terminated :: ByteString -> ByteString
terminated = BS.takeWhile (/= 0)

readAt :: (Storable a) => Int -> ByteString -> a
readAt offset text = value
  where
    value =
      unsafeDupablePerformIO $ unsafeUseAsCString room (`peekByteOff` 0)
    room = field (sizeOf value) (BS.drop offset text)

pokeBytes :: Ptr Word8 -> Int -> ByteString -> IO ()
pokeBytes target at contents =
  unsafeUseAsCStringLen contents \(from, size) ->
    copyBytes (target `plusPtr` at) (castPtr from) size
