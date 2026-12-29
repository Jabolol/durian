module Durian.Native.Cpu (probeHypervisor) where

import Foreign.C.Types (CBool (..))

foreign import ccall safe "durian_probe_hypervisor"
  c_probeHypervisor :: IO CBool

probeHypervisor :: IO Bool
probeHypervisor = (/= 0) <$> c_probeHypervisor
