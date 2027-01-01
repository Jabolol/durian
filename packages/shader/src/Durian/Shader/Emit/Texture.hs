module Durian.Shader.Emit.Texture (Place (..), texture) where

import Durian.Shader.Emit.Surface (samplerHandle)
import Durian.Shader.Emit.Texture.Image
import Durian.Shader.Emit.Texture.Request
import Durian.Shader.Emit.Value
import Durian.Shader.Ir.Operands

texture ::
  (Type -> Value -> Emit Operand) ->
  Place ->
  Sampling ->
  [Value] ->
  Emit Operand
texture valueAs' found sampling' values = case query sampling' of
  Sample level -> sampled level
  Fetch -> do
    at <- position Uint >>= moved
    words' (part detail) >>= fetch at
  Gather component -> gathering component
  Lod -> levels
  Size -> sizes
  Samples -> property "num_samples" []
  ImageLoad _ -> do
    at <- position Uint
    numbers [0] >>= fetch at
  ImageStore _ -> storeTexel
  ImageAtomic action _ -> imageAtomic action
  where
    ?request = requested valueAs' found sampling' values

sampled :: (Requested) => Level -> Emit Operand
sampled level = do
  start <- opening
  moves <- displaced (part offsets)
  way <- mode
  least' <- orZero (part limit)
  case level of
    Gradient -> do
      steps <- slopes
      sampling' "_grad" (start <> steps <> least' <> moves <> way)
    _ -> do
      explicit <- (I1,) <$> truth (level == Explicit)
      degree <- orZero (part detail)
      sampling' "" (start <> moves <> [explicit] <> degree <> least' <> way)
  where
    orZero values = reals (if null values then [zero] else values)
    name = if shadow form then "air.sample_compare_" else "air.sample_"
    sampling' ending =
      answered (shadow form) Filtering (name <> family <> ending)

gathering :: (Requested) => Int -> Emit Operand
gathering component
  | shift (ask sampling) == Scattered =
      traverse scattered (pairs moves) >>= gathered (kindOf elementType)
  | otherwise = gather moves
  where
    moves = part offsets
    scattered pair = gather pair >>= (`element` 3)
    pairs = \case
      one : two : more -> [one, two] : pairs more
      _ -> []
    (way, name) =
      if shadow form
        then (Acting, "air.gather_compare_")
        else (Reading, "air.gather_")
    gather items = do
      still <- displaced items
      start <- opening
      picked <- numbers [component | not (shadow form)]
      end <- mode
      answered False way (name <> family) (start <> still <> picked <> end)

levels :: (Requested) => Emit Operand
levels = do
  clamped' <- measured "air.calculate_clamped_lod_"
  free <- measured "air.calculate_unclamped_lod_"
  empty <- real 0
  gathered F32 [clamped', free, empty, empty]
  where
    measured name = do
      smooth <- sampler (ask spot)
      at <- position Float
      end <- mode
      call Filtering (name <> family) F32 $
        [target, (samplerHandle, smooth), at] <> end

fetch :: (Requested) => Argument -> [Argument] -> Emit Operand
fetch at level = do
  plain <- call Inaccessible "air.get_read_sampler" samplerHandle []
  fixed <- depths
  among <- layers
  moves <- if flat == Multisampled then pure [] else motionless
  end <- mode
  answered (shadow form) Reading ("air.read_" <> family) $
    [target, (samplerHandle, plain)]
      <> fixed
      <> [at]
      <> among
      <> moves
      <> (if flat == Texels then [] else level)
      <> end

property :: (Requested) => ByteString -> [Argument] -> Emit Operand
property name level =
  call Reading ("air.get_" <> name <> "_" <> family) I32 (target : level)

sizes :: (Requested) => Emit Operand
sizes = do
  level <- if single then pure [] else words' (part detail)
  one <- whole 1
  width <- property "width" level
  total <- if single then pure one else property "num_mip_levels" []
  (height, depth) <-
    if flat == Line && layered form
      then (,one) <$> count
      else
        (,)
          <$> ( if flat `elem` [Line, Texels]
                  then pure one
                  else property "height" level
              )
          <*> depthOf level one
  gathered I32 [width, height, depth, total]
  where
    single = flat `elem` [Texels, Multisampled]
    count = property "array_size" []
    depthOf level one
      | flat == Volume = property "depth" level
      | layered form = if flat == Cube then count >>= (.* 6) else count
      | otherwise = pure one
