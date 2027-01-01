module Durian.App.Settings.Keyboard (controls, keyNames) where

import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Word (Word16, Word32)

controls :: [(Text, Word32, Text)]
controls =
  [ ("a", 0, "z"),
    ("b", 1, "x"),
    ("x", 2, "c"),
    ("y", 3, "v"),
    ("l", 6, "i"),
    ("r", 7, "o"),
    ("zl", 8, "left-shift"),
    ("zr", 9, "space"),
    ("plus", 10, "return"),
    ("minus", 11, "delete"),
    ("left", 12, "a"),
    ("up", 13, "w"),
    ("right", 14, "d"),
    ("down", 15, "s"),
    ("stick-left", 16, "left"),
    ("stick-up", 17, "up"),
    ("stick-right", 18, "right"),
    ("stick-down", 19, "down"),
    ("right-stick-left", 20, "f"),
    ("right-stick-up", 21, "t"),
    ("right-stick-right", 22, "h"),
    ("right-stick-down", 23, "g")
  ]

keyNames :: Map Text Word16
keyNames =
  Map.fromList . concat $
    [ zip ["none"] [0],
      zip (Text.chunksOf 1 "abcdefghijklmnopqrstuvwxyz1234567890") [0x04 ..],
      zip ["return", "escape", "delete", "tab", "space"] [0x28 ..],
      zip ["hyphen", "equals", "left-bracket", "right-bracket"] [0x2d ..],
      zip ["backslash"] [0x31],
      zip ["semicolon", "quote", "grave", "comma", "period"] [0x33 ..],
      zip ["slash", "caps-lock"] [0x38 ..],
      zip (numbered "f" [1 .. 12]) [0x3a ..],
      zip ["insert", "home", "page-up", "forward-delete", "end"] [0x49 ..],
      zip ["page-down", "right", "left", "down", "up"] [0x4e ..],
      zip ["num-lock", "keypad-slash", "keypad-asterisk"] [0x53 ..],
      zip ["keypad-hyphen", "keypad-plus", "keypad-enter"] [0x56 ..],
      zip (numbered "keypad-" [1 .. 9]) [0x59 ..],
      zip ["keypad-0", "keypad-period"] [0x62 ..],
      zip ["keypad-equals"] [0x67],
      zip (sided "left-") [0xe0 ..],
      zip (sided "right-") [0xe4 ..]
    ]
  where
    numbered name = map ((name <>) . Text.show @Int)
    sided side = (side <>) <$> ["control", "shift", "option", "command"]
