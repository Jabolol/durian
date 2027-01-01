module Durian.Service.Avatar.Face.Record (face, faceSize) where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Word (Word8)
import Durian.Service.Pack

faceSize :: Int
faceSize = 0x58

face :: Int -> ByteString
face number =
  BS.concat
    [identity, field 0x16 "m\0i\0i\0", BS.pack (features (odd number) pick)]
  where
    identity =
      BS.pack [0xd0 + pick [0 .. 15], 1, 2, 3, 4, 5, 6, 7, 0x80]
        <> BS.replicate 6 0
        <> BS.singleton (fromIntegral number + 1)
    pick options = options !! (number `div` 2 `mod` length options)

features :: Bool -> ([Word8] -> Word8) -> [Word8]
features female pick =
  person <> shape <> eyes <> eyebrows <> nose <> mouth <> extras
  where
    person
      | female = [0, pick [2, 6, 7], 1, 64, 64, 0, 0]
      | otherwise = [0, pick [4, 5, 0], 0, 64, 64, 0, 0]
    shape
      | female = [0, pick [2, 0, 0], 0, 0, pick [24, 14, 12], color, 0]
      | otherwise = [0, pick [4, 0, 1], 0, 0, pick [68, 55, 33], color, 0]
    eyes
      | female = [4, pick [8, 13, 8], 4, 3, 3, 2, 12]
      | otherwise = [2, pick [8, 12, 8], 4, 3, 4, 2, 12]
    eyebrows = [if female then 0 else 6, color, 4, 3, 6, 2, 10]
    color = pick (if female then [8, 7, 1] else [8, 6, 1])
    nose = [1, 4, 9]
    mouth = [23, 19, 4, 3, 13]
    extras = [8, 0, 0, 4, 10, 0, 8, 4, 10, 0, 4, 2, 20, 0]
