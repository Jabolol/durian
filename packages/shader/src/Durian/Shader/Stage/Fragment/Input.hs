module Durian.Shader.Stage.Fragment.Input where

import Data.List (elemIndex, find)
import Durian.Shader.Stage.Common
import Durian.Shader.Stage.Raster

data Reception = Reception
  { half :: !Bool,
    groups :: ![Group]
  }

fragmentInputs :: Reception -> Uses -> [Parameter]
fragmentInputs received uses =
  Parameter
    "position"
    (Many 4 F32)
    Granted
    ( [Text "air.position", Text "air.center", Text "air.no_perspective"]
        <> formed "float4"
    )
    : map (groupParameter received) (groups received)
      <> [parameter | (origins, parameter) <- builtins, uses (fromAny origins)]
  where
    fromAny origins = \case
      Input origin -> origin `elem` origins
      _ -> False

builtins :: [([Source], Parameter)]
builtins =
  [ ([FrontFacing], builtin "air.front_facing" I1 "bool" "front"),
    ( [PointCoordinate 0, PointCoordinate 1],
      builtin "air.point_coord" (Many 2 F32) "float2" "pointPlace"
    )
  ]
    <> [([origin], wordInput note name) | (origin, (note, name)) <- words']

words' :: [(Source, (ByteString, ByteString))]
words' =
  [ (LayerIndex, ("air.render_target_array_index", "layer")),
    (ViewportIndex, ("air.viewport_array_index", "viewport")),
    (PrimitiveIndex, ("air.primitive_id", "primitive")),
    (SampleIndex, ("air.sample_id", "sampleIndex")),
    (CoverageMask, ("air.sample_mask_in", "coverage"))
  ]

groupParameter :: Reception -> Group -> Parameter
groupParameter received group =
  Parameter (groupName group) form Granted $
    [Text "air.fragment_input", groupUser group]
      <> placing
      <> formed (groupForm group)
  where
    form = if style group == Pulled then interpolant else groupKind group
    straight = not (half received) && kind group == Linear
    placing
      | kind group == Flat = [Text "air.flat"]
      | otherwise =
          [ Text case style group of
              Pulled -> "air.interpolation_function"
              Fixed Center -> "air.center"
              Fixed Centroid -> "air.centroid",
            Text (if straight then "air.no_perspective" else "air.perspective")
          ]

interpolant :: Kind
interpolant = Pointer 1 (Handle "struct._interpolant_t")

fragmentHooks :: Reception -> (Outcome -> Emit ()) -> Uses -> Emit Hooks
fragmentHooks received finish uses = do
  reached <-
    indexedWhen
      (uses indexed)
      [ (slot, carried received group part >>= unsigned . (`Held` groupType group))
      | group <- groups received,
        style group == Fixed Center,
        (slot, part) <- zip (groupWords group) (members group)
      ]
  pure
    plainHooks
      { sources = fragmentSource received,
        pulled = pulledFrom received,
        indexed = reached,
        finishing = finish
      }
  where
    indexed = \case
      InputAt _ -> True
      _ -> False

groupAt :: Reception -> Int -> Interpolation -> Style -> Maybe Group
groupAt received slot way how = find matches (groups received)
  where
    matches group =
      location group == slot `div` 4 && kind group == way && style group == how

partIn :: Group -> Int -> Operand -> Emit Operand
partIn group part value
  | length (members group) == 1 = pure value
  | otherwise = element value (fromMaybe 0 (elemIndex part (members group)))

carried :: Reception -> Group -> Int -> Emit Operand
carried received group part = do
  value <- argument (groupName group) >>= partIn group part
  if half received && kind group == Linear
    then value .* partOf "position" 3
    else pure value

fragmentSource :: Reception -> Source -> Emit Held
fragmentSource received = \case
  Varying slot way placement ->
    case groupAt
      received
      slot
      way
      (Fixed (if way == Flat then Center else placement)) of
      Just group -> held (groupType group) (carried received group (slot `rem` 4))
      Nothing -> held Uint (whole 0)
  FragmentPosition axis -> held Float (fragmentPlace axis)
  FrontFacing -> held Bool (argument "front")
  PointCoordinate axis -> held Float (partOf "pointPlace" axis)
  HelperThread -> held Bool (call Crossing "air.simd_is_helper_thread" I1 [])
  input
    | Just (_, name) <- lookup input words' -> held Uint (argument name)
    | otherwise -> commonSource input

fragmentPlace :: Int -> Emit Operand
fragmentPlace axis
  | axis >= 2 = partOf "position" axis
  | otherwise = do
      place <- partOf "position" axis
      scale <- fragmentScale axis
      start <- fragmentShift axis
      place .* scale .+ start

pulledFrom ::
  Reception -> Int -> Interpolation -> Operand -> Operand -> Emit Operand
pulledFrom received slot way x y = case groupAt received slot way Pulled of
  Nothing -> real 0
  Just group -> do
    places <- traverse sixteenths [x, y] >>= gathered F32
    input <- argument (groupName group)
    call
      Reading
      ("air.interpolate_offset_" <> straight group <> "." <> form group)
      (groupKind group)
      [(interpolant, input), (Many 2 F32, places)]
      >>= partIn group (slot `rem` 4)
  where
    form group =
      sized "v" "" (length (members group))
        <> (if kind group == Flat then "i32" else "f32")
    straight group =
      if kind group == Linear then "no_perspective" else "perspective"
    sixteenths amount = do
      steps <- call Pure "air.convert.f.f32.s.i32" F32 [(I32, amount)]
      shifted <- steps .* real (1 / 4096)
      shifted .+ real 0.5
