module Durian.Shader.Script.Picture (places, pictured) where

import Data.List (mapAccumL)
import Durian.Shader.Ir
import Durian.Shader.Ir.Operands
import Durian.Shader.Script.Operand (Operand (..))

data Pool
  = Planar
  | PlanarLayered
  | PlanarShadow
  | PlanarLayeredShadow
  | Solid
  | Cubic
  | CubicLayered
  | Multiple
  deriving (Eq, Enum)

poolOf :: Shape -> Maybe Pool
poolOf Shape {..} = case dimension of
  (Line; Plane) -> Just planar
  Cube | not shadow -> Just (if layered then CubicLayered else Cubic)
  Volume | plain -> Just Solid
  Multisampled | plain -> Just Multiple
  _ -> Nothing
  where
    plain = not (layered || shadow)
    planar
      | layered, shadow = PlanarLayeredShadow
      | layered = PlanarLayered
      | shadow = PlanarShadow
      | otherwise = Planar

sizes, starts :: [Int]
sizes = [24, 8, 6, 4, 4, 6, 6, 4]
starts = scanl (+) 0 sizes

places :: [Shape] -> Maybe [Int]
places shapes = traverse poolOf shapes >>= sequenceA . snd . mapAccumL next []
  where
    next seen pool
      | taken < sizes !! index = (pool : seen, Just (starts !! index + taken))
      | otherwise = (seen, Nothing)
      where
        index = fromEnum pool
        taken = length (filter (== pool) seen)

queryNumber :: Sampling -> Maybe Int
queryNumber Sampling {..} = case query of
  _ | texel /= FloatComponent || clamped -> Nothing
  Sample Automatic -> Just 0
  Sample Explicit -> Just 1
  Sample Biased -> Just 2
  Gather component | not (shadow shape) -> Just (3 + component)
  Lod -> Just 7
  Size | dimension shape /= Line -> Just 8
  Fetch | shift == Centered -> Just 9
  _ -> Nothing

pictured ::
  (Value -> Operand) ->
  (Int, Int) ->
  Sampling ->
  [Value] ->
  Maybe (Int, [Operand])
pictured operand (place, index) sampling values = do
  pool <- poolOf (shape sampling)
  query' <- queryNumber sampling
  moved <- case shift sampling of
    Centered -> Just False
    Moved -> Just (dimension (shape sampling) /= Cube)
    Scattered -> Nothing
  let Operands {place = at, ..} = parts
      half = case query sampling of
        Fetch -> Literal 0
        _ -> Literal 0x3f000000
      padded count rest items = take count (map operand items <> repeat rest)
      across = padded (if length at == 1 then 2 else 3) half at
  pure
    ( fromEnum pool + 8 * query' + (if moved then 128 else 0),
      Plain (fromIntegral (place + 256 * index))
        : take 3 (across <> repeat (Literal 0))
          <> padded 1 (Literal 0) layer
          <> padded 1 (Literal 0) reference
          <> padded 1 (Literal 0) detail
          <> (if moved then padded 3 (Literal 0) offsets else [])
    )
  where
    parts = snd (mapAccumL next values (operandTypes sampling))
    next rest types = (drop (length types) rest, take (length types) rest)
