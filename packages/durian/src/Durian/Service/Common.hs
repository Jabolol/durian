module Durian.Service.Common (module Common, readyEvent) where

import Data.ByteString.Builder as Common
import Durian.Common as Common
import Durian.Ipc.Message as Common (Buffer (..))
import Durian.Ipc.Service as Common
import Durian.Kernel.Handler as Common
import Durian.Native.System.Kernel as Common hiding (Request (..))
import Durian.Service.Pack as Common

readyEvent :: IO Event
readyEvent = do
  event <- createEvent
  event <$ signalEvent event
