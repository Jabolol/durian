module Durian.Service (newRegistry, serviceManager) where

import Data.ByteString.Char8 qualified as Char8
import Data.Map.Strict qualified as Map
import Durian.Emulator (Emulator (..))
import Durian.Ipc.Session (Sessions, openSession)
import Durian.Service.Avatar.Face (faces)
import Durian.Service.Common
import Durian.Service.Constant
import Durian.Service.Graphics.Display (display)
import Durian.Service.Graphics.Driver (driver)
import Durian.Service.Graphics.Driver.Memory (newMemory)
import Durian.Service.Graphics.Font (fonts)
import Durian.Service.Input (controllers)
import Durian.Service.Sound
import Durian.Service.Storage.FileSystem
import Durian.Service.System.Account (accounts)
import Durian.Service.System.Applet (applet)
import Durian.Service.System.Clock (clock)
import Durian.Service.System.Settings (settings, systemSettings)

type Registry = Map ByteString Service

newRegistry :: Bool -> Emulator -> IO Registry
newRegistry traced emulator = do
  memory <- newMemory
  event <- createEvent
  started <-
    traverse
      sequence
      [ (["acc:u0", "acc:u1"], accounts),
        (["appletAE", "appletOE"], applet emulator),
        (["hid"], controllers emulator),
        (["mii:u"], faces),
        (["nvdrv", "nvdrv:a"], driver traced memory),
        (["pl:u"], fonts emulator),
        (["time:a", "time:s", "time:u"], clock emulator),
        (["vi:m", "vi:s", "vi:u"], display memory)
      ]
  let constant =
        [ (["aoc:u"], addOnContent emulator.game event),
          (["audin:u"], audioInputs),
          (["audout:u"], audioOutputs),
          (["audren:u"], audioRenderers),
          (["fsp-srv"], fileSystemProxy emulator),
          (["set"], settings),
          (["set:sys"], systemSettings)
        ]
          <> constants event
  pure . Map.fromList $
    [(name, found) | (names, found) <- started <> constant, name <- names]

serviceManager :: Registry -> Sessions -> Service
serviceManager registry sessions = service "sm" [0 ~> (), 1 ~> connect]
  where
    connect :: Word64 -> Attempt Reply
    connect packed = case Map.lookup name registry of
      Just found -> Right . move <$> openSession sessions found
      Nothing ->
        Left (Failure 0xc15)
          <$ warn ("no service " <> Char8.unpack name)
      where
        name = terminated (pack (word64LE packed))
