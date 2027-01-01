module Durian.Shader.Stage.Raster where

import Data.IntSet qualified as IntSet
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Durian.Shader.Stage.Common

type Raster = (Result, Outcome -> Emit Operand)

clipWords :: Environment -> [Int]
clipWords given =
  [176 + index | index <- [0 .. 7], testBit (clipDistances given) index]

rasterWords :: Environment -> IntSet -> [Group] -> [Int]
rasterWords given written groups =
  IntSet.toAscList . IntSet.intersection written . IntSet.fromList $
    [28 .. 31]
      <> [27 | points given]
      <> [25, 26]
      <> clipWords given
      <> concatMap groupWords groups

rasterFields :: Environment -> Bool -> IntSet -> [Group] -> [Raster]
rasterFields given half written groups =
  field
    (Many 4 F32)
    "float4"
    "position"
    (positionValue given)
    ["position", "invariant"]
    : [field F32 "float" "pointSize" size ["point_size"] | points given]
      <> [word' "layer" 25 "render_target_array_index" | has 25]
      <> [word' "viewport" 26 "viewport_array_index" | has 26]
      <> [clip | not (null clips)]
      <> map (varying half) groups
  where
    has = (`IntSet.member` written)
    size = if has 27 then slotValue Float 27 else const pointSize
    word' name slot note = field I32 "uint" name (slotValue Uint slot) [note]
    clips = clipWords given
    clip =
      ( Result kind . Notes $
          [ Text "air.clip_distance",
            Text "air.clip_distance_array_size",
            Number (length clips)
          ]
            <> named "float" "clip",
        \values ->
          traverse (\slot -> slotValue Float slot values) clips
            >>= built kind
      )
      where
        kind = Array (length clips) F32

field ::
  Kind ->
  ByteString ->
  ByteString ->
  (Outcome -> Emit Operand) ->
  [ByteString] ->
  Raster
field kind form name value notes =
  ( Result kind . Notes $
      map (Text . ("air." <>)) notes <> named form name,
    value
  )

varying :: Bool -> Group -> Raster
varying half group =
  ( Result (groupKind group) . Notes $
      [Text "air.vertex_output", groupUser group]
        <> named (groupForm group) (groupName group),
    \values -> do
      weigh <-
        if half && kind group == Linear
          then flip (.*) <$> slotValue Float 31 values
          else pure pure
      traverse
        (\slot -> slotValue kind' slot values >>= weigh)
        (groupWords group)
        >>= gathered (kindOf kind')
  )
  where
    kind' = groupType group

positionValue :: Environment -> Outcome -> Emit Operand
positionValue given values = do
  x <- slotValue Float 28 values
  y <- slotValue Float 29 values
  z <- slotValue Float 30 values
  w <- slotValue Float 31 values
  across <- x .* viewport 0
  down <- y .* viewport 1
  near <-
    if depthRange given == MinusOneToOne then (z .+ w) .* real 0.5 else pure z
  far <- w .* viewport 2
  pinned <- testReal Equal z w
  depth <- select pinned far near
  gathered F32 [across, down, depth, w]

slotValue :: Type -> Int -> Outcome -> Emit Operand
slotValue kind slot values =
  outcomeOr values kind missing (outputVariable slot)
  where
    missing = if slot `rem` 4 == 3 && slot >= 28 then 0x3f800000 else 0

leaveRaster :: [Raster] -> Outcome -> Emit ()
leaveRaster fields values =
  traverse (`snd` values) fields
    >>= built (outputsKind (map fst fields))
    >>= leaveWith

data Style = Fixed !Placement | Pulled
  deriving stock (Eq, Ord, Show)

data Group = Group
  { location :: !Int,
    kind :: !Interpolation,
    style :: !Style,
    members :: ![Int]
  }
  deriving stock (Eq, Show)

groupsOf :: Header -> Graph -> [Group]
groupsOf header graph =
  [ Group {members = Set.toList letters, ..}
  | ((location, kind, style), letters) <-
      Map.toList (Map.fromListWith Set.union used)
  ]
  where
    used = concatMap (uses . op) (toList (nodes graph))
    uses = \case
      Input (Varying slot way place) ->
        [entry slot way (Fixed (if way == Flat then Center else place))]
      InputOffset slot way -> [entry slot way Pulled]
      InputAt _ ->
        [ entry
            (32 + place * 4 + part)
            (interpolationOf header place part)
            (Fixed Center)
        | place <- [0 .. 31],
          part <- [0 .. 3],
          usesInput header place part
        ]
      _ -> []
    entry slot way how = ((slot `div` 4, way, how), Set.singleton (slot `rem` 4))

universal :: [Group]
universal = map (group Perspective) [8 .. 19] <> map (group Linear) [8 .. 15]
  where
    group way place = Group place way (Fixed Center) [0 .. 3]

isUniversal :: Group -> Bool
isUniversal group = group {members = [0 .. 3]} `elem` universal

groupWords :: Group -> [Int]
groupWords group = map (location group * 4 +) (members group)

groupName :: Group -> ByteString
groupName group = numbered "a" (location group) <> way <> how
  where
    way = case kind group of
      Perspective -> "p"
      Linear -> "l"
      Flat -> "f"
    how = case style group of
      Fixed Center -> ""
      Fixed Centroid -> "c"
      Pulled -> "i"

groupType :: Group -> Type
groupType = interpolated . kind

groupKind :: Group -> Kind
groupKind group = several (length (members group)) (kindOf (groupType group))

groupForm :: Group -> ByteString
groupForm group =
  componentName
    (if kind group == Flat then UintComponent else FloatComponent)
    (length (members group))

groupUser :: Group -> Note
groupUser group = Text ("user(" <> groupName group <> ")")
