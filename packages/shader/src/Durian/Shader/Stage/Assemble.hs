module Durian.Shader.Stage.Assemble (Assembled, assemble) where

import Data.IntMap.Strict qualified as IntMap
import Data.Map.Strict qualified as Map
import Durian.Shader.Air.Container
import Durian.Shader.Air.Module
import Durian.Shader.Emit
import Durian.Shader.Emit.Memory (Memory (..))
import Durian.Shader.Emit.Surface
import Durian.Shader.Emit.Texture (Place (..))
import Durian.Shader.Emit.Value
import Durian.Shader.Graph (Graph)
import Durian.Shader.Guest.Header (localBytes)
import Durian.Shader.Lower.Common (Plan (..))
import Durian.Shader.Stage.Assemble.Layout
import Durian.Shader.Stage.Assemble.Parameter (numbered)
import Durian.Shader.Stage.Assemble.Support (table)
import Durian.Shader.Translation (Function)

type Assembled = (Packaged, Function)

assemble :: Wrapper -> Graph -> Assembled
assemble wrapper original =
  ( Packaged
      { packagedStage = planStage (plan wrapper),
        packagedInputs = attributeForms wrapper,
        packagedCode =
          bitcode (entryFor wrapper layout) (bodyFor wrapper layout)
      },
    functionFor wrapper layout
  )
  where
    layout = layoutOf wrapper original

bodyFor :: Wrapper -> Layout -> Emit ()
bodyFor wrapper layout = do
  written <- whenUsed (`elem` [OutputAt, StoreOutputAt]) (table 256)
  scratch <-
    whenUsed touchesLocal $
      reread (Pointer 0 I8) (table (max 4 ((bytes + 3) `div` 4)))
  expected <- whenUsed exchanges (cell I32)
  texels <- whenUsed exchangesTexels (cell (Many 4 I32))
  hooks <- prologue wrapper (uses layout)
  places <- traverse placed (slots layout)
  emitGraph
    Names
      { constantPlaces = IntMap.fromDistinctAscList places,
        texturePlace = placeOf layout texels,
        memory = Memory {..},
        ..
      }
    (types layout)
    (graph layout)
  where
    bytes = localBytes (header (plan wrapper))
    whenUsed wants act = if uses layout wants then act else nil I32
    placed (slot, _, kind) = (slot,) <$> held kind (argument (numbered "c" slot))

touchesLocal :: Op -> Bool
touchesLocal = \case
  Load Local _; Store Local _ -> True
  _ -> False

exchanges, exchangesTexels :: Op -> Bool
exchanges = \case
  Atomically action _ -> loops action
  _ -> False
exchangesTexels = \case
  Texture Sampling {query = ImageAtomic action _} -> loops action
  _ -> False

loops :: Atomic -> Bool
loops = (`elem` [AtomicIncrement, AtomicDecrement, AtomicCompare])

placeOf :: Layout -> Operand -> Node -> Sampling -> Emit Place
placeOf layout texelCell node sampling = do
  surface <- argument (numbered "t" index)
  pure Place {sampler = whole index >>= samplerAt, ..}
  where
    (index, access) =
      known Map.! (textureKey (graph layout) node, textureTypeOf sampling)
    known =
      Map.fromDistinctAscList
        [ ((Just handle, kind), (place, way))
        | (place, ((handle, kind), way)) <- zip [0 ..] (images layout)
        ]

samplerAt :: Operand -> Emit Operand
samplerAt index = do
  samplers <- argument "samplers"
  recalled [samplers, index] $
    load samplerHandle 4 (offset samplerHandle samplers index)
