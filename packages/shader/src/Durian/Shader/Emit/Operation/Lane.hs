module Durian.Shader.Emit.Operation.Lane where

import Data.Bits (shiftR, (.&.))
import Durian.Shader.Emit.Value

vote :: ByteString -> Operand -> Emit Operand
vote name value = call Crossing name I1 [(I1, value)]

voteEqual :: Operand -> Emit Operand
voteEqual value = do
  everyone <- vote "air.simd_all" value
  someone <- vote "air.simd_any" value
  everyone .| (someone .^ truth True)

crossing :: Type -> ByteString -> Operand -> Operand -> Emit Operand
crossing natural name value from
  | natural == Float = across ".f32" F32
  | otherwise = across ".u.i32" I32
  where
    across form kind =
      call Crossing (name <> form) kind [(kind, value), (I16, from)]

laneMask :: Relation -> Emit Operand
laneMask relation = do
  lane <- argument "lane"
  case relation of
    Equal -> shifted 1 lane
    Less -> below 1 lane
    LessEqual -> below 2 lane
    Greater -> below 2 lane .^ (-1)
    _ -> below 1 lane .^ (-1)
  where
    shifted start lane = lane .& 31 >>= \distance -> whole start .<< distance
    below start lane = shifted start lane .- 1

swizzledAdd :: Int -> Operand -> Operand -> Emit Operand
swizzledAdd mask one two = do
  lane <- argument "quadLane" .& 3
  together <- one .+ two
  forward <- one .- two
  backward <- two .- one
  let result place =
        [together, forward, backward, two] !! (mask `shiftR` (2 * place) .&. 3)
      choose' other place = do
        same <- lane .== place
        select same (result place) other
  foldM choose' (result 0) [1 .. 3]
