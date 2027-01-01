module Durian.Shader.Emit.Operation where

import Durian.Shader.Emit.Operation.Double
import Durian.Shader.Emit.Operation.Lane
import Durian.Shader.Emit.Value

operate,
  operateWhole,
  operateBits,
  operateMixed,
  operateLong ::
    Op -> Type -> [Operand] -> Emit Operand
operate operation natural values = case (operation, values) of
  (Add, [a, b]) -> a .+ b
  (Multiply, [a, b]) -> a .* b
  (MultiplyZero, [a, b]) -> do
    result <- a .* b
    none <- real 0
    zeroed a b none result
  (Fused, _) -> floats "air.fma.f32"
  (FusedZero, [a, b, c]) -> floats "air.fma.f32" >>= zeroed a b c
  (Minimum, _) -> floats "air.fast_fmin.f32"
  (Maximum, _) -> floats "air.fast_fmax.f32"
  (Negate, [a]) -> negated a
  (Absolute, _) -> floats "air.fast_fabs.f32"
  (Saturate, _) -> floats "air.fast_saturate.f32"
  (Round mode, _) -> floats (roundingName mode)
  (Curve Reciprocal, [a]) -> real 1 ./ a
  (Curve kind, _) -> floats (curveName kind)
  _ -> operateWhole operation natural values
  where
    floats name = math name F32 (map (F32,) values)
operateWhole operation natural values = case (operation, values) of
  (IntAdd, [a, b]) -> a .+ b
  (IntSubtract, [a, b]) -> a .- b
  (IntNegate, [a]) -> 0 .- a
  (IntAbsolute, _) -> wholes values "air.abs.s.i32"
  (IntMultiply, [a, b]) -> a .* b
  (IntMultiplyHigh sign, _) -> wholes values ("air.mul_hi" <> signed sign)
  (And, [a, b]) -> a .& b
  (Or, [a, b]) -> a .| b
  (Xor, [a, b]) -> a .^ b
  (BoolAnd, [a, b]) -> a .& b
  (BoolOr, [a, b]) -> a .| b
  (BoolXor, [a, b]) -> a .^ b
  (Not, [a]) -> a .^ (-1)
  (BoolNot, [a]) -> a .^ truth True
  (ShiftLeft, [a, b]) -> a .<< (b .& 31)
  (ShiftRight sign, [a, b]) -> b .& 31 >>= rightward sign a
  (IntMinimum sign, _) -> wholes values ("air.min" <> signed sign)
  (IntMaximum sign, _) -> wholes values ("air.max" <> signed sign)
  (IntCompare _ (Never; Unordered), _) -> truth False
  (IntCompare _ (Always; Ordered), _) -> truth True
  (IntCompare sign relation, [a, b]) -> testWhole sign relation a b
  _ -> operateBits operation natural values
operateBits operation natural values = case (operation, values) of
  (ExtractBits sign, _) -> wholes values ("air.extract_bits" <> signed sign)
  (InsertBits, _) -> wholes values "air.insert_bits.u.i32"
  (Merge, [a, b]) -> a .& 0xffff >>= \low -> b .<< 16 .| low
  (ReverseBits, _) -> wholes values "air.reverse_bits.i32"
  (CountBits, _) -> wholes values "air.popcount.i32"
  (LeadingBit Unsigned, [a]) -> leading a
  (LeadingBit Signed, [a]) -> a .^ a .>>> 31 >>= leading
  _ -> operateMixed operation natural values
operateMixed operation natural values = case (operation, values) of
  (Compare Never, _) -> truth False
  (Compare Always, _) -> truth True
  (Compare relation, [a, b]) -> testReal relation a b
  (Select, [c, a, b]) -> select c a b
  (IntToFloat sign, [a]) -> convert F32 (".f.f32" <> signed sign) I32 a
  (FloatToInt sign, [a]) -> convert I32 (signed sign <> ".f.f32") F32 a
  (HalfToFloat index, [a]) ->
    widenedReal F32 (element (reread (Many 2 F16) a) index)
  (PackHalves, _) ->
    gathered F32 values
      >>= convert (Many 2 F16) ".f.v2f16.f.v2f32" (Many 2 F32)
      >>= reread I32
  _ -> operateLong operation natural values
operateLong operation natural values = case (operation, values) of
  (MakeLong, [low, high]) -> paired low high
  (LongLow, [a]) -> shortened I32 a
  (LongHigh, [a]) -> shortened I32 (a .>> long 32)
  (LongAdd, [a, b]) -> a .+ b
  (LongNegate, [a]) -> long 0 .- a
  (LongMultiply one two, [a, b]) -> lengthened one a .* lengthened two b
  (LongShiftLeft, [a, b]) -> a .<< widened I64 (b .& 63)
  (LongShiftRight sign, [a, b]) -> widened I64 (b .& 63) >>= rightward sign a
  (LongToFloat sign, [a]) -> convert F32 (".f.f32" <> signedLong sign) I64 a
  (FloatToLong sign, [a]) -> convert I64 (signedLong sign <> ".f.f32") F32 a
  (DoubleToFloat, [low, high]) -> doubleToFloat low high
  (FloatToDouble, [a]) -> floatToDouble a
  (QuadExchange lanes, [a]) ->
    short lanes >>= crossing natural "air.quad_shuffle_xor" a
  (Shuffle, [a, from]) ->
    shortened I16 from >>= crossing natural "air.simd_shuffle" a
  (SwizzledAdd mask, [a, b]) -> swizzledAdd mask a b
  (Ballot, [a]) ->
    shortened I32 (call Crossing "air.simd_ballot.i64" I64 [(I1, a)])
  (VoteAll, [a]) -> vote "air.simd_all" a
  (VoteAny, [a]) -> vote "air.simd_any" a
  (VoteEqual, [a]) -> voteEqual a
  (LaneMask relation, _) -> laneMask relation
  _ -> nil (kindOf natural)

wholes :: [Operand] -> ByteString -> Emit Operand
wholes values name = call Pure name I32 (map (I32,) values)

convert :: Kind -> ByteString -> Kind -> Operand -> Emit Operand
convert result name kind value =
  call Pure ("air.convert" <> name) result [(kind, value)]

signed, signedLong :: Sign -> ByteString
signed sign = if sign == Signed then ".s.i32" else ".u.i32"
signedLong sign = if sign == Signed then ".s.i64" else ".u.i64"

rightward :: Sign -> Operand -> Operand -> Emit Operand
rightward sign = if sign == Signed then (.>>>) else (.>>)

lengthened :: Sign -> Operand -> Emit Operand
lengthened sign = if sign == Signed then widenedSigned I64 else widened I64

zeroed :: Operand -> Operand -> Operand -> Operand -> Emit Operand
zeroed a b none value = do
  either' <- testReal Equal a (real 0) .| testReal Equal b (real 0)
  select either' none value

leading :: Operand -> Emit Operand
leading value = do
  defined <- truth False
  empty <- call Pure "air.clz.i32" I32 [(I32, value), (I1, defined)]
  31 .- empty

roundingName :: Rounding -> ByteString
roundingName = \case
  Nearest -> "air.fast_rint.f32"
  Down -> "air.fast_floor.f32"
  Up -> "air.fast_ceil.f32"
  Truncate -> "air.fast_trunc.f32"

curveName :: Curve -> ByteString
curveName = \case
  Sine -> "air.sin.f32"
  Cosine -> "air.cos.f32"
  Exponential -> "air.fast_exp2.f32"
  Logarithm -> "air.fast_log2.f32"
  Reciprocal; InverseRoot -> "air.fast_rsqrt.f32"
  Root -> "air.fast_sqrt.f32"
