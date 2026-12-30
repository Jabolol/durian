module Durian.Native.Cpu
  ( withMachine,
    runCpu,
  )
where

import Control.Exception (bracket_)
import Foreign (Ptr, Storable (peek), Word32, Word64, alloca, withArrayLen)
import Foreign.C.Types (CSize (..))

foreign import ccall safe "durian_machine_create"
  c_machineCreate :: IO ()

foreign import ccall safe "durian_machine_destroy"
  c_machineDestroy :: IO ()

foreign import ccall safe "durian_cpu_run"
  c_cpuRun :: Ptr Word32 -> CSize -> Ptr Word32 -> Ptr Word64 -> IO ()

withMachine :: IO a -> IO a
withMachine = bracket_ c_machineCreate c_machineDestroy

runCpu :: [Word32] -> IO (Word32, Word64)
runCpu instructions = withArrayLen instructions $ \count codePtr ->
  alloca $ \exitPtr ->
    alloca $ \x0Ptr ->
      c_cpuRun codePtr (fromIntegral count) exitPtr x0Ptr
        >> (,) <$> peek exitPtr <*> peek x0Ptr
