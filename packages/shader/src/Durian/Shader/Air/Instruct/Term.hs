module Durian.Shader.Air.Instruct.Term where

import Durian.Shader.Air.Code

class Term term where
  operand :: term -> Emit Operand

instance Term Operand where
  operand = pure
  {-# INLINE operand #-}

instance Term Int where
  operand = whole
  {-# INLINE operand #-}

instance (result ~ Operand) => Term (Emit result) where
  operand = id
  {-# INLINE operand #-}

whole :: Int -> Emit Operand
whole value = literal I32 (Whole (fromIntegral (fromIntegral value :: Int32)))

long, short :: Int -> Emit Operand
long = literal I64 . Whole
short = literal I16 . Whole

truth :: Bool -> Emit Operand
truth = literal I1 . Whole . negate . fromEnum

real :: Float -> Emit Operand
real = realBits . castFloatToWord32

realBits :: Word32 -> Emit Operand
realBits = literal F32 . Real

nil :: Kind -> Emit Operand
nil kind = literal kind Zero

call :: Family -> ByteString -> Kind -> [(Kind, Operand)] -> Emit Operand
call family name result values =
  calling family name result values (ordinary values) >>= perform 34

math :: ByteString -> Kind -> [(Kind, Operand)] -> Emit Operand
math name result values =
  calling Pure name result values [0x28001, 88] >>= perform 34

run :: Family -> ByteString -> [(Kind, Operand)] -> Emit ()
run family name values =
  calling family name Empty values (ordinary values) >>= effect 34

calling ::
  Family -> ByteString -> Kind -> [(Kind, Operand)] -> [Int] -> Emit [Field]
calling family name result values flags = do
  (number, function) <- routine family name result (map fst values)
  pure $
    map Plain (0 : flags)
      <> (Plain number : Use function : map (Use . snd) values)

ordinary :: [(Kind, Operand)] -> [Int]
ordinary values = [if any (local . fst) values then 0x8000 else 0x8001]
  where
    local = \case
      Pointer 0 _ -> True
      _ -> False
