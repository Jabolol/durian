module Durian.Shader.Emit.Operation.Double where

import Durian.Shader.Emit.Value

doubleToFloat :: Operand -> Operand -> Emit Operand
doubleToFloat low high = do
  exponent' <- high .>> 20 .& 0x7ff .- 896
  fraction <- (high .& 0xfffff) .<< 3 .| low .>> 29
  sign <- high .& 0x80000000
  joined' <- fraction .| (sign .| exponent' .<< 23)
  ordinary <- joined' .+ low .>> 28 .& 1
  none <- whole 0
  unusual <- exponent' .== 1151
  kept <- select unusual fraction none
  infinite <- kept .| (sign .| 0x7f800000)
  large <- testWhole Signed GreaterEqual exponent' 255
  small <- testWhole Signed LessEqual exponent' none
  bounded <- select large infinite ordinary
  reread F32 (select small sign bounded)

floatToDouble :: Operand -> Emit Operand
floatToDouble value = do
  bits <- reread I32 value
  exponent' <- bits .>> 23 .& 0xff
  fraction <- bits .& 0x7fffff
  none <- whole 0
  empty <- exponent' .== none
  full <- exponent' .== 255
  usual <- exponent' .+ 896
  finite <- select full 0x7ff usual
  wide <- select empty none finite .<< 20
  sign <- bits .& 0x80000000
  upper <- select empty none (fraction .>> 3)
  lower <- select empty none (fraction .<< 29)
  high <- upper .| (sign .| wide)
  paired lower high
