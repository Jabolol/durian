module Main (main) where

import Control.Monad (filterM)
import Data.Foldable (traverse_)
import Distribution.Simple
  ( defaultMainWithHooks,
    preBuild,
    simpleUserHooks,
  )
import Distribution.Simple.Setup (buildDistPref, fromFlag)
import Distribution.Simple.Utils (getDirectoryContentsRecursive)
import Distribution.Utils.Path (getSymbolicPath)
import System.Directory
  ( createDirectoryIfMissing,
    getModificationTime,
    removeFile,
  )
import System.FilePath (takeExtension, (</>))

main :: IO ()
main =
  defaultMainWithHooks
    simpleUserHooks
      { preBuild = \arguments flags -> do
          removeStale (getSymbolicPath (fromFlag (buildDistPref flags)))
          preBuild simpleUserHooks arguments flags
      }

removeStale :: FilePath -> IO ()
removeStale output = do
  sources <- foldMap filesIn ["include", "shaders", "cbits"]
  let included =
        filter ((`elem` [".h", ".metal"]) . takeExtension) sources
  newest <-
    maximum <$> traverse getModificationTime ("native.cabal" : included)
  objects <- foldMap (filesIn . (output </>)) ["build/cbits", "build/Durian"]
  filterM (fmap (< newest) . getModificationTime) objects
    >>= traverse_ removeFile

filesIn :: FilePath -> IO [FilePath]
filesIn folder = do
  createDirectoryIfMissing True folder
  map (folder </>) <$> getDirectoryContentsRecursive folder
