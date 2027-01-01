module Durian.Shader.Emit.Value
  ( module Value,
    module Durian.Shader.Emit.Value,
    default Class.Term,
  )
where

import Durian.Shader.Air.Code as Value
  ( Emit,
    Family (..),
    Kind (..),
    Label,
    Note (..),
    Operand,
    argument,
    arrive,
    begin,
    here,
    join,
    newJoint,
    newLabel,
    recalled,
    recollecting,
  )
import Durian.Shader.Air.Instruct.Arithmetic as Value
import Durian.Shader.Air.Instruct.Branch as Value
import Durian.Shader.Air.Instruct.Memory as Value
import Durian.Shader.Air.Instruct.Term as Value hiding (Term, ordinary)
import Durian.Shader.Air.Instruct.Term qualified as Class (Term)
import Durian.Shader.Ir as Value

default Class.Term (Int)

data Held = Held !Operand !Type

held :: Type -> Emit Operand -> Emit Held
held kind = fmap (`Held` kind)

kindOf :: Type -> Kind
kindOf = \case
  Float -> F32
  Bool -> I1
  Long -> I64
  Vector component -> Many 4 (kindOf (componentType component))
  Void -> Empty
  _ -> I32

constantAs :: Type -> Word32 -> Emit Operand
constantAs wanted value = case wanted of
  Float -> realBits value
  Bool -> truth (value /= 0)
  Long -> long (fromIntegral value)
  _ -> whole (fromIntegral value)

converted :: Type -> Held -> Emit Operand
converted wanted (Held value from)
  | wanted == Any || from == wanted = pure value
  | otherwise = case (from, wanted) of
      (Bool, Float) -> reread F32 (widened I32 value)
      (_, Float) -> reread F32 value
      (Float, Bool) -> reread I32 value >>= apart I32
      (Float, _) -> reread I32 value
      (Long, Bool) -> apart I64 value
      (Long, _) -> shortened I32 value
      (Bool, _) -> widened (kindOf wanted) value
      (_, Bool) -> apart I32 value
      (_, Long) -> widened I64 value
      _ -> pure value
  where
    apart kind item = item ./= nil kind

unsigned :: Held -> Emit Operand
unsigned = converted Uint

vectorOf :: Kind -> [Operand] -> Emit (Kind, Operand)
vectorOf kind values = (several (length values) kind,) <$> gathered kind values
