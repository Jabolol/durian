module Durian.Shader.Translation where

import Durian.Shader.Ir
  ( Component,
    ImageFormat,
    Shape,
    Stage,
    TextureHandle,
  )
import Durian.Shader.Script (Script)

data Translation = Translation
  { library :: !ByteString,
    functions :: ![Function]
  }
  deriving (Eq, Show)

data Function = Function
  { stage :: !Stage,
    constantBuffers :: ![ConstantUse],
    helperBuffers :: ![(Binding, Int)],
    functionTextures :: ![TextureUse],
    attributesRead :: ![Int],
    aim :: !Component,
    script :: !(Maybe Script)
  }
  deriving (Eq, Show)

data Binding
  = Support
  | Samplers
  | Ram
  | Pages
  | Vertices
  deriving (Eq, Ord, Show, Enum)

data ConstantUse = ConstantUse
  { constantSlot :: !Int,
    constantSize :: !Word32
  }
  deriving (Eq, Ord, Show)

data Access = Sampled | ReadOnly | WriteOnly | ReadWrite
  deriving (Eq, Ord, Show, Enum, Bounded)

data TextureType = TextureType
  { textureShape :: !Shape,
    textureComponent :: !Component,
    textureFormat :: !(Maybe ImageFormat)
  }
  deriving (Eq, Ord, Show)

data TextureUse = TextureUse
  { useHandle :: !TextureHandle,
    useType :: !TextureType,
    useAccess :: !Access
  }
  deriving (Eq, Ord, Show)
