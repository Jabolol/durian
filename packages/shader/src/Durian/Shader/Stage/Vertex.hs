module Durian.Shader.Stage.Vertex (compileVertex) where

import Data.IntMap.Strict qualified as IntMap
import Data.IntSet qualified as IntSet
import Durian.Shader.Stage.Common
import Durian.Shader.Stage.Raster
import Durian.Shader.Stage.Vertex.Attribute

compileVertex ::
  Environment ->
  Bool ->
  [Group] ->
  Maybe Flow ->
  Header ->
  Flow ->
  Attempt Assembled
compileVertex environment half groups leadingFlow header flow
  | half,
    any (`IntSet.member` written) ([25, 26] <> clipWords environment) =
      Left (Unsupported 0 "other results in a half")
  | otherwise = do
      graph <- program plan
      let used = attributesOf header graph
      pure $
        assemble
          Wrapper
            { outputs = map fst fields,
              aim = FloatComponent,
              qualities = [],
              inputs =
                if half
                  then const (vertexInput : instanceInputs)
                  else inputsOf used,
              helpers = Support : if half then [Ram, Pages, Vertices] else [],
              attributesRead = used,
              attributeForms =
                [attributeForm environment index | not half, index <- used],
              played =
                if half
                  then
                    Just (IntMap.fromList [(outputVariable slot, slot) | slot <- [27 .. 79]])
                  else Nothing,
              prologue = attributeHooks (source used) used (leaveRaster fields),
              ..
            }
          graph
  where
    plan = Plan {planStage = VertexStage, alphaVariable = Nothing, ..}
    written = writtenOutputs flow
    finalVariables =
      map outputVariable $
        rasterWords environment written groups
          <> [27 | half, 27 `IntSet.member` written]
    fields = rasterFields environment half written groups
    vertexInput = wordInput "air.vertex_id" "vertexIndex"
    inputsOf used uses =
      map (attributeParameter environment) used
        <> [vertexInput | uses (== Input VertexIndex)]
        <> concat [instanceInputs | uses (== Input InstanceIndex)]
    source used
      | half = do
          fetched <- fetchAttributes used
          pure \case
            VertexAttribute index component -> fetched index component
            input' -> attributeSource environment input'
      | otherwise = pure (attributeSource environment)
