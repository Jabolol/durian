module Durian.Service.Avatar.Archive (systemArchive) where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder
import Data.List (mapAccumL)
import Data.Word (Word32, Word64)
import Durian.Service.Avatar.Model.Paint
import Durian.Service.Avatar.Model.Resource
import Durian.Service.Avatar.Model.Solid
import Durian.Service.Avatar.Part.Feature
import Durian.Service.Avatar.Part.Hair
import Durian.Service.Avatar.Part.Head
import Durian.Service.Pack

systemArchive :: Word64 -> Maybe ByteString
systemArchive = \case
  0x0100000000000802 -> Just (archive faceModels)
  _ -> Nothing

faceModels :: [(ByteString, ByteString)]
faceModels =
  [ ("NXTextureLowLinear.dat", textures),
    ("NXTextureLowSRGB.dat", textures),
    ("NXTextureMidLinear.dat", textures),
    ("NXTextureMidSRGB.dat", textures),
    ("ShapeHigh.dat", shapes),
    ("ShapeMid.dat", shapes)
  ]
  where
    textures =
      textureFile
        [ blank 132,
          eyes,
          eyebrows,
          blank 2,
          blank 12,
          blank 12,
          blank 20,
          blank 2,
          mouths,
          blank 6,
          noseMarks
        ]
    blank count = replicate count (canvas Colour 16 16 1 1 [])
    shapes =
      shapeFile (replicate 132 (replicate 18 0)) facePlaces $
        map (map solid) $
          [none 4, faces, masks]
            <> [none 132, none 132, none 132, none 132, bare hairs, bare hairs]
            <> [none 1, bare noses, noseLines]
    none count = replicate count mempty
    bare = map (wrap (const (0, 0)))

nothing :: Word32
nothing = maxBound

archive :: [(ByteString, ByteString)] -> ByteString
archive files =
  field dataStart (pack (foldMap (word64LE . fromIntegral) header) <> tables)
    <> BS.concat (padded 16 . snd <$> files)
  where
    header = [0x50, 0x50, 4, 0x54, 0x18, 0x6c, 4, 0x70, BS.length entries, dataStart]
    tables = pack (word32LE 0 <> root <> word32LE 0) <> entries
    root = foldMap word32LE [0, nothing, nothing, 0, nothing, 0]
    dataStart = align 0x200 (0x70 + BS.length entries)
    entries = BS.concat (snd (mapAccumL entry (0, 0, length files) files))

    entry (start :: Int, offset :: Int, remaining :: Int) (name, contents) =
      ( (following, offset + align 16 (BS.length contents), remaining - 1),
        record
      )
      where
        following = start + 0x20 + align 4 (BS.length name)
        next = if remaining == 1 then nothing else fromIntegral following
        record =
          pack
            ( word32LE 0
                <> word32LE next
                <> word64LE (fromIntegral offset)
                <> word64LE (fromIntegral (BS.length contents))
                <> word32LE next
                <> word32LE (fromIntegral (BS.length name))
            )
            <> padded 4 name
