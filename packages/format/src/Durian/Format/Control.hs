module Durian.Format.Control
  ( Control (..),
    parseControl,
    readControl,
  )
where

import Control.Monad (join)
import Data.ByteString qualified as BS
import Data.List (find)
import Data.Map qualified as Map
import Data.Maybe (listToMaybe)
import Durian.Format.Parser
import Durian.Format.RomFs (RomFs, rootFiles)

data Control = Control
  { title, publisher, displayVersion :: ByteString,
    icon :: Maybe ByteString
  }

readControl :: RomFs -> Either String Control
readControl romFs = do
  files <- rootFiles romFs
  source <-
    join (required "control data" (Map.lookup "control.nacp" files))
  let icons = Map.elems (Map.filterWithKey isIcon files)
  picture <- sequence (listToMaybe icons)
  parseControl picture source
  where
    isIcon name _ = "icon_" `BS.isPrefixOf` name

parseControl :: Maybe ByteString -> ByteString -> Either String Control
parseControl icon source = parse source do
  titles <- traverse titleAt [0, 0x300 .. 0x2d00]
  (title, publisher) <-
    required "title" (find (not . BS.null . fst) titles)
  displayVersion <- text "display version" 0x3060 0x10
  pure Control {..}
  where
    titleAt start =
      (,)
        <$> text "title" start 0x200
        <*> text "publisher" (start + 0x200) 0x100
