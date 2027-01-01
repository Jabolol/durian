module Durian.Service.Input (controllers) where

import Durian.Emulator
import Durian.Native.Gpu.Display (startInput)
import Durian.Service.Common

controllers :: Emulator -> IO Service
controllers emulator = do
  (view, share) <- newShare emulator 0x40000
  startInput view
  changed <- readyEvent
  pure $
    service
      "hid"
      [ 0 ~> service "hid resource" [0 ~> share],
        71 ~> floatLE 0.03 <> floatLE 0.4,
        80 ~> word32 1,
        101 ~> word32 0x1f,
        106 ~> changed,
        108 ~> \player -> word64 (2 ^ (min 3 (word32 player) + 1) - 1),
        [121, 129] ~>> word64 0,
        [68, 82, 205, 211] ~>> True,
        [131, 400, 402, 403] ~>> False,
        200 ~> \device ->
          (word32 1, word32 (1 + (device `div` 0x10000) `mod` 2)),
        202 ~> foldMap floatLE [0, 160, 0, 320],
        203 ~> service "vibration list" [0 ~> ()],
        silent ~>> ()
      ]
  where
    silent =
      [1, 11, 21, 26, 31, 32]
        <> [66, 67, 69, 70, 72, 73, 75, 76, 78, 79, 81, 91, 92]
        <> [100, 102, 103, 104, 107, 109, 120]
        <> [122 .. 128]
        <> [130, 132, 134, 201, 204, 206, 207, 209, 210]
        <> [300 .. 310]
        <> [401, 1000, 1001]
