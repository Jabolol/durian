module Durian.Shader.Emit.Memory where

import Durian.Shader.Emit.Value

data Memory = Memory
  { scratch :: !Operand,
    expected :: !Operand
  }

near :: Memory -> Operand -> Emit Operand
near memory = offset I8 (scratch memory)

pointed :: Space -> Kind -> Kind
pointed space = Pointer (if space == Global then 1 else 0)

memoryKind :: Width -> Type -> (Kind, Int)
memoryKind width natural = case width of
  Byte _ -> (I8, 1)
  Short _ -> (I16, 2)
  Single -> (kindOf natural, 3)
  Double -> (Many 2 I32, 3)
  Quad -> (Many 4 I32, 3)

loadFrom :: Memory -> Space -> Width -> Type -> [Operand] -> Emit Operand
loadFrom memory space width natural = \case
  [low, high] -> obtained result low high through
  place : _ -> near memory place >>= through
  [] -> nil result
  where
    (kind, align) = memoryKind width natural
    result = case width of
      Byte _; Short _ -> I32
      _ -> kind
    through from = do
      value <- load kind align (reread (pointed space kind) from)
      case width of
        Byte sign -> lengthened sign value
        Short sign -> lengthened sign value
        _ -> pure value
    lengthened sign =
      if sign == Signed then widenedSigned I32 else widened I32

storeTo :: Memory -> Space -> Width -> [Operand] -> Emit ()
storeTo memory space width values = case (space, values) of
  (Global, low : high : parts) -> guarded low high (into parts)
  (_, place : parts) -> near memory place >>= into parts
  _ -> pure ()
  where
    (kind, align) = memoryKind width Uint
    into parts to = do
      value <- case (width, parts) of
        (Byte _, [part]) -> shortened I8 part
        (Short _, [part]) -> shortened I16 part
        _ -> gathered I32 parts
      store align (reread (pointed space kind) to) value

atomically :: Memory -> Atomic -> Type -> [Operand] -> Emit Operand
atomically memory action natural = \case
  low : high : operands -> obtained kind low high \from -> do
    place <- (Pointer 1 kind,) <$> reread (Pointer 1 kind) from
    case operands of
      [wanted, value] -> swap memory place wanted value
      [value] ->
        exchange (globalCell memory natural place) Unsigned action value
      _ -> nil kind
  _ -> nil kind
  where
    kind = kindOf natural

globalCell :: Memory -> Type -> (Kind, Operand) -> Cell
globalCell memory natural place =
  Cell
    { found = acted "load.i32" [],
      direct = \name value -> acted (spelled name) [(kind, value)],
      swapped = \found wanted -> do
        seen <- swap memory place found wanted
        (,seen) <$> (seen .== found)
    }
  where
    kind = kindOf natural
    acted name values = do
      order <- ordering
      call Acting ("air.atomic.global." <> name) kind $
        place : values <> order
    spelled = \case
      "exchange" -> "xchg.i32"
      name
        | natural == Float -> name <> ".f32"
        | natural == Sint,
          name `elem` ["min", "max", "add"] ->
            name <> ".s.i32"
        | otherwise -> name <> ".u.i32"

swap :: Memory -> (Kind, Operand) -> Operand -> Operand -> Emit Operand
swap memory place wanted value = do
  order <- ordering
  storeWord (expected memory) wanted
  call Acting "air.atomic.global.cmpxchg.weak.i32" I32 $
    [place, (Pointer 0 I32, expected memory), (I32, value)]
      <> take 1 order
      <> order

ordering :: Emit [(Kind, Operand)]
ordering =
  traverse
    sequenceA
    [(I32, whole 0), (I32, whole 2), (I32, whole 0), (I1, truth True)]

atomicLong :: Atomic -> [Operand] -> Emit Operand
atomicLong action = \case
  [low, high, value] -> obtained I64 low high \from -> do
    place <- reread at from
    load I64 4 place <* do
      order <- ordering
      run Acting name ((at, place) : (I64, value) : order)
  _ -> nil I64
  where
    at = Pointer 1 I64
    name
      | action == AtomicMin = "air.atomic.global.min.u.i64"
      | otherwise = "air.atomic.global.max.u.i64"

locate :: Operand -> Operand -> Emit (Operand, Operand)
locate low high = do
  pages <- argument "pages"
  number <- high .<< 16 .| low .>> 16
  page <- loadWord (offset I32 pages (number .& 0xffffff))
  mapped <- page ./= 0xffffffff
  base <- widened I64 page .<< long 12
  (mapped,) <$> base .+ widened I64 (low .& 0xffff)

memoryAt :: Operand -> Emit Operand
memoryAt place = argument "ram" >>= \ram -> offset I8 ram place

guarded :: Operand -> Operand -> (Operand -> Emit ()) -> Emit ()
guarded low high use = do
  (mapped, place) <- locate low high
  whenever mapped (memoryAt place >>= use)

obtained ::
  Kind -> Operand -> Operand -> (Operand -> Emit Operand) -> Emit Operand
obtained kind low high use = do
  (mapped, place) <- locate low high
  detour kind (branch mapped) (nil kind) (memoryAt place >>= use)

within :: Operand -> Emit Operand
within place = loadWord (reread (Pointer 1 I32) (memoryAt place))

data Cell = Cell
  { found :: Emit Operand,
    direct :: ByteString -> Operand -> Emit Operand,
    swapped :: Operand -> Operand -> Emit (Operand, Operand)
  }

exchange :: Cell -> Sign -> Atomic -> Operand -> Emit Operand
exchange Cell {..} sign action limit = case action of
  AtomicIncrement -> repeated \seen -> do
    beyond <- testWhole sign GreaterEqual seen limit
    more <- seen .+ 1
    select beyond 0 more
  AtomicDecrement -> repeated \seen -> do
    outside <- (seen .== 0) .| testWhole sign Greater seen limit
    less <- seen .- 1
    select outside limit less
  AtomicExchange -> direct "exchange" limit
  AtomicMin -> direct "min" limit
  AtomicMax -> direct "max" limit
  AtomicAnd -> direct "and" limit
  AtomicOr -> direct "or" limit
  AtomicXor -> direct "xor" limit
  _ -> direct "add" limit
  where
    repeated next = do
      first <- found
      looping I32 first \seen -> next seen >>= swapped seen
