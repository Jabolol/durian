module Durian.Kernel.Call (answerCall) where

import Control.Monad.Trans.State.Strict (StateT (..), evalStateT)
import Data.Semigroup (Max (..))
import Durian.Common
import Durian.Emulator
import Durian.Format.Program (Permission (..))
import Durian.Kernel.Handler
import Durian.Kernel.Memory
import Durian.Native.System.Kernel
import Durian.Native.System.Memory
import Foreign (pokeArray, pokeByteOff, pokeElemOff)
import Numeric (showHex)

data Registers = Registers {start :: Ptr Word64, next :: Int}

instance Source Registers where
  type Outcome Registers = Max Word32
  seek next registers = registers {next}
  load = StateT \Registers {..} ->
    (,Registers {next = next + 1, ..}) <$> peekByteOff start (8 * next)
  store value = StateT \registers ->
    (mempty, registers) <$ pokeByteOff registers.start 8 value
  refuse = pure . Max

instance Parameter Registers Permission where
  parameter = allowed <$> load
    where
      allowed permission
        | permission `elem` [ReadOnly, ReadWrite, ReadExecute] = permission
        | otherwise = NoAccess

answerCall :: Emulator -> Word32 -> Ptr Word64 -> IO ()
answerCall emulator number registers = do
  Max code <- evalStateT (call emulator number) (Registers registers 0)
  pokeElemOff registers 0 (fromIntegral code)

call :: Emulator -> Word32 -> StateT Registers IO (Max Word32)
call emulator = \case
  0x01 -> result (setHeapSize emulator)
  0x02 -> result (protect emulator)
  (0x03; 0x14) -> result ()
  0x04 -> result (mapMemory emulator)
  0x05 -> result \target source size -> do
    unmapRange emulator target size
    protect emulator source size ReadWrite
  0x06 -> result (queryMemory emulator)
  0x13 -> result mapShare
  0x15 -> result createTransfer
  0x29 -> result (getInfo emulator)
  0x2c -> result \address size ->
    mapFresh emulator address (Range size Alias ReadWrite)
  0x2d -> result (unmapRange emulator)
  number ->
    result $
      unsupported <$ warn ("unknown system call " <> showHex number "")
  where
    purpose = Shared
    mapShare share address size permission =
      handleTag share >>= \case
        Nothing -> pure (Left (Failure 0xe401))
        Just offset ->
          Right <$> mapRange emulator address offset Range {..}

unsupported :: Failure
unsupported = Failure 0xf001

heapBase, heapLimit, heapOffset :: Word64
heapBase = 0x2000000000
heapLimit = 0x140000000
heapOffset = 0x40000000

setHeapSize :: Emulator -> At 1 Word64 -> Attempt Word64
setHeapSize emulator (At size)
  | size .&. 0x1fffff /= 0 || size > heapLimit =
      pure (Left (Failure 0xca01))
  | otherwise = do
      old <- readIORef emulator.heapSize
      when (size > old) $
        mapRange emulator (heapBase + old) (heapOffset + old) $
          Range (size - old) Heap ReadWrite
      when (size < old) $
        unmapRange emulator (heapBase + size) (old - size)
      Right heapBase <$ writeIORef emulator.heapSize size

protect :: Emulator -> Word64 -> Word64 -> Permission -> IO ()
protect emulator address size permission = do
  (_, range) <- findRange address <$> readIORef emulator.ranges
  protectRange emulator address (Range size range.purpose permission)

mapMemory :: Emulator -> Word64 -> Word64 -> Word64 -> IO ()
mapMemory emulator target source size = do
  aliasPages target source size ReadWrite
  protect emulator source size NoAccess
  record emulator target (Range size Stack ReadWrite)

queryMemory ::
  Emulator -> Word64 -> At 2 Word64 -> Attempt Word64
queryMemory emulator output (At address) = do
  (start, Range size (Purpose purpose) (Permission permission)) <-
    findRange address <$> readIORef emulator.ranges
  guestPointer output 0x28 >>= \case
    Nothing -> pure (Left (Failure 0xd401))
    Just pointer ->
      Right 0
        <$ pokeArray
          pointer
          [start, size, purpose, fromIntegral permission, 0]

createTransfer :: At 1 Word64 -> IO Word64
createTransfer (At address) = do
  transfer <- createShare address
  fromIntegral <$> addHandle transfer <* releaseObject transfer

getInfo :: Emulator -> At 1 Word64 -> Attempt Word64
getInfo emulator (At kind) = case kind of
  0 -> known 0xf
  1 -> known 0xfffffffff0000000
  (2; 3) -> known 0x1000000000
  4 -> known heapBase
  5 -> known heapLimit
  (6; 21) -> known 0xcd500000
  (7; 22) -> Right . (+ 0x8000000) <$> readIORef emulator.heapSize
  (8; 11; 16; 17; 20; 28) -> known 0
  (10; 0xf0000002) -> Right <$> guestTicks
  12 -> known codeBase
  13 -> known 0x7ff8000000
  14 -> known stackBase
  15 -> known 0x80000000
  18 -> known 0x0100000000010000
  _ -> Left unsupported <$ warn ("unknown info " <> show kind)
  where
    known = pure . Right
