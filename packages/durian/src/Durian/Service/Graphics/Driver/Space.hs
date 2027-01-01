module Durian.Service.Graphics.Driver.Space
  ( Space,
    newSpace,
    spaceFile,
  )
where

import Data.Map.Strict qualified as Map
import Durian.Kernel.Memory (Ranges, claim, occupy, removeRange)
import Durian.Native.Gpu.Driver (mapGpu, unmapGpu)
import Durian.Service.Common
import Durian.Service.Graphics.Driver.Device
import Durian.Service.Graphics.Driver.Memory

data Mapping = Mapping {source, size :: Word64, reserved :: Bool}

data Space = Space
  { memory :: Memory,
    taken :: IORef Ranges,
    mappings :: IORef (Map Word64 Mapping)
  }

newSpace :: Memory -> IO Space
newSpace memory = Space memory <$> newIORef mempty <*> newIORef mempty

smallStart, bigStart, bigEnd, bigPage :: Word64
smallStart = 0x4000000
bigStart = 0x400000000
bigEnd = 0xffe00000000
bigPage = 0x10000

regions :: ByteString
regions =
  pack $
    region 0x1000 smallStart bigStart <> region bigPage bigStart bigEnd
  where
    region page from to =
      foldMap word64LE [from, page, (to - from) `div` page]

spaceFile :: Space -> File
spaceFile space =
  device
    [ [0x01, 0x09] ~>> (),
      0x02 ~> allocate,
      0x03 ~> discard,
      0x05 ~> unmapBuffer,
      0x06 ~> mapBuffer space,
      0x08 ~> (At @8 (word64 0x30), (regions, Inline regions)),
      0x14 ~> traverse_ @[] (remap space)
    ]
  where
    vacate base size = modifyIORef' space.taken (removeRange base size)
    allocate (pages, unit) flags (At wanted :: At 0x10 Word64) = do
      let page = fromIntegral (word32 unit)
          size = fromIntegral (word32 pages) * page
      At @0x10
        <$> if testBit (word32 flags) 0
          then wanted <$ modifyIORef' space.taken (occupy wanted size)
          else claimPages space page (max page wanted) size
    discard base ((pages, page) :: Pair) = do
      let size = fromIntegral pages * fromIntegral page
          outside key _ = key < base || key >= base + size
      modifyIORef' space.mappings (Map.filterWithKey outside)
      unmapGpu base size
      vacate base size
    unmapBuffer base = do
      found <- Map.lookup base <$> readIORef space.mappings
      for_ found \mapping -> do
        unmapGpu base mapping.size
        modifyIORef' space.mappings (Map.delete base)
        when mapping.reserved (vacate base mapping.size)

claimPages :: Space -> Word64 -> Word64 -> Word64 -> IO Word64
claimPages space page =
  claim space.taken (if page >= bigPage then bigStart else smallStart)

mapBuffer ::
  Space ->
  Pair ->
  Pair ->
  (Word64, Word64) ->
  At 0x20 Word64 ->
  Attempt (At 0x20 Word64)
mapBuffer space (flags, _) (handle, page) (inside, wanted) (At offset)
  | testBit flags 8 =
      readIORef space.mappings >>= known remapped . Map.lookup offset
  | otherwise =
      allocation space.memory handle >>= known \found -> do
        let size = if wanted == 0 then found.size else wanted
            unit = if page == 0 then found.alignment else fromIntegral page
            source = found.address + inside
            reserved = not (testBit flags 0)
        base <-
          if reserved
            then claimPages space unit (max unit bigPage) size
            else pure offset
        mapGpu base source size
        base <$ modifyIORef' space.mappings (Map.insert base Mapping {..})
  where
    known run = maybe (pure (Left badParameter)) (fmap (Right . At) . run)
    remapped mapping =
      offset <$ mapGpu (offset + inside) (mapping.source + inside) wanted

remap :: Space -> ((Word16, Word16), (Pair, Pair)) -> IO ()
remap space (_, ((handle, inside), (offset, pages))) =
  allocation space.memory handle >>= \case
    Just found
      | handle /= 0 ->
          mapGpu base (found.address + fromIntegral inside * bigPage) size
    _ -> unmapGpu base size
  where
    base = fromIntegral offset * bigPage
    size = fromIntegral pages * bigPage
