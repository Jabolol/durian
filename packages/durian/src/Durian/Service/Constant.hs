module Durian.Service.Constant (constants) where

import Data.ByteString.Char8 qualified as Char8
import Durian.Service.Common

constants :: Event -> [([ByteString], Service)]
constants event = players event <> network event <> system event

players :: Event -> [([ByteString], Service)]
players event =
  [ ( ["friend:u"],
      service "friend" [0 ~> list, 1 ~> notices, 2 ~> daemon]
    ),
    (["ldn:u"], service "ldn" [0 ~> communication]),
    (["nfp:user"], service "nfp" [0 ~> tags])
  ]
  where
    daemon = service "friend daemon" []
    list =
      service
        "friend list"
        [ 0 ~> event,
          [10100, 10101, 10400] ~>> word32 0,
          10120 ~> word8 1,
          [1, 10121, 10500, 10600, 10601, 10610] ~>> ()
        ]
    notices =
      service
        "friend notices"
        [0 ~> event, 1 ~> (), 2 ~> Failure 0x1e7a]
    communication =
      service
        "local communication"
        [ 0 ~> word32 0,
          100 ~> event,
          401 ~> (),
          [400, 402] ~>> Failure 0x100cb
        ]
    tags =
      service
        "nfp user"
        [ [0, 1] ~>> (),
          [2, 20] ~>> word32 0,
          19 ~> word32 1,
          [17, 18, 23] ~>> event
        ]

network :: Event -> [([ByteString], Service)]
network event =
  [ ( ["bsd:u"],
      service
        "bsd"
        [[0, 1] ~>> word64 0, [2 .. 32] ~>> (word32 maxBound, word32 1)]
    ),
    (["nifm:u"], service "nifm" [[4, 5] ~>> general]),
    (["ssl"], service "ssl" [5 ~> ()]),
    (["nsd:u", "ntc", "sfdnsres"], service "quiet service" [])
  ]
  where
    general =
      service
        "nifm general"
        [ 1 ~> filling (pack (word32LE 1)) (),
          4 ~> request,
          [5, 12, 15, 18] ~>> offline,
          [17, 20, 21] ~>> word8 0
        ]
    request =
      service
        "nifm request"
        [ 0 ~> word32 1,
          1 ~> offline,
          2 ~> (event, event),
          21 ~> replicate 3 (word32 0),
          [3 .. 20] <> [22 .. 25] ~>> ()
        ]
    offline = Failure 0x2586e

system :: Event -> [([ByteString], Service)]
system event =
  [ (["apm"], service "apm" [0 ~> speed, 1 ~> word32 1, 6 ~> False]),
    (["bcat:u", "caps:su", "csrng", "irs"], service "quiet service" []),
    (["lm"], service "lm" [0 ~> service "logger" [0 ~> write, 1 ~> ()]]),
    (["mm:u"], clocks),
    (["pctl", "pctl:a"], service "pctl" [[0, 1] ~>> parental]),
    (["prepo:u"], reports)
  ]
  where
    speed = service "apm session" [[0, 2] ~>> (), 1 ~> word32 0x20003]
    write = Char8.putStrLn . ("log: " <>) . Char8.filter readable
    readable c = c >= ' ' && c < '\DEL'
    clocks =
      service
        "mm"
        [ [0, 1, 2, 5, 6] ~>> (),
          [3, 7] ~>> word32 1000000,
          4 ~> word32 1
        ]
    parental =
      service
        "parental control"
        [ [1, 1001, 1002, 1017, 1061, 1063, 1064] ~>> (),
          1013 ~> Failure 0x1808e,
          [1018, 1065] ~>> True,
          [1031, 1062, 1403, 1455] ~>> False,
          [1432, 1457] ~>> event
        ]
    reports =
      service
        "prepo"
        [ [10100 .. 10107] <> [10200] ~>> (),
          10300 ~> word32 0,
          10400 ~> word64 1
        ]
