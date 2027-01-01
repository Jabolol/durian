module Durian.Shader.Ir.Signature
  ( Signature (..),
    signature,
    resultType,
    interpolated,
  )
where

import Durian.Shader.Ir.Op
import Durian.Shader.Ir.Operands (integer, operandTypes, resultOf)
import Durian.Shader.Ir.Type

data Signature = Signature ![Type] !Type

resultType :: Op -> Type
resultType operation = result
  where
    Signature _ result = signature operation

signature :: Op -> Signature
signature = \case
  Alias; Extract _; QuadExchange _ -> [Any] `to` Any
  Phi _ -> repeat Any `to` Any
  Select -> [Bool, Any, Any] `to` Any
  Shuffle -> [Any, Uint] `to` Any
  Negate; Absolute; Saturate; Round _; Curve _ -> all' 1 Float
  Add; Multiply; MultiplyZero; Minimum; Maximum; SwizzledAdd _ -> all' 2 Float
  Fused; FusedZero -> all' 3 Float
  Compare _ -> [Float, Float] `to` Bool
  IntNegate; Not; ReverseBits; CountBits -> all' 1 Uint
  IntAdd; IntSubtract; IntMultiply; And; Or; Xor; ShiftLeft; Merge -> all' 2 Uint
  InsertBits -> all' 4 Uint
  IntAbsolute -> [Sint] `to` Uint
  IntMultiplyHigh sign -> all' 2 (integer sign)
  IntMinimum sign -> all' 2 (integer sign)
  IntMaximum sign -> all' 2 (integer sign)
  ShiftRight sign -> [integer sign, Uint] `to` integer sign
  IntCompare sign _ -> [integer sign, integer sign] `to` Bool
  ExtractBits sign -> [integer sign, Uint, Uint] `to` integer sign
  LeadingBit sign -> [integer sign] `to` Uint
  BoolNot; VoteAll; VoteAny; VoteEqual -> all' 1 Bool
  BoolAnd; BoolOr; BoolXor -> all' 2 Bool
  Ballot -> [Bool] `to` Uint
  LaneMask _ -> [] `to` Uint
  IntToFloat sign -> [integer sign] `to` Float
  FloatToInt sign -> [Float] `to` integer sign
  HalfToFloat _ -> [Uint] `to` Float
  PackHalves -> [Float, Float] `to` Uint
  MakeLong -> [Uint, Uint] `to` Long
  LongLow; LongHigh -> [Long] `to` Uint
  LongAdd -> all' 2 Long
  LongNegate -> all' 1 Long
  LongMultiply one two -> [integer one, integer two] `to` Long
  LongShiftLeft; LongShiftRight _ -> [Long, Uint] `to` Long
  LongToFloat _ -> [Long] `to` Float
  FloatToLong _; FloatToDouble -> [Float] `to` Long
  DoubleToFloat -> [Uint, Uint] `to` Float
  Constant _ _ -> [] `to` Any
  AttributeAt; OutputAt -> [Uint] `to` Any
  ConstantAt _ -> [Uint, Uint] `to` Any
  ConstantAny -> [Uint, Uint, Uint] `to` Any
  Input source -> [] `to` sourceType source
  InputAt kind -> [Uint] `to` interpolated kind
  InputOffset _ kind -> [Sint, Sint] `to` interpolated kind
  Bound _ -> [] `to` Uint
  Texture sampling ->
    (Uint : concat (operandTypes sampling)) `to` resultOf sampling
  Load space width -> place space `to` loaded width
  Store space width -> (place space <> replicate (wordCount width) Uint) `to` Void
  Atomically AtomicCompare kind -> [Uint, Uint, kind, kind] `to` kind
  Atomically _ kind -> [Uint, Uint, kind] `to` kind
  AtomicLong _ -> [Uint, Uint, Long] `to` Long
  StoreOutputAt -> [Uint, Uint] `to` Void
  Discard -> [Bool] `to` Void
  Fence -> [] `to` Void
  Finish _ -> repeat Any `to` Void
  where
    to = Signature
    all' count kind = Signature (replicate count kind) kind
    place space = if space == Global then [Uint, Uint] else [Uint]

interpolated :: Interpolation -> Type
interpolated way = if way == Flat then Uint else Float

loaded :: Width -> Type
loaded = \case
  Double; Quad -> Vector UintComponent
  Single -> Any
  _ -> Uint

sourceType :: Source -> Type
sourceType = \case
  Varying _ way _ -> interpolated way
  VertexAttribute _ _ -> Any
  FrontFacing; HelperThread -> Bool
  FragmentPosition _; PointCoordinate _ -> Float
  VerticalDirection; AlphaReference -> Float
  _ -> Uint
