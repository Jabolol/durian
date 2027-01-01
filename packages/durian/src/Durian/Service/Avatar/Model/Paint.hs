module Durian.Service.Avatar.Model.Paint
  ( Ink (..),
    Layer,
    oval,
    box,
    polygon,
    stroke,
    brush,
    both,
    without,
    at,
    canvas,
    black,
  )
where

import Data.Bits (shiftL, shiftR, (.&.), (.|.))
import Data.ByteString qualified as BS
import Data.ByteString.Builder
import Durian.Service.Avatar.Model.Resource
import Durian.Service.Pack (pack)

type Field = Float -> Float -> Float

type Spot = (Float, Float)

data Ink = Ink !Float !Float !Float !Float

type Layer = (Field, Ink)

black, clear :: Ink
black = Ink 0 0 0 1
clear = Ink 0 0 0 0

oval :: Float -> Float -> Field
oval a b x y = near * (near - 1) / max 1e-4 slope
  where
    near = sqrt (p * p + q * q)
    slope = sqrt (p * p / (a * a) + q * q / (b * b))
    p = x / a
    q = y / b

box :: Float -> Float -> Float -> Field
box a b corner x y =
  sqrt (max p 0 ^ two + max q 0 ^ two) + min 0 (max p q) - corner
  where
    p = abs x - a + corner
    q = abs y - b + corner
    two = 2 :: Int

polygon :: [Spot] -> Field
polygon corners = \x y -> maximum [side x y | side <- sides]
  where
    sides = zipWith edge corners (drop 1 corners <> take 1 corners)
    edge (a, b) (c, d) = \x y -> (x - a) * p - (y - b) * q
      where
        size = sqrt ((c - a) * (c - a) + (d - b) * (d - b))
        p = (d - b) / size
        q = (c - a) / size

stroke :: Float -> [Spot] -> Field
stroke thick = brush thick thick

brush :: Float -> Float -> [Spot] -> Field
brush from to points = \x y -> minimum [part x y | part <- parts]
  where
    count = fromIntegral (length points - 1)
    parts = zipWith3 segment [0 ..] points (drop 1 points)
    segment i (a, b) (c, d) = \x y ->
      let t = max 0 (min 1 (((x - a) * u + (y - b) * v) / size))
          p = x - a - t * u
          q = y - b - t * v
       in sqrt (p * p + q * q) - (from + step * (i + t))
      where
        (u, v) = (c - a, d - b)
        size = max 1e-6 (u * u + v * v)
        step = (to - from) / count

both, without :: Field -> Field -> Field
both f g x y = max (f x y) (g x y)
without f g x y = max (f x y) (negate (g x y))

at :: Float -> Float -> Field -> Field
at a b f x y = f (x - a) (y - b)

canvas :: Format -> Int -> Int -> Float -> Float -> [Layer] -> Texture
canvas format width height a b layers =
  Texture
    { width = fromIntegral width,
      height = fromIntegral height,
      pixels = pack (foldMap tile [0 .. row * align tall rows - 1]),
      ..
    }
  where
    bytes = depth format
    row = align 64 (width * bytes) `div` 64
    tall = blockHeight height
    rows = (height + 7) `div` 8
    tile gob
      | null near = byteString (BS.replicate 0x200 0)
      | otherwise = foldMap pixel [0, bytes .. 0x1ff]
      where
        (block, level) = gob `divMod` tall
        (down, along) = block `divMod` row
        left = along * 64 `div` bytes
        top = (down * tall + level) * 8
        half = 32 / fromIntegral bytes
        (p, q) = spot (fromIntegral left + half) (fromIntegral top + 4)
        far = 1.5 * (half + 4) / sharp
        near = [layer | layer@(field, _) <- layers, field p q < far]
        pixel offset = emit format (foldl' (over sharp x y) clear near)
          where
            (column, line) = placeInTile offset
            (x, y) =
              spot
                (fromIntegral (left + column `div` bytes) + 0.5)
                (fromIntegral (top + line) + 0.5)
    spot column line = (a * (2 * column / w - 1), b * (1 - 2 * line / h))
    w = fromIntegral width
    h = fromIntegral height
    sharp = min (w / (2 * a)) (h / (2 * b))

depth :: Format -> Int
depth = \case
  Red -> 1
  RedGreen -> 2
  Colour -> 4

blockHeight :: Int -> Int
blockHeight height
  | height > 64 = 16
  | height > 32 = 8
  | height > 16 = 4
  | otherwise = 2

placeInTile :: Int -> (Int, Int)
placeInTile offset =
  ( offset .&. 15 .|. bit 5 4 .|. bit 8 5,
    bit 4 0 .|. shiftL (shiftR offset 6 .&. 3) 1
  )
  where
    bit from = shiftL (shiftR offset from .&. 1)

over :: Float -> Float -> Float -> Ink -> Layer -> Ink
over sharp x y old@(Ink r g b o) (field, Ink r' g' b' o')
  | cover <= 0 = old
  | otherwise = Ink (mix r r') (mix g g') (mix b b') (o * rest + k)
  where
    cover = 0.5 - field x y * sharp
    k = o' * min 1 cover
    rest = 1 - k
    mix u v = u * rest + v * k

emit :: Format -> Ink -> Builder
emit format (Ink r g b a) = case format of
  Red -> byte a
  RedGreen -> byte (r / full) <> byte a
  Colour -> foldMap (byte . (/ full)) [r, g, b] <> byte a
  where
    full = if a > 0 then a else 1
    byte v = word8 (round (255 * max 0 (min 1 v)))
