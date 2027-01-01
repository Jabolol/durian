module Durian.Service.System.Account (accounts, player) where

import Data.ByteString qualified as BS
import Durian.Service.Common

player :: Builder
player = word64LE 1 <> word64LE 0x1000000000000000

accounts :: IO Service
accounts = do
  finished <- readyEvent
  pure $
    service
      "acc"
      [ 0 ~> word32 1,
        1 ~> \user -> word8 (if user == word64 1 then 1 else 0),
        [2, 3, 60, 141] ~>> filling (field 0x80 (pack player)) (),
        [4, 51] ~>> player,
        5 ~> profile,
        [50, 150] ~>> word8 0,
        101 ~> manager (task finished),
        102 ~> task finished,
        [100, 110, 140, 160] ~>> ()
      ]

task :: Event -> Service
task finished =
  service
    "async context"
    [0 ~> finished, [1, 3] ~>> (), 2 ~> word8 1, 100 ~> word32 0]

manager :: Service -> Service
manager login =
  service
    "account manager"
    [ 0 ~> Failure 0x2c87c,
      1 ~> word64 0xcafe,
      [2, 170] ~>> login,
      [3, 4] ~>> word32 0,
      160 ~> ()
    ]

profile :: Service
profile =
  service
    "profile"
    [ 0 ~> filling (BS.replicate 0x80 0) base,
      1 ~> base,
      [10, 11] ~>> word32 0
    ]
  where
    base = player <> word64LE 1 <> byteString (field 0x20 "Player")
