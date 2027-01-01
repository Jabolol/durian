module Durian.Shader.Stage.Program where

import Data.IntMap.Strict qualified as IntMap
import Data.IntSet qualified as IntSet
import Durian.Shader.Environment (Attempt, Environment (..))
import Durian.Shader.Graph
import Durian.Shader.Graph.Build
import Durian.Shader.Graph.Fold (fold)
import Durian.Shader.Graph.Optimize (optimize)
import Durian.Shader.Guest.Decode
  ( Instruction (..),
    Opcode (..),
    bits,
    extend,
  )
import Durian.Shader.Guest.Flow
import Durian.Shader.Ir
import Durian.Shader.Lower (lower)
import Durian.Shader.Lower.Common
  ( Context (..),
    Plan (..),
    condition,
    getPredicate,
    getRegister,
    outputVariable,
    setVariable,
  )

program :: Plan -> Attempt Graph
program plan@Plan {..} =
  runBuild shape 0 (traverse_ build (blockOrder shape)) >>= optimize
  where
    whole = maybe id joinFlows leadingFlow flow
    before = maybe 0 blockCount leadingFlow
    shape =
      orderOf
        (blockCount whole)
        (maybe [] (toList . exit) . (`IntMap.lookup` blocks whole))
    context =
      Context
        { carried = maybe IntSet.empty writtenOutputs leadingFlow,
          leading = False,
          promoted = canPromote whole,
          indirectOutputs = hasIndirectOutputs flow,
          ..
        }
    build block = fill block do
      when (block == 0) (prepare context)
      let Block body end = blocks whole IntMap.! block
      traverse_ (lower context {leading = block < before}) body
      beginInstruction 0 (Truth True)
      depart context end

prepare :: Context -> Build ()
prepare Context {plan = Plan {..}, indirectOutputs} = do
  beginInstruction 0 (Truth True)
  for_ ones \slot -> setVariable (outputVariable slot) (float 1)
  when indirectOutputs $
    for_ ones \slot -> fold StoreOutputAt [Word (fromIntegral slot), float 1]
  where
    ones =
      [ slot
      | planStage == VertexStage,
        slot <- map (subtract (outputVariable 0)) finalVariables,
        slot >= 28,
        slot < 256,
        slot `rem` 4 == 3
      ]

depart :: Context -> Leave Guard Int Int -> Build Exit
depart Context {plan = plan@Plan {..}, indirectOutputs} = \case
  Halt -> do
    alphaTested plan
    values <- traverse final finalVariables
    Halt <$ fold (Finish finalVariables) values
  Goto next -> pure (Goto next)
  Fork guard' one two -> do
    chosen <- getPredicate (guardPredicate guard') (guardInverted guard')
    code <- condition (guardCondition guard')
    (\holds -> Fork holds one two) <$> fold BoolAnd [chosen, code]
  Choose register choices -> (`Choose` choices) <$> getRegister register
  where
    final variable
      | indirectOutputs,
        variable >= outputVariable 0 =
          fold OutputAt [Word (fromIntegral (variable - outputVariable 0))]
      | otherwise = readVariable variable

alphaTested :: Plan -> Build ()
alphaTested Plan {..} =
  for_ tests \(variable, relation) -> do
    alpha <- readVariable variable
    reference <- fold (Input AlphaReference) []
    passed <- fold (Compare relation) [alpha, reference]
    failed <- fold BoolNot [passed]
    when (failed /= Truth False) (void (fold Discard [failed]))
  where
    tests = (,) <$> alphaVariable <*> alphaTest environment

wordsOf :: [Opcode] -> Flow -> [Word64]
wordsOf wanted flow =
  [ word instruction
  | block <- IntMap.elems (blocks flow),
    instruction <- instructions block,
    opcode instruction `elem` wanted
  ]

writtenOutputs :: Flow -> IntSet
writtenOutputs flow
  | hasIndirectOutputs flow = IntSet.fromDistinctAscList [0 .. 255]
  | otherwise =
      IntSet.fromList
        [ bits 20 10 w `div` 4 + index
        | w <- wordsOf [Ast] flow,
          index <- [0 .. bits 47 2 w]
        ]

hasIndirectOutputs :: Flow -> Bool
hasIndirectOutputs flow = any ((/= 255) . baseRegister) (wordsOf [Ast] flow)

baseRegister :: Word64 -> Int
baseRegister = bits 8 8

canPromote :: Flow -> Bool
canPromote flow = all fixed (wordsOf [Ldl, Stl] flow)
  where
    fixed w =
      baseRegister w == 255
        && bits 48 3 w >= (4 :: Int)
        && place >= 0
        && place < (0x4000 :: Int)
        && place `rem` 4 == 0
      where
        place = extend 24 (bits 20 24 w)
