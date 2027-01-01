{-# LANGUAGE MagicHash #-}

module Durian.Shader.Ir.Op where

import Durian.Shader.Ir.Type
import GHC.Exts (Int (I#), dataToTag#)

data Source
  = Varying !Int !Interpolation !Placement
  | VertexAttribute !Int !Int
  | VertexIndex
  | InstanceIndex
  | FragmentPosition !Int
  | FrontFacing
  | PointCoordinate !Int
  | LayerIndex
  | ViewportIndex
  | PrimitiveIndex
  | HelperThread
  | SampleIndex
  | CoverageMask
  | LaneIndex
  | VerticalDirection
  | AlphaReference
  deriving (Eq, Ord, Show)

data Op
  = Alias
  | Phi !Int
  | Add
  | Multiply
  | MultiplyZero
  | Fused
  | FusedZero
  | Minimum
  | Maximum
  | Negate
  | Absolute
  | Saturate
  | Round !Rounding
  | Curve !Curve
  | Compare !Relation
  | IntAdd
  | IntSubtract
  | IntNegate
  | IntAbsolute
  | IntMultiply
  | IntMultiplyHigh !Sign
  | And
  | Or
  | Xor
  | Not
  | ShiftLeft
  | ShiftRight !Sign
  | IntMinimum !Sign
  | IntMaximum !Sign
  | IntCompare !Sign !Relation
  | ExtractBits !Sign
  | InsertBits
  | Merge
  | ReverseBits
  | CountBits
  | LeadingBit !Sign
  | BoolAnd
  | BoolOr
  | BoolXor
  | BoolNot
  | Select
  | IntToFloat !Sign
  | FloatToInt !Sign
  | HalfToFloat !Int
  | PackHalves
  | MakeLong
  | LongLow
  | LongHigh
  | LongAdd
  | LongNegate
  | LongMultiply !Sign !Sign
  | LongShiftLeft
  | LongShiftRight !Sign
  | LongToFloat !Sign
  | FloatToLong !Sign
  | DoubleToFloat
  | FloatToDouble
  | Constant !Int !Int
  | ConstantAt !Int
  | ConstantAny
  | Input !Source
  | InputAt !Interpolation
  | InputOffset !Int !Interpolation
  | AttributeAt
  | OutputAt
  | StoreOutputAt
  | Extract !Int
  | Bound !TextureHandle
  | Texture !Sampling
  | Load !Space !Width
  | Store !Space !Width
  | Atomically !Atomic !Type
  | AtomicLong !Atomic
  | QuadExchange !Int
  | Shuffle
  | SwizzledAdd !Int
  | Ballot
  | VoteAll
  | VoteAny
  | VoteEqual
  | LaneMask !Relation
  | Discard
  | Fence
  | Finish ![Int]
  deriving (Eq, Ord, Show)

data Value = Ref !Int | Word !Word32 | Truth !Bool
  deriving (Eq, Ord, Show)

type Exit = Leave Value Value Int

data Node = Node
  { op :: !Op,
    arguments :: ![Value]
  }
  deriving (Eq, Ord, Show)

key :: Node -> Int
key (Node operation values) = foldl' blend start values
  where
    blend seed value = (seed * 0x100000001b3) `xor` number value
    number value = case value of
      Ref item -> 4 * item
      Word word -> 4 * fromIntegral word + 1
      Truth truth -> 4 * fromEnum truth + 2
    start = case operation of
      Constant slot offset -> blend (blend tag (Ref slot)) (Ref offset)
      _ -> tag
    tag = I# (dataToTag# operation)

zero :: Value
zero = Word 0

float :: Float -> Value
float = Word . castFloatToWord32

isEffect :: Op -> Bool
isEffect = \case
  Store {}; Atomically {}; AtomicLong _ -> True
  StoreOutputAt; Discard; Fence; Finish _ -> True
  Texture Sampling {query = (ImageStore _; ImageAtomic {})} -> True
  _ -> False

isVolatile :: Op -> Bool
isVolatile = \case
  Phi _; Load {}; OutputAt -> True
  Input HelperThread; Shuffle; QuadExchange _; SwizzledAdd _ -> True
  Ballot; VoteAll; VoteAny; VoteEqual -> True
  Texture Sampling {query = (ImageLoad _; Lod; Sample (Automatic; Biased))} -> True
  operation -> isEffect operation
