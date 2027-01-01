module Durian.Service.System.Settings
  ( language,
    settings,
    systemSettings,
  )
where

import Data.ByteString qualified as BS
import Durian.Service.Common

languages :: [Word64]
languages =
  readAt 0
    <$> ["ja", "en-US", "fr", "de", "it", "es", "zh-CN", "ko", "nl", "pt"]
      <> ["ru", "zh-TW", "en-GB", "fr-CA", "es-419"]
      <> ["zh-Hans", "zh-Hant", "pt-BR"]

language :: Word64
language = readAt 0 "en-US"

settings :: Service
settings =
  service
    "set"
    [ 0 ~> language,
      1 ~> list 15,
      2 ~> languageAt,
      3 ~> word32 15,
      4 ~> word32 1,
      5 ~> list count,
      6 ~> word32 count,
      8 ~> False
    ]
  where
    count = fromIntegral (length languages)
    list size =
      filling
        (pack (foldMap word64LE (take (fromIntegral size) languages)))
        (word32 size)
    languageAt index =
      maybe (Left (Failure 0x4e269)) Right . listToMaybe $
        drop (fromIntegral (word32 index)) languages

systemSettings :: Service
systemSettings =
  service
    "set:sys"
    [ [3, 4] ~>> filling firmware (),
      23 ~> word32 0,
      [37, 38] ~>> Failure 0x1b669,
      62 ~> False
    ]
  where
    firmware =
      BS.pack [11, 0, 0, 0, 0, 0, 0, 0]
        <> field 0x20 "NX"
        <> field 0x40 ""
        <> field 0x18 "11.0.0"
        <> field 0x80 "11.0.0"
