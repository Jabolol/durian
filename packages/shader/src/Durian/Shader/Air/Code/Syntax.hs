module Durian.Shader.Air.Code.Syntax where

data Kind
  = Empty
  | F16
  | F32
  | I1
  | I8
  | I16
  | I32
  | I64
  | Many !Int !Kind
  | Array !Int !Kind
  | Tuple !Bool ![Kind]
  | Handle !ByteString
  | Pointer !Int !Kind
  | Procedure !Kind ![Kind]
  deriving stock (Eq)

data Operand
  = Callee !Int
  | Constant !Int
  | Argument !Int
  | Local !Int
  deriving stock (Eq, Ord)

data Literal
  = Whole !Int
  | Real !Word32
  | Zero
  | Undefined
  deriving stock (Eq)

type Label = Int

type Joint = Int

data Field
  = Plain !Int
  | Use !Operand
  | Exact !Operand
  | To !Label

data Row
  = Row !Int ![Int]
  | Valued !Int !Operand
  | Opaque !ByteString
  | Phrase !ByteString
  deriving stock (Eq)

data Step
  = Yield !Int ![Field]
  | Act !Int ![Field]
  | Join !Joint !Int

data Family
  = Pure
  | Crossing
  | Filtering
  | Reading
  | Writing
  | Acting
  | Inaccessible
  deriving stock (Enum, Bounded)

data Note
  = Text !ByteString
  | Number !Int
  | Entrance !Kind
  | Notes ![Note]
