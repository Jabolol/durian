{-# LANGUAGE CApiFFI #-}

module Durian.Shader.Air.Container (Packaged (..), container) where

import Data.ByteString qualified as BS
import Data.ByteString.Builder
import Data.ByteString.Internal (unsafeCreate)
import Data.ByteString.Lazy qualified as Lazy
import Data.ByteString.Unsafe (unsafeUseAsCStringLen)
import Data.List (zipWith4)
import Durian.Shader.Air.Module.Entry (entryName)
import Durian.Shader.Ir.Type (Stage)
import Foreign (Ptr)
import Foreign.C (CChar)

data Packaged = Packaged
  { packagedStage :: !Stage,
    packagedInputs :: ![(ByteString, Int, Word8)],
    packagedCode :: !ByteString
  }

foreign import capi unsafe "CommonCrypto/CommonDigest.h CC_SHA256"
  digestInto :: Ptr CChar -> Word32 -> Ptr Word8 -> IO (Ptr Word8)

digest :: ByteString -> ByteString
digest bytes = unsafeCreate 32 \output ->
  unsafeUseAsCStringLen bytes \(input, size) ->
    void (digestInto input (fromIntegral size) output)

container :: [Packaged] -> ByteString
container functions = BS.concat (header : sections)
  where
    header =
      strict $
        foldMap word32LE [0x424c544d, 0x00028001, 0x81000009, 0x0003001b]
          <> foldMap wide (headerSize + sum sizes : places)
    sections = listing : attributes <> map (const nothing) functions <> codes
    attributes = map attributeList functions
    codes = map packagedCode functions
    listing =
      strict $
        word32LE (fromIntegral (length functions))
          <> mconcat
            (zipWith4 entry functions (startsOf attributes) [0, 8 ..] (startsOf codes))
          <> end
    sizes =
      [ BS.length listing,
        total attributes,
        BS.length nothing * length functions,
        total codes
      ]
    places =
      concat
        . zipWith (\start size -> [start, size]) (scanl (+) headerSize sizes)
        $ BS.length listing - 8 : drop 1 sizes
    total = sum . map BS.length
    startsOf = scanl (+) 0 . map BS.length

headerSize :: Int
headerSize = 88

entry :: Packaged -> Int -> Int -> Int -> Builder
entry Packaged {..} public private place =
  counted $
    tag "NAME" (byteString (entryName packagedStage) <> word8 0)
      <> tag "TYPE" (word8 (fromIntegral (fromEnum packagedStage)))
      <> tag "HASH" (byteString (digest packagedCode))
      <> tag "OFFT" (foldMap wide [public, private, place])
      <> tag "VERS" (foldMap word16LE [2, 9, 3, 2])
      <> tag "MDSZ" (wide (BS.length packagedCode))
      <> end

attributeList :: Packaged -> ByteString
attributeList Packaged {packagedInputs = []} = nothing
attributeList Packaged {packagedInputs = list} =
  strict . counted $
    tag "VATT" (count <> foldMap named list)
      <> tag "VATY" (count <> foldMap (\(_, _, kind) -> word8 kind) list)
      <> end
  where
    count = word16LE (fromIntegral (length list))
    named (name, place, _) =
      byteString name <> word8 0 <> word16LE (0x8000 + fromIntegral place)

strict :: Builder -> ByteString
strict = Lazy.toStrict . toLazyByteString

wide :: Int -> Builder
wide = int64LE . fromIntegral

counted :: Builder -> Builder
counted inner = word32LE (fromIntegral (BS.length body) + 4) <> byteString body
  where
    body = strict inner

nothing :: ByteString
nothing = strict (word32LE 8 <> end)

end :: Builder
end = string7 "ENDT"

tag :: String -> Builder -> Builder
tag name inner =
  string7 name <> word16LE (fromIntegral (BS.length body)) <> byteString body
  where
    body = strict inner
