module Durian.Shader.Emit.Texture.Request where

import Data.List (mapAccumL)
import Data.Tuple (swap)
import Durian.Shader.Emit.Surface
import Durian.Shader.Emit.Value
import Durian.Shader.Ir.Operands
import Durian.Shader.Translation (Access)

data Place = Place
  { surface :: !Operand,
    sampler :: Emit Operand,
    texelCell :: !Operand,
    access :: !Access
  }

data Request = Request
  { valueAs :: Type -> Value -> Emit Operand,
    spot :: !Place,
    sampling :: !Sampling,
    operands :: !(Operands [Value])
  }

type Requested = (?request :: Request)

type Argument = (Kind, Operand)

requested ::
  (Type -> Value -> Emit Operand) -> Place -> Sampling -> [Value] -> Request
requested valueAs spot sampling values = Request {..}
  where
    operands = snd (mapAccumL next values (operandTypes sampling))
    next rest types = swap (splitAt (length types) rest)

part :: (Requested) => (Operands [Value] -> [Value]) -> [Value]
part = ($ ask operands)

ask :: (Requested) => (Request -> a) -> a
ask field = field ?request

form :: (Requested) => Shape
form = shape (ask sampling)

flat :: (Requested) => Dimension
flat = dimension form

elementType :: (Requested) => Type
elementType = componentType (texel (ask sampling))

texelKind :: (Requested) => Kind
texelKind = Many 4 (kindOf elementType)

family, typed :: (Requested) => ByteString
family = surfaceFamily form
typed
  | shadow form = ".f32"
  | otherwise = case texel (ask sampling) of
      FloatComponent -> ".v4f32"
      SintComponent -> ".s.v4i32"
      UintComponent -> ".u.v4i32"

target :: (Requested) => Argument
target = (surfaceHandle form, surface (ask spot))

words', reals :: (Requested) => [Value] -> Emit [Argument]
words' = traverse (fmap (I32,) . ask valueAs Uint)
reals = traverse (fmap (F32,) . ask valueAs Float)

numbers :: [Int] -> Emit [Argument]
numbers = traverse (fmap (I32,) . whole)

mode, depths, layers, motionless, opening :: (Requested) => Emit [Argument]
mode = numbers [fromEnum (access (ask spot))]
depths = numbers [1 | shadow form]
layers = words' (part layer)
motionless = if flat == Texels then pure [] else pure <$> centre
opening =
  (target :) . concat
    <$> sequenceA
      [ pure . (samplerHandle,) <$> sampler (ask spot),
        depths,
        pure <$> position Float,
        layers,
        reals (part reference)
      ]

padded :: (Requested) => Type -> Word32 -> [Value] -> Emit Argument
padded kind rest items = do
  known <- traverse (ask valueAs kind) items
  more <- traverse (constantAs kind) [rest | flat == Line]
  vectorOf (kindOf kind) (known <> more)

position :: (Requested) => Type -> Emit Argument
position kind =
  padded kind (if kind == Float then 0x3f000000 else 0) (part place)

moved :: (Requested) => Argument -> Emit Argument
moved at
  | shift (ask sampling) /= Moved = pure at
  | otherwise = do
      (kind, moves) <- padded Sint 0 (part offsets)
      (kind,) <$> snd at .+ moves

slopes :: (Requested) => Emit [Argument]
slopes = traverse (padded Float 0) [evens items, evens (drop 1 items)]
  where
    items = part detail
    evens = \case
      one : _ : more -> one : evens more
      rest -> rest

displaced :: (Requested) => [Value] -> Emit [Argument]
displaced items
  | flat == Cube = pure []
  | otherwise = do
      used <- truth True
      moves <- if null items then centre else padded Sint 0 items
      pure [(I1, used), moves]

centre :: (Requested) => Emit Argument
centre = (kind,) <$> nil kind
  where
    kind = Many (if flat == Volume then 3 else 2) I32

texels :: (Requested) => [Operand] -> Emit Argument
texels = vectorOf (kindOf elementType)

answered ::
  (Requested) => Bool -> Family -> ByteString -> [Argument] -> Emit Operand
answered single way name given =
  call way (name <> typed) (Tuple False [kind, I8]) given >>= member 0
  where
    kind = if single then F32 else texelKind
