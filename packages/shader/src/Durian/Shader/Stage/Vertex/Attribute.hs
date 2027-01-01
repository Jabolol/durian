module Durian.Shader.Stage.Vertex.Attribute where

import Data.Bits (setBit)
import Data.IntSet qualified as IntSet
import Durian.Shader.Emit.Memory (within)
import Durian.Shader.Stage.Common

attributesOf :: Header -> Graph -> [Int]
attributesOf header graph =
  IntSet.toAscList (foldMap (IntSet.fromList . reads' . op) (nodes graph))
  where
    reads' = \case
      Input (VertexAttribute index _) -> [index]
      AttributeAt -> filter (\index -> any (usesInput header index) [0 .. 3]) [0 .. 31]
      _ -> []

attributeKind :: Environment -> Int -> AttributeKind
attributeKind given index =
  fromMaybe FloatAttribute (listToMaybe (drop index (attributes given)))

stored :: Environment -> Int -> Component
stored given index = case attributeKind given index of
  FloatAttribute -> FloatComponent
  SintAttribute; SscaledAttribute -> SintComponent
  UintAttribute; UscaledAttribute -> UintComponent

attributeName :: Int -> ByteString
attributeName = numbered "a"

attributeParameter :: Environment -> Int -> Parameter
attributeParameter given index =
  Parameter
    (attributeName index)
    (Many 4 (kindOf (componentType component)))
    Granted
    ( Text "air.vertex_input"
        : located index
          <> formed (componentName component 4)
    )
  where
    component = stored given index

attributeForm :: Environment -> Int -> (ByteString, Int, Word8)
attributeForm given index = (attributeName index, index, form)
  where
    form = case stored given index of
      FloatComponent -> 0x06
      SintComponent -> 0x20
      UintComponent -> 0x24

attributeSource :: Environment -> Source -> Emit Held
attributeSource given = \case
  VertexAttribute index component -> do
    value <- partOf (attributeName index) component
    case attributeKind given index of
      SscaledAttribute -> scaled "air.convert.f.f32.s.i32" value
      UscaledAttribute -> scaled "air.convert.f.f32.u.i32" value
      _ -> pure (Held value (componentType (stored given index)))
  VertexIndex -> held Uint (argument "vertexIndex")
  InstanceIndex -> held Uint instanceNumber
  input -> commonSource input
  where
    scaled name value = held Float (call Pure name F32 [(I32, value)])

attributeHooks ::
  Emit (Source -> Emit Held) ->
  [Int] ->
  (Outcome -> Emit ()) ->
  Uses ->
  Emit Hooks
attributeHooks source used finish uses = do
  from <- source
  reached <-
    indexedWhen
      (uses (== AttributeAt))
      [ ( 32 + index * 4 + component,
          from (VertexAttribute index component) >>= unsigned
        )
      | index <- used,
        component <- [0 .. 3]
      ]
  pure plainHooks {sources = from, finishing = finish, indexed = reached}

fetchAttributes :: [Int] -> Emit (Int -> Int -> Emit Held)
fetchAttributes [] = pure \_ _ -> held Uint (whole 0)
fetchAttributes used = do
  slots <- cell (Array (4 * size) I32) >>= reread (Pointer 0 I32)
  first <- whole (minimum used)
  limit <- whole size .| hiddenZero
  _ <- looping I32 first \index -> do
    wanted <- (whole (foldl' setBit 0 used) .>> index) .& 1
    fetching <- wanted ./= 0
    whenever fetching (fetchAttribute slots index)
    next <- index .+ 1
    done <- testWhole Unsigned GreaterEqual next limit
    pure (done, next)
  pure \index component ->
    held Uint (loadWord (offset I32 slots (4 * index + component)))
  where
    size = maximum used + 1

data Format = Format
  { shifts :: Operand,
    widths :: Operand,
    form :: Operand,
    moves :: Operand
  }

formatOf :: Operand -> Emit Format
formatOf index =
  Format
    <$> formatWord index 4
    <*> formatWord index 5
    <*> formatWord index 6
    <*> formatWord index 7

fetchAttribute :: Operand -> Operand -> Emit ()
fetchAttribute slots index = do
  format <- formatOf index
  place <- placeOf index
  target <- index .<< 2
  let keep component value = do
        missing <- if component == 3 then lastOf (form format) else whole 0
        absent <- byteAt component (widths format) .== 0
        select absent missing value
          >>= storeWord (offset I32 slots (target .+ component))
  integers <- traverse (integerAt format place) [0 .. 3]
  for_ (zip [0 ..] integers) \(component, integer) ->
    plainOf format component integer >>= keep component
  reals <- form format `among` [3, 4, 5]
  whenever reals $
    for_ (zip [0 ..] integers) \(component, integer) ->
      ratio index component integer
        >>= limited (form format)
        >>= reread I32
        >>= keep component

byteAt :: Int -> Operand -> Emit Operand
byteAt component packed = (packed .>> (8 * component)) .& 255

integerAt :: Format -> Operand -> Int -> Emit Operand
integerAt Format {..} place component = do
  width <- byteAt component widths
  raw <- byteAt component shifts >>= bitsAt place
  unused <- (32 .- width) .& 31
  top <- raw .<< unused
  negative <- form `among` [1, 4, 5]
  select negative (top .>>> unused) (top .>> unused)

plainOf :: Format -> Int -> Operand -> Emit Operand
plainOf Format {..} component integer = do
  halves <- form .== 2
  select halves (halved (integer .<< byteAt component moves)) integer

among :: Operand -> [Int] -> Emit Operand
among form forms = do
  kept <- whole (sum (map (2 ^) forms)) .>> form
  testWhole Unsigned Less 0 (kept .& 1)

halved :: Emit Operand -> Emit Operand
halved = reread I32 . widenedReal F32 . reread F16 . shortened I16

ratio :: Operand -> Int -> Operand -> Emit Operand
ratio index component value = do
  size <- reread F32 (formatRow index 2 >>= (`element` component))
  call Pure "air.convert.f.f32.s.i32" F32 [(I32, value)] ./ size

limited :: Operand -> Operand -> Emit Operand
limited form value = do
  lowest <- real (-1)
  low <- testReal Less value lowest
  bounded <- select low lowest value
  select (form .== 4) bounded value

lastOf :: Operand -> Emit Operand
lastOf form = select (testWhole Unsigned Less form 2) 1 0x3f800000

formatWord :: Operand -> Int -> Emit Operand
formatWord index place =
  formatRow index (place `div` 4) >>= (`element` (place `rem` 4))

formatRow :: Operand -> Int -> Emit Operand
formatRow index row = do
  vertices <- argument "vertices"
  index .* 3 .+ row >>= rowOf I32 vertices

placeOf :: Operand -> Emit Operand
placeOf index = do
  vertices <- argument "vertices"
  recalled [index, vertices] do
    base <- paired (formatWord index 0) (formatWord index 1)
    stride <- widened I64 (formatWord index 2)
    divisor <- formatWord index 3
    stepped <- divisor ./= 0
    row <-
      widened I64 $
        detour
          I32
          (branch stepped)
          (argument "vertexIndex")
          (argument "baseInstance" .+ instanceNumber ./ divisor)
    base .+ stride .* row

bitsAt :: Operand -> Operand -> Emit Operand
bitsAt place shift = do
  inner <- place .& long 3
  start <- place .- inner
  skipped <- shortened I32 inner
  moved <- shift .+ skipped .<< 3
  ahead <- widened I64 (moved .>> 5 .<< 2)
  value <- start .+ ahead >>= within
  value .>> (moved .& 31)
