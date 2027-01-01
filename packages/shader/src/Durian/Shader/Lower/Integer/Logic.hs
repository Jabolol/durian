module Durian.Shader.Lower.Integer.Logic where

import Data.Array (Array, listArray, (!))
import Data.Bits (complement)
import Data.Bits qualified as Bits
import Data.Map.Strict qualified as Map
import Durian.Shader.Lower.Common

logic :: (Decoded) => Build ()
logic = do
  a <- applyIf (on (wideOr 55 39)) Not operandA
  b <- applyIf (on (wideOr 56 40)) Not integerB
  result <- case field (wideOr 53 41) 2 of
    0 -> a .&. b
    1 -> a .|. b
    2 -> a .^. b
    _ -> pure b
  logicFlags (on (wideOr 57 43)) result
  unless isWide (testResult (field 44 2) result)
  store result

logicTable :: (Decoded) => Build ()
logicTable = do
  (a, b, c) <- operandsABC
  result <- formula (choice (if fromRegisters then 28 else 48) 8) [a, b, c]
  logicFlags (fromRegisters && on 38) result
  when fromRegisters (testResult (field 36 2) result)
  store result

logicFlags :: (Decoded) => Bool -> Value -> Build ()
logicFlags continued = resultFlags continued (Truth False) (Truth False)

testResult :: (Decoded) => Int -> Value -> Build ()
testResult mode result =
  unless (predicate == 7) (tested >>= setPredicate predicate)
  where
    predicate = field 48 3
    tested = case mode of
      0 -> pure (Truth False)
      1 -> pure (Truth True)
      2 -> isZero result
      _ -> binary (IntCompare Unsigned NotEqual) result zero

data Logic
  = Leaf !Int
  | Empty
  | Inverse Logic
  | Pair !Op Logic Logic

levels :: [Map Word8 Logic]
levels = leaves : grow [leaves] leaves
  where
    leaves =
      Map.fromList
        [(0xf0, Leaf 0), (0xcc, Leaf 1), (0xaa, Leaf 2), (0, Empty)]
    grow done seen
      | Map.size seen == 256 = []
      | otherwise = fresh : grow (done ++ [fresh]) (Map.union seen fresh)
      where
        fresh = Map.fromList (inverted ++ paired) `Map.difference` seen
        inverted =
          [ (complement table, Inverse inner)
          | (table, inner) <- Map.toList (last done)
          ]
        paired =
          [ (join one two, Pair operation left right)
          | (small, large) <- zip done (reverse done),
            (one, left) <- Map.toList small,
            (two, right) <- Map.toList large,
            (operation, join) <-
              [(Xor, xor), (Or, (Bits..|.)), (And, (Bits..&.))]
          ]

formulas :: Array Word8 Logic
formulas = listArray (0, 255) (Map.elems (Map.unions levels))

formula :: Word8 -> [Value] -> Build Value
formula table inputs = build (formulas ! table)
  where
    build = \case
      Leaf index -> pure (inputs !! index)
      Empty -> pure zero
      Inverse inner -> unary Not (build inner)
      Pair operation left right -> binary operation (build left) (build right)

relation :: (Decoded) => Relation
relation = case field 49 3 of
  7 -> Always
  code -> toEnum code

compared :: (Decoded) => Build Value
compared = do
  (a, b) <- operandsAB
  if on 43
    then chained (signAt 48) relation a b
    else binary (IntCompare (signAt 48) relation) a b

chained :: Sign -> Relation -> Value -> Value -> Build Value
chained sign wanted a b = case wanted of
  Less -> less
  LessEqual -> lessOrEqual
  Greater -> inverse lessOrEqual
  GreaterEqual -> inverse less
  Equal -> equal
  NotEqual -> inverse equal
  Always -> pure (Truth True)
  _ -> pure (Truth False)
  where
    strictly = binary (IntCompare sign Less) a b
    tied = binary (IntCompare Unsigned Equal) a b
    borrowed = inverse (getFlag CarryFlag)
    less = strictly .||. (tied .&&. borrowed)
    lessOrEqual = strictly .||. (tied .&&. (borrowed .||. getFlag ZeroFlag))
    equal = tied .&&. getFlag ZeroFlag
