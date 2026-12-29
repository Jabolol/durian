module Main (main) where

import Distribution.Simple
  ( Args,
    defaultMainWithHooks,
    postBuild,
    simpleUserHooks,
  )
import Distribution.Simple.Setup (BuildFlags (buildDistPref), fromFlag)
import Distribution.Types.LocalBuildInfo (LocalBuildInfo)
import Distribution.Types.PackageDescription (PackageDescription)
import System.FilePath ((</>))
import System.Process (callProcess)

main :: IO ()
main = defaultMainWithHooks simpleUserHooks {postBuild = signExecutable}

signExecutable ::
  Args -> BuildFlags -> PackageDescription -> LocalBuildInfo -> IO ()
signExecutable _ flags _ _ =
  callProcess
    "codesign"
    [ "--force",
      "--sign",
      "-",
      "--entitlements",
      "entitlements.plist",
      executable
    ]
  where
    executable = fromFlag (buildDistPref flags) </> "build" </> "durian" </> "durian"
