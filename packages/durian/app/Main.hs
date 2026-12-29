module Main (main) where

import Data.Maybe (fromMaybe)
import Durian.Native.Cpu (probeHypervisor)
import Durian.Native.Gpu (probeGpu)

main :: IO ()
main = do
  hypervisor <- probeHypervisor
  gpu <- probeGpu
  putStrLn ("hypervisor: " <> if hypervisor then "yes" else "no")
  putStrLn ("gpu: " <> fromMaybe "none" gpu)
