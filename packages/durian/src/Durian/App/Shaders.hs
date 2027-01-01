module Durian.App.Shaders (serveShaders) where

import Control.Exception (SomeException, handle)
import Durian.Common (forever)
import Durian.Native.Gpu.Shader
import Durian.Shader

serveShaders :: IO ()
serveShaders = forever do
  Request {..} <- nextRequest
  handle @SomeException (failShader number False . show) $
    case translate environment <$> stages of
      Nothing -> failShader number False "no code"
      Just (Left problem) ->
        failShader number (needsTable problem) (show problem)
      Just (Right translation) -> finishShader number translation
  where
    needsTable = \case
      MissingJumpTable _ -> True
      _ -> False
