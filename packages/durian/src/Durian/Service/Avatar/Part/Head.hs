module Durian.Service.Avatar.Part.Head
  ( neck,
    facePlaces,
    faces,
    masks,
    noses,
    noseLines,
  )
where

import Durian.Service.Avatar.Model.Resource (Place (..))
import Durian.Service.Avatar.Model.Ring
import Durian.Service.Avatar.Model.Solid

neck :: Float
neck = 34

skull :: [Ring]
skull =
  [ Ring 64.5 0 0 0 0 0.86,
    Ring 62 14 14 (-18) 16 0.86,
    Ring 58 18 18 (-22) 20 0.86,
    Ring 54 21 21 (-25) 22.3 0.86,
    Ring 50 23 23 (-27) 23.1 0.86,
    Ring 46 24.6 24.6 (-28.5) 23.7 0.86,
    Ring 42 25.4 25.4 (-29.5) 24 0.86,
    Ring 38 25.7 25.7 (-30) 24.3 0.86,
    Ring 34 25.6 25.6 (-30) 24.4 0.86,
    Ring 32 25.3 25.3 (-30) 24.4 0.86,
    Ring 30 24.9 24.9 (-29.8) 24.3 0.86,
    Ring 26 24 24 (-29) 24.1 0.86,
    Ring 22 22.6 22.6 (-24) 23.6 0.86,
    Ring 18 20.9 20.9 (-21.5) 22.9 0.86,
    Ring 16 19.9 19.9 (-20.4) 22.4 0.86,
    Ring 14 18.8 18.8 (-19.8) 22 0.86,
    Ring 12 17.4 17.4 (-19.4) 21.4 0.86,
    Ring 10 15.7 15.7 (-19.1) 20.5 0.86,
    Ring 8 13.9 13.9 (-14.7) 19.5 0.86,
    Ring 6 11.8 11.8 (-10.9) 18.7 0.86,
    Ring 4 9.7 9.7 (-5.7) 17.4 0.86,
    Ring 2 6.6 6.6 1.5 15.9 0.86,
    Ring 0.6 2.5 2.5 8 13.5 0.86,
    Ring 0.4 0 0 10.5 10.5 0.86
  ]

surface :: Float -> Float -> Vector
surface u v = hull skull (360 * u) (between heights v)
  where
    heights = zip (steps (length skull - 1) 0 1) [y | Ring y _ _ _ _ _ <- skull]

faces :: [Solid]
faces =
  replicate 12 . wrap plan $
    sheet (steps 36 (-0.5) 0.5) (steps (length skull - 1) 0 1) surface
  where
    plan (Vector x y z) =
      (max 0.01 (min 0.99 (0.5 + atan2 x z / pi)), (76 - y) / 82)

masks :: [Solid]
masks =
  replicate 12 . wrap plan $
    sheet (steps 24 (-0.25) 0.25) (steps 44 0.05 0.98) \u v ->
      let Vector x y z = surface u v in Vector x y (z + 0.35)
  where
    plan (Vector x y z) = (0.5 + x * near, 0.45 - (y - 34.5) * near)
      where
        near = 4.106 / (407.7 - z)

facePlaces :: [Place]
facePlaces =
  replicate 12 $
    Place {hair = [0, neck, 0], nose = [0, neck - 9.3, 24], beard = [0, 0, 0]}

noses :: [Solid]
noses =
  replicate 18 $
    sheet (steps 16 (-0.5) 0.5) (steps 24 0 1) \u v ->
      scaled (1 / 1.1) $
        hull bridge (360 * u) (29.4 - 10.4 * v) - Vector 0 23.2 24
  where
    bridge =
      [ Ring 29.4 0 0 21 21 1,
        Ring 28.1 0.7 0.7 21 24.8 1,
        Ring 25.6 1.2 1.2 21 26.4 1,
        Ring 23.7 1.9 1.9 21 27.9 1,
        Ring 22.4 2.7 2.7 21 28.9 1,
        Ring 21.2 2.9 2.9 21 28.9 1,
        Ring 20.6 2.8 2.8 21 28.3 1,
        Ring 19.9 2.1 2.1 21 27.3 1,
        Ring 19 0 0 21 24 1
      ]

noseLines :: [Solid]
noseLines = replicate 18 $
  sheet [0, 0.5, 1] [0, 0.5, 1] \u v ->
    Vector (12 * u - 6) (6 - 12 * v) 1.6
