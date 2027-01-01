module Durian.Shader.Environment where

import Durian.Shader.Ir (Component, Dimension, Relation, TextureHandle)

data Stages
  = Render !Pipeline
  | Half !ByteString
  deriving (Eq, Show)

data Pipeline = Pipeline
  { vertexA :: !(Maybe ByteString),
    vertexB :: !ByteString,
    fragment :: !(Maybe ByteString),
    others :: ![ByteString]
  }
  deriving (Eq, Show)

data TextureKind = TextureKind
  { kindDimension :: !Dimension,
    kindLayered :: !Bool,
    kindComponent :: !Component
  }
  deriving (Eq, Ord, Show)

data AttributeKind
  = FloatAttribute
  | SintAttribute
  | UintAttribute
  | SscaledAttribute
  | UscaledAttribute
  deriving (Eq, Ord, Show, Enum, Bounded)

data DepthRange = ZeroToOne | MinusOneToOne
  deriving (Eq, Ord, Show, Enum, Bounded)

data Environment = Environment
  { attributes :: ![AttributeKind],
    depthRange :: !DepthRange,
    textureSlot :: !Word8,
    textures :: !(Map TextureHandle TextureKind),
    jumpTables :: !ByteString,
    points :: !Bool,
    alphaTest :: !(Maybe Relation),
    targets :: ![Component],
    earlyTests :: !Bool,
    clipDistances :: !Word8
  }
  deriving (Eq, Ord, Show)

data ShaderError
  = BadHeader !String
  | UnknownInstruction !Int !Word64
  | Unsupported !Int !String
  | TooComplex
  | MissingJumpTable !Int
  deriving (Eq, Show)

type Attempt = Either ShaderError
