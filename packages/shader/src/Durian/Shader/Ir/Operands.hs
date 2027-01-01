module Durian.Shader.Ir.Operands where

import Durian.Shader.Ir.Type

data Operands part = Operands
  { place :: !part,
    layer :: !part,
    reference :: !part,
    detail :: !part,
    offsets :: !part,
    limit :: !part,
    extras :: !part
  }
  deriving (Functor, Foldable, Traversable)

none :: Operands [value]
none = Operands [] [] [] [] [] [] []

operandTypes :: Sampling -> Operands [Type]
operandTypes Sampling {shape = Shape {..}, ..} = case query of
  Sample level ->
    (at Float) {detail = detailOf level, limit = [Float | clamped]}
  Fetch -> (at Uint) {detail = [Uint]}
  Gather _; Lod -> at Float
  Size -> none {detail = [Uint]}
  Samples -> none
  ImageLoad _ -> at Uint
  ImageStore _ -> (at Uint) {extras = replicate 4 (componentType texel)}
  ImageAtomic action sign ->
    (at Uint)
      { extras =
          integer sign : [integer sign | action == AtomicCompare]
      }
  where
    count = coordinates dimension
    at kind =
      none
        { place = replicate count kind,
          layer = [Uint | layered],
          reference = [Float | shadow],
          offsets = case shift of
            Centered -> []
            Moved -> replicate count Sint
            Scattered -> replicate 8 Sint
        }
    detailOf = \case
      Automatic -> []
      Gradient -> replicate (2 * count) Float
      _ -> [Float]

resultOf :: Sampling -> Type
resultOf Sampling {shape, query, texel} = case query of
  Sample _ | shadow shape -> Float
  Lod -> Vector FloatComponent
  Size -> Vector UintComponent
  Samples -> Uint
  ImageStore _ -> Void
  ImageAtomic _ sign -> integer sign
  _ -> Vector texel

integer :: Sign -> Type
integer Signed = Sint
integer Unsigned = Uint
