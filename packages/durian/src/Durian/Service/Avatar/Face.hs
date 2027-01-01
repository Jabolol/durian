module Durian.Service.Avatar.Face (faces) where

import Data.Bits (testBit)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder
import Data.IORef (atomicModifyIORef', newIORef)
import Data.List (find, findIndex)
import Data.Word (Word32)
import Durian.Ipc.Service
import Durian.Kernel.Handler (Commands, (~>))
import Durian.Service.Avatar.Face.Record
import Durian.Service.Pack

faces :: IO Service
faces = do
  counter <- newIORef 0
  let next = atomicModifyIORef' counter \number -> (number + 1, number)
      open = answer (object (service "mii database" (database next)))
  pure (service "mii" [0 ~> open, 1 ~> open])

database :: IO Int -> [Commands Call]
database next =
  [ 0 ~> answer (flag False),
    1 ~> answer (flag False),
    2 ~> fmap (u32 . total) . chosen,
    3 ~> list (\(origin, record) -> record <> pack (word32LE origin)),
    4 ~> list snd,
    5 ~> fmap latest . given,
    6 ~> \call -> do
      gender <- arg call 4 :: IO Word32
      number <- next
      pure . made $
        if gender > 1 then number else 2 * number + fromIntegral gender,
    7 ~> \call -> made . fromIntegral <$> (arg call 0 :: IO Word32),
    21 ~> \call -> do
      record <- given call
      pure $
        maybe
          (failure notFound)
          (u32 . fromIntegral)
          (findIndex (sameFace record) stored),
    22 ~> answer mempty
  ]
  where
    made = bytes . byteString . face
    total = fromIntegral . length
    list element call = do
      records <- map element <$> chosen call
      fill (output call 0) (BS.concat records)
      pure (u32 (total records))
    latest record = case find (sameFace record) stored of
      Nothing -> failure notFound
      Just known
        | known == record -> failure notUpdated
        | otherwise -> bytes (byteString known)

chosen :: Call -> IO [(Word32, ByteString)]
chosen call = do
  sources <- arg call 0 :: IO Word32
  pure $
    [(0, record) | testBit sources 0, record <- stored]
      <> [(1, face number) | testBit sources 1, number <- [0 .. 5]]

given :: Call -> IO ByteString
given call = pack . foldMap word64LE <$> mapM (arg call) [0, 8 .. faceSize - 8]

stored :: [ByteString]
stored = [face 0]

sameFace :: ByteString -> ByteString -> Bool
sameFace record = (== BS.take 0x10 record) . BS.take 0x10

notUpdated, notFound :: Word32
notUpdated = 0x67e
notFound = 0x87e
