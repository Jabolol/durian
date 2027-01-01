module Durian.Common (module Common, roundUp, warn) where

import Control.Monad as Common (forever, unless, void, when)
import Data.Bits as Common
  ( Bits,
    shiftL,
    shiftR,
    testBit,
    (.&.),
    (.|.),
  )
import Data.ByteString as Common (ByteString)
import Data.Foldable as Common (for_, traverse_)
import Data.IORef as Common
import Data.IntMap.Strict as Common (IntMap)
import Data.Map.Strict as Common (Map)
import Data.Maybe as Common (fromMaybe, listToMaybe)
import Data.Traversable as Common (for)
import Data.Word as Common
import Foreign as Common (Ptr, castPtr, copyBytes, peekByteOff, plusPtr)
import System.IO (hPutStrLn, stderr)

roundUp :: (Num a, Bits a) => a -> a -> a
roundUp unit size = (size + unit - 1) .&. negate unit
{-# INLINE roundUp #-}

warn :: String -> IO ()
warn = hPutStrLn stderr
