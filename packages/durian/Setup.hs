module Main (main) where

import Distribution.PackageDescription
  ( BuildInfo (ldOptions),
    emptyBuildInfo,
    mkUnqualComponentName,
  )
import Distribution.Simple
  ( UserHooks (..),
    defaultMainWithHooks,
    simpleUserHooks,
  )
import Distribution.Simple.Setup (buildDistPref, fromFlag)
import Distribution.Utils.Path (getSymbolicPath)
import System.Directory (makeAbsolute, removePathForcibly)
import System.FilePath (takeDirectory, (</>))
import System.Process (callProcess, readProcess)

main :: IO ()
main =
  defaultMainWithHooks
    simpleUserHooks
      { preBuild = \_ flags -> do
          removePathForcibly (output flags)
          options <- buildMenu
          pure
            ( Nothing,
              [ ( mkUnqualComponentName "durian",
                  emptyBuildInfo {ldOptions = options}
                )
              ]
            ),
        postBuild = \_ flags _ _ -> sign (output flags)
      }
  where
    output flags =
      getSymbolicPath (fromFlag (buildDistPref flags))
        </> "build/durian/durian"

buildMenu :: IO [String]
buildMenu = do
  callProcess "swift" (build <> ["--product", "Menu"])
  folder <- line <$> readProcess "swift" (build <> ["--show-bin-path"]) ""
  library <- makeAbsolute (folder </> "libMenu.a")
  kit <- line <$> readProcess "xcrun" ["--show-sdk-path"] ""
  compiler <- line <$> readProcess "xcrun" ["--find", "swiftc"] ""
  let tools = takeDirectory (takeDirectory compiler)
  pure
    [ library,
      "-L" <> kit </> "usr/lib/swift",
      "-L" <> tools </> "lib/swift/macosx",
      "-lc++"
    ]
  where
    build = ["build", "--package-path", "../../app", "-c", "release"]
    line = concat . take 1 . lines

sign :: FilePath -> IO ()
sign executable =
  callProcess
    "codesign"
    [ "--force",
      "--sign",
      "-",
      "--entitlements",
      "entitlements.plist",
      executable
    ]
