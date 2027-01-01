module Durian.Native.System.Memory
  ( aliasPages,
    createMemory,
    guestPointer,
    mapPages,
    protectPages,
    readGuest,
    ramPointer,
    touchGuest,
    unmapPages,
    writeGuest,
  )
where

import Control.Monad (mfilter)
import Data.Bits ((.&.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Unsafe (unsafeUseAsCStringLen)
import Data.Maybe (isJust)
import Data.Word (Word64, Word8)
import Durian.Format.Program (Permission (..))
import Foreign (Ptr, castPtr, copyBytes, minusPtr, nullPtr, plusPtr)

foreign import ccall unsafe "durian_memory_create"
  createMemory :: IO ()

foreign import ccall unsafe "durian_memory_map"
  mapPages :: Word64 -> Word64 -> Word64 -> Permission -> IO ()

foreign import ccall unsafe "durian_memory_alias"
  aliasPages :: Word64 -> Word64 -> Word64 -> Permission -> IO ()

foreign import ccall unsafe "durian_memory_unmap"
  unmapPages :: Word64 -> Word64 -> IO ()

foreign import ccall unsafe "durian_memory_ram"
  c_ram :: IO (Ptr Word8)

foreign import ccall unsafe "durian_memory_touch"
  c_touch :: Word64 -> Word64 -> IO ()

foreign import ccall safe "durian_memory_reach"
  c_pointer :: Word64 -> Word64 -> IO (Ptr Word8)

pageSize :: Word64
pageSize = 0x1000

protectPages :: Word64 -> Word64 -> Permission -> IO ()
protectPages address = aliasPages address address

guestPointer :: Word64 -> Word64 -> IO (Maybe (Ptr a))
guestPointer address size =
  mfilter (/= nullPtr) . Just . castPtr <$> c_pointer address size

overPieces ::
  Word64 -> Word64 -> (Word64 -> Word64 -> Ptr a -> IO b) -> IO (Maybe [b])
overPieces _ 0 _ = pure (Just [])
overPieces address size visit = do
  first <- guestPointer address piece >>= traverse (visit address piece)
  rest <- overPieces (address + piece) (size - piece) visit
  pure ((:) <$> first <*> rest)
  where
    piece = min size (pageSize - address .&. (pageSize - 1))

readGuest :: Word64 -> Word64 -> IO (Maybe ByteString)
readGuest address size =
  fmap BS.concat <$> overPieces address size \_ piece from ->
    BS.packCStringLen (from, fromIntegral piece)

writeGuest :: Word64 -> ByteString -> IO Bool
writeGuest address bytes = unsafeUseAsCStringLen bytes \(from, size) ->
  isJust <$> overPieces address (fromIntegral size) \at piece to -> do
    let source = from `plusPtr` fromIntegral (at - address)
    copyBytes to source (fromIntegral piece)
    touchGuest to piece

ramPointer :: Word64 -> IO (Ptr a)
ramPointer offset = (`plusPtr` fromIntegral offset) <$> c_ram

touchGuest :: Ptr a -> Word64 -> IO ()
touchGuest pointer size = do
  ram <- c_ram
  c_touch (fromIntegral (pointer `minusPtr` ram)) size
