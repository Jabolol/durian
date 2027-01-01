module Durian.Shader.Graph.Fold.Evaluate where

import Data.Bits hiding (And, Xor)
import Durian.Shader.Graph.Build (Build, make, nodeOf)
import Durian.Shader.Ir

data View = View
  { value :: !Value,
    node :: !(Maybe Node)
  }

pattern Literal :: Word32 -> View
pattern Literal word <- View (Word word) _

pattern Known :: Bool -> View
pattern Known truth <- View (Truth truth) _

pattern Made :: Op -> [Value] -> View
pattern Made operation values <- View _ (Just (Node operation values))

pattern Mask :: Value -> View
pattern Mask chosen <- Made Select [chosen, Word 0xffffffff, Word 0]

view :: Value -> Build View
view item = View item <$> nodeOf item

keep :: View -> Build Value
keep = pure . value

same :: View -> View -> Bool
same a b = value a == value b

settle :: Op -> [View] -> Build Value
settle operation views = case views of
  [Literal a] | Just result <- single operation a -> pure result
  [Literal a, Literal b] | Just result <- double operation a b -> pure result
  [a, b] | commutes operation, late a b -> make operation [value b, value a]
  _ -> make operation (map value views)
  where
    late (View (Ref a) _) (View (Ref b) _) = a > b
    late _ (View (Ref _) _) = True
    late _ _ = False

commutes :: Op -> Bool
commutes operation = case operation of
  (Add; Multiply; MultiplyZero) -> True
  (IntAdd; IntMultiply; IntMultiplyHigh _) -> True
  (And; Or; Xor) -> True
  (BoolAnd; BoolOr; BoolXor) -> True
  _ -> False

single :: Op -> Word32 -> Maybe Value
single operation a = case operation of
  Saturate -> real (max 0 . min 1) a
  Negate -> word (a `xor` 0x80000000)
  Absolute -> word (a .&. 0x7fffffff)
  IntNegate -> word (negate a)
  IntAbsolute -> word (if testBit a 31 then negate a else a)
  Not -> word (complement a)
  CountBits -> word (fromIntegral (popCount a))
  LeadingBit Unsigned -> word (31 - fromIntegral (countLeadingZeros a))
  IntToFloat Unsigned | a < 0x1000000 -> Just (float (fromIntegral a))
  IntToFloat Signed
    | abs (toInteger (signed a)) < 0x1000000 ->
        Just (float (fromIntegral (signed a)))
  _ -> Nothing

double :: Op -> Word32 -> Word32 -> Maybe Value
double operation a b = case operation of
  Add -> reals (+)
  Minimum -> reals min
  Maximum -> reals max
  Compare relation ->
    Just (Truth (relate relation (castWord32ToFloat a) (castWord32ToFloat b)))
  IntAdd -> word (a + b)
  IntSubtract -> word (a - b)
  IntMultiply -> word (a * b)
  And -> word (a .&. b)
  Or -> word (a .|. b)
  Xor -> word (a `xor` b)
  Merge -> word ((a .&. 0xffff) .|. (b `unsafeShiftL` 16))
  ShiftLeft -> word (a `unsafeShiftL` amount)
  ShiftRight Unsigned -> word (a `unsafeShiftR` amount)
  ShiftRight Signed -> word (fromIntegral (signed a `unsafeShiftR` amount))
  IntMinimum sign -> word (if holds sign Less a b then a else b)
  IntMaximum sign -> word (if holds sign Less a b then b else a)
  IntCompare sign relation -> Just (Truth (holds sign relation a b))
  _ -> Nothing
  where
    amount = fromIntegral (b .&. 31)
    reals combine
      | ordinary b = real (`combine` castWord32ToFloat b) a
      | otherwise = Nothing

relate :: (Ord a) => Relation -> a -> a -> Bool
relate relation a b
  | a < b = includes relation 0
  | a == b = includes relation 1
  | a > b = includes relation 2
  | otherwise = includes relation 3

holds :: Sign -> Relation -> Word32 -> Word32 -> Bool
holds Unsigned relation a b = relate relation a b
holds Signed relation a b = relate relation (signed a) (signed b)

swapped :: Relation -> Relation
swapped relation = case relation of
  Less -> Greater
  LessEqual -> GreaterEqual
  Greater -> Less
  GreaterEqual -> LessEqual
  _ -> relation

word :: Word32 -> Maybe Value
word = Just . Word

real :: (Float -> Float) -> Word32 -> Maybe Value
real change a
  | ordinary a, ordinary result = word result
  | otherwise = Nothing
  where
    result = castFloatToWord32 (change (castWord32ToFloat a))

ordinary :: Word32 -> Bool
ordinary number = size /= 0xff && (size /= 0 || number .&. 0x7fffff == 0)
  where
    size = (number `unsafeShiftR` 23) .&. 0xff

signed :: Word32 -> Int32
signed = fromIntegral

harmless :: View -> Bool
harmless (Literal word') = word' .&. 0x7fffffff /= 0 && ordinary word'
harmless _ = False
