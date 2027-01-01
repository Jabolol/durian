module Durian.Shader.Emit.Surface where

import Data.ByteString.Char8 qualified as Char8
import Durian.Shader.Emit.Value
import Durian.Shader.Translation (Access (..), TextureType (..))

surfaceFamily :: Shape -> ByteString
surfaceFamily kind = title kind <> "_" <> form <> arrayed kind
  where
    form = case dimension kind of
      Texels -> "buffer_1d"
      flat -> dimensionName flat

surfaceHandle :: Shape -> Kind
surfaceHandle kind =
  Pointer 1 (Handle ("struct._" <> surfaceFamily kind <> "_t"))

samplerHandle :: Kind
samplerHandle = Pointer 2 (Handle "struct._sampler_t")

surfaceName :: TextureType -> Access -> ByteString
surfaceName (TextureType kind component _) access =
  title kind
    <> dimensionName (dimension kind)
    <> arrayed kind
    <> "<"
    <> componentName component 1
    <> ", "
    <> accessName access
    <> ">"

dimensionName :: Dimension -> ByteString
dimensionName = \case
  Line; Plane -> "2d"
  Volume -> "3d"
  Cube -> "cube"
  Texels -> "_buffer"
  Multisampled -> "2d_ms"

title :: Shape -> ByteString
title kind = if shadow kind then "depth" else "texture"

arrayed :: Shape -> ByteString
arrayed kind = if layered kind then "_array" else ""

accessName :: Access -> ByteString
accessName = \case
  Sampled -> "sample"
  ReadOnly -> "read"
  WriteOnly -> "write"
  ReadWrite -> "read_write"

componentName :: Component -> Int -> ByteString
componentName component = sized "" case component of
  FloatComponent -> "float"
  SintComponent -> "int"
  UintComponent -> "uint"

sized :: ByteString -> ByteString -> Int -> ByteString
sized prefix name count
  | count == 1 = name
  | otherwise = name <> prefix <> Char8.pack (show count)
