module Durian.Service.Avatar.Part.Feature
  ( eyes,
    eyebrows,
    mouths,
    noseMarks,
  )
where

import Durian.Service.Avatar.Model.Paint
import Durian.Service.Avatar.Model.Resource

colour :: Ink
colour = Ink 0 0 1 1

eyes :: [Texture]
eyes = [if kind == 4 then lashed else plain | kind <- [0 .. 61 :: Int]]
  where
    plain = eye 0 0.385 0.4 [lid (-0.3) 0.86 0.78 0]
    lashed = eye (-0.1) 0.5 0.52 [lid (-0.25) 0.76 0.87 (-0.14), lash]
    lash = stroke 0.05 [(-0.5, 0.06), (-1, 0.3)]
    eye y a b marks =
      canvas Colour 64 64 1.14 1 $
        [ (at 0.2 y (oval a b), colour),
          (at 0.2 y (oval (0.5 * a) (0.52 * b)), black)
        ]
          <> map (,black) marks
    lid y a b end =
      both
        (at 0.2 y (without (rim 0.09) (rim (-0.09))))
        \_ y' -> end - y'
      where
        rim by = oval (a + by) (b + by)

eyebrows :: [Texture]
eyebrows = [if kind == 0 then arched else heavy | kind <- [0 .. 23 :: Int]]
  where
    heavy =
      brow
        [ polygon
            [(-0.99, 0.47), (0.99, -0.14), (0.99, 0.18), (-0.63, 1.01), (-0.99, 0.57)]
        ]
    arched =
      brow
        [brush 0.055 0.09 (take 5 bow), brush 0.09 0.055 (drop 4 bow)]
    bow =
      [ (-1.01, 0.46),
        (-0.79, 0.62),
        (-0.59, 0.7),
        (-0.39, 0.72),
        ( -0.19,
          0.72
        ),
        (0.01, 0.68),
        (0.21, 0.61),
        (0.41, 0.51),
        (0.61, 0.4),
        (0.81, 0.26),
        (0.95, 0.14)
      ]
    brow = canvas Red 64 64 1.08 1 . map (,black)

mouths :: [Texture]
mouths =
  replicate
    37
    (canvas Colour 64 64 1.32 1 [(at 0 (-0.044) (box 0.873 0.087 0), black)])

noseMarks :: [Texture]
noseMarks =
  replicate 18 (canvas Red 64 64 6 6 [(both (stroke 0.55 path) ends, black)])
  where
    ends x y = max (x - 0.34) (y - 4.64)
    path =
      [ (-1.07, 5.27),
        (-1.07, 4.02),
        (-1.25, 3.3),
        (-1.61, 1.88),
        ( -1.96,
          1.25
        ),
        (-2.27, 0.62),
        (-2.73, 0),
        (-2.98, -0.54),
        (-3.18, -0.98),
        (-3.25, -1.7),
        (-3.18, -2.41),
        (-2.95, -3),
        (-2.5, -3.54),
        ( -1.79,
          -3.89
        ),
        (-0.89, -4.07),
        (1.07, -4.09)
      ]
