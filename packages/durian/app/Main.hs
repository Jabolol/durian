module Main (main) where

import Durian.App.About (aboutLoaded, describe)
import Durian.App.Load (openLoaded)
import Durian.App.Options (Options (..), readOptions)
import Durian.App.Run (run)
import System.Exit (die)
import System.IO (hSetEncoding, stdout, utf8)
import System.IO.Error (catchIOError)
import System.IO.MMap (mmapFileByteString)

main :: IO ()
main = do
  options <- readOptions
  file <-
    mmapFileByteString options.image Nothing `catchIOError` (die . show)
  loaded <- either die pure (openLoaded file)
  let about = aboutLoaded options.image loaded
  if options.describes
    then hSetEncoding stdout utf8 >> putStr (describe about)
    else run options about loaded
