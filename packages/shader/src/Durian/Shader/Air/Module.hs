module Durian.Shader.Air.Module
  ( Entry (..),
    Parameter (..),
    Grant (..),
    Result (..),
    entryName,
    outputsKind,
    bitcode,
  )
where

import Data.ByteString qualified as BS
import Data.Vector qualified as V
import Durian.Shader.Air.Bitstream
import Durian.Shader.Air.Code
import Durian.Shader.Air.Module.Entry
import Durian.Shader.Air.Module.Table

bitcode :: Entry -> Emit () -> ByteString
bitcode entry body =
  written $
    foldMap word [0x0b17c0de, 0, 20]
      <> counted (\count -> 4 * (count - 1)) (word 0xffffffff <> stream)
  where
    ((entrance, chapters), code) =
      runEmit (map parameterName (parameters entry)) $
        newLabel >>= begin >> body *> described entry
    stream =
      word 0xdec04342
        <> block 8 (sections entry entrance chapters code)
        <> blob 23 (BS.concat (nameOf entry : callees code))

sections :: Entry -> Int -> [(ByteString, [Int])] -> Code -> Bits
sections entry entrance chapters code =
  record 1 [2]
    <> block 17 (kindTable places code)
    <> block 10 (attributeGroups grants)
    <> block 9 (attributeLists grants)
    <> target
    <> declarations entry entrance code
    <> block 11 (constantTable code)
    <> block 15 (noteTable places code chapters)
    <> block 12 (definition places code)
  where
    places = placesOf code
    grants = map parameterGrant (parameters entry)

nameOf :: Entry -> ByteString
nameOf = entryName . entryStage

callees :: Code -> [ByteString]
callees = map fst . V.toList . routines

target :: Bits
target =
  text 2 "air64_v29-apple-macosx27.3.0"
    <> text
      3
      "e-p:64:64:64-i1:8:8-i8:8:8-i16:16:16-i32:32:32-i64:64:64-f32:32:32-f64:64:64-v16:16:16-v24:32:32-v32:32:32-v48:64:64-v64:64:64-v96:128:128-v128:128:128-v192:256:256-v256:256:256-v512:512:512-v1024:1024:1024-n8:16:32"

declarations :: Entry -> Int -> Code -> Bits
declarations entry entrance code =
  declared 0 (nameOf entry) entrance 0 8
    <> mconcat (zipWith called starts (V.toList (routines code)))
  where
    starts = scanl (+) (BS.length (nameOf entry)) (map BS.length (callees code))
    called start (name, (kind, family)) =
      declared start name kind 1 (fromEnum family + 1)
    declared start name kind outside attributes =
      recordOf
        fromIntegral
        8
        [start, BS.length name, kind, 0, outside, 0, attributes, 0, 0, 0]
