module Durian.Shader.Graph.Fold.Product (rejoin) where

import Control.Monad (guard)
import Control.Monad.Trans.Maybe (MaybeT)
import Durian.Shader.Graph.Build (Build)
import Durian.Shader.Graph.Fold.Evaluate
import Durian.Shader.Ir

rejoin :: View -> View -> MaybeT Build [Value]
rejoin upper lower = do
  Made ShiftLeft [shifted, Word 16] <- pure upper
  Made IntMultiply [a, b] <- pure lower
  inner <- lift (view shifted)
  Made IntMultiply [c, d] <- case inner of
    Made Merge [low, _] -> lift (view low)
    _ -> pure inner
  asum
    [ rule high low
    | rule <- [byWord, byHalves],
      high <- [(c, d), (d, c)],
      low <- [(a, b), (b, a)]
    ]

byWord,
  byHalves ::
    (Value, Value) -> (Value, Value) -> MaybeT Build [Value]
byWord (high, x) (low, y) = do
  whole <- highOf high
  other <- lowOf low
  [whole, x] <$ guard (whole == other && x == y)
byHalves (low, high) (whole, partial) = do
  start <- lowOf low
  factor <- highOf high
  other <- lowOf partial
  [whole, factor] <$ guard (start == whole && factor == other)

lowOf, highOf :: Value -> MaybeT Build Value
lowOf item = do
  Made And [a, Word 0xffff] <- lift (view item)
  pure a
highOf item = do
  Made (ShiftRight Unsigned) [a, Word 16] <- lift (view item)
  pure a
