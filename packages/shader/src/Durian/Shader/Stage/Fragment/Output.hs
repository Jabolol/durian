module Durian.Shader.Stage.Fragment.Output where

import Data.IntMap.Strict qualified as IntMap
import Data.Vector qualified as V
import Durian.Shader.Graph.Typing (typesOf)
import Durian.Shader.Stage.Common

data Outputs = Outputs
  { colours :: ![(Int, [(Int, Int)])],
    coverageRegister :: ![Int],
    depthRegister :: ![Int]
  }

outputsOf :: Header -> Outputs
outputsOf header =
  Outputs
    { colours =
        [ (target, [(part, base + part) | part <- parts])
        | (base, (target, parts)) <- zip [0, 4 ..] enabled
        ],
      coverageRegister = [after | writesCoverage header],
      depthRegister = [after + 1 | writesDepth header]
    }
  where
    enabled =
      filter
        (not . null . snd)
        [(target, filter (isWritten target) [0 .. 3]) | target <- [0 .. 7]]
    isWritten target part = testBit (targetWord header) (target * 4 + part)
    after = 4 * length enabled

outputRegisters :: Outputs -> [Int]
outputRegisters Outputs {..} =
  concatMap (map snd . snd) colours <> coverageRegister <> depthRegister

fragmentResults :: Environment -> Outputs -> [Result]
fragmentResults given Outputs {..} =
  map target colours
    <> [ Result F32 . Notes $
           [Text "air.depth", Text "air.depth_qualifier", Text "air.any"]
             <> named "float" "depth"
       | _ <- depthRegister
       ]
    <> [ Result I32 (Notes (Text "air.sample_mask" : named "uint" "coverage"))
       | _ <- coverageRegister
       ]
  where
    target (place, _) =
      Result (Many 4 (kindOf (componentType component))) . Notes $
        [Text "air.render_target", Number place, Number 0]
          <> named (componentName component 4) (numbered "color" place)
      where
        component = componentAt given place

aimOf :: Outputs -> Graph -> Component
aimOf Outputs {..} graph = case colours of
  (0, _) : _ | not (null reached), all integral reached -> UintComponent
  _ -> FloatComponent
  where
    types = typesOf graph
    integral number = types V.! number `elem` [Uint, Sint]
    reached =
      [ number
      | Node {op = Finish _, arguments = Ref number : _} <- toList (nodes graph)
      ]

componentAt :: Environment -> Int -> Component
componentAt given target =
  fromMaybe FloatComponent (listToMaybe (drop target (targets given)))

leaveFragment :: Environment -> Outputs -> Outcome -> Emit ()
leaveFragment given found@Outputs {..} values
  | null results = quit
  | otherwise = do
      shades <- traverse colour colours
      depth <- traverse (outcomeOr values Float 0) depthRegister
      coverage <- traverse (outcomeOr values Uint 0) coverageRegister
      built (outputsKind results) (shades <> depth <> coverage) >>= leaveWith
  where
    results = fragmentResults given found
    colour (target, parts) =
      traverse (shade parts element') [0 .. 3] >>= gathered (kindOf element')
      where
        element' = componentType (componentAt given target)
    shade parts element' index = case lookup index parts of
      Just register -> outcomeOr values element' 0 register
      Nothing ->
        constantAs
          element'
          (if index == 3 && element' == Float then 0x3f800000 else 0)

performance :: Outputs -> Maybe (IntMap Int)
performance Outputs {..}
  | null coverageRegister =
      Just . IntMap.fromList $
        [ (register, 4 * target + part)
        | (target, parts) <- colours,
          (part, register) <- parts
        ]
          <> map (,32) depthRegister
  | otherwise = Nothing
