{-# LANGUAGE LinearTypes #-}
{-# LANGUAGE QualifiedDo #-}

module Durian.Shader.Graph.Optimize where

import Control.Functor.Linear qualified as Control
import Control.Monad.Borrow.Pure
import Data.Functor.Const (Const (..))
import Data.Functor.Identity (Identity (..))
import Data.Vector qualified as V
import Data.Vector.Generic.Mutable.Linear.Borrow.Unrestricted qualified as Fixed
import Data.Vector.Unboxed qualified as U
import Durian.Shader.Borrow (inPlace)
import Durian.Shader.Environment (ShaderError)
import Durian.Shader.Graph
import Durian.Shader.Graph.Build
import Durian.Shader.Graph.Fold (fold)
import Durian.Shader.Ir

optimize :: Graph -> Either ShaderError Graph
optimize graph = do
  first <- resolved <$> refine (resolved graph)
  prune <$> if promising first then resolved <$> refine first else pure first

promising :: Graph -> Bool
promising graph =
  any (settled . leave) (bodies graph) || any ((== Alias) . op) (nodes graph)
  where
    settled = \case
      Fork (Truth _) _ _ -> True
      Choose (Word _) _ -> True
      _ -> False

resolved :: Graph -> Graph
resolved graph
  | V.null found =
      graph
        { nodes =
            V.map
              (\node -> node {arguments = map target (arguments node)})
              (nodes graph),
          bodies = V.map settle (bodies graph)
        }
  | otherwise = resolved graph {nodes = V.update (nodes graph) found}
  where
    found = V.imapMaybe trivial (nodes graph)
    trivial number = \case
      Node (Phi _) values ->
        (number,) <$> collapsed number (map target values)
      _ -> Nothing
    settle body =
      body
        { phis = filter ((/= Alias) . op . (nodes graph V.!)) (phis body),
          leave = runIdentity (decided (Identity . target) (leave body))
        }
    target value = case value of
      Ref number | Node Alias [next] <- nodes graph V.! number -> target next
      _ -> value

decided ::
  (Applicative f) =>
  (Value -> f Value) -> Exit -> f Exit
decided change = \case
  Fork value first second ->
    (\chosen -> Fork chosen first second) <$> change value
  Choose value choices -> (`Choose` choices) <$> change value
  end -> pure end

simplify :: Exit -> Exit
simplify end = case end of
  Fork (Truth True) first _ -> Goto first
  Fork (Truth False) _ second -> Goto second
  Fork _ first second | first == second -> Goto first
  Choose (Word value) choices -> maybe end Goto (lookup value choices)
  Choose _ [(_, target)] -> Goto target
  _ -> end

refine :: Graph -> Either ShaderError Graph
refine graph = runBuild fresh (V.length (nodes graph)) do
  pending <- concat <$> traverse rewrite (blockOrder fresh)
  for_ pending \(number, values) ->
    traverse current values >>= completePhi number
  where
    ends = V.map (simplify . leave) (bodies graph)
    fresh = orderOf (V.length ends) (toList . (ends V.!))

    rewrite block = do
      let body = bodies graph V.! block
      placed <- traverse (joint block) (phis body)
      fill block do
        traverse_ again (code body)
        decided current (ends V.! block)
      pure placed

    joint block number = do
      new <- placePhi block
      rename number (Ref new)
      let kept = predecessors fresh V.! block
          before = predecessors (order graph) V.! block
          values = arguments (nodes graph V.! number)
      pure (new, [value | (from, value) <- zip before values, from `elem` kept])

    again number = do
      let Node operation values = nodes graph V.! number
      traverse current values >>= fold operation >>= rename number

current :: Value -> Build Value
current (Ref number) = renamed number
current value = pure value

prune :: Graph -> Graph
prune graph =
  graph
    { bodies = V.map trim (bodies graph),
      nodes =
        V.imap
          (\number node -> if live U.! number then node else dead)
          (nodes graph)
    }
  where
    dead = Node Alias []
    live = reachable (nodes graph) (foldMap roots (bodies graph))
    trim body =
      body
        { phis = filter (live U.!) (phis body),
          code = filter (live U.!) (code body)
        }
    roots body =
      getConst (decided (Const . numbersIn . pure) (leave body))
        <> filter (isEffect . op . (nodes graph V.!)) (code body)

numbersIn :: [Value] -> [Int]
numbersIn values = [number | Ref number <- values]

reachable :: V.Vector Node -> [Int] -> U.Vector Bool
reachable nodes roots =
  inPlace (U.replicate (V.length nodes) False) (spread roots)
  where
    spread ::
      [Int] ->
      Mut α (Fixed.Vector U.Vector Bool) %1 ->
      BO α (Mut α (Fixed.Vector U.Vector Bool))
    spread [] seen = Control.pure seen
    spread (number : rest) seen = Control.do
      (Ur known, seen') <- Fixed.set number True seen
      if known
        then spread rest seen'
        else spread (numbersIn (arguments (nodes V.! number)) <> rest) seen'
