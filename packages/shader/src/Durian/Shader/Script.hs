module Durian.Shader.Script (Script (..), Subject (..), scriptOf) where

import Data.Bits (shiftL, (.|.))
import Data.ByteString.Builder (toLazyByteString, word32LE)
import Data.ByteString.Lazy qualified as Lazy
import Data.IntMap.Strict qualified as IntMap
import Data.Map.Strict qualified as Map
import Data.Vector qualified as V
import Durian.Shader.Graph hiding (order)
import Durian.Shader.Graph qualified as Graph
import Durian.Shader.Graph.Typing (Types)
import Durian.Shader.Ir
import Durian.Shader.Script.Action
import Durian.Shader.Script.Operand
import Durian.Shader.Script.Picture
import Durian.Shader.Script.Register

data Script = Script
  { words' :: !ByteString,
    picturePlaces :: ![Int],
    resultPlaces :: ![Int],
    discards :: !Bool
  }
  deriving (Eq, Show)

data Subject = Subject
  { body :: !Graph,
    kinds :: !Types,
    banks :: !(IntMap Int),
    surfaces :: ![Shape],
    surfaceOf :: Node -> Sampling -> Int,
    results :: !(IntMap Int)
  }

data Row = Row
  { action :: !Action,
    detail :: !Int,
    target :: !(Maybe (Int, Int)),
    given :: ![Operand]
  }

data Piece = Label !(Int, Int) | Does !Row

registerLimit, bankLimit, ownBank, supportBank :: Int
registerLimit = 128
bankLimit = 8
ownBank = 8
supportBank = 9

scriptOf :: Subject -> Maybe Script
scriptOf subject
  | IntMap.size (banks subject) > bankLimit || not (honest subject) = Nothing
  | otherwise = do
      found <- places (surfaces subject)
      parts <- traverse (part subject found operand) order'
      registers <- assign registerLimit (map sectionOf parts)
      encoded <- encode registers (straightened (concatMap snd parts))
      pure
        Script
          { words' = encoded,
            picturePlaces = found,
            resultPlaces = IntMap.elems (results subject),
            discards = any ((== Discard) . op) (nodes (body subject))
          }
  where
    operand =
      operandIn $
        operandsOf (banks subject IntMap.!) supportBank (body subject)
    order' = blockOrder (Graph.order (body subject))
    sectionOf (block, pieces) =
      ( block,
        Section
          { joined = phis (bodies (body subject) V.! block),
            following = nub (toList (leave (bodies (body subject) V.! block))),
            steps = [accessOf step | Does step <- pieces]
          }
      )

honest :: Subject -> Bool
honest Subject {..} = and (V.izipWith agrees kinds (nodes body))
  where
    agrees _ Bool (Node (Alias; Phi _) values) = all holds values
    agrees _ Bool (Node Select (_ : values)) = all holds values
    agrees _ _ _ = True
    holds = \case
      Ref number -> kinds V.! number == Bool
      Word value -> value < 2
      Truth _ -> True

accessOf :: Row -> Access
accessOf Row {..} = Access [item | Item item _ _ <- given] target

part ::
  Subject -> [Int] -> (Value -> Operand) -> Int -> Maybe (Int, [Piece])
part subject@Subject {body} found operand block = do
  rows <- traverse (row subject found operand) (code (bodies body V.! block))
  pure (block, Label (block, 0) : map Does (concat rows) <> ending)
  where
    ending = departing body operand block

row :: Subject -> [Int] -> (Value -> Operand) -> Int -> Maybe [Row]
row Subject {..} found operand number = case operation of
  (Alias; Negate; Absolute; Constant _ _; Extract _; Bound _) -> Just []
  Input (VerticalDirection; AlphaReference) -> Just []
  Input source -> one Received <$> received source <*> pure []
  IntNegate -> Just (one WholeMinus 0 (Literal 0 : values))
  Not -> Just (one Differing 0 (values <> [Literal maxBound]))
  ConstantAt slot -> Just (one Indexed (banks IntMap.! slot) values)
  Load Global width -> (\count -> one Loaded count values) <$> countOf width
  Finish variables ->
    Just $
      [ Row Given slot Nothing [value]
      | (variable, value) <- zip variables values,
        Just slot <- [IntMap.lookup variable results]
      ]
        <> [ Row Given slot Nothing [Literal value]
           | (slot, value) <- unwritten (IntMap.elems results)
           ]
  Texture sampling -> do
    let index = surfaceOf node sampling
    (form, given) <-
      pictured operand (found !! index, index) sampling (drop 1 (arguments node))
    Just (one Sampled form given)
  _ -> (\(action, detail) -> one action detail values) <$> plain operation
  where
    node = nodes body V.! number
    operation = op node
    values = map operand (arguments node)
    one action detail given = [Row {..}]
    target
      | resultType operation == Void = Nothing
      | otherwise = Just (number, vectorSize operation)
    countOf = \case
      Single -> Just 1
      Double -> Just 2
      Quad -> Just 4
      _ -> Nothing

unwritten :: [Int] -> [(Int, Word32)]
unwritten written =
  [ (4 * target + index, if index == 3 then 0x3f800000 else 0)
  | target <- nub [place `div` 4 | place <- written, place < 32],
    index <- [0 .. 3],
    4 * target + index `notElem` written
  ]

received :: Source -> Maybe Int
received = \case
  Varying slot Perspective Center -> Just slot
  Varying slot Linear Center -> Just (slot + 128)
  VertexAttribute index component -> Just (256 + 4 * index + component)
  VertexIndex -> Just 0
  InstanceIndex -> Just 1
  FragmentPosition axis -> Just (2 + axis)
  FrontFacing -> Just 6
  _ -> Nothing

departing :: Graph -> (Value -> Operand) -> Int -> [Piece]
departing graph operand block = case leave (bodies graph V.! block) of
  Halt -> [plainly Stop []]
  Goto next -> going next
  Fork chosen one two ->
    plainly Skip [operand chosen, Mark (block, 1)]
      : going one
        <> (Label (block, 1) : going two)
  Choose value choices ->
    [ plainly Case [operand value, Plain wanted, Mark (block, index)]
    | (index, (wanted, _)) <- cases choices
    ]
      <> going (snd (last choices))
      <> concat
        [Label (block, index) : going next | (index, (_, next)) <- cases choices]
  where
    cases = zip [1 ..] . init
    plainly action given = Does Row {detail = 0, target = Nothing, ..}
    going next =
      map
        Does
        ( copies
            (V.length (nodes graph) + 1024 * block)
            operand
            (edges graph block next)
        )
        <> [plainly Jump [Mark (next, 0)]]

edges :: Graph -> Int -> Int -> [(Int, Value)]
edges graph from to =
  [ (number, value)
  | number <- phis (bodies graph V.! to),
    (before, value) <- zip into (arguments (nodes graph V.! number)),
    before == from
  ]
  where
    into = predecessors (Graph.order graph) V.! to

copies :: Int -> (Value -> Operand) -> [(Int, Value)] -> [Row]
copies fresh operand pairs
  | any crossing moves =
      [move to value | (to, (_, value)) <- zip [fresh ..] moves]
        <> [move number (Item to 0 0) | (to, (number, _)) <- zip [fresh ..] moves]
  | otherwise = map (uncurry move) moves
  where
    moves =
      [ (number, value)
      | (number, from) <- pairs,
        let value = operand from,
        value /= Item number 0 0
      ]
    move number value = Row Move 0 (Just (number, 1)) [value]
    crossing (number, value) = case value of
      Item from _ _ -> from /= number && any ((== from) . fst) moves
      _ -> False

straightened :: [Piece] -> [Piece]
straightened = \case
  Does Row {action = Jump, given = [Mark wanted]} : rest
    | wanted `elem` [label | Label label <- takeWhile isLabel rest] ->
        straightened rest
  piece : rest -> piece : straightened rest
  [] -> []
  where
    isLabel = \case
      Label _ -> True
      Does _ -> False

encode :: IntMap Int -> [Piece] -> Maybe ByteString
encode registers pieces
  | size + Map.size literals > 0xffff = Nothing
  | otherwise =
      Just . Lazy.toStrict . toLazyByteString . foldMap word32LE $
        concatMap line rows <> map fst (sortOnValue literals)
  where
    rows = [found | Does found <- pieces]
    size = 4 * sum (map rowsOf rows)
    rowsOf found = (length (given found) + 4) `div` 4
    labels = Map.fromList (snd (foldl' note (0, []) pieces))
    note (at, known) = \case
      Label label -> (at, (label, at) : known)
      Does found -> (at + rowsOf found, known)
    literals =
      Map.fromList
        (zip (nub' [value | found <- rows, Literal value <- given found]) [0 ..])
    nub' = Map.keys . Map.fromList . map (,())
    sortOnValue = map (\(value, index) -> (value, index :: Int)) . Map.toAscList
    line found@Row {..} =
      take (4 * rowsOf found) (headOf found : map word given <> repeat 0)
    headOf Row {..} =
      fromIntegral (fromEnum action)
        .|. fromIntegral (maybe 0 ((registers IntMap.!) . fst) target) `shiftL` 8
        .|. fromIntegral detail `shiftL` 20
    word value = case value of
      Item number component _ ->
        flagsOf value .|. fromIntegral (registers IntMap.! number + component)
      Bank bank index _ -> flagsOf value .|. banked bank index
      Literal bits -> banked ownBank (size + literals Map.! bits)
      Plain bits -> bits
      Mark label -> fromIntegral (labels Map.! label)
    banked bank index =
      bit 29 .|. fromIntegral bank `shiftL` 16 .|. fromIntegral index
