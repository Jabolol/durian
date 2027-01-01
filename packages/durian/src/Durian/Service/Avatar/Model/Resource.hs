module Durian.Service.Avatar.Model.Resource
  ( Format (..),
    Texture (..),
    Shape (..),
    Place (..),
    textureFile,
    shapeFile,
    align,
    padded,
  )
where

import Codec.Compression.Zlib
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder
import Data.List (mapAccumL)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Word (Word16, Word32)
import Durian.Service.Pack

data Format = Red | RedGreen | Colour
  deriving (Enum)

data Texture = Texture
  { width :: Word16,
    height :: Word16,
    format :: Format,
    pixels :: ByteString
  }

data Shape = Shape
  { positions :: ByteString,
    normals :: ByteString,
    coordinates :: ByteString,
    parameters :: ByteString,
    indices :: ByteString
  }

data Place = Place
  { hair :: [Float],
    nose :: [Float],
    beard :: [Float]
  }

textureFile :: [[Texture]] -> ByteString
textureFile kinds =
  parts "NFTR\1" 0x2000 0x1c mempty (map (map entry) kinds)
  where
    entry Texture {..} =
      ( pixels,
        word32LE 0
          <> word16LE width
          <> word16LE height
          <> word8 (fromIntegral (fromEnum format))
          <> word8 1
          <> word16LE 0
      )

shapeFile :: [[Float]] -> [Place] -> [[Shape]] -> ByteString
shapeFile hats places kinds =
  parts "NFSR\1" 0 0x58 records (map (map entry) kinds)
  where
    records = pack (foldMap (foldMap floatLE) (hats <> map place places))
    place Place {..} = hair <> nose <> beard
    entry Shape {..} =
      ( BS.concat (map (padded 8) streams <> [indices]),
        foldMap word32LE (offsets <> map size streams)
          <> word32LE start
          <> word32LE (size indices)
          <> foldMap floatLE (replicate 6 0)
      )
      where
        streams = [positions, normals, coordinates, mempty, parameters]
        (start, offsets) = mapAccumL after 0 streams
        after at stream = (at + size (padded 8 stream), at)

parts ::
  ByteString ->
  Int ->
  Int ->
  ByteString ->
  [[(ByteString, Builder)]] ->
  ByteString
parts signature room width records kinds =
  BS.concat ([limits, entries, records] <> reverse blobs)
  where
    limits = field 0x0c signature <> pack (foldMap (limit . map snd) rows)
    limit sizes = word32LE most <> word32LE most
      where
        most = fromIntegral (align 0x200 (maximum (room : sizes)))
    entries = BS.concat (map fst (concat rows))
    (Contents {blobs = blobs}, rows) =
      mapAccumL (mapAccumL add) (Contents first Map.empty []) kinds
    first =
      0x0c
        + 8 * length kinds
        + width * length (concat kinds)
        + BS.length records
    add contents (raw, description) =
      (following, (field width (pack record), max (BS.length raw) count))
      where
        (following, (at, count)) = store raw contents
        record =
          foldMap
            (word32LE . fromIntegral)
            [at, BS.length raw, count, 0x200]
            <> description

data Contents = Contents
  { end :: Int,
    known :: Map ByteString (Int, Int),
    blobs :: [ByteString]
  }

store :: ByteString -> Contents -> (Contents, (Int, Int))
store raw contents@Contents {..} = case Map.lookup raw known of
  Just spot -> (contents, spot)
  Nothing ->
    ( Contents
        (end + BS.length stored)
        (Map.insert raw spot known)
        (stored : blobs),
      spot
    )
    where
      stored = deflate raw
      spot = (end, BS.length stored)

deflate :: ByteString -> ByteString
deflate =
  BS.toStrict . compressWith fast . BS.fromStrict
  where
    fast = defaultCompressParams {compressLevel = bestSpeed}

size :: ByteString -> Word32
size = fromIntegral . BS.length

align :: Int -> Int -> Int
align unit count = (count + unit - 1) `div` unit * unit

padded :: Int -> ByteString -> ByteString
padded unit text = field (align unit (BS.length text)) text
