module Durian.Service.Sound
  ( audioInputs,
    audioOutputs,
    audioRenderers,
  )
where

import Durian.Native.Audio.Sound hiding (Output)
import Durian.Native.Audio.Sound qualified as Sound
import Durian.Native.System.Memory (guestPointer)
import Durian.Service.Common
import Foreign (nullPtr)

audioRenderers :: Service
audioRenderers =
  service
    "audio renderers"
    [ [0, 3] ~>> openRenderer . arguments,
      1 ~> playerMemory . arguments,
      [2, 4] ~>> audioDevice
    ]

audioOutputs :: Service
audioOutputs =
  service
    "audio outputs"
    [[0, 2] ~>> filling outputName (word32 1), [1, 3] ~>> openOutput]

audioInputs :: Service
audioInputs =
  service
    "audio inputs"
    [[0, 2, 4] ~>> word32 0, [1, 3, 5] ~>> Failure 0x299]

unsupported :: Either Failure a
unsupported = Left (Failure 0x499)

audioDevice :: IO Service
audioDevice = do
  event <- createEvent
  volume <- newIORef (1 :: Float)
  let device =
        service
          "audio device"
          [ [0, 6, 14] ~>> filling (foldMap name devices) (word32 3),
            [1, 7] ~>> writeIORef volume,
            [2, 8] ~>> readIORef volume,
            [3, 10, 13] ~>> filling (name television) (),
            [4, 11, 12] ~>> event,
            5 ~> word32 2
          ]
  pure device {close = releaseObject event}
  where
    name = field 0x100
    television = "AudioTvOutput"
    devices =
      ["AudioStereoJackOutput", "AudioBuiltInSpeakerOutput", television]

outputName :: ByteString
outputName = field 0x100 "DeviceOut"

openOutput ::
  At 4 Word16 -> Output -> Attempt ([Word32], Service)
openOutput (At channels) name = do
  event <- createEvent
  createOutput count event >>= \case
    Nothing -> unsupported <$ releaseObject event
    Just made -> do
      opened <- audioOutput made event
      Right <$> filling outputName ([48000, count, 2, 1], opened) name
  where
    count = if channels == 0 then 2 else fromIntegral channels

audioOutput :: Ptr Sound.Output -> Event -> IO Service
audioOutput made event = do
  running <- newIORef False
  volume <- newIORef (1 :: Float)
  let run state = writeIORef running state >> runOutput made state
      opened =
        service
          "audio output"
          [ 0 ~> not <$> readIORef running,
            1 ~> run True,
            2 ~> run False,
            [3, 7] ~>> append made,
            4 ~> event,
            [5, 8] ~>> released made,
            6 ~> outputContains made,
            9 ~> outputPending made,
            10 ~> outputPlayed made,
            11 ~> ((> 0) <$> outputPending made) <* flushOutput made,
            12 ~> \level ->
              writeIORef volume level >> outputVolume made level,
            13 ~> readIORef volume
          ]
  pure opened {close = destroyOutput made >> releaseObject event}

append ::
  Ptr Sound.Output -> Word64 -> ByteString -> Attempt ()
append made tag description = do
  accepted <- appendOutput made tag (at 0x08 + at 0x20) (at 0x18)
  pure (if accepted then Right () else Left (Failure 0x1099))
  where
    at = (`readAt` description)

released :: Ptr Sound.Output -> Output -> IO Word32
released made (Output tags) = do
  found <- releaseOutput made (fromIntegral (tags.size `div` 8))
  fill tags (pack (foldMap word64LE found))
  pure (fromIntegral (length found))

openRenderer ::
  Ptr Word8 -> Word32 -> Word32 -> Word32 -> Attempt Service
openRenderer parameters rate samples buffers =
  playerSupported parameters >>= \case
    False -> pure unsupported
    True -> do
      event <- createEvent
      player <- createPlayer parameters event
      running <- newIORef False
      limit <- newIORef (100 :: Word32)
      let run state = writeIORef running state >> runPlayer player state
          renderer =
            service
              "audio renderer"
              [ 0 ~> rate,
                1 ~> samples,
                2 ~> buffers,
                3 ~> not <$> readIORef running,
                [4, 10] ~>> update player,
                5 ~> run True,
                6 ~> run False,
                7 ~> event,
                8 ~> writeIORef limit,
                9 ~> readIORef limit,
                11 ~> ()
              ]
      pure $
        Right
          renderer {close = destroyPlayer player >> releaseObject event}

update ::
  Ptr Player -> Input -> Output -> Output -> IO Failure
update player (Input input) (Output main) (Output timing) = do
  from <- region input
  to <- region main
  times <- fromMaybe (nullPtr, 0) <$> region timing
  case (from, to) of
    (Just source, Just target) ->
      Failure <$> updatePlayer player source target times
    _ -> pure (Failure 0x7299)
  where
    region (Buffer at len) = fmap (,len) <$> guestPointer at len
