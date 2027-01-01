module Durian.App.Settings.Live (apply, openConfig) where

import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text.Encoding (decodeUtf8Lenient)
import Durian.App.Settings.Config
import Durian.Common
import Durian.Native.Audio.Sound (soundVolume)
import Durian.Native.System.Host (followFile)
import Durian.Native.System.Power (setPower)
import Durian.Native.Window (bindKey, setFullScreen, setHud, setWidth)
import System.IO.Error (catchIOError, isDoesNotExistError)

openConfig :: FilePath -> FilePath -> Text -> IO (Config, IO ())
openConfig home file identity = do
  state <- newIORef (mempty, defaults home)
  let refresh =
        catchIOError reload \problem ->
          unless (isDoesNotExistError problem) (warn (show problem))
      reload = do
        new <- BS.readFile file
        (old, before) <- readIORef state
        when (new /= old) do
          let (problems, after) =
                parseConfig home identity before (decodeUtf8Lenient new)
          traverse_ (warn . ((file <> ":") <>)) problems
          writeIORef state (new, after)
      current = snd <$> readIORef state
      follow = followFile file do
        before <- current
        refresh
        current >>= apply (Just before)
  refresh
  (,follow) <$> current

apply :: Maybe Config -> Config -> IO ()
apply before after = do
  update (\config -> (config.power, config.savingResolution == 720)) (uncurry setPower)
  update (.volume) soundVolume
  update (.keys) (traverse_ (uncurry bindKey) . Map.toList)
  update (.width) setWidth
  update (.fullScreen) setFullScreen
  update (.hud) setHud
  where
    update :: (Eq a) => (Config -> a) -> (a -> IO ()) -> IO ()
    update field action =
      when (fmap field before /= Just (field after)) $ action (field after)
