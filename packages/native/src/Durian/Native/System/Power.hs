module Durian.Native.System.Power
  ( Power (..),
    isHandheld,
    setPower,
    watchPower,
  )
where

import Data.Word (Word32)
import Durian.Native.System.Kernel (Object)
import Foreign (Ptr, fromBool, toBool)
import Foreign.C (CBool (..))

data Power = Automatic | Saving | Full
  deriving (Bounded, Enum, Eq)

foreign import ccall unsafe "durian_power_set"
  c_set :: Word32 -> CBool -> IO ()

foreign import ccall unsafe "durian_power_watch"
  watchPower :: Ptr Object -> IO ()

foreign import ccall unsafe "durian_power_handheld"
  c_handheld :: IO CBool

setPower :: Power -> Bool -> IO ()
setPower power = c_set (fromIntegral (fromEnum power)) . fromBool

isHandheld :: IO Bool
isHandheld = toBool <$> c_handheld
