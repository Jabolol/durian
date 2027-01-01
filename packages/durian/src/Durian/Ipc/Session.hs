module Durian.Ipc.Session
  ( Sessions,
    closeSession,
    deliver,
    newSessions,
    openSession,
  )
where

import Data.ByteString.Builder
import Data.IntMap.Strict qualified as IntMap
import Data.Monoid (First (..))
import Data.Semigroup (Max (..))
import Durian.Common
import Durian.Ipc.Message (Message (..), readMessage, writeMessage)
import Durian.Ipc.Service
import Durian.Kernel.Pool
import Durian.Native.System.Kernel
import Foreign (pokeElemOff)

data Target = Single Service | Domain (IORef (IntMap Service))

data Sessions = Sessions {table :: Pool (IORef Target), traced :: Bool}

newSessions :: Bool -> IO Sessions
newSessions traced = (`Sessions` traced) <$> newPool

register :: Sessions -> Target -> IO Word32
register sessions target = do
  session <-
    newIORef target >>= add sessions.table >>= createSession . fromIntegral
  addHandle session <* releaseObject session

openSession :: Sessions -> Service -> IO Word32
openSession sessions = register sessions . Single

closeSession :: Sessions -> Word64 -> IO ()
closeSession sessions tag =
  remove sessions.table (fromIntegral tag) >>= traverse readIORef >>= \case
    Just (Single target) -> target.close
    _ -> pure ()

deliver ::
  Sessions -> Word64 -> Ptr Word64 -> Ptr Word8 -> Ptr Thread -> IO ()
deliver sessions tag registers block thread = do
  incoming <- readMessage block
  find sessions.table (fromIntegral tag) >>= \case
    Just session | incoming.kind /= closing -> do
      Reply {..} <-
        if incoming.kind == 5 || incoming.kind == 7
          then control sessions session incoming.body
          else request sessions session incoming
      writeMessage block copies moves incoming.received payload
      pokeElemOff registers 0 0
      fromMaybe finishRequest (getFirst release) thread
    _ -> pokeElemOff registers 0 0xf601 >> finishRequest thread
  where
    closing = 2

control :: Sessions -> IORef Target -> Ptr Word8 -> IO Reply
control sessions session body =
  headed <$> do
    command <- peekByteOff body 8 :: IO Word32
    target <- readIORef session
    case command of
      0 -> bytes (word32LE 1) <$ becomeDomain target
      3 -> pure (bytes (word16LE 0x8000))
      _ -> move <$> register sessions target
  where
    becomeDomain = \case
      Single target ->
        newIORef (IntMap.singleton 1 target)
          >>= writeIORef session . Domain
      Domain _ -> pure ()

headed :: Reply -> Reply
headed reply = reply {payload = header <> reply.payload}
  where
    header =
      word64LE 0x4f434653 <> word64LE (fromIntegral (getMax reply.status))

request :: Sessions -> IORef Target -> Message -> IO Reply
request sessions session incoming =
  readIORef session >>= \case
    Single target -> do
      reply <- headed <$> dispatch sessions target incoming incoming.body
      handles <- traverse (openSession sessions) reply.objects
      pure reply {moves = reply.moves <> handles}
    Domain members -> do
      reply <- headed <$> requestMember sessions members incoming
      identities <- traverse (adopt members) reply.objects
      let count = fromIntegral (length identities)
      pure
        reply
          { payload =
              foldMap word64LE [count, 0]
                <> reply.payload
                <> foldMap word32LE identities
          }

requestMember ::
  Sessions -> IORef (IntMap Service) -> Message -> IO Reply
requestMember sessions members incoming = do
  kind <- peekByteOff incoming.body 0 :: IO Word8
  identity <- fromIntegral @Word32 <$> peekByteOff incoming.body 4
  target <- IntMap.lookup identity <$> readIORef members
  if kind == closing
    then do
      traverse_ close target
      mempty <$ modifyIORef' members (IntMap.delete identity)
    else maybe (pure (failure 0x1a80a)) run target
  where
    closing = 2
    run found =
      dispatch sessions found incoming (incoming.body `plusPtr` 16)

adopt :: IORef (IntMap Service) -> Service -> IO Word32
adopt members child = atomicModifyIORef' members \known ->
  let identity = maybe 1 ((+ 1) . fst) (IntMap.lookupMax known)
   in (IntMap.insert identity child known, fromIntegral identity)

dispatch :: Sessions -> Service -> Message -> Ptr Word8 -> IO Reply
dispatch sessions target incoming body = do
  command <- peekByteOff body 8
  let label = target.name <> " " <> show command
  when sessions.traced (warn label)
  fromMaybe (mempty <$ warn ("missing: " <> label)) $
    invoke target command incoming (body `plusPtr` 16)
