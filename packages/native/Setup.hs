module Main (main) where

import Control.Monad (filterM)
import Distribution.Simple
  ( defaultMainWithHooks,
    preBuild,
    preRepl,
    simpleUserHooks,
  )
import Distribution.Simple.Setup
  ( BuildFlags (buildDistPref),
    ReplFlags (replDistPref),
    fromFlag,
  )
import Distribution.Simple.Utils (getDirectoryContentsRecursive)
import System.Directory
  ( doesDirectoryExist,
    getModificationTime,
    removeFile,
  )
import System.FilePath ((</>))

main :: IO ()
main =
  defaultMainWithHooks
    simpleUserHooks
      { preBuild = \args flags -> do
          removeStaleObjects (fromFlag (buildDistPref flags))
          preBuild simpleUserHooks args flags,
        preRepl = \args flags -> do
          removeStaleObjects (fromFlag (replDistPref flags))
          preRepl simpleUserHooks args flags
      }

removeStaleObjects :: FilePath -> IO ()
removeStaleObjects distPref = do
  headers <- filesIn "include"
  newestInput <-
    maximum <$> traverse getModificationTime ("native.cabal" : headers)
  objects <- filesIn (distPref </> "build" </> "cbits")
  stale <- filterM (fmap (< newestInput) . getModificationTime) objects
  mapM_ removeFile stale

filesIn :: FilePath -> IO [FilePath]
filesIn directory = do
  exists <- doesDirectoryExist directory
  if exists
    then map (directory </>) <$> getDirectoryContentsRecursive directory
    else pure []
