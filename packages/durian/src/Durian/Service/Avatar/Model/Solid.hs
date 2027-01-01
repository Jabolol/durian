module Durian.Service.Avatar.Model.Solid
  ( Vector (..),
    Solid (..),
    scaled,
    unit,
    sheet,
    move,
    wrap,
    solid,
    steps,
  )
where

import Data.Bits (shiftL, shiftR, (.&.), (.|.))
import Data.ByteString.Builder
import Data.Word (Word16, Word32)
import Durian.Service.Avatar.Model.Resource
import Durian.Service.Pack
import GHC.Float (castFloatToWord32)

data Vector = Vector !Float !Float !Float

instance Num Vector where
  Vector a b c + Vector x y z = Vector (a + x) (b + y) (c + z)
  Vector a b c * Vector x y z = Vector (a * x) (b * y) (c * z)
  negate = scaled (-1)
  abs = lift abs
  signum = lift signum
  fromInteger n = Vector x x x
    where
      x = fromInteger n

data Point = Point
  { spot :: !Vector,
    facing :: !Vector,
    across :: !Float,
    down :: !Float
  }

data Solid = Solid [Point] [Int]

instance Semigroup Solid where
  Solid points order <> Solid others next =
    Solid (points <> others) (order <> map (+ length points) next)

instance Monoid Solid where
  mempty = Solid [] []

lift :: (Float -> Float) -> Vector -> Vector
lift f (Vector x y z) = Vector (f x) (f y) (f z)

scaled :: Float -> Vector -> Vector
scaled k = lift (* k)

unit :: Vector -> Vector
unit v@(Vector x y z) = scaled (1 / max 1e-6 size) v
  where
    size = sqrt (x * x + y * y + z * z)

cross :: Vector -> Vector -> Vector
cross (Vector a b c) (Vector x y z) =
  Vector (b * z - c * y) (c * x - a * z) (a * y - b * x)

steps :: Int -> Float -> Float -> [Float]
steps count from to =
  [ from + (to - from) * fromIntegral i / fromIntegral count
  | i <- [0 .. count]
  ]

sheet :: [Float] -> [Float] -> (Float -> Float -> Vector) -> Solid
sheet columns rows surface =
  Solid [point u v | v <- rows, u <- columns] order
  where
    point u v = Point (surface u v) (unit (cross fall run)) u v
      where
        run = surface (u + tiny) level - surface (u - tiny) level
        fall = surface u (level + tiny) - surface u (level - tiny)
        level = max (2 * tiny) (min (1 - 2 * tiny) v)
    tiny = 0.004
    width = length columns
    order =
      [ corner
      | row <- [0 .. length rows - 2],
        column <- [0 .. width - 2],
        let a = row * width + column
            c = a + width,
        corner <- [a, c, a + 1, a + 1, c, c + 1]
      ]

move :: Vector -> Solid -> Solid
move by (Solid points order) =
  Solid [p {spot = spot p + by} | p <- points] order

wrap :: (Vector -> (Float, Float)) -> Solid -> Solid
wrap place (Solid points order) = Solid (map placed points) order
  where
    placed p = p {across = u, down = v}
      where
        (u, v) = place (spot p)

solid :: Solid -> Shape
solid (Solid [] _) = solid (Solid [Point 0 0 0 0] [0, 0, 0])
solid (Solid points order) =
  Shape
    { positions = stream \Point {spot = Vector x y z} ->
        foldMap half [x, y, z, 1],
      normals = stream (word32LE . direction . facing),
      coordinates = stream \Point {..} -> half across <> half down,
      parameters = stream (const (word32LE 0)),
      indices = pack (foldMap (word16LE . fromIntegral) order)
    }
  where
    stream item = pack (foldMap item points)
    half = word16LE . halved

direction :: Vector -> Word32
direction (Vector x y z) =
  part x .|. shiftL (part y) 10 .|. shiftL (part z) 20
  where
    part v = fromIntegral (round (511 * v) :: Int) .&. 0x3ff

halved :: Float -> Word16
halved value
  | magnitude < 0x38800000 = sign
  | otherwise = sign + fromIntegral (shiftR (magnitude - 0x37fff000) 13)
  where
    bits = castFloatToWord32 value
    sign = fromIntegral (shiftR bits 16) .&. 0x8000
    magnitude = bits .&. 0x7fffffff
