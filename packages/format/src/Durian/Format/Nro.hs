{-# LANGUAGE OverloadedStrings #-}

module Durian.Format.Nro
  ( Assets (..),
    parseNro,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Durian.Bytes (ByteError, ReadAt, magic, slice, word32, word64)
import Durian.Format.Program (Permission (..), Program (..), Segment (..))

data Assets = Assets
  { icon :: Maybe ByteString,
    titleData :: Maybe ByteString,
    romFS :: Maybe ByteString
  }

parseNro :: ByteString -> Either ByteError (Program, Maybe Assets)
parseNro bytes = signature >> (,) <$> program <*> assets
  where
    signature = magic "signature" "NRO0" 0x10 bytes
    bss = word32 "bss size" 0x38 bytes
    sections =
      sequence
        [ parseSegment ReadExecute "text" 0x20 bytes,
          parseSegment ReadOnly "ro" 0x28 bytes,
          parseSegment ReadWrite "data" 0x30 bytes
        ]
    program = Program <$> sections <*> bss
    programSize = word32 "program size" 0x18 bytes
    readAssets size = parseAssets $ BS.drop (fromIntegral size) bytes
    assets = programSize >>= readAssets

parseSegment :: Permission -> ReadAt Segment
parseSegment perms name start bytes = do
  begin <- fromIntegral <$> word32 (name ++ " offset") start bytes
  size <- fromIntegral <$> word32 (name ++ " size") (start + 4) bytes
  source <- slice name begin size bytes
  pure
    Segment
      { offset = begin,
        contents = source,
        permission = perms
      }

parseAsset :: ReadAt (Maybe ByteString)
parseAsset name start bytes = do
  begin <- word64 (name ++ " offset") start bytes
  size <- word64 (name ++ " size") (start + 8) bytes
  case size of
    0 -> pure Nothing
    _ -> Just <$> slice name begin size bytes

parseAssets :: ByteString -> Either ByteError (Maybe Assets)
parseAssets bytes
  | BS.null bytes = Right Nothing
  | otherwise = signature >> Just <$> assets
  where
    signature = magic "asset signature" "ASET" 0 bytes
    assets =
      Assets
        <$> parseAsset "icon" 0x08 bytes
        <*> parseAsset "title data" 0x18 bytes
        <*> parseAsset "romfs" 0x28 bytes
