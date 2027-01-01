module Durian.Service.System.Applet (applet) where

import Data.ByteString qualified as BS
import Durian.Emulator (Emulator (..))
import Durian.Format.Control (Control (..))
import Durian.Format.Image (Game (..))
import Durian.Native.System.Power (isHandheld, watchPower)
import Durian.Service.Common
import Durian.Service.System.Account (player)
import Durian.Service.System.Settings (language)

applet :: Emulator -> IO Service
applet emulator = do
  state <- commonState
  self <- selfController
  functions <- applicationFunctions emulator
  let proxy =
        service
          "application proxy"
          [ 0 ~> state,
            1 ~> self,
            2 ~> service "window controller" [1 ~> word64 1, 10 ~> ()],
            3 ~> audioController,
            4 ~> service "display controller" [],
            10 ~> service "winding controller" [],
            11 ~> appletCreator,
            20 ~> functions,
            21 ~> service "common functions" [],
            1000 ~> service "debug functions" []
          ]
  pure (service "applet" [[0, 100, 200, 201] ~>> proxy])
  where
    audioController =
      service
        "audio controller"
        [[0, 3, 4] ~>> (), [1, 2] ~>> floatLE 1]

applicationFunctions :: Emulator -> IO Service
applicationFunctions emulator = do
  event <- createEvent
  unread <- newIORef True
  let launchParameter kind = do
        available <- readIORef unread
        if available && kind == preselectedUser
          then Right <$> storage launchUser <* writeIORef unread False
          else pure (Left notAvailable)
  pure $
    service
      "application functions"
      [ 1 ~> launchParameter,
        [20, 25] ~>> word64 0,
        21 ~> language,
        23 ~> field 16 version,
        26 ~> (word64 0x10000000, word64 0x10000000),
        40 ~> word8 1,
        50 ~> (word64 0x0123456789abcdef, word64 0xfedcba9876543210),
        65 ~> word8 0,
        [110, 111] ~>> word32 0,
        123 ~> word32 maxBound,
        [130, 140, 150, 160] ~>> event,
        141 ~> notAvailable,
        ignored ~>> ()
      ]
  where
    ignored = [22, 60, 66, 67, 90, 100, 101, 102] <> [30 .. 33]
    notAvailable = Failure 0x480
    version = maybe "1.0.0" (.control.displayVersion) emulator.game
    preselectedUser = 2 :: Word32
    launchUser =
      field 0x88 (pack (word32LE 0xc79497ca <> word32LE 1 <> player))

commonState :: IO Service
commonState = do
  waiting <- newIORef [focusChanged]
  changed <- readyEvent
  other <- createEvent
  watchPower changed
  portable <- isHandheld >>= newIORef
  pure $
    service
      "common state"
      [ 0 ~> changed,
        1 ~> receive waiting portable changed,
        5 ~> word8 . docked <$> isHandheld,
        6 ~> word32 . docked <$> isHandheld,
        8 ~> word8 0,
        9 ~> word8 inFocus,
        [13, 61] ~>> other,
        50 ~> False,
        60 ~> resolution <$> isHandheld,
        66 ~> (),
        91 ~> word32 0x20003,
        300 ~> word8 1
      ]
  where
    focusChanged = 15
    docked handheld = if handheld then 0 else 1
    resolution handheld
      | handheld = (word32 1280, word32 720)
      | otherwise = (word32 1920, word32 1080)
    inFocus = 1

receive ::
  IORef [Word32] -> IORef Bool -> Event -> Attempt Word32
receive waiting portable changed = do
  clearEvent changed
  handheld <- isHandheld
  before <- atomicModifyIORef' portable (handheld,)
  modifyIORef' waiting (<> if handheld /= before then [30, 31] else [])
  readIORef waiting >>= \case
    [] -> pure (Left (Failure 0x680))
    message : rest -> do
      writeIORef waiting rest
      unless (null rest) (signalEvent changed)
      pure (Right message)

selfController :: IO Service
selfController = do
  launchable <- readyEvent
  suspended <- createEvent
  pure $
    service
      "self controller"
      [ 9 ~> launchable,
        40 ~> word64 1,
        41 ~> Failure 0x680,
        44 ~> (word64 1, word64 0),
        63 ~> word32 0,
        [67, 69] ~>> False,
        71 ~> (word32 0, word32 0),
        90 ~> word64 0,
        91 ~> suspended,
        ignored ~>> ()
      ]
  where
    ignored =
      [0 .. 4] <> [10 .. 16] <> [19, 50, 62, 65, 68, 80, 100, 120, 130]

appletCreator :: Service
appletCreator =
  service
    "applet creator"
    [ [0, 3] ~>> libraryApplet,
      10 ~> blankStorage,
      11 ~> \(At size :: At 8 Word64) -> blankStorage size
    ]
  where
    blankStorage size =
      storage (BS.replicate (fromIntegral (word64 size)) 0)

libraryApplet :: Word32 -> IO Service
libraryApplet identity = do
  changed <- createEvent
  results <- createEvent
  interactive <- createEvent
  pure $
    service
      ("library applet " <> show identity)
      [ 0 ~> changed,
        1 ~> True,
        10 ~> traverse_ signalEvent [changed, results],
        [20, 25, 30, 50, 60, 100, 103, 150] ~>> (),
        101 ~> storage (outcome identity),
        104 ~> Failure 0x480,
        105 ~> results,
        106 ~> interactive,
        110 ~> False,
        160 ~> word64 1
      ]

outcome :: Word32 -> ByteString
outcome = \case
  0x0c -> pack (foldMap word32LE [1, 0, 0])
  0x10 -> pack (word64LE 0 <> player)
  _ -> BS.replicate 0x1000 0

storage :: ByteString -> IO Service
storage initial = do
  contents <- newIORef initial
  let accessor =
        service
          "storage accessor"
          [ 0 ~> word64 . fromIntegral . BS.length <$> readIORef contents,
            10 ~> \offset -> modifyIORef' contents . overwrite offset,
            11 ~> \offset (Output to) ->
              readIORef contents >>= fill to . BS.drop (position offset)
          ]
  pure (service "storage" [0 ~> accessor])
  where
    position = fromIntegral . word64
    overwrite offset new old =
      BS.take (position offset) old
        <> new
        <> BS.drop (position offset + BS.length new) old
