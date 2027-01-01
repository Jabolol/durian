module Durian.Shader.Ir.Type where

data Type
  = Float
  | Uint
  | Sint
  | Bool
  | Long
  | Vector !Component
  | Any
  | Void
  deriving (Eq, Ord, Show)

data Sign = Unsigned | Signed
  deriving (Eq, Ord, Show, Enum, Bounded)

data Relation
  = Never
  | Less
  | Equal
  | LessEqual
  | Greater
  | NotEqual
  | GreaterEqual
  | Ordered
  | Unordered
  | LessOrUnordered
  | EqualOrUnordered
  | LessEqualOrUnordered
  | GreaterOrUnordered
  | NotEqualOrUnordered
  | GreaterEqualOrUnordered
  | Always
  deriving (Eq, Ord, Show, Enum, Bounded)

includes :: Relation -> Int -> Bool
includes = testBit . fromEnum

data Leave test subject target
  = Halt
  | Goto !target
  | Fork !test !target !target
  | Choose !subject ![(Word32, target)]
  deriving (Functor, Foldable)

data Component = FloatComponent | SintComponent | UintComponent
  deriving (Eq, Ord, Show, Enum, Bounded)

data Curve
  = Cosine
  | Sine
  | Exponential
  | Logarithm
  | Reciprocal
  | InverseRoot
  | Root
  deriving (Eq, Ord, Show, Enum, Bounded)

data Rounding = Nearest | Down | Up | Truncate
  deriving (Eq, Ord, Show, Enum, Bounded)

data Width = Byte !Sign | Short !Sign | Single | Double | Quad
  deriving (Eq, Ord, Show)

wordCount :: Width -> Int
wordCount = \case
  Double -> 2
  Quad -> 4
  _ -> 1

data Space = Global | Local
  deriving (Eq, Ord, Show, Enum, Bounded)

data Atomic
  = AtomicAdd
  | AtomicMin
  | AtomicMax
  | AtomicIncrement
  | AtomicDecrement
  | AtomicAnd
  | AtomicOr
  | AtomicXor
  | AtomicExchange
  | AtomicCompare
  | AtomicFloatAdd
  deriving (Eq, Ord, Show, Enum, Bounded)

data Interpolation = Perspective | Linear | Flat
  deriving (Eq, Ord, Show, Enum, Bounded)

data Placement = Center | Centroid
  deriving (Eq, Ord, Show, Enum, Bounded)

data Stage = VertexStage | FragmentStage
  deriving (Eq, Show, Enum)

componentType :: Component -> Type
componentType = \case
  FloatComponent -> Float
  SintComponent -> Sint
  UintComponent -> Uint

data SamplerPlace = SamplerPlace
  { samplerSlot :: !Word8,
    samplerOffset :: !Word32,
    samplerBit :: !Word8
  }
  deriving (Eq, Ord, Show)

data TextureHandle = TextureHandle
  { handleSlot :: !Word8,
    handleOffset :: !Word32,
    samplerPlace :: !(Maybe SamplerPlace)
  }
  deriving (Eq, Ord, Show)

data Dimension = Line | Plane | Volume | Cube | Texels | Multisampled
  deriving (Eq, Ord, Show, Enum, Bounded)

data Shape = Shape
  { dimension :: !Dimension,
    layered :: !Bool,
    shadow :: !Bool
  }
  deriving (Eq, Ord, Show)

data Level = Automatic | Biased | Explicit | Gradient
  deriving (Eq, Ord, Show, Enum, Bounded)

data Shift = Centered | Moved | Scattered
  deriving (Eq, Ord, Show, Enum, Bounded)

data Query
  = Sample !Level
  | Fetch
  | Gather !Int
  | Lod
  | Size
  | Samples
  | ImageLoad !ImageFormat
  | ImageStore !ImageFormat
  | ImageAtomic !Atomic !Sign
  deriving (Eq, Ord, Show)

data ImageFormat = Formatted | Raw !Width
  deriving (Eq, Ord, Show)

data Sampling = Sampling
  { shape :: !Shape,
    query :: !Query,
    shift :: !Shift,
    clamped :: !Bool,
    texel :: !Component
  }
  deriving (Eq, Ord, Show)

coordinates :: Dimension -> Int
coordinates = \case
  Line; Texels -> 1
  Plane; Multisampled -> 2
  Volume; Cube -> 3
