module Durian.Format.Program
  ( Permission (..),
    Segment (..),
    Program (..),
  )
where

import Data.ByteString (ByteString)
import Data.Word (Word32, Word64)

data Permission = ReadExecute | ReadOnly | ReadWrite deriving (Eq, Show)

data Segment = Segment
  { offset :: Word64,
    contents :: ByteString,
    permission :: Permission
  }

data Program = Program
  { segments :: [Segment],
    bssSize :: Word32
  }
