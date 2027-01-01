module Durian.Service.Graphics.Display (display) where

import Control.Concurrent (forkIO)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Durian.Native.Gpu.Display
import Durian.Service.Common
import Durian.Service.Graphics.Driver.Memory

type Buffers = IORef (Map Word32 ByteString)

screenWidth, screenHeight :: Word32
screenWidth = 1920
screenHeight = 1080

display :: Memory -> IO Service
display memory = do
  vsync <- createEvent
  freed <- createEvent
  openDisplay vsync freed
  binder <- newBinder memory freed
  pure $ service "vi" [[0, 1, 2] ~>> application binder vsync]

application :: Service -> Event -> Service
application binder vsync =
  service
    "application display"
    [ [100, 103] ~>> binder,
      101 ~> system,
      102 ~> manager,
      1000 ~> filling description (word64 1),
      [1010, 1011] ~>> word64 1,
      [1020, 1101, 2021, 2031, 2101] ~>> (),
      1102 ~> resolution,
      2020 ~> filling window windowSize,
      2030 ~> stray,
      2102 ~> fromIntegral @Word32 @Word64,
      5202 ~> vsync
    ]
  where
    description =
      field 0x40 "Default" <> pack (word64LE 1 <> resolution)

system :: Service
system =
  service
    "system display"
    [ 1200 ~> word64 0,
      [2205, 2207] ~>> (),
      2312 ~> stray,
      3000 ~> word32 0
    ]

manager :: Service
manager =
  service
    "manager display"
    [ 1102 ~> resolution,
      2010 ~> word64 1,
      2012 ~> stray,
      [2011, 6000, 6002] ~>> ()
    ]

resolution :: Builder
resolution = foldMap (word64LE . fromIntegral) [screenWidth, screenHeight]

stray :: Output -> IO (Word64, Word64)
stray = filling window (1, windowSize)

window :: ByteString
window =
  pack $
    foldMap word32LE [0x28, 0x10, 4, 0x38, 2, 0, 1, 0, 0, 0]
      <> byteString (field 8 "dispdrv")
      <> word64LE 0
      <> word32LE 0

windowSize :: Word64
windowSize = fromIntegral (BS.length window)

newBinder :: Memory -> Event -> IO Service
newBinder memory freed = do
  buffers <- newIORef mempty
  pure $
    service
      "binder"
      [[0, 3] ~>> transact memory buffers, 1 ~> (), 2 ~> freed]

transact ::
  Memory -> Buffers -> At 4 Word32 -> ByteString -> Output -> IO Reply
transact memory buffers (At code) sent (Output target) = case code of
  3 ->
    dequeueBuffer >>= \case
      Just slot -> reply (dequeued slot)
      Nothing
        | readAt 0 request /= word32 0 ->
            reply (foldMap int32LE [-1, 0, wouldBlock])
        | otherwise -> pure $ deferred \thread -> void $ forkIO do
            waitBuffer >>= void . reply . dequeued
            finishRequest thread
  _ -> respond memory buffers code request >>= reply
  where
    request = opened sent
    reply contents = mempty <$ fill target (sealed contents)
    wouldBlock = -11
    dequeued slot = word32LE slot <> flattened noFence <> succeeded
    noFence = field 0x24 (pack (word32LE 0 <> word32LE maxBound))

succeeded :: Builder
succeeded = word32LE 0

respond :: Memory -> Buffers -> Word32 -> ByteString -> IO Builder
respond memory buffers code request = case code of
  1 ->
    maybe (word32LE 0 <> invalid) ((<> succeeded) . flattened) <$> buffer
  2 -> pure succeeded
  4 -> succeeded <$ setBuffer slot False
  7 ->
    buffer >>= \case
      Nothing -> pure (geometry 0 <> invalid)
      Just found -> do
        waiting <- surface memory found (BS.drop 12 request) >>= queueBuffer slot
        pure (geometry waiting <> succeeded)
  8 -> succeeded <$ setBuffer slot True
  9 -> pure (word32LE (attribute slot) <> succeeded)
  10 -> pure (geometry 0 <> succeeded)
  11 -> succeeded <$ (resetDisplay >> writeIORef buffers mempty)
  14 -> do
    let present = readAt 4 request /= word32 0
        contents = BS.take (readWord 8 request) (BS.drop 16 request)
        given = if present then Just contents else Nothing
    modifyIORef' buffers (Map.alter (const given) slot)
    succeeded <$ setBuffer slot present
  _ -> succeeded <$ warn ("unknown transaction " <> show code)
  where
    slot = readAt 0 request
    buffer = Map.lookup slot <$> readIORef buffers
    invalid = int32LE (-22)

geometry :: Word32 -> Builder
geometry waiting = foldMap word32LE [screenWidth, screenHeight, 0, waiting]

attribute :: Word32 -> Word32
attribute = \case
  0 -> screenWidth
  1 -> screenHeight
  (2; 3) -> 1
  _ -> 0

readWord :: (Num a) => Int -> ByteString -> a
readWord at = fromIntegral . word32 . readAt at

sealed :: Builder -> ByteString
sealed contents =
  pack (foldMap word32LE [size, 0x10, 0, 0x10 + size]) <> packed
  where
    packed = pack contents
    size = fromIntegral (BS.length packed)

opened :: ByteString -> ByteString
opened parcel = BS.drop (8 + roundUp 4 (2 * letters + 2)) contents
  where
    contents = BS.drop (readWord 4 parcel) parcel
    letters = readWord 4 contents

flattened :: ByteString -> Builder
flattened contents =
  foldMap word32LE [1, fromIntegral (BS.length contents), 0]
    <> byteString contents

surface :: Memory -> ByteString -> ByteString -> IO Surface
surface memory buffer queued = do
  found <- allocation memory (readAt 0x2c buffer)
  pure
    Surface
      { address = maybe 0 (.address) found + readWord 0x78 buffer,
        width = readAt 0x04 buffer,
        height = readAt 0x08 buffer,
        stride = readAt 0x0c buffer,
        format = readAt 0x10 buffer,
        blockHeight = readAt 0x80 buffer,
        transform = readAt 0x20 queued,
        crop = (edge 0x0c, edge 0x10, edge 0x14, edge 0x18),
        fences = fence <$> take (readWord 0x30 queued) [0x34, 0x3c ..],
        swapInterval = readAt 0x2c queued
      }
  where
    edge at = readAt at queued
    fence at = (readAt at queued, readAt (at + 4) queued)
