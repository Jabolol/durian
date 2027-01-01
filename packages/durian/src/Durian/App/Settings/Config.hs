module Durian.App.Settings.Config
  ( Config (..),
    defaults,
    parseConfig,
  )
where

import Data.List (sort)
import Data.Map.Strict ((!))
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as Text
import Durian.App.Settings.Keyboard (controls, keyNames)
import Durian.Common hiding (warn)
import Durian.Native.System.Power (Power (..))
import System.FilePath ((</>))
import Toml
import Toml.Schema
import Toml.Schema.Matcher (withScope)

data Config = Config
  { rate :: Word32,
    power :: Power,
    savingResolution :: Word32,
    fullScreen, hud :: Bool,
    volume :: Word32,
    width :: Word32,
    folder :: FilePath,
    keys :: Map Word32 Word16
  }

type Match a = Value' Position -> Matcher Position a

type Entries = ParseTable Position

defaults :: FilePath -> Config
defaults home =
  Config
    { rate = 60,
      power = Automatic,
      savingResolution = 1080,
      fullScreen = False,
      hud = False,
      volume = 100,
      width = 1280,
      folder = home </> ".local/share/durian",
      keys =
        Map.fromList
          [(control, keyNames ! name) | (_, control, name) <- controls]
    }

parseConfig :: FilePath -> Text -> Config -> Text -> ([String], Config)
parseConfig home identity before source = case parse source of
  Left problem -> ([problem], before)
  Right entries -> case runMatcher (match entries) of
    Failure problems -> (describe problems, before)
    Success problems after -> (describe problems, after)
  where
    match = parseTable (config home identity before) (Position 0 1 1)
    describe = map prettyMatchMessage . sort

config :: FilePath -> Text -> Config -> Entries Config
config home identity before = do
  general <- settings home before (defaults home)
  games <-
    optKeyOf "games" . orKeep Map.empty $
      mapOf (const (pure . Text.toLower)) \_ ->
        orKeep general (parseTableFromValue (game general))
  pure (fromMaybe general (games >>= Map.lookup identity))
  where
    game general =
      optKeyOf "title" (const (pure ())) *> settings home before general

settings :: FilePath -> Config -> Config -> Entries Config
settings home before base = do
  rate <- setting "fps" (.rate) (number "60 or 120" (`elem` [60, 120]))
  power <- setting "power" (.power) powers
  savingResolution <-
    setting "saving-resolution" (.savingResolution) $
      number "1080 or 720" (`elem` [1080, 720])
  fullScreen <- setting "full-screen" (.fullScreen) fromValue
  hud <- setting "hud" (.hud) fromValue
  volume <- setting "volume" (.volume) (between 0 100)
  width <- setting "width" (.width) (between 320 7680)
  folder <- setting "data" (.folder) (location home)
  keys <-
    setting "keys" (.keys) . parseTableFromValue $
      Map.fromList <$> for controls \(name, control, _) ->
        (control,) <$> setting name ((! control) . (.keys)) key
  pure Config {..}
  where
    setting :: Text -> (Config -> a) -> Match a -> Entries a
    setting name get match =
      fromMaybe (get base) <$> optKeyOf name (orKeep (get before) match)

orKeep :: a -> Match a -> Match a
orKeep old match value = case runMatcher (match value) of
  Failure problems -> old <$ traverse_ report problems
  Success problems new -> new <$ traverse_ report problems
  where
    report MatchMessage {..} =
      foldr withScope (maybe warn warnAt matchAnn matchMessage) matchPath

expect :: (FromValue a) => String -> (a -> Maybe b) -> Match b
expect wanted check value = do
  found <- fromValue value
  let refuse = failAt (valueAnn value) ("expected " <> wanted)
  maybe refuse pure (check found)

number :: (Num a) => String -> (Integer -> Bool) -> Match a
number wanted fits = expect wanted \found ->
  if fits found then Just (fromInteger found) else Nothing

between :: (Num a) => Integer -> Integer -> Match a
between low high =
  number
    ("a whole number from " <> show low <> " to " <> show high)
    (\found -> low <= found && found <= high)

powers :: Match Power
powers =
  expect
    "\"automatic\", \"saving\" or \"full\""
    (`lookup` zip ["automatic" :: Text, "saving", "full"] [minBound ..])

location :: FilePath -> Match FilePath
location home = expect "the full path of a folder" \text ->
  if "/" `Text.isPrefixOf` text
    then Just (Text.unpack text)
    else (home </>) . Text.unpack <$> Text.stripPrefix "~/" text

key :: Match Word16
key =
  expect
    "the name of a key, such as \"z\" or \"left-shift\""
    (`Map.lookup` keyNames)
