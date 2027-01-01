module Durian.Shader.Emit.Texture.Image where

import Durian.Shader.Emit.Memory (Cell (..), exchange)
import Durian.Shader.Emit.Texture.Request
import Durian.Shader.Emit.Value
import Durian.Shader.Ir.Operands (extras)

storeTexel :: (Requested) => Emit Operand
storeTexel = do
  at <- position Uint
  among <- layers
  colour <- amounts >>= texels
  level <- numbers [0 | flat /= Texels]
  end <- mode
  whole 0
    <* run
      Writing
      ("air.write_" <> family <> typed)
      ([target, at] <> among <> [colour] <> level <> end)

amounts :: (Requested) => Emit [Operand]
amounts = traverse (ask valueAs elementType) (part extras)

imageAtomic :: (Requested) => Atomic -> Emit Operand
imageAtomic action = do
  at <- position Uint
  among <- layers
  still <- motionless
  given <- amounts
  relaxed <- numbers [0]
  end <- mode
  let cell' = texelPlace ([target, at] <> among <> still) relaxed end
  case given of
    [wanted, amount] -> compared (swapped cell' wanted amount) wanted
    [amount] ->
      exchange
        cell'
        (if elementType == Sint then Signed else Unsigned)
        action
        amount
    _ -> whole 0

texelPlace :: (Requested) => [Argument] -> [Argument] -> [Argument] -> Cell
texelPlace start relaxed end =
  Cell
    { found = first (acted "load" texelKind relaxed),
      direct = \name amount -> do
        colour <- splat amount
        first (acted (spelled name) texelKind (colour : relaxed)),
      swapped = \seen wanted -> do
        (_, before) <- splat seen
        colour <- splat wanted
        store 5 cell' before
        done <-
          acted "compare_exchange_weak" I1 $
            (Pointer 0 texelKind, cell') : colour : relaxed <> relaxed
        (done,) <$> first (load texelKind 5 cell')
    }
  where
    cell' = texelCell (ask spot)
    first vector = element vector 0
    splat = texels . replicate 4
    acted name result given =
      call
        Acting
        ("air.atomic_" <> name <> "_explicit_" <> family <> typed)
        result
        (start <> given <> end)
    spelled name = if name == "exchange" then name else "fetch_" <> name

compared :: Emit (Operand, Operand) -> Operand -> Emit Operand
compared swap wanted = do
  again <- newLabel
  after <- newLabel
  jump again
  begin again
  (done, seen) <- swap
  finished <- done .| (seen ./= wanted)
  branch finished after again
  seen <$ begin after
