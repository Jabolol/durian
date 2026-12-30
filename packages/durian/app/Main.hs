module Main (main) where

import Data.ByteString qualified as BS
import Durian.Bytes (describeError)
import Durian.Format.Nro (parseNro)
import Durian.Format.Program (Program (..), Segment (..))
import System.Environment (getArgs)
import System.Exit (die)
import System.IO.MMap (mmapFileByteString)
import Text.Printf (printf)

printSegment :: Segment -> IO ()
printSegment segment =
  printf
    "offset 0x%x, size 0x%x, %s\n"
    (offset segment)
    (BS.length (contents segment))
    (show (permission segment))

printProgram :: Program -> IO ()
printProgram program = do
  mapM_ printSegment (segments program)
  printf "bss size 0x%x\n" (bssSize program)

main :: IO ()
main = do
  args <- getArgs
  case args of
    [path] -> do
      bytes <- mmapFileByteString path Nothing
      case parseNro bytes of
        Left err -> die (describeError err)
        Right (program, _) -> printProgram program
    _ -> die "usage: durian <file>"
