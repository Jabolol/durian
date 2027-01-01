module Durian.Shader.Air.Instruct.Branch where

import Durian.Shader.Air.Code

jump :: Label -> Emit ()
jump label = effect 11 [To label]

branch :: Operand -> Label -> Label -> Emit ()
branch condition yes no
  | yes == no = jump yes
  | otherwise = effect 11 [To yes, To no, Use condition]

choose :: Operand -> Label -> [(Operand, Label)] -> Emit ()
choose value other choices = do
  number <- kindNumber I32
  effect 12 $
    [Plain number, Use value, To other]
      <> concat [[Exact wanted, To label] | (wanted, label) <- choices]

meet :: Kind -> [(Label, Operand)] -> Emit Operand
meet kind incoming = do
  joint <- newJoint
  join joint kind <* arrive joint incoming

whenever :: Operand -> Emit () -> Emit ()
whenever condition act = do
  inside <- newLabel
  after <- newLabel
  branch condition inside after
  begin inside
  aside act
  jump after
  begin after

detour ::
  Kind ->
  (Label -> Label -> Emit ()) ->
  Emit Operand ->
  Emit Operand ->
  Emit Operand
detour kind split other act = do
  before <- here
  inside <- newLabel
  after <- newLabel
  split inside after
  begin inside
  value <- act
  from <- here
  jump after
  begin after
  missing <- other
  meet kind [(before, missing), (from, value)]

looping ::
  Kind -> Operand -> (Operand -> Emit (Operand, Operand)) -> Emit Operand
looping kind first step = do
  before <- here
  again <- newLabel
  after <- newLabel
  jump again
  begin again
  joint <- newJoint
  found <- join joint kind
  (done, next) <- step found
  from <- here
  arrive joint [(before, first), (from, next)]
  branch done after again
  found <$ begin after

leaveWith :: Operand -> Emit ()
leaveWith value = effect 10 [Use value]

quit :: Emit ()
quit = effect 10 []
