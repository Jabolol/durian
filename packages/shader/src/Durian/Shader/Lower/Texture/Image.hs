module Durian.Shader.Lower.Texture.Image where

import Durian.Shader.Lower.Common
import Durian.Shader.Lower.Memory (widthOf)
import Durian.Shader.Lower.Texture.Lookup

surface :: (Decoded) => Surface
surface = case field 33 3 of
  0 -> Surface Line False
  1 -> Surface Texels False
  2 -> Surface Line True
  3 -> Surface Plane False
  4 -> Surface Plane True
  _ -> Surface Volume False

access ::
  (Decoded, Staged) => Bool -> Query -> [Value] -> Build Value
access bindless wanted values = do
  handle <- reach bindless registerC
  (_, found) <- resolved handle surface
  place <- traverse (getRegisterAt registerA) [0 .. count - 1]
  layer <-
    whenever (layers surface) (halfOf (getRegisterAt registerA count))
  fold
    (Texture (Sampling shape wanted Centered False (elementOf found wanted)))
    (handle : place ++ layer ++ values)
  where
    count = coordinates (kind surface)
    shape = Shape (kind surface) (layers surface) False

elementOf :: Component -> Query -> Component
elementOf found = \case
  ImageLoad format -> stored format
  ImageStore format -> stored format
  ImageAtomic _ Signed -> SintComponent
  ImageAtomic _ Unsigned -> UintComponent
  _ -> found
  where
    stored = \case
      Formatted -> found
      Raw (Byte Signed; Short Signed) -> SintComponent
      Raw _ -> UintComponent

loadImage,
  storeImage,
  atomicImage,
  exchangeImage,
  reduceImage ::
    (Decoded, Staged) => Build ()
loadImage = do
  result <- access (not (on 51)) (ImageLoad format) []
  traverse (\index -> unary (Extract index) result) wanted
    >>= setRegisters target
  where
    (format, wanted)
      | on 52 = (Raw width, [0 .. wordCount width - 1])
      | otherwise = (Formatted, maskAt 20)
    width = widthOf (field 20 3)
storeImage = do
  values <- traverse (getRegisterAt target) [0 .. count - 1]
  void $
    access
      (not (on 51))
      (ImageStore format)
      (take 4 (values ++ repeat zero))
  where
    (format, count)
      | on 52 = (Raw width, wordCount width)
      | otherwise = (Formatted, 4)
    width = widthOf (field 20 3)
atomicImage
  | size `elem` [0, 1, 6],
    code <= fromEnum AtomicExchange = do
      amount <- getRegister registerB
      access detached (ImageAtomic (toEnum code) sign) [amount] >>= store
  | otherwise = unsupported "image atomic size"
  where
    code = field 29 4
    sign = if size == 1 then Signed else Unsigned
    size
      | detached = field 36 3
      | on 54 = 0
      | otherwise = field 51 3
exchangeImage = do
  expected <- getRegisterAt registerB 0
  wanted <- getRegisterAt registerB 1
  access detached (ImageAtomic AtomicCompare Unsigned) [expected, wanted]
    >>= store
reduceImage = do
  amount <- getRegister target
  void (access (not (on 51)) (ImageAtomic (choice 24 3) sign) [amount])
  where
    sign = if field 20 3 == 1 then Signed else Unsigned

detached :: (Decoded) => Bool
detached = field 51 13 `elem` [0x1d4e, 0x1d5a] || field 56 8 == 0xeb
