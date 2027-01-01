module Durian.Shader.Script.Action where

import Durian.Shader.Ir

data Action
  = Stop
  | Move
  | Plus
  | Times
  | TimesPlus
  | Least
  | Most
  | Clamp
  | Rounded
  | Curved
  | Compared
  | ComparedSigned
  | ComparedUnsigned
  | WholePlus
  | WholeMinus
  | WholeTimes
  | WholeAbsolute
  | High
  | HighSigned
  | Both
  | Either'
  | Differing
  | Left'
  | Right'
  | RightSigned
  | WholeLeast
  | WholeLeastSigned
  | WholeMost
  | WholeMostSigned
  | Taken
  | TakenSigned
  | Merged
  | Reversed
  | Counted
  | Leading
  | LeadingSigned
  | BothHold
  | EitherHolds
  | OneHolds
  | Refused
  | Chosen
  | Real
  | RealSigned
  | Whole
  | WholeSigned
  | Unpacked
  | Packed
  | Indexed
  | Loaded
  | Received
  | Fetched
  | Given
  | Discarded
  | Sampled
  | Jump
  | Skip
  | Case
  deriving (Eq, Show, Enum)

plain :: Op -> Maybe (Action, Int)
plain = \case
  Add -> Just (Plus, 0)
  Multiply -> Just (Times, 0)
  Fused -> Just (TimesPlus, 0)
  Minimum -> Just (Least, 0)
  Maximum -> Just (Most, 0)
  Saturate -> Just (Clamp, 0)
  Round mode -> Just (Rounded, fromEnum mode)
  Curve kind -> Just (Curved, fromEnum kind)
  Compare relation -> Just (Compared, fromEnum relation)
  IntCompare sign relation ->
    Just (by sign ComparedUnsigned ComparedSigned, fromEnum relation)
  Select -> Just (Chosen, 0)
  Discard -> Just (Discarded, 0)
  operation -> wholePlain operation

wholePlain :: Op -> Maybe (Action, Int)
wholePlain = \case
  IntAdd -> Just (WholePlus, 0)
  IntSubtract -> Just (WholeMinus, 0)
  IntMultiply -> Just (WholeTimes, 0)
  IntAbsolute -> Just (WholeAbsolute, 0)
  IntMultiplyHigh sign -> Just (by sign High HighSigned, 0)
  And -> Just (Both, 0)
  Or -> Just (Either', 0)
  Xor -> Just (Differing, 0)
  ShiftLeft -> Just (Left', 0)
  ShiftRight sign -> Just (by sign Right' RightSigned, 0)
  IntMinimum sign -> Just (by sign WholeLeast WholeLeastSigned, 0)
  IntMaximum sign -> Just (by sign WholeMost WholeMostSigned, 0)
  ExtractBits sign -> Just (by sign Taken TakenSigned, 0)
  Merge -> Just (Merged, 0)
  ReverseBits -> Just (Reversed, 0)
  CountBits -> Just (Counted, 0)
  LeadingBit sign -> Just (by sign Leading LeadingSigned, 0)
  operation -> mixedPlain operation

mixedPlain :: Op -> Maybe (Action, Int)
mixedPlain = \case
  BoolAnd -> Just (BothHold, 0)
  BoolOr -> Just (EitherHolds, 0)
  BoolXor -> Just (OneHolds, 0)
  BoolNot -> Just (Refused, 0)
  IntToFloat sign -> Just (by sign Real RealSigned, 0)
  FloatToInt sign -> Just (by sign Whole WholeSigned, 0)
  HalfToFloat part -> Just (Unpacked, part)
  PackHalves -> Just (Packed, 0)
  _ -> Nothing

by :: Sign -> a -> a -> a
by sign one two = if sign == Signed then two else one
