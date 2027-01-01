module Durian.Native.System.Kernel
  ( Object,
    Request (..),
    Thread,
    addHandle,
    clearEvent,
    createEvent,
    createKernel,
    createSession,
    createShare,
    destroyKernel,
    finishRequest,
    guestTicks,
    handleTag,
    nextRequest,
    prepareKernel,
    releaseObject,
    signalEvent,
    startKernel,
  )
where

import Control.Monad (mfilter)
import Data.Word (Word32, Word64, Word8)
import Foreign (Ptr, allocaBytes, peekByteOff)

#include <durian/kernel/kernel.h>
#let at field = "%zu", offsetof(struct durian_request, field)

data Object

data Thread

data Request
  = SystemCall Word32 (Ptr Word64) (Ptr Thread)
  | Message Word64 (Ptr Word64) (Ptr Word8) (Ptr Thread)
  | Closed Word64
  | Stop Word32

foreign import ccall unsafe "durian_kernel_create"
  createKernel :: Word64 -> Word64 -> Bool -> IO ()

foreign import ccall unsafe "durian_kernel_prepare"
  prepareKernel :: Word64 -> Word64 -> Word32 -> Word32 -> IO Word32

foreign import ccall unsafe "durian_kernel_start"
  startKernel :: Word32 -> Word64 -> Word64 -> IO ()

foreign import ccall safe "durian_kernel_destroy"
  destroyKernel :: IO ()

foreign import ccall safe "durian_request_next"
  c_next :: Ptr () -> IO ()

foreign import ccall unsafe "durian_request_finish"
  finishRequest :: Ptr Thread -> IO ()

foreign import ccall unsafe "durian_object_create"
  c_createObject :: Word32 -> Word64 -> IO (Ptr Object)

foreign import ccall unsafe "durian_event_signal"
  signalEvent :: Ptr Object -> IO ()

foreign import ccall unsafe "durian_event_clear"
  clearEvent :: Ptr Object -> IO ()

foreign import ccall unsafe "durian_object_release"
  releaseObject :: Ptr Object -> IO ()

foreign import ccall unsafe "durian_handle_add"
  addHandle :: Ptr Object -> IO Word32

foreign import ccall unsafe "durian_handle_tag"
  c_handleTag :: Word32 -> IO Word64

foreign import ccall unsafe "durian_kernel_ticks"
  guestTicks :: IO Word64

createEvent :: IO (Ptr Object)
createEvent = c_createObject #{const OBJECT_EVENT} 0

createSession, createShare :: Word64 -> IO (Ptr Object)
createSession = c_createObject #{const OBJECT_SESSION}
createShare = c_createObject #{const OBJECT_SHARE}

handleTag :: Word32 -> IO (Maybe Word64)
handleTag handle = mfilter (/= maxBound) . Just <$> c_handleTag handle

nextRequest :: IO Request
nextRequest = allocaBytes #{size struct durian_request} \request -> do
  c_next request
  kind <- peekByteOff request #{at kind}
  number <- peekByteOff request #{at number}
  tag <- peekByteOff request #{at tag}
  registers <- peekByteOff request #{at registers}
  message <- peekByteOff request #{at message}
  thread <- peekByteOff request #{at thread}
  pure case kind :: Word32 of
    #{const DURIAN_REQUEST_CALL} -> SystemCall number registers thread
    #{const DURIAN_REQUEST_MESSAGE} -> Message tag registers message thread
    #{const DURIAN_REQUEST_CLOSED} -> Closed tag
    _ -> Stop number
