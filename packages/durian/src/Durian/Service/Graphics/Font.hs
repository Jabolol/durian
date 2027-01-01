module Durian.Service.Graphics.Font (fonts) where

import Data.ByteString qualified as BS
import Durian.Emulator
import Durian.Service.Common

fonts :: Emulator -> IO Service
fonts emulator = do
  (view, share) <- newShare emulator 0x1100000
  font <- BS.readFile "/System/Library/Fonts/Supplemental/Arial.ttf"
  pokeBytes view start font
  let size = fromIntegral (BS.length font) :: Word32
  pure $
    service
      "pl"
      [ 0 ~> (),
        1 ~> word32 1,
        2 ~> size,
        3 ~> offset,
        4 ~> share,
        [5, 6] ~>> ordered size
      ]
  where
    start = 8
    offset = fromIntegral start :: Word32
    list = filling . pack . foldMap word32LE
    ordered size names offsets sizes = do
      list [0 .. 5] () names
      list (replicate 6 offset) () offsets
      list (replicate 6 size) (True, word32 6) sizes
