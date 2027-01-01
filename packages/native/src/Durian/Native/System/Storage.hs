module Durian.Native.System.Storage (openStorage, readStorage) where

import Data.Vector.Storable (Vector)
import Data.Vector.Storable qualified as Vector
import Data.Word (Word64)
import Durian.Format.RomFs (Extent)
import Durian.Native.System.Kernel (Thread)
import Foreign (Ptr, newArray)
import Foreign.C (CString, withCString)

foreign import ccall unsafe "durian_storage_create"
  c_create :: CString -> Ptr Extent -> Word64 -> IO ()

foreign import ccall unsafe "durian_storage_read"
  c_read :: Ptr Thread -> Word64 -> Word64 -> Word64 -> IO ()

openStorage :: FilePath -> Vector Extent -> IO ()
openStorage path extents = do
  table <- newArray (Vector.toList extents)
  withCString path $ \name ->
    c_create name table (fromIntegral (Vector.length extents))

readStorage :: Word64 -> Word64 -> Word64 -> Ptr Thread -> IO ()
readStorage offset address size thread = c_read thread offset address size
