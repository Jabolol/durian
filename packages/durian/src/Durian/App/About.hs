module Durian.App.About (About (..), aboutLoaded, describe) where

import Data.ByteString.Base64 qualified as Base64
import Data.Char (isAsciiLower, isDigit)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding
import Durian.App.Load (Loaded (..))
import Durian.Common
import Durian.Format.Control (Control (..), parseControl)
import Durian.Format.Image (Game (control, titleId))
import Durian.Format.Program (Assets (..))
import System.FilePath (takeBaseName)
import Text.Printf (printf)
import Toml (prettyToml)
import Toml.Schema (table, (.=))

data About = About {identity :: Text, control :: Control}

describe :: About -> String
describe (About identity Control {..}) =
  show . prettyToml . table $
    [ "id" .= identity,
      "title" .= decodeUtf8Lenient title,
      "publisher" .= decodeUtf8Lenient publisher,
      "version" .= decodeUtf8Lenient displayVersion
    ]
      <> foldMap (pure . ("icon" .=) . decodeLatin1 . Base64.encode) icon

aboutLoaded :: FilePath -> Loaded -> About
aboutLoaded file = \case
  Packaged game ->
    About (Text.pack (printf "%016x" game.titleId)) game.control
  Homebrew _ Assets {..} ->
    About (bareKey name)
      . fromMaybe (Control (encodeUtf8 name) "" "" icon)
      $ titleData >>= either (const Nothing) Just . parseControl icon
  where
    name = Text.pack (takeBaseName file)

bareKey :: Text -> Text
bareKey name = if Text.null key then "homebrew" else key
  where
    key = Text.intercalate "-" (filter (not . Text.null) parts)
    parts = Text.split (not . allowed) (Text.toLower name)
    allowed letter = isAsciiLower letter || isDigit letter
