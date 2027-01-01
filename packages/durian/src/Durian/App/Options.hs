{-# LANGUAGE ApplicativeDo #-}

module Durian.App.Options (Options (..), readOptions) where

import Data.Version (showVersion)
import Options.Applicative hiding (flag)
import PackageInfo_durian (version)
import System.FilePath ((</>))
import System.Posix.User (getRealUserID, getUserEntryForID, homeDirectory)

data Options = Options
  { image, config, home :: FilePath,
    describes, traceCalls, traceServices :: Bool
  }

readOptions :: IO Options
readOptions = do
  user <- getRealUserID >>= getUserEntryForID
  execParser (program (homeDirectory user))
  where
    program home =
      info (options home <**> simpleVersioner number <**> helper) $
        progDesc "Runs a game or a homebrew program."
    number = "durian " <> showVersion version

options :: FilePath -> Parser Options
options home = do
  image <-
    strArgument $
      metavar "FILE"
        <> help "Game image or homebrew program to run."
  config <-
    strOption $
      long "config"
        <> metavar "CONFIG"
        <> value (home </> ".config/durian/config.toml")
        <> showDefaultWith id
        <> help "File with the settings. durian follows its changes."
  describes <-
    flag "describe" "the id, title, publisher, version and icon as TOML."
  traceCalls <- flag "trace-calls" "the system calls of the program."
  traceServices <-
    flag "trace-services" "the service requests of the program."
  pure Options {..}
  where
    flag name printed = switch (long name <> help ("Print " <> printed))
