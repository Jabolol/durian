{-# LANGUAGE PatternSynonyms #-}

module Durian.Format.Image.Title
  ( Title (..),
    newest,
    title,
    pattern AddedContent,
    pattern Application,
    pattern ControlContent,
    pattern DataContent,
    pattern ProgramContent,
    pattern Update,
  )
where

import Data.List (sortOn)
import Data.Maybe (listToMaybe)
import Data.Ord (Down (..))
import Durian.Format.Parser

pattern Application, Update, AddedContent :: Word8
pattern Application = 0x80
pattern Update = 0x81
pattern AddedContent = 0x82

pattern ProgramContent, DataContent, ControlContent :: Word8
pattern ProgramContent = 1
pattern DataContent = 2
pattern ControlContent = 3

data Title = Title
  { kind :: Word8,
    identity :: Word64,
    version :: Word32,
    related :: Word64,
    contents :: [(Word8, ByteString)]
  }

newest :: Word8 -> [Title] -> Maybe Title
newest kind =
  listToMaybe . sortOn (Down . (.version)) . filter ((== kind) . (.kind))

title :: Parser Title
title = do
  extraSize <- word16 "content header size" 0x0e
  count <- word16 "content count" 0x10
  Title
    <$> word8 "title kind" 0x0c
    <*> word64 "title id" 0
    <*> word32 "title version" 8
    <*> word64 "related title id" 0x20
    <*> traverse content (take count [0x20 + extraSize, 0x58 + extraSize ..])
  where
    content start =
      (,)
        <$> word8 "content kind" (start + 0x36)
        <*> (bytes <$> slice "content id" (start + 0x20) 0x10)
