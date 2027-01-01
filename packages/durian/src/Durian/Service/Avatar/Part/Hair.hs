module Durian.Service.Avatar.Part.Hair (hairs) where

import Data.List (nub, sort)
import Durian.Service.Avatar.Model.Ring
import Durian.Service.Avatar.Model.Solid
import Durian.Service.Avatar.Part.Hair.Bobbed
import Durian.Service.Avatar.Part.Hair.Cropped
import Durian.Service.Avatar.Part.Hair.Flowing
import Durian.Service.Avatar.Part.Hair.Fringed
import Durian.Service.Avatar.Part.Hair.Style
import Durian.Service.Avatar.Part.Hair.Swept
import Durian.Service.Avatar.Part.Hair.Waved
import Durian.Service.Avatar.Part.Head (neck)

hairs :: [Solid]
hairs = map (shell . style) [0 .. 131 :: Int]
  where
    style = \case
      12 -> bobbed
      14 -> flowing
      24 -> waved
      55 -> swept
      68 -> cropped
      _ -> fringed

shell :: Style -> Solid
shell (Style rings hem) =
  move (Vector 0 (-neck) 0) $
    sheet columns (steps 10 0 0.6 <> [0.62, 0.8, 1]) \u v ->
      let turn = 360 * u - 180
          end = between hem turn
          down = if v < 0.6 then v / 0.6 else (1 - v) / 0.4
          spot = hull rings turn (top + (end - top) * down ** 1.5)
          Vector x _ z = spot
          inset = max 0 (min 1 ((v - 0.6) / 0.02))
       in spot - scaled (1.2 * inset) (unit (Vector x 0 (z + 4)))
  where
    top = maximum [height | Ring height _ _ _ _ _ <- rings]
    columns =
      [ (turn + 180) / 360
      | turn <- sort (nub (map fst hem <> steps 16 (-180) 180))
      ]
