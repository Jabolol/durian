module Durian.Format.Parser
  ( module Data.Word,
    ByteString,
    Parser,
    Region (..),
    parse,
    inside,
    slice,
    word8,
    word16,
    word32,
    word64,
    extent,
    text,
    magic,
    required,
    encrypted,
    unsupported,
    damaged,
    unless,
    when,
  )
where

import Control.Monad (unless, when)
import Control.Monad.Except (MonadError, throwError)
import Control.Monad.Reader (ReaderT, ask, local, runReaderT)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Word
import Text.Printf (printf)

data Region = Region
  { position :: Word64,
    bytes :: ByteString
  }

type Parser = ReaderT Region (Either String)

parse :: ByteString -> Parser a -> Either String a
parse source parser = runReaderT parser (Region 0 source)

inside :: Region -> Parser a -> Parser a
inside = local . const

slice :: String -> Word64 -> Word64 -> Parser Region
slice name start size = do
  Region origin source <- ask
  let total = fromIntegral (BS.length source)
      left = total - min start total
  when (start > total || size > left) . throwError $
    printf "%s: wanted %d bytes at 0x%x, %d left" name size start left
  pure . Region (origin + start) $
    BS.take (fromIntegral size) (BS.drop (fromIntegral start) source)

word8, word16, word32, word64 :: (Num a) => String -> Word64 -> Parser a
word8 = word 1
word16 = word 2
word32 = word 4
word64 = word 8

word :: (Num a) => Word64 -> String -> Word64 -> Parser a
word size name start = BS.foldr' push 0 . bytes <$> slice name start size
  where
    push byte high = high * 256 + fromIntegral byte

extent :: String -> Word64 -> Parser (Word64, Word64)
extent name start =
  (,)
    <$> word64 (name <> " offset") start
    <*> word64 (name <> " size") (start + 8)

text :: String -> Word64 -> Word64 -> Parser ByteString
text name start size =
  BS.takeWhile (/= 0) . bytes <$> slice name start size

magic :: String -> ByteString -> Word64 -> Parser ()
magic name expected start = do
  found <- slice name start (fromIntegral (BS.length expected))
  unless (found.bytes == expected) . throwError $
    printf
      "%s: expected %s at 0x%x, found %s"
      name
      (show expected)
      start
      (show found.bytes)

required :: (MonadError String m) => String -> Maybe a -> m a
required name = maybe (throwError (name <> ": not found")) pure

encrypted, unsupported, damaged :: (MonadError String m) => String -> m a
encrypted name =
  throwError (name <> ": encrypted, only plain images can be opened")
unsupported name = throwError (name <> ": not supported")
damaged name = throwError (name <> ": damaged")
