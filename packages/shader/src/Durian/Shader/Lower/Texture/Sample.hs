module Durian.Shader.Lower.Texture.Sample where

import Durian.Shader.Environment (TextureKind (..))
import Durian.Shader.Ir.Operands
import Durian.Shader.Lower.Common
import Durian.Shader.Lower.Texture.Lookup

data Parameters = Parameters
  { image :: !Value,
    found :: !(Operands [Value]),
    amount :: ![Value],
    final :: ![Value]
  }

parameters ::
  (Decoded, Staged) =>
  Bool -> Bool -> [Value -> Build [Value]] -> Build Parameters
parameters bindless leveled shifts = do
  spot <- located
  image <- reach bindless registerB
  amount <- whenever leveled (extra 0)
  parts <- zipWithM (\index part -> extra index >>= part) [moved ..] shifts
  final <- whenever (on 50) (extra (moved + length shifts))
  pure Parameters {found = spot {offsets = concat parts}, ..}
  where
    extra = getRegisterAt registerB . (+ fromEnum bindless)
    moved = fromEnum leveled

levelOf :: (Staged) => Int -> [Value] -> (Level, [Value])
levelOf mode amount = case mode of
  1 -> fixed
  (2; 6) -> (if implicit then Biased else Explicit, amount)
  (3; 7) -> (Explicit, amount)
  _ -> if implicit then (Automatic, []) else fixed
  where
    implicit = inStage FragmentStage
    fixed = (Explicit, [zero])

sample, gather :: (Decoded, Staged) => Int -> Bool -> Build ()
sample start bindless
  | on (start + 3) = unsupported "level of detail clamp"
  | otherwise = do
      Parameters {..} <-
        parameters
          bindless
          (mode `elem` [2, 3, 6, 7])
          [smallOffsets 0 4 (coordinates (kind surfaceOf)) | on (start - 1)]
      let (level, detail) = levelOf mode amount
      perform surfaceOf (Sample level) image found {reference = final, detail}
        >>= storeMasked (on 50)
  where
    mode = field start 3
gather start bindless = do
  Parameters {..} <- parameters bindless False case field start 2 of
    0 -> []
    1 -> [smallOffsets 0 8 (coordinates (kind surfaceOf))]
    2 -> replicate 2 (smallOffsets 0 8 4)
    _ -> [const (pure [])]
  perform
    surfaceOf
    (Gather (field (start + 2) 2))
    image
    found {reference = final}
    >>= storeMasked False

fetch, sampleGradient :: (Decoded, Staged) => Bool -> Build ()
fetch bindless = do
  Parameters {..} <-
    parameters
      bindless
      leveled
      [smallOffsets 0 4 (coordinates kind) | on 35]
  perform
    (Surface shape layers)
    Fetch
    image
    found {detail = take 1 (final <> amount <> [zero])}
    >>= storeMasked False
  where
    Surface {..} = surfaceOf
    leveled = on 55
    shape
      | on 50 = Multisampled
      | kind == Line && not layers && not leveled = Texels
      | otherwise = kind
sampleGradient bindless = do
  handle <- reach bindless registerA
  place <- traverse (getRegisterAt registerA . (+ first)) [0 .. count - 1]
  packed <- getRegisterAt registerA (first + count)
  layer <- whenever layers (slice Unsigned 0 layerBits packed)
  detail <- traverse (getRegisterAt registerB) [0 .. 2 * count - 1]
  offsets <- if on 35 then smallOffsets layerBits 4 count packed else pure []
  limit <-
    whenever limited $
      binary
        Multiply
        (unary (IntToFloat Unsigned) (slice Unsigned 20 12 packed))
        (float (1 / 256))
  perform
    surfaceOf
    (Sample Gradient)
    handle
    none {place, layer, detail, offsets, limit}
    >>= storeMasked False
  where
    Surface {..} = surfaceOf
    first = fromEnum bindless
    count = coordinates kind
    limited = on 50
    layerBits = if limited then 12 else 16

queryLevel :: (Decoded, Staged) => Bool -> Build ()
queryLevel bindless = do
  spot <- located
  handle <- reach bindless registerB
  result <- perform surfaceOf {layers = False} Lod handle spot {layer = []}
  parts <- for (maskAt 31) \case
    0 -> halfOf (fixedPoint Signed 1 result)
    1 -> fixedPoint Unsigned 0 result
    _ -> pure zero
  setRegisters target parts

fixedPoint :: Sign -> Int -> Value -> Build Value
fixedPoint sign index result =
  unary
    (FloatToInt sign)
    (binary Multiply (unary (Extract index) result) (float 256))

queryShape :: (Decoded, Staged) => Bool -> Build ()
queryShape bindless = do
  handle <- reach bindless registerA
  amount <- getRegisterAt registerA (fromEnum bindless)
  case field 22 6 of
    1 -> do
      surface <- maybe (Surface Plane False) known <$> kindOf handle
      perform surface Size handle none {detail = [amount]}
        >>= storeMasked False
    2 -> do
      result <- perform (Surface Multisampled False) Samples handle none
      setRegisters
        target
        [if index == 2 then result else Word 1 | index <- maskAt 31]
    mode -> unsupported ("texture query " ++ show mode)
  where
    known (TextureKind dimension arrayed _) = Surface dimension arrayed
