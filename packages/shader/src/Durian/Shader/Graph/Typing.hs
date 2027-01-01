{-# LANGUAGE LinearTypes #-}
{-# LANGUAGE QualifiedDo #-}

module Durian.Shader.Graph.Typing (Types, typesOf) where

import Control.Functor.Linear qualified as Control
import Control.Monad.Borrow.Pure
import Data.List (elemIndex)
import Data.Vector qualified as V
import Data.Vector.Generic.Mutable.Linear.Borrow.Unrestricted qualified as Fixed
import Data.Vector.Unboxed qualified as U
import Durian.Shader.Borrow (inPlace)
import Durian.Shader.Graph (Graph (..))
import Durian.Shader.Ir

type Types = V.Vector Type

choices :: [Type]
choices = [Float, Uint, Sint, Bool]

type Ballot = (Int, Type, Int)

typesOf :: Graph -> Types
typesOf graph = V.imap chosen results
  where
    results = V.map (resultType . op) (nodes graph)
    items = zip [0 ..] (V.toList (nodes graph))
    opened =
      V.zipWith
        (\node result -> result == Any && op node /= Alias)
        (nodes graph)
        results
    open = (opened V.!)
    leaders =
      leadersOf
        (V.length results)
        [ (number, source)
        | (number, node) <- items,
          open number,
          (Any, Ref source) <- needing node,
          open source
        ]
    votes =
      U.accum
        (+)
        (U.replicate (4 * V.length results) 0)
        [ (4 * leaders U.! number + index, weight)
        | (at, node) <- items,
          (number, kind, weight) <- ballots open results at node,
          Just index <- [elemIndex kind choices]
        ]
    chosen number = \case
      Any
        | open number ->
            choices !! U.maxIndex (U.slice (4 * leaders U.! number) 4 votes)
      Any -> Float
      result -> result

needing :: Node -> [(Type, Value)]
needing node = zip needs (arguments node)
  where
    Signature needs _ = signature (op node)

ballots :: (Int -> Bool) -> Types -> Int -> Node -> [Ballot]
ballots open results at node = extracted node <> concatMap ballot (needing node)
  where
    ballot = \case
      (Any, Truth _) | open at -> [(at, Bool, 1000000)]
      (Any, Ref source)
        | open at,
          not (open source) ->
            let kind = results V.! source
             in [(at, kind, if kind == Bool then 1000000 else 2)]
      (Any, _) -> []
      (needed, Ref source) | open source -> [(source, needed, 1)]
      _ -> []
    extracted = \case
      Node (Extract _) [Ref source]
        | Vector component <- results V.! source ->
            [(at, componentType component, 100)]
      _ -> []

type Forest = Fixed.Vector U.Vector Int

leadersOf :: Int -> [(Int, Int)] -> U.Vector Int
leadersOf count pairs = U.map settled joined
  where
    settled number
      | above == number = number
      | otherwise = settled above
      where
        above = joined U.! number
    joined = inPlace (U.enumFromN 0 count) (unite pairs)

    unite :: [(Int, Int)] -> Mut α Forest %1 -> BO α (Mut α Forest)
    unite [] forest = Control.pure forest
    unite ((one, two) : rest) forest = Control.do
      (Ur first, forest') <- find one forest
      (Ur second, forest'') <- find two forest'
      Fixed.unsafeWrite second first forest'' Control.>>= unite rest

    find :: Int -> Mut α Forest %1 -> BO α (Ur Int, Mut α Forest)
    find number forest = Control.do
      (Ur above, forest') <- Fixed.unsafeGet number forest
      if above == number
        then Control.pure (Ur number, forest')
        else Control.do
          (Ur top, forest'') <- find above forest'
          (Ur top,) Control.<$> Fixed.unsafeWrite number top forest''
