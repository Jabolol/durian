{-# LANGUAGE CApiFFI #-}
{-# LANGUAGE PatternSynonyms #-}

module Durian.Format.Program
  ( Assets (..),
    Permission (.., NoAccess, ReadExecute, ReadOnly, ReadWrite),
    Process (..),
    Program (..),
    Segment (..),
    parseNro,
    parseNso,
    parseProcess,
  )
where

import Control.Monad (zipWithM)
import Control.Monad.Reader (asks)
import Data.Bits (testBit)
import Data.ByteString qualified as BS
import Data.ByteString.Internal (unsafeCreateUptoN)
import Data.ByteString.Unsafe (unsafeUseAsCStringLen)
import Durian.Format.Parser
import Foreign (Ptr, Storable, castPtr, nullPtr)
import Foreign.C.Types (CInt (..), CSize (..))

newtype Permission = Permission Word32 deriving newtype (Eq, Storable)

pattern NoAccess, ReadOnly, ReadWrite, ReadExecute :: Permission
pattern NoAccess = Permission 0
pattern ReadOnly = Permission 1
pattern ReadWrite = Permission 3
pattern ReadExecute = Permission 5

data Segment = Segment
  { offset :: Word64,
    contents :: ByteString,
    permission :: Permission
  }

data Program = Program {segments :: [Segment], bssSize :: Word64}

data Assets = Assets {icon, titleData :: Maybe ByteString}

data Process = Process {priority, core :: Word32, stackSize :: Word64}

foreign import capi "compression.h value COMPRESSION_LZ4_RAW"
  lz4 :: CInt

foreign import capi "compression.h compression_decode_buffer"
  c_decode ::
    Ptr Word8 -> CSize -> Ptr Word8 -> CSize -> Ptr () -> CInt -> IO CSize

parseProcess :: Parser Process
parseProcess = do
  magic "process signature" "META" 0
  Process
    <$> word8 "main thread priority" 0x0e
    <*> word8 "main thread core" 0x0f
    <*> word32 "main thread stack size" 0x1c

parseNso :: Parser Program
parseNso = do
  magic "program signature" "NSO0" 0
  flags <- word32 "program flags" 0x0c
  when (testBit flags 7) $ unsupported "zstandard program"
  Program
    <$> zipWithM (stored flags) [0 ..] [ReadExecute, ReadOnly, ReadWrite]
    <*> word32 "bss size" 0x3c

stored :: Word32 -> Int -> Permission -> Parser Segment
stored flags index permission = do
  start <- word32 "segment file offset" header
  offset <- word32 "segment memory offset" (header + 4)
  size <- word32 "segment size" (header + 8)
  storedSize <-
    word32 "segment stored size" (0x60 + fromIntegral index * 4)
  packed <- slice "segment" start storedSize
  contents <-
    if testBit flags index
      then decompress (fromIntegral size) packed.bytes
      else bytes <$> inside packed (slice "segment" 0 size)
  pure Segment {..}
  where
    header = 0x10 + fromIntegral index * 0x10

decompress :: Int -> ByteString -> Parser ByteString
decompress size packed = do
  unless (BS.length unpacked == size) $ damaged "compressed segment"
  pure unpacked
  where
    room = size + 1
    unpacked = unsafeCreateUptoN room \output ->
      unsafeUseAsCStringLen packed \(input, length') ->
        fromIntegral
          <$> c_decode
            output
            (fromIntegral room)
            (castPtr input)
            (fromIntegral length')
            nullPtr
            lz4

parseNro :: Parser (Program, Assets)
parseNro = do
  magic "signature" "NRO0" 0x10
  segments <-
    sequence
      [ segment ReadExecute "text" 0x20,
        segment ReadOnly "ro" 0x28,
        segment ReadWrite "data" 0x30
      ]
  bssSize <- word32 "bss size" 0x38
  size <- word32 "program size" 0x18
  rest <- asks (BS.drop size . bytes)
  (Program {..},)
    <$> inside (Region (fromIntegral size) rest) (assets rest)
  where
    segment permission name start = do
      offset <- word32 (name <> " offset") start
      size <- word32 (name <> " size") (start + 4)
      contents <- bytes <$> slice name offset size
      pure Segment {..}

assets :: ByteString -> Parser Assets
assets rest
  | BS.null rest = pure (Assets Nothing Nothing)
  | otherwise =
      magic "asset signature" "ASET" 0
        *> (Assets <$> asset "icon" 0x08 <*> asset "title data" 0x18)
  where
    asset name start =
      extent name start >>= \case
        (_, 0) -> pure Nothing
        (offset, size) -> Just . bytes <$> slice name offset size
