module Durian.Ipc.Message
  ( Buffer (..),
    Message (..),
    readMessage,
    writeMessage,
  )
where

import Data.ByteString.Builder (Builder)
import Data.ByteString.Builder.Extra (runBuilder)
import Durian.Common
import Foreign (pokeArray)

data Buffer = Buffer {address :: !Word64, size :: !Word64}

data Message = Message
  { kind :: !Word32,
    inputs, outputs, received :: [Buffer],
    body :: !(Ptr Word8)
  }

bits :: (Integral a, Bits a, Num b) => Int -> Int -> a -> b
bits at width word =
  fromIntegral ((word `shiftR` at) .&. ((1 `shiftL` width) - 1))
{-# INLINE bits #-}

readMessage :: Ptr Word8 -> IO Message
readMessage message = do
  first <- peekByteOff message 0 :: IO Word32
  second <- peekByteOff message 4 :: IO Word32
  special <- if testBit second 31 then peekByteOff message 8 else pure 0
  let process = 8 * bits 0 1 (special :: Word32)
      handles = bits 1 4 special + bits 5 4 special
      staticsAt
        | testBit second 31 = 12 + process + 4 * handles
        | otherwise = 8
      inputsAt = staticsAt + 8 * bits 16 4 first
      outputsAt = inputsAt + 12 * bits 20 4 first
      dataAt = outputsAt + 12 * (bits 24 4 first + bits 28 4 first)
      listAt = case bits 20 11 second of
        0 -> dataAt + 4 * bits 0 10 second
        offset -> 4 * offset
      listCount = case bits 10 4 second of
        mode | mode < 2 -> 0
        mode -> max 1 (mode - 2)
      table entry from step to =
        traverse (entry message) [from, from + step .. to - step]
  statics <- table readStatic staticsAt 8 inputsAt
  mapped <- table readBuffer inputsAt 12 outputsAt
  outputs <- table readBuffer outputsAt 12 dataAt
  received <- table readReceived listAt 8 (listAt + 8 * listCount)
  pure
    Message
      { kind = bits 0 16 first,
        inputs = choose mapped statics,
        outputs = choose outputs received,
        body = message `plusPtr` roundUp 16 dataAt,
        ..
      }

choose :: [Buffer] -> [Buffer] -> [Buffer]
choose (mapped : others) (pointer : rest) =
  (if mapped.size > 0 then mapped else pointer) : choose others rest
choose mapped pointers = mapped <> pointers

readStatic, readBuffer, readReceived :: Ptr Word8 -> Int -> IO Buffer
readStatic message at = do
  entry <- peekByteOff message at :: IO Word64
  pure $
    Buffer
      (joined (bits 32 32 entry) (bits 12 4 entry) (bits 6 6 entry))
      (bits 16 16 entry)
readBuffer message at = do
  entry <- peekByteOff message at :: IO Word64
  info <- peekByteOff message (at + 8) :: IO Word32
  pure $
    Buffer
      (joined (bits 32 32 entry) (bits 28 4 info) (bits 2 22 info))
      (bits 0 32 entry .|. bits 24 4 info `shiftL` 32)
readReceived message at = do
  entry <- peekByteOff message at :: IO Word64
  pure (Buffer (bits 0 48 entry) (bits 48 16 entry))

joined :: Word64 -> Word64 -> Word64 -> Word64
joined low middle high = low .|. middle `shiftL` 32 .|. high `shiftL` 36

writeMessage ::
  Ptr Word8 -> [Word32] -> [Word32] -> [Buffer] -> Builder -> IO ()
writeMessage message copies moves replies contents = do
  (size, _) <-
    runBuilder contents (message `plusPtr` start) (0x100 - start)
  pokeArray (castPtr message) $
    take (start `div` 4) (header (fromIntegral size) <> repeat 0)
  where
    start = roundUp 16 (4 * length (header 0))
    count list = fromIntegral (length list)
    header size =
      [count replies `shiftL` 16]
        <> special ((size + 3) `div` 4 + 4)
        <> foldMap descriptor (zip [0 ..] replies)
    special size = case copies <> moves of
      [] -> [size]
      handles ->
        [size .|. 0x80000000, 2 * count copies .|. 32 * count moves]
          <> handles

descriptor :: (Word32, Buffer) -> [Word32]
descriptor (index, Buffer address size) =
  [ index
      .|. bits 36 6 address
      `shiftL` 6
      .|. bits 32 4 address
      `shiftL` 12
      .|. fromIntegral size
      `shiftL` 16,
    fromIntegral address
  ]
