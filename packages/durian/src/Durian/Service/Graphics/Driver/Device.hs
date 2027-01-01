module Durian.Service.Graphics.Driver.Device
  ( File (..),
    Inline (..),
    Pair,
    Request (offset),
    badParameter,
    device,
    perform,
  )
where

import Control.Applicative ((<|>))
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.State.Strict (get, gets, modify')
import Data.ByteString qualified as BS
import Data.ByteString.Unsafe (unsafePackCStringLen)
import Data.IntMap.Strict qualified as IntMap
import Data.Semigroup (Max (..))
import Durian.Service.Common
import Foreign (allocaBytes, fillBytes, pokeByteOff)
import Numeric (showHex)

data File = File
  { commands :: Commands Request,
    eventAt :: Word32 -> IO (Maybe Event),
    shut :: IO ()
  }

data Request = Request
  { memory :: Ptr Word8,
    room, offset :: Int,
    inline, extra :: ByteString
  }

newtype Inline = Inline ByteString

type Pair = (Word32, Word32)

device :: [Commands Request] -> File
device entries =
  File (IntMap.unions entries) (const (pure Nothing)) (pure ())

badParameter :: Failure
badParameter = Failure 4

perform ::
  File ->
  Word32 ->
  ByteString ->
  ByteString ->
  IO (Word32, ByteString, ByteString)
perform file code contents inline =
  allocaBytes (room + slack) \memory -> do
    fillBytes (memory `plusPtr` room) 0 slack
    pokeBytes memory 0 contents
    (Max status, Request {extra}) <-
      fromMaybe unknown (found 0xffff <|> found 0xff) $
        Request {offset = 0, extra = "", ..}
    (status,,extra) <$> BS.packCStringLen (castPtr memory, room)
  where
    room = BS.length contents
    slack = 16
    found mask = IntMap.lookup (fromIntegral (code .&. mask)) file.commands
    unknown given =
      (mempty, given)
        <$ warn ("unknown ioctl " <> showHex (code .&. 0xffff) "")

instance Source Request where
  type Outcome Request = Max Word32
  seek offset request = request {offset}
  load = aligned (.offset) \Request {..} at ->
    peekByteOff memory (min room at)
  store value =
    mempty <$ aligned (.offset) \Request {..} at ->
      value <$ pokeByteOff memory (min room at) value
  refuse = pure . Max

instance Parameter Request ByteString where
  parameter =
    get >>= \Request {..} ->
      lift . unsafePackCStringLen $
        (memory `plusPtr` offset, max 0 (room - offset))

instance Parameter Request Inline where
  parameter = gets \request -> Inline request.inline

instance (Parameter Request a) => Parameter Request [a] where
  parameter = do
    value <- parameter
    request <- get
    if request.offset > request.room
      then pure []
      else (value :) <$> parameter

instance Result Request ByteString where
  result new = do
    Request {..} <- get
    let fitting = BS.take (room - offset) new
    lift (pokeBytes memory offset fitting)
    mempty <$ modify' (seek (offset + BS.length new))

instance Result Request Inline where
  result (Inline extra) = mempty <$ modify' \request -> request {extra}
