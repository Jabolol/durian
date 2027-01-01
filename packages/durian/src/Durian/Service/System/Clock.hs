module Durian.Service.System.Clock (clock) where

import Data.Int (Int64)
import Data.Time
import Data.Time.Calendar.OrdinalDate (toOrdinalDate)
import Data.Time.Clock.POSIX
import Durian.Emulator
import Durian.Service.Common

clock :: Emulator -> IO Service
clock emulator = do
  (view, share) <- newShare emulator 0x1000
  moment <- pack . context <$> now
  for_ [0x08, 0x20] \at -> pokeBytes view at (pack (timePoint 0))
  for_ [0x40, 0x60, 0x88, 0xa8] \at -> pokeBytes view at moment
  changed <- createEvent
  pure $
    service
      "time"
      [ [0, 1, 4, 5] ~>> systemClock changed,
        2 ~> steadyClock,
        3 ~> timeZones,
        20 ~> share,
        100 ~> False,
        102 ~> word32 2020,
        200 ~> True,
        201 ~> timePoint . steady <$> now,
        300 ~> \offset -> (offset +) . steady <$> now,
        400 ~> snapshot
      ]

systemClock :: Event -> Service
systemClock changed =
  service
    "system clock"
    [ 0 ~> posix <$> now,
      2 ~> context <$> now,
      [1, 3] ~>> (),
      4 ~> changed
    ]

steadyClock :: Service
steadyClock =
  service
    "steady clock"
    [ 0 ~> timePoint . steady <$> now,
      100 ~> posix <$> now,
      101 ~> False,
      102 ~> word32 0,
      [2, 200] ~>> word64 0
    ]

snapshot :: Word32 -> Output -> IO ()
snapshot kind (Output to) = do
  moment <- now
  let (parts, details) = calendar moment.zone moment.posix
  fill to . field 0xd0 . pack $
    foldMap
      (\part -> part <> part)
      [context moment, int64LE moment.posix, parts, details]
      <> timePoint moment.steady
      <> byteString locationName
      <> word8 0
      <> word8 (fromIntegral kind)

timeZones :: Service
timeZones =
  service
    "time zones"
    [ 0 ~> locationName,
      2 ~> word32 1,
      3 ~> filling locationName (word32 1),
      4 ~> filling (field 0x4000 "") (),
      5 ~> field 16 "2026a",
      6 ~> (field 0x28 locationName,) . timePoint . steady <$> now,
      [100, 101] ~>> \seconds -> (`calendar` seconds) . zone <$> now,
      [201, 202] ~>> \packed (Output to) -> do
        offset <- zone <$> now
        word32 1 <$ fill to (pack (int64LE (fromCalendar offset packed)))
    ]

data Moment = Moment {steady, posix :: Int64, zone :: TimeZone}

now :: IO Moment
now = do
  ticks <- guestTicks
  seconds <- floor <$> getPOSIXTime
  Moment (fromIntegral (ticks `div` 19200000)) seconds
    <$> getCurrentTimeZone

timePoint :: Int64 -> Builder
timePoint seconds =
  int64LE seconds
    <> foldMap word64LE [0x6472696c6f636b31, 0x6472696c6f636b32]

context :: Moment -> Builder
context moment =
  int64LE (moment.posix - moment.steady) <> timePoint moment.steady

locationName :: ByteString
locationName = field 0x24 "UTC"

calendar :: TimeZone -> Int64 -> (Builder, Builder)
calendar offset seconds = (parts, details)
  where
    LocalTime date time =
      utcToLocalTime offset (posixSecondsToUTCTime (fromIntegral seconds))
    (year, month, day) = toGregorian date
    parts =
      word16LE (fromIntegral year)
        <> foldMap
          (word8 . fromIntegral)
          [month, day, time.todHour, time.todMin, floor time.todSec, 0]
    details =
      foldMap
        (word32LE . fromIntegral)
        [fromEnum (dayOfWeek date) `mod` 7, snd (toOrdinalDate date) - 1]
        <> byteString (field 12 "UTC")
        <> int32LE (fromIntegral (timeZoneMinutes offset * 60))

fromCalendar :: TimeZone -> Word64 -> Int64
fromCalendar offset packed =
  floor . utcTimeToPOSIXSeconds . localTimeToUTC offset $
    LocalTime
      (fromGregorian year (part 16) (part 24))
      (TimeOfDay (part 32) (part 40) (fromIntegral (part 48)))
  where
    year = fromIntegral (fromIntegral packed :: Word16)
    part at = fromIntegral (packed `shiftR` at .&. 0xff)
