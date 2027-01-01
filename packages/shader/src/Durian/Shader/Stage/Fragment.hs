module Durian.Shader.Stage.Fragment (compileFragment) where

import Durian.Shader.Stage.Common
import Durian.Shader.Stage.Fragment.Input
import Durian.Shader.Stage.Fragment.Output
import Durian.Shader.Stage.Raster

compileFragment ::
  Environment -> Bool -> Header -> Flow -> Attempt ([Group], Assembled)
compileFragment environment half header flow = do
  graph <- program plan
  let found = groupsOf header graph
      received = Reception {groups = if half then universal else found, ..}
  case filter (not . isUniversal) found of
    others@(_ : _) | half -> Left (Unsupported 0 (show others))
    _ -> pure (found, assemble (wrapper received (aimed graph)) graph)
  where
    plan = Plan {planStage = FragmentStage, leadingFlow = Nothing, ..}
    outputs' = outputsOf header
    finalVariables = outputRegisters outputs'
    alphaVariable = listToMaybe (colours outputs') >>= lookup 3 . snd
    aimed graph
      | half = environment {targets = [aimOf outputs' graph]}
      | otherwise = environment
    wrapper received given =
      Wrapper
        { outputs = fragmentResults given outputs',
          aim = componentAt given 0,
          qualities = [Text "early_fragment_tests" | earlyTests environment],
          inputs = fragmentInputs received,
          helpers = [Support | half],
          attributesRead = [],
          attributeForms = [],
          played = if half then performance outputs' else Nothing,
          prologue = fragmentHooks received \values ->
            when half discardUnpatched
              >> leaveFragment given outputs' values,
          ..
        }

discardUnpatched :: Emit ()
discardUnpatched = do
  never <- hiddenZero ./= 0
  parts <-
    concat
      <$> traverse (\group -> argument (groupName group) >>= spread 4) universal
  total <- real 0 >>= \start -> foldM (.+) start parts
  odd' <- testReal Equal total (real 1)
  both <- never .& odd'
  whenever both (run Acting "air.discard_fragment" [])
