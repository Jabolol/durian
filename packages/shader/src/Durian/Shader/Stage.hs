module Durian.Shader.Stage (translate) where

import Data.ByteString qualified as BS
import Durian.Shader.Air.Container (container)
import Durian.Shader.Guest.Flow (readFlow)
import Durian.Shader.Stage.Common
import Durian.Shader.Stage.Fragment
import Durian.Shader.Stage.Raster (universal)
import Durian.Shader.Stage.Vertex
import Durian.Shader.Translation (Translation (..))

translate :: Environment -> Stages -> Attempt Translation
translate given =
  fmap finished . \case
    Half code -> do
      (header, flow) <- parsed given code
      pure <$> case stageNumber header of
        1 -> compileVertex given True universal Nothing header flow
        5 -> snd <$> compileFragment given True header flow
        _ -> Left (Unsupported 0 "a half of another stage")
    Render Pipeline {others = _ : _} ->
      Left (Unsupported 0 "tessellation and geometry")
    Render Pipeline {..} -> do
      pixel <-
        traverse (parsed given) fragment
          >>= traverse (uncurry (compileFragment given False))
      leading <- traverse (parsed given) vertexA
      (header, flow) <- parsed given vertexB
      vertex <-
        compileVertex
          given
          False
          (foldMap fst pixel)
          (snd <$> leading)
          header
          flow
      pure (vertex : maybeToList (snd <$> pixel))

parsed :: Environment -> ByteString -> Attempt (Header, Flow)
parsed given code =
  (,)
    <$> parseHeader code
    <*> readFlow (jumpTables given) (BS.drop headerSize code)

finished :: [Assembled] -> Translation
finished parts = Translation (container (map fst parts)) (map snd parts)
