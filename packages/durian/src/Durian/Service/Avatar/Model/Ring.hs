module Durian.Service.Avatar.Model.Ring where

import Durian.Service.Avatar.Model.Solid

data Ring = Ring Float Float Float Float Float Float

hull :: [Ring] -> Float -> Float -> Vector
hull rings turn height =
  Vector
    ((if across < 0 then left else right) * across)
    height
    ((front + back) / 2 + (front - back) / 2 * bent (cos t))
  where
    t = turn * pi / 180
    across = bent (sin t)
    bent x = signum x * abs x ** corner
    Ring _ left right back front corner = slice rings
    slice (Ring y a b c d e : rest@(Ring y' a' b' c' d' e' : _))
      | height >= y = Ring y a b c d e
      | height >= y' =
          let mix p q = p + (q - p) * (y - height) / (y - y')
           in Ring height (mix a a') (mix b b') (mix c c') (mix d d') (mix e e')
      | otherwise = slice rest
    slice rings' = last rings'

between :: [(Float, Float)] -> Float -> Float
between ((x, y) : rest@((x', y') : _)) at
  | at <= x = y
  | at <= x' = y + (y' - y) * (at - x) / (x' - x)
  | otherwise = between rest at
between points _ = snd (last points)
