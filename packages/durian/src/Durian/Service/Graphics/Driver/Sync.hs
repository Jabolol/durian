module Durian.Service.Graphics.Driver.Sync (openSync) where

import Control.Monad (filterM)
import Data.Map.Strict qualified as Map
import Durian.Native.Gpu.Driver
import Durian.Service.Common
import Durian.Service.Graphics.Driver.Device

data Waiter = Waiter {event :: Event, syncpoint, threshold :: Word32}

type Waiters = IORef (Map Word32 Waiter)

type Checked = (Failure, At 0xc Word32)

openSync :: IO File
openSync = syncFile <$> newIORef mempty

syncFile :: Waiters -> File
syncFile waiters =
  file
    { eventAt = fmap (fmap (.event)) . waiterAt waiters,
      shut = readIORef waiters >>= traverse_ cancel
    }
  where
    cancel = cancelSyncpoint . (.event)
    cancelAt slot = waiterAt waiters slot >>= traverse_ cancel
    file =
      device
        [ 0x14 ~> readSyncpoint,
          0x15 ~> incrementSyncpoint,
          [0x16, 0x19] ~>> check,
          0x1a ~> (`reserveSyncpoint` 0),
          0x1b ~> badParameter,
          0x1c ~> cancelAt,
          0x1d ~> \fence patience ->
            idleSlot waiters >>= await waiters fence patience,
          0x1e ~> \fence patience slot ->
            await waiters fence patience (slot .&. 0xff),
          0x1f ~> \slot -> do
            fresh <- createEvent
            modifyIORef' waiters (Map.insert slot (Waiter fresh 0 0)),
          0x20 ~> \slot ->
            cancelAt slot >> modifyIORef' waiters (Map.delete slot),
          0x21 ~> ()
        ]

waiterAt :: Waiters -> Word32 -> IO (Maybe Waiter)
waiterAt waiters slot = Map.lookup slot <$> readIORef waiters

late :: Failure
late = Failure 5

passed :: Word32 -> Word32 -> Bool
passed threshold value = value - threshold < 0x80000000

check :: Word32 -> Word32 -> IO Checked
check identity limit = do
  value <- readSyncpoint identity
  pure (if passed limit value then Failure 0 else late, At value)

idleSlot :: Waiters -> IO Word32
idleSlot waiters = do
  known <- readIORef waiters
  idle <- filterM (finished . snd) (Map.toList known)
  pure (maybe (fromIntegral (Map.size known)) fst (listToMaybe idle))
  where
    finished Waiter {..} = passed threshold <$> readSyncpoint syncpoint

await :: Waiters -> Pair -> Word32 -> Word32 -> Attempt Checked
await waiters (syncpoint, threshold) patience slot =
  check syncpoint threshold >>= \case
    reached@(Failure 0, _) -> pure (Right reached)
    _ | patience == 0 -> pure (Left late)
    _ -> do
      event <-
        waiterAt waiters slot >>= maybe createEvent (pure . (.event))
      modifyIORef' waiters (Map.insert slot Waiter {..})
      clearEvent event
      notifySyncpoint syncpoint threshold event
      pure (Right (late, At name))
  where
    name = (syncpoint .&. 0xfff) `shiftL` 16 .|. 0x10000000 .|. slot
