module Durian.Shader.Stage.Assemble.Support where

import Durian.Shader.Emit
import Durian.Shader.Emit.Value

supported :: Type -> Int -> Emit Operand
supported kind place = do
  support <- argument "support"
  value <-
    element (whole (place `div` 4) >>= rowOf F32 support) (place `rem` 4)
  converted kind (Held value Float)

viewport, fragmentScale, fragmentShift :: Int -> Emit Operand
viewport = supported Float
fragmentScale = supported Float . (+ 4)
fragmentShift = supported Float . (+ 6)

pointSize, hiddenZero :: Emit Operand
pointSize = supported Float 9
hiddenZero = supported Uint 11

instanceNumber :: Emit Operand
instanceNumber = argument "instanceIndex" .- argument "baseInstance"

partOf :: ByteString -> Int -> Emit Operand
partOf name = element (argument name)

table :: Int -> Emit Operand
table size = do
  slots <- cell (Array size I32)
  bytes <- reread (Pointer 0 I8) slots
  nothing <- nil I8
  count <- long (4 * size)
  steady <- truth False
  run
    Acting
    "llvm.memset.p0i8.i64"
    [(Pointer 0 I8, bytes), (I8, nothing), (I64, count), (I1, steady)]
  reread (Pointer 0 I32) slots

indexedWhen ::
  Bool -> [(Int, Emit Operand)] -> Emit (Operand -> Emit Operand)
indexedWhen False _ = pure (indexed plainHooks)
indexedWhen True known = do
  slots <- table 256
  for_ known \(slot, value) -> storeWord (offset I32 slots slot) value
  pure \slot -> loadWord (offset I32 slots (slot .& 255))

outcomeOr :: Outcome -> Type -> Word32 -> Int -> Emit Operand
outcomeOr values kind missing variable =
  maybe (constantAs kind missing) ($ kind) (lookup variable values)

commonSource :: Source -> Emit Held
commonSource = \case
  LaneIndex -> held Uint (argument "lane")
  VerticalDirection -> held Float (supported Float 8)
  AlphaReference -> held Float (supported Float 10)
  _ -> held Uint (whole 0)

plainHooks :: Hooks
plainHooks =
  Hooks
    { sources = commonSource,
      finishing = const quit,
      indexed = const (whole 0),
      pulled = \_ _ _ _ -> real 0
    }
