module Durian.Shader.Lower.Control where

import Durian.Shader.Lower.Common

combined, tested :: (Decoded) => Build Value
combined = do
  a <- predicateAt 12 15
  b <- predicateAt 29 32
  combine (field 24 2) a b
tested = condition (field 8 5)

byteStart :: (Decoded) => Word32
byteStart = fromIntegral (field 41 2 * 8)

toPredicates :: (Decoded) => Build ()
toPredicates = do
  (source, mask) <- operandsAB
  for_ [0 .. 6] \index -> do
    chosen <- bitOf mask index
    value <- bitOf source (fromIntegral byteStart + index)
    select chosen value (getPredicate index False) >>= setPredicate index
  where
    bitOf value index =
      binary (IntCompare Unsigned NotEqual) (value .&. Word (bit index)) zero

fromPredicates :: (Decoded) => Build ()
fromPredicates = do
  source <- operandA
  mask <- integerB .&. Word 0xff
  parts <- for [0 .. 6] \index ->
    select (getPredicate index False) (Word (bit index)) zero
  gathered <- foldM (.|.) zero parts
  old <- slice Unsigned byteStart 8 source
  fresh <- (old .&. unary Not mask) .|. (gathered .&. mask)
  insert byteStart 8 source fresh >>= store

discard :: (Decoded) => Build ()
discard =
  predicateAt 16 19 .&&. condition (field 0 5) >>= \case
    Truth False -> pure ()
    test -> emit Discard [test]

vote :: (Decoded) => Build ()
vote = do
  test <- predicateC
  unary question test >>= setPredicate (field 45 3)
  when (target /= 255) $
    unary Ballot test >>= store
  where
    question = case field 48 2 of
      0 -> VoteAll
      2 -> VoteEqual
      _ -> VoteAny

readPixel :: (Decoded) => Build ()
readPixel = case field 31 3 of
  (1; 2) -> input CoverageMask >>= store
  5 -> input SampleIndex >>= store
  mode -> unsupported ("PIXLD " ++ show mode)

shuffle :: (Decoded) => Build ()
shuffle = do
  source <- operandA
  index <- immediateAt 28 20 5 20
  mask <- immediateAt 29 34 13 39
  case (field 30 2, index, mask) of
    (3, Word lane, Word limits)
      | lane `elem` [1, 2, 3],
        limits `elem` [3, 0x1c03, 31] -> do
          unary (QuadExchange (fromIntegral lane)) source >>= store
          setPredicate (field 48 3) (Truth True)
    (mode, _, _) -> do
      (place, inside) <- laneFor mode index mask
      binary Shuffle source place >>= store
      setPredicate (field 48 3) inside

laneFor :: Int -> Value -> Value -> Build (Value, Value)
laneFor mode index mask = do
  lane <- input LaneIndex
  clamp <- slice Unsigned 0 5 mask
  segment <- slice Unsigned 8 5 mask
  outside <- unary Not segment
  lowest <- lane .&. segment
  highest <- lowest .|. (clamp .&. outside)
  wanted <- case mode of
    0 -> (index .&. outside) .|. lowest
    1 -> lane .-. index
    2 -> lane .+. index
    _ -> lane .^. index
  inside <-
    if mode == 1
      then binary (IntCompare Signed GreaterEqual) wanted lowest
      else binary (IntCompare Unsigned LessEqual) wanted highest
  (,inside) <$> select inside wanted lane

readSpecial :: (Decoded, Staged) => Build ()
readSpecial =
  store =<< case field 20 8 of
    0 -> input LaneIndex
    18 -> input VerticalDirection
    19
      | inStage FragmentStage ->
          select (input HelperThread) allOnes zero
    (30; 31) -> pure (float 1)
    code -> maybe (pure zero) (nullary . LaneMask) (lookup code masks)
  where
    masks = zip [56 ..] [Equal, Less, LessEqual, Greater, GreaterEqual]
