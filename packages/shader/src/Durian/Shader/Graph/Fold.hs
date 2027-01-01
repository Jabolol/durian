module Durian.Shader.Graph.Fold (fold) where

import Control.Applicative (empty)
import Control.Monad.Trans.Maybe (MaybeT, runMaybeT)
import Data.Bits (countTrailingZeros, popCount, (.&.))
import Durian.Shader.Graph.Build (Build, make)
import Durian.Shader.Graph.Fold.Evaluate
import Durian.Shader.Graph.Fold.Product (rejoin)
import Durian.Shader.Ir

fold :: Op -> [Value] -> Build Value
fold operation values = traverse view values >>= rewrite operation

rewrite,
  rewriteCompare,
  rewriteFloat,
  rewriteBits,
  rewriteShift,
  rewriteInteger ::
    Op -> [View] -> Build Value
{-# INLINE rewriteInteger #-}
{-# INLINE rewriteShift #-}
{-# INLINE rewriteBits #-}
{-# INLINE rewriteFloat #-}
{-# INLINE rewriteCompare #-}
rewrite operation views = case (operation, views) of
  (Alias, [a]) -> keep a
  (BoolNot, [Known truth]) -> pure (Truth (not truth))
  (BoolNot, [Made BoolNot [a]]) -> pure a
  (BoolNot, [Made (Compare relation) values]) ->
    make (Compare (toEnum (15 - fromEnum relation))) values
  (BoolNot, [Made (IntCompare sign relation) values]) ->
    make (IntCompare sign (toEnum (7 - fromEnum relation))) values
  (BoolAnd, [a, b]) -> junction True a b
  (BoolOr, [a, b]) -> junction False a b
  (BoolXor, [Known truth, b]) -> if truth then inverse b else keep b
  (BoolXor, [a, Known truth]) -> if truth then inverse a else keep a
  (Select, [Known chosen, a, b]) -> keep (if chosen then a else b)
  (Select, [_, a, b]) | same a b -> keep a
  (Select, [c, Known True, Known False]) -> keep c
  (Select, [c, Known False, Known True]) -> inverse c
  (Select, [c, Known True, b]) -> fold BoolOr [value c, value b]
  (Select, [c, Known False, b]) -> do
    other <- inverse c
    fold BoolAnd [other, value b]
  (Select, [c, a, Known False]) -> fold BoolAnd [value c, value a]
  (Select, [c, a, Known True]) -> do
    other <- inverse c
    fold BoolOr [other, value a]
  (Select, [Made BoolNot [c], a, b]) -> fold Select [c, value b, value a]
  _ -> rewriteCompare operation views
  where
    junction neutral a b = case (a, b) of
      (Known truth, _) -> keep (if truth == neutral then b else a)
      (_, Known truth) -> keep (if truth == neutral then a else b)
      _ -> if same a b then keep a else settle operation views
    inverse a = rewrite BoolNot [a]
rewriteCompare operation views = case (operation, views) of
  (Compare relation, [a, b])
    | same a b -> case (includes relation 1, includes relation 3) of
        (True, False) -> settle (Compare Ordered) views
        (False, True) -> settle (Compare Unordered) views
        (holding, _) -> pure (Truth holding)
  (IntCompare _ Always, _) -> pure (Truth True)
  (IntCompare _ Never, _) -> pure (Truth False)
  (IntCompare _ relation, [a, b])
    | same a b -> pure (Truth (includes relation 1))
  (IntCompare Unsigned Less, [_, Literal 0]) -> pure (Truth False)
  (IntCompare Unsigned GreaterEqual, [_, Literal 0]) -> pure (Truth True)
  (IntCompare sign relation, [Made Select [c, Word x, Word y], Literal z]) ->
    fold Select (c : [Truth (holds sign relation item z) | item <- [x, y]])
  (IntCompare sign relation, [a@(Literal _), b@(View (Ref _) _)]) ->
    rewrite (IntCompare sign (swapped relation)) [b, a]
  _ -> rewriteFloat operation views
rewriteFloat operation views = case (operation, views) of
  (Multiply, [Literal 0x3f800000, b]) -> keep b
  (Multiply, [a, Literal 0x3f800000]) -> keep a
  (Multiply, [Literal 0xbf800000, b]) -> rewrite Negate [b]
  (Multiply, [a, Literal 0xbf800000]) -> rewrite Negate [a]
  (MultiplyZero, [a, b])
    | harmless a || harmless b -> rewrite Multiply views
    | otherwise -> multiplied a b
  (Multiply, [a, b]) -> multiplied a b
  (FusedZero, [a, b, _]) | harmless a || harmless b -> settle Fused views
  (Negate, [Made Negate [a]]) -> pure a
  (Absolute, [Made Negate [a]]) -> fold Absolute [a]
  (Absolute, [a@(Made Absolute _)]) -> keep a
  (Saturate, [a@(Made Saturate _)]) -> keep a
  (HalfToFloat index, [Made PackHalves halves]) ->
    view (halves !! index) >>= \case
      half@(Made (Extract _) _) -> keep half
      _ -> do
        packed <- traverse view halves >>= settle PackHalves
        make operation [packed]
  _ -> rewriteBits operation views
  where
    multiplied a b =
      cancel a b <|> cancel b a `orElse` settle operation views
rewriteBits operation views = case (operation, views) of
  (And, [Literal _, Literal _]) -> settle And views
  (And, [Literal _, _]) -> rewrite And (reverse views)
  (And, [_, Literal 0]) -> pure zero
  (And, [a, Literal 0xffffffff]) -> keep a
  (And, [Made And [a, Word x], Literal kept]) ->
    fold And [a, Word (x .&. kept)]
  (And, [Made Select [c, Word x, Word y], Literal kept]) ->
    fold Select [c, Word (x .&. kept), Word (y .&. kept)]
  (And, [a@(Made (ShiftRight Unsigned) [_, Word x]), Literal kept])
    | (x, kept) == (16, 0xffff) || (x, kept) == (24, 0xff) -> keep a
  (And, [Made Merge [a, _], Literal 0xffff]) -> fold And [a, Word 0xffff]
  (Or, [Literal 0, b]) -> keep b
  (Or, [a, Literal 0]) -> keep a
  (And, [a, b]) | same a b -> keep a
  (Or, [a, b]) | same a b -> keep a
  (And, [Mask c, Mask d]) -> fold BoolAnd [c, d] >>= masked
  (Or, [Mask c, Mask d]) -> fold BoolOr [c, d] >>= masked
  (Xor, [a, Literal 0]) -> keep a
  (Xor, [Literal 0, b]) -> keep b
  (Xor, [a, Literal 0xffffffff]) -> rewrite Not [a]
  (Not, [Made Not [a]]) -> pure a
  _ -> rewriteShift operation views
  where
    masked chosen = fold Select [chosen, Word 0xffffffff, zero]
rewriteShift operation views = case (operation, views) of
  (ShiftLeft, [a, Literal 0]) -> keep a
  (ShiftRight _, [a, Literal 0]) -> keep a
  (ShiftLeft, [Made ShiftLeft [a, Word x], Literal y]) -> further a (x + y)
  ( ShiftRight Unsigned,
    [Made (ShiftRight Unsigned) [a, Word x], Literal y]
    ) -> further a (x + y)
  (ShiftRight Unsigned, [Made Merge [_, high], Literal 16]) ->
    fold And [high, Word 0xffff]
  (ExtractBits _, [_, _, Literal 0]) -> pure zero
  (ExtractBits _, [a, Literal 0, Literal 32]) -> keep a
  (ExtractBits sign, [a, Literal start, Literal size])
    | start < 32,
      start + size > 32 ->
        fold operation [value a, Word start, Word (32 - start)]
    | start + size == 32 -> fold (ShiftRight sign) [value a, Word start]
    | sign == Unsigned,
      start == 0 ->
        fold And [value a, Word (bit (fromIntegral size) - 1)]
    | Literal _ <- a -> do
        raised <- fold ShiftLeft [value a, Word (32 - start - size)]
        fold (ShiftRight sign) [raised, Word (32 - size)]
  (InsertBits, [_, b, Literal 0, Literal 32]) -> keep b
  (Shuffle, [a@(Literal _), _]) -> keep a
  (LongLow, [Made MakeLong [low, _]]) -> pure low
  (LongHigh, [Made MakeLong [_, high]]) -> pure high
  _ -> rewriteInteger operation views
  where
    further a amount
      | amount < 32 = fold operation [a, Word amount]
      | otherwise = pure zero
rewriteInteger operation views = case (operation, views) of
  (IntMultiply, [Literal 0, _]) -> pure zero
  (IntMultiply, [_, Literal 0]) -> pure zero
  (IntMultiply, [a, Literal y]) | popCount y == 1 -> scaled a y
  (IntMultiply, [Literal x, b]) | popCount x == 1 -> scaled b x
  (IntSubtract, [a, Literal 0]) -> keep a
  (IntNegate, [Made IntNegate [a]]) -> pure a
  (IntAdd, [Literal 0, b]) -> keep b
  (IntAdd, [a, Literal 0]) -> keep a
  (IntAdd, [Literal _, Literal _]) -> settle IntAdd views
  (IntAdd, [Literal _, _]) -> rewrite IntAdd (reverse views)
  (IntAdd, [Made IntAdd [a, Word x], Literal y]) ->
    fold IntAdd [a, Word (x + y)]
  (IntAdd, [_, Literal _]) -> settle IntAdd views
  (IntAdd, [a, Made IntNegate [b]]) -> fold IntSubtract [value a, b]
  (IntAdd, [Made IntNegate [a], b]) -> fold IntSubtract [value b, a]
  (IntAdd, [a, b]) ->
    joined a b
      <|> joined b a
      <|> within a b
      <|> within b a
      `orElse` settle IntAdd views
  _ -> settle operation views
  where
    scaled a power =
      fold ShiftLeft [value a, Word (fromIntegral (countTrailingZeros power))]

infixl 2 `orElse`

orElse :: MaybeT Build a -> Build a -> Build a
orElse attempt rest = runMaybeT attempt >>= maybe rest pure

cancel :: View -> View -> MaybeT Build Value
cancel (Made Multiply [x, w]) (Made (Curve Reciprocal) [depth])
  | w == depth || x == depth = do
      Made (Input (FragmentPosition 3)) _ <- lift (view depth)
      pure (if w == depth then x else w)
cancel _ _ = empty

joined, within :: View -> View -> MaybeT Build Value
joined upper lower = rejoin upper lower >>= lift . fold IntMultiply
within term (Made IntAdd [x, y]) = with x y <|> with y x
  where
    with part rest = do
      total <- lift (view part) >>= joined term
      lift (fold IntAdd [total, rest])
within _ _ = empty
