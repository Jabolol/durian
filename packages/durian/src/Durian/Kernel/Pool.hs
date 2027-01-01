module Durian.Kernel.Pool (Pool, add, change, find, newPool, remove) where

import Data.IntMap.Strict qualified as IntMap
import Durian.Common

type Pool a = IORef (Int, IntMap a)

newPool :: IO (Pool a)
newPool = newIORef (1, mempty)

add :: Pool a -> a -> IO Word32
add pool member = atomicModifyIORef' pool \(key, members) ->
  ((key + 1, IntMap.insert key member members), fromIntegral key)

find :: Pool a -> Word32 -> IO (Maybe a)
find pool key =
  IntMap.lookup (fromIntegral key) . snd <$> readIORef pool

change :: Pool a -> Word32 -> (a -> a) -> IO ()
change pool key edit =
  modifyIORef' pool (IntMap.adjust edit (fromIntegral key) <$>)

remove :: Pool a -> Word32 -> IO (Maybe a)
remove pool key =
  find pool key
    <* modifyIORef' pool (IntMap.delete (fromIntegral key) <$>)
