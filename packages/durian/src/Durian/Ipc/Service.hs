{-# LANGUAGE DerivingVia #-}

module Durian.Ipc.Service
  ( Call (arguments),
    Event,
    Input (..),
    Output (..),
    Reply (..),
    Service (..),
    answer,
    arg,
    bytes,
    deferred,
    failure,
    fill,
    filling,
    flag,
    invoke,
    move,
    object,
    output,
    service,
    u32,
  )
where

import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.State.Strict (get, state)
import Data.ByteString qualified as BS
import Data.ByteString.Builder
import Data.ByteString.Builder.Prim (primFixed)
import Data.ByteString.Builder.Prim.Internal (fixedPrim)
import Data.IntMap.Strict qualified as IntMap
import Data.Monoid (First (..))
import Data.Semigroup (Max (..))
import Durian.Common
import Durian.Ipc.Message (Buffer (..), Message (..))
import Durian.Kernel.Handler
import Durian.Native.System.Kernel (Object, Thread, addHandle)
import Durian.Native.System.Memory (readGuest, writeGuest)
import Foreign (Storable, poke, sizeOf)
import GHC.Generics (Generic, Generically (..))

data Service = Service
  { name :: String,
    commands :: Commands Call,
    close :: IO ()
  }

data Call = Call
  { inputs, outputs :: [Buffer],
    arguments :: Ptr Word8,
    offset :: Int
  }

data Reply = Reply
  { status :: Max Word32,
    payload :: Builder,
    copies, moves :: [Word32],
    objects :: [Service],
    release :: First (Ptr Thread -> IO ())
  }
  deriving stock (Generic)
  deriving (Semigroup, Monoid) via Generically Reply

newtype Input = Input Buffer

newtype Output = Output Buffer

type Event = Ptr Object

service :: String -> [Commands Call] -> Service
service name entries = Service name (IntMap.unions entries) (pure ())

invoke :: Service -> Word32 -> Message -> Ptr Word8 -> Maybe (IO Reply)
invoke target command Message {inputs, outputs} arguments =
  answered <$> IntMap.lookup (fromIntegral command) target.commands
  where
    answered run = fst <$> run Call {offset = 0, ..}

answer :: Reply -> Call -> IO Reply
answer reply _ = pure reply

failure :: Word32 -> Reply
failure code = mempty {status = Max code}

bytes :: Builder -> Reply
bytes contents = mempty {payload = contents}

u32 :: Word32 -> Reply
u32 = bytes . word32LE

flag :: Bool -> Reply
flag = u32 . fromIntegral . fromEnum

move :: Word32 -> Reply
move handle' = mempty {moves = [handle']}

object :: Service -> Reply
object child = mempty {objects = [child]}

deferred :: (Ptr Thread -> IO ()) -> Reply
deferred run = mempty {release = First (Just run)}

arg :: (Storable a) => Call -> Int -> IO a
arg call = peekByteOff call.arguments
{-# INLINE arg #-}

output :: Call -> Int -> Buffer
output call index = first (drop index call.outputs)

first :: [Buffer] -> Buffer
first = fromMaybe (Buffer 0 0) . listToMaybe

fill :: Buffer -> ByteString -> IO ()
fill (Buffer at len) =
  void . writeGuest at . BS.take (fromIntegral len)

filling :: ByteString -> a -> Output -> IO a
filling contents reply (Output to) = reply <$ fill to contents

instance Source Call where
  type Outcome Call = Reply
  seek offset call = call {offset}
  {-# INLINE seek #-}
  load = aligned (.offset) \call -> peekByteOff call.arguments
  {-# INLINE load #-}
  store value = pure (bytes (primFixed (fixedPrim size write) value))
    where
      size = sizeOf value
      write new pointer = poke (castPtr pointer) new
  {-# INLINE store #-}
  refuse = pure . failure

instance Parameter Call Call where
  parameter = get

instance Parameter Call Input where
  parameter = state \Call {inputs, ..} ->
    (Input (first inputs), Call {inputs = drop 1 inputs, ..})

instance Parameter Call Output where
  parameter = state \Call {outputs, ..} ->
    (Output (first outputs), Call {outputs = drop 1 outputs, ..})

instance Parameter Call ByteString where
  parameter = do
    Input (Buffer at len) <- parameter
    fromMaybe BS.empty <$> lift (readGuest at len)

instance Result Call Reply where
  result = pure

instance Result Call Builder where
  result = pure . bytes

instance Result Call ByteString where
  result = result . byteString

instance Result Call Service where
  result = pure . object

instance Result Call Event where
  result shared =
    (\handle' -> mempty {copies = [handle']}) <$> lift (addHandle shared)
