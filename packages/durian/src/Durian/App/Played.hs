module Durian.App.Played (countTime) where

import Control.Concurrent (forkIO, killThread, threadDelay)
import Durian.Common
import Durian.Native.System.Kernel (guestTicks)
import System.Directory (renameFile)
import System.FilePath ((<.>))
import System.IO.Error (catchIOError)
import Text.Read (readMaybe)

countTime :: FilePath -> IO (IO ())
countTime file = do
  before <-
    (readMaybe <$> readFile file) `catchIOError` const (pure Nothing)
  start <- guestTicks
  let save = do
        now <- guestTicks
        writeFile (file <.> "new") . show $
          fromMaybe 0 before + (now - start) `div` 19200000
        renameFile (file <.> "new") file
  thread <- forkIO (forever (threadDelay 10000000 >> save))
  pure (killThread thread >> save)
