module Durian.Shader.Stage.Assemble.Parameter where

import Data.ByteString.Char8 qualified as Char8
import Durian.Shader.Air.Module
import Durian.Shader.Emit.Surface
import Durian.Shader.Emit.Value
import Durian.Shader.Translation

numbered :: ByteString -> Int -> ByteString
numbered name place = name <> Char8.pack (show place)

formed :: ByteString -> [Note]
formed form = [Text "air.arg_type_name", Text form]

named :: ByteString -> ByteString -> [Note]
named form name = formed form <> [Text "air.arg_name", Text name]

builtin :: ByteString -> Kind -> ByteString -> ByteString -> Parameter
builtin note kind form name =
  Parameter name kind Granted (Text note : formed form)

wordInput :: ByteString -> ByteString -> Parameter
wordInput note = builtin note I32 "uint"

instanceInputs :: [Parameter]
instanceInputs =
  [ wordInput "air.instance_id" "instanceIndex",
    wordInput "air.base_instance" "baseInstance"
  ]

laneInputs :: ((Op -> Bool) -> Bool) -> [Parameter]
laneInputs uses =
  [wordInput "air.thread_index_in_simdgroup" "lane" | uses lanes]
    <> [wordInput "air.thread_index_in_quadgroup" "quadLane" | uses quads]
  where
    lanes = \case
      Input LaneIndex; LaneMask _ -> True
      _ -> False
    quads = \case
      SwizzledAdd _ -> True
      _ -> False

buffer ::
  Grant -> ByteString -> Int -> Kind -> ByteString -> Int -> Parameter
buffer grant name size kind form place =
  Parameter name (Pointer space kind) grant $
    Text "air.buffer" : placed region place <> measured size size form
  where
    region@(_, space) = case grant of
      WritableBuffer -> ("air.read_write", 1)
      _ -> constantSpace

constantSpace :: (ByteString, Int)
constantSpace = ("air.read", 2)

placed :: (ByteString, Int) -> Int -> [Note]
placed (way, space) place =
  located place <> [Text way, Text "air.address_space", Number space]

located :: Int -> [Note]
located place = [Text "air.location_index", Number place, Number 1]

measured :: Int -> Int -> ByteString -> [Note]
measured size align form =
  [ Text "air.arg_type_size",
    Number size,
    Text "air.arg_type_align_size",
    Number align
  ]
    <> formed form

helper :: Binding -> Int -> Parameter
helper binding place = case binding of
  Support -> support place
  Samplers -> samplerTable place
  Ram -> buffer WritableBuffer "ram" 1 I8 "uchar" place
  Pages -> buffer ReadableBuffer "pages" 4 I32 "uint" place
  Vertices -> buffer ReadableBuffer "vertices" 16 (Many 4 I32) "uint4" place

samplerTable :: Int -> Parameter
samplerTable place =
  Parameter "samplers" (Pointer 2 samplerHandle) ReadableBuffer $
    Text "air.indirect_buffer"
      : placed constantSpace place
        <> [Text "air.struct_type_info", Notes members]
        <> measured 8 8 "Sampler"
  where
    members =
      map Number [0, 8, 0]
        <> [ Text "sampler",
             Text "s",
             Text "air.indirect_argument",
             Notes $
               [Number 0, Text "air.sampler"]
                 <> located 0
                 <> named "sampler" "s"
           ]

support :: Int -> Parameter
support place =
  Parameter "support" (Pointer 2 (Many 4 F32)) (Structured 80) $
    [Text "air.buffer", Text "air.buffer_size", Number 80]
      <> placed constantSpace place
      <> [Text "air.struct_type_info", Notes (concatMap noted members)]
      <> measured 80 16 "Support"
  where
    noted (at, size, form, name) =
      [Number at, Number size, Number 0, Text form, Text name]
    members =
      [ (0, 16, "float4", "viewport"),
        (16, 16, "float4", "fragmentTransform"),
        (32, 4, "float", "yDirection"),
        (36, 4, "float", "pointSize"),
        (40, 4, "float", "alphaReference"),
        (44, 4, "uint", "hiddenZero"),
        (48, 4, "uint", "firstVertex"),
        (52, 4, "uint", "verticesPerInstance"),
        (56, 4, "uint", "instanceCount"),
        (60, 4, "uint", "baseVertex"),
        (64, 16, "uint4", "draw")
      ]

surfaceParameter :: Int -> TextureType -> Access -> Parameter
surfaceParameter place kind access =
  Parameter (numbered "t" place) (surfaceHandle (textureShape kind)) Granted $
    Text "air.texture"
      : located place
        <> [Text ("air." <> accessName access)]
        <> formed (surfaceName kind access)
