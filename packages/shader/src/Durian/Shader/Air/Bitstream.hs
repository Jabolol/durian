{-# LANGUAGE LinearTypes #-}
{-# LANGUAGE QualifiedDo #-}

module Durian.Shader.Air.Bitstream
  ( Bits,
    written,
    word,
    record,
    recordOf,
    text,
    block,
    counted,
    blob,
  )
where

import Control.Functor.Linear qualified as Control
import Control.Monad.Borrow.Pure
import Data.Bits ((.&.), (.|.))
import Data.ByteString qualified as BS
import Data.ByteString.Internal (ByteString (BS))
import Data.ByteString.Unsafe (unsafeIndex)
import Data.Vector.Generic.Mutable.Growable.Linear.Borrow.Unrestricted qualified as Growing
import Data.Vector.Storable qualified as S
import Foreign (castForeignPtr)
import Prelude.Linear (unur)

type Sheet = Growing.GrowableVector S.Vector Word32

data Pen α where
  Pen :: !Word64 -> !Int -> Mut α Sheet %1 -> Pen α

type Stroke = forall α. Pen α %1 -> BO α (Pen α)

newtype Bits = Bits Stroke

instance Semigroup Bits where
  Bits first <> Bits second = Bits \pen -> first pen Control.>>= second
  {-# INLINE (<>) #-}

instance Monoid Bits where
  mempty = Bits Control.pure
  {-# INLINE mempty #-}

written :: Bits -> ByteString
written (Bits stroke) = BS (castForeignPtr start) (4 * count)
  where
    (start, count) = S.unsafeToForeignPtr0 (unur (linearly drawn))

    drawn :: Linearly %1 -> Ur (S.Vector Word32)
    drawn linear = runBO linear Control.do
      (sheet, lent) <- borrowLinearlyM (Growing.withCapacity 8192)
      Pen _ _ sheet' <- stroke (Pen 0 0 sheet)
      () <- Control.pure (consume sheet')
      pureAfter (Growing.toVector (reclaim lent))

fixed :: Int -> Word64 -> Bits
fixed width value = Bits (draw width value)
{-# INLINE fixed #-}

draw :: Int -> Word64 -> Stroke
draw width value (Pen bits used sheet)
  | total < 32 = Control.pure (Pen joined total sheet)
  | otherwise = flushed joined total sheet
  where
    total = used + width
    joined = bits .|. value `unsafeShiftL` used
{-# INLINE draw #-}

flushed :: Word64 -> Int -> Mut α Sheet %1 -> BO α (Pen α)
flushed bits used sheet = Control.do
  sheet' <- Growing.push (fromIntegral bits) sheet
  Control.pure (Pen (bits `unsafeShiftR` 32) (used - 32) sheet')
{-# NOINLINE flushed #-}

word :: Word32 -> Bits
word = fixed 32 . fromIntegral

variable :: Int -> Word64 -> Stroke
variable width value pen
  | value < more = draw width value pen
  | otherwise =
      draw width (value .&. (more - 1) .|. more) pen
        Control.>>= variable width (value `unsafeShiftR` (width - 1))
  where
    more = 1 `unsafeShiftL` (width - 1)

number :: Word64 -> Stroke
number value pen
  | value < 1024 = draw width chunks pen
  | otherwise = variable 6 value pen
  where
    (width, chunks) = if value < 32 then (6, value) else (12, paired)
    paired =
      value .&. 31 .|. 32 .|. (value `unsafeShiftR` 5) `unsafeShiftL` 6
{-# INLINE number #-}

align :: Bits
align = Bits \(Pen bits used sheet) ->
  if used == 0
    then Control.pure (Pen 0 0 sheet)
    else draw (32 - used) 0 (Pen bits used sheet)

record :: Int -> [Word64] -> Bits
record = recordOf id

recordOf :: forall item. (item -> Word64) -> Int -> [item] -> Bits
recordOf field code items = Bits \pen ->
  heading code (length items) pen Control.>>= go items
  where
    go :: [item] -> Stroke
    go [] (Pen bits used sheet) = Control.pure (Pen bits used sheet)
    go (item : rest) pen = number (field item) pen Control.>>= go rest
{-# INLINE recordOf #-}

text :: Int -> ByteString -> Bits
text code content =
  Bits (heading code (BS.length content)) <> bytes number content

bytes :: (Word64 -> Stroke) -> ByteString -> Bits
bytes stroke content = Bits (go 0)
  where
    go :: Int -> Stroke
    go place (Pen bits used sheet)
      | place == BS.length content = Control.pure (Pen bits used sheet)
      | otherwise =
          stroke
            (fromIntegral (unsafeIndex content place))
            (Pen bits used sheet)
            Control.>>= go (place + 1)
{-# INLINE bytes #-}

heading :: Int -> Int -> Stroke
heading code count pen =
  draw 2 3 pen
    Control.>>= number (fromIntegral code)
    Control.>>= number (fromIntegral count)

block :: Int -> Bits -> Bits
block code content = framed code 2 (content <> fixed 2 0)

framed :: Int -> Word64 -> Bits -> Bits
framed code width content =
  fixed 2 1
    <> Bits (variable 8 (fromIntegral code))
    <> fixed 4 width
    <> align
    <> counted id (content <> align)

counted :: (Int -> Int) -> Bits -> Bits
counted measure (Bits fill) = Bits \(Pen bits used sheet) -> Control.do
  (Ur place, sheet') <- Growing.size sheet
  opened <- Growing.push 0 sheet'
  Pen bits' used' filled <- fill (Pen bits used opened)
  (Ur end, filled') <- Growing.size filled
  Pen bits' used'
    Control.<$> Growing.unsafeWrite
      place
      (fromIntegral (measure (end - place - 1)))
      filled'

blob :: Int -> ByteString -> Bits
blob code content =
  framed code 3 $
    fixed 3 2
      <> fixed 5 2
      <> fixed 1 1
      <> fixed 8 1
      <> fixed 1 0
      <> fixed 3 5
      <> fixed 3 4
      <> Bits (number (fromIntegral (BS.length content)))
      <> align
      <> bytes (draw 8) content
      <> align
      <> fixed 3 0
