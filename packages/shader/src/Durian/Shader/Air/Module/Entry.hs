module Durian.Shader.Air.Module.Entry where

import Data.ByteString qualified as BS
import Durian.Shader.Air.Bitstream
import Durian.Shader.Air.Code
import Durian.Shader.Ir.Type (Stage (..))

data Parameter = Parameter
  { parameterName :: !ByteString,
    parameterKind :: !Kind,
    parameterGrant :: !Grant,
    parameterNotes :: ![Note]
  }

data Result = Result
  { outputKind :: !Kind,
    outputNote :: !Note
  }

data Entry = Entry
  { entryStage :: !Stage,
    parameters :: ![Parameter],
    outputs :: ![Result],
    qualities :: ![Note]
  }

outputsKind :: [Result] -> Kind
outputsKind [] = Empty
outputsKind list = Tuple True (map outputKind list)

entryKind :: Entry -> Kind
entryKind entry =
  Procedure
    (outputsKind (outputs entry))
    (map parameterKind (parameters entry))

described :: Entry -> Emit (Int, [(ByteString, [Int])])
described entry = do
  _ <- kindNumber (Pointer 0 (entryKind entry))
  chapters <- traverse (traverse (traverse noteNumber)) (common <> [own])
  (,chapters) <$> kindNumber (entryKind entry)
  where
    own = ("air." <> stageName (entryStage entry), [Notes signature])
    signature =
      Entrance (entryKind entry)
        : Notes (map outputNote (outputs entry))
        : Notes (zipWith numbered [0 ..] (parameters entry))
        : qualities entry
    numbered place parameter =
      Notes $
        Number place
          : parameterNotes parameter
            <> [Text "air.arg_name", Text (parameterName parameter)]

stageName, entryName :: Stage -> ByteString
stageName stage = if stage == VertexStage then "vertex" else "fragment"
entryName stage = stageName stage <> "_main"

common :: [(ByteString, [Note])]
common =
  [ ( "llvm.module.flags",
      [ Notes [Number 7, Text name, Number value]
      | (name, value) <-
          [ ("air.max_device_buffers", 31),
            ("air.max_constant_buffers", 31),
            ("air.max_threadgroup_buffers", 31),
            ("air.max_textures", 128),
            ("air.max_read_write_textures", 8),
            ("air.max_samplers", 16)
          ]
      ]
    ),
    ("air.version", [Notes (map Number [2, 9, 0])]),
    ("air.language_version", [Notes (Text "Metal" : map Number [3, 2, 0])]),
    ( "air.compile_options",
      [ Notes [Text "air.compile.denorms_disable"],
        Notes [Text "air.compile.fast_math_disable"],
        Notes [Text "air.compile.framebuffer_fetch_enable"]
      ]
    )
  ]

data Grant = Granted | ReadableBuffer | WritableBuffer | Structured !Int

attributeGroups :: [Grant] -> Bits
attributeGroups grants =
  mconcat (zipWith group [1 ..] (families <> restricted))
  where
    group index (target, attributes) =
      record 3 (index : target : attributes)
    restricted =
      [ (index, attributes)
      | (index, attributes) <- zip [1 ..] (map granted grants),
        not (null attributes)
      ]

families :: [(Word64, [Word64])]
families =
  [(whole, familyAttributes family) | family <- [minBound .. maxBound]]
    <> [ (1, flags [11, 21]),
         (2, flags [11, 21]),
         (1, flags [11]),
         (whole, flags [18, 43, 70])
       ]
  where
    whole = 0xffffffff

attributeLists :: [Grant] -> Bits
attributeLists grants =
  foldMap
    (record 2)
    ([listed family | family <- [minBound .. maxBound]] <> [own])
  where
    own = take (1 + length (filter (not . null . granted) grants)) [11 ..]
    listed family =
      fromIntegral (fromEnum family) + 1 : case family of
        Filtering -> [8, 9]
        Reading -> [8]
        Writing -> [10]
        _ -> []

flags :: [Word64] -> [Word64]
flags = concatMap \key -> [0, key]

familyAttributes :: Family -> [Word64]
familyAttributes =
  flags . \case
    Pure -> [18, 20, 61, 62, 63, 70]
    Crossing -> [18, 43, 61, 70]
    Filtering -> [18, 21, 43, 45, 61, 62, 70]
    Reading -> [18, 21, 45, 61, 62, 70]
    Writing -> [18, 45, 61, 70]
    Acting -> [18, 61, 70]
    Inaccessible -> [18, 21, 49, 61, 62, 70]

granted :: Grant -> [Word64]
granted = \case
  Granted -> []
  ReadableBuffer -> flags [11, 21] <> alone
  WritableBuffer -> flags [11] <> alone
  Structured size ->
    flags [11, 21] <> [1, 1, 16, 1, 41, fromIntegral size] <> alone
  where
    alone = 3 : map fromIntegral (BS.unpack "air-buffer-no-alias") <> [0]
