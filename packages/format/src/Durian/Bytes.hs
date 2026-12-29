{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RecordWildCards #-}

module Durian.Bytes
  ( ByteError (..),
    slice,
    word8,
    word16,
    word32,
    word64,
    magic,
    describeError,
    ReadAt,
  )
where

import Data.Bits (Bits (shiftL), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Word (Word16, Word32, Word64, Word8)
import Text.Printf (printf)

data ByteError
  = TooShort
      { field :: String,
        offset :: Word64,
        sizeWanted :: Word64,
        bytesLeft :: Word64
      }
  | WrongMagic
      { field :: String,
        offset :: Word64,
        bytesExpected :: ByteString,
        bytesFound :: ByteString
      }
  deriving (Eq, Show)

type ReadAt a = String -> Word64 -> ByteString -> Either ByteError a

slice ::
  String -> Word64 -> Word64 -> ByteString -> Either ByteError ByteString
slice name start size bytes
  | start > byteLen = tooShort
  | size > left = tooShort
  | otherwise =
      Right $ BS.take (fromIntegral size) $ BS.drop (fromIntegral start) bytes
  where
    byteLen = fromIntegral (BS.length bytes)
    tooShort =
      Left
        TooShort
          { field = name,
            offset = start,
            sizeWanted = size,
            bytesLeft = left
          }
    left = if start > byteLen then 0 else byteLen - start

wordX :: (Bits a, Num a) => Word64 -> ReadAt a
wordX size name start bytes = bsToWord <$> slice name start size bytes

word8 :: ReadAt Word8
word8 = wordX 1

word16 :: ReadAt Word16
word16 = wordX 2

word32 :: ReadAt Word32
word32 = wordX 4

word64 :: ReadAt Word64
word64 = wordX 8

bsToWord :: (Bits a, Num a) => ByteString -> a
bsToWord = BS.foldr' step 0
  where
    step byte acc = shiftL acc 8 .|. fromIntegral byte

magic ::
  String -> ByteString -> Word64 -> ByteString -> Either ByteError ()
magic name expected start bytes = found >>= check
  where
    found = slice name start len bytes
    len = fromIntegral $ BS.length expected
    check bs
      | bs == expected = Right ()
      | otherwise =
          Left
            WrongMagic
              { field = name,
                offset = start,
                bytesExpected = expected,
                bytesFound = bs
              }

describeError :: ByteError -> String
describeError err = case err of
  TooShort {..} ->
    printf
      "%s: wanted %d bytes at 0x%x, %d left"
      field
      sizeWanted
      offset
      bytesLeft
  WrongMagic {..} ->
    printf
      "%s: expected %s at 0x%x, found %s"
      field
      (show bytesExpected)
      offset
      (show bytesFound)
