module Durian.App.Run (run) where

import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Monad (replicateM_)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8Lenient)
import Durian.App.About (About (..))
import Durian.App.Load (Loaded (..), startLoaded)
import Durian.App.Options (Options (..))
import Durian.App.Played (countTime)
import Durian.App.Settings.Config (Config (..))
import Durian.App.Settings.Live
import Durian.App.Shaders (serveShaders)
import Durian.Common
import Durian.Emulator
import Durian.Format.Control (Control (title))
import Durian.Format.Program (Permission (..))
import Durian.Ipc.Session
import Durian.Kernel.Call (answerCall)
import Durian.Kernel.Memory (Purpose (..), Range (Range))
import Durian.Native.Gpu.Driver (createGpu)
import Durian.Native.System.Host (spawn)
import Durian.Native.System.Kernel
import Durian.Native.System.Memory (createMemory)
import Durian.Native.Window
import Durian.Service (newRegistry, serviceManager)
import Foreign (pokeElemOff)
import System.Directory (createDirectoryIfMissing, makeAbsolute)
import System.Exit (ExitCode (..), exitWith)
import System.FilePath ((<.>), (</>))

run :: Options -> About -> Loaded -> IO ()
run options about loaded = do
  file <- makeAbsolute options.config
  (settings, follow) <- openConfig options.home file about.identity
  let belonging kind = do
        createDirectoryIfMissing True (settings.folder </> kind)
        pure (settings.folder </> kind </> identity)
  createMemory
  createWindow
    (Text.unpack (decodeUtf8Lenient about.control.title))
    file
    settings.width
    settings.rate
    >>= (`createGpu` (settings.rate == 120))
  belonging "pictures" >>= keepPicture . (<.> "heic")
  saveTime <- belonging "played" >>= countTime
  apply Nothing settings
  spawn "durian config" follow
  replicateM_ 5 (spawn "durian shaders" serveShaders)
  code <- play options settings.folder identity loaded
  saveTime
  destroyKernel
  exitWith (if code == 0 then ExitSuccess else ExitFailure 1)
  where
    identity = Text.unpack about.identity

play :: Options -> FilePath -> FilePath -> Loaded -> IO Word32
play options folder identity loaded = do
  emulator <- newEmulator packaged folder identity
  startBlocks emulator options.traceCalls
  sessions <- newSessions options.traceServices
  registry <- newRegistry options.traceServices emulator
  finished <- newEmptyMVar
  spawn "durian services" do
    settleWindow
    startLoaded emulator options.image loaded
    serve
      emulator
      sessions
      (openSession sessions (serviceManager registry sessions))
      >>= putMVar finished
    closeWindow
  runWindow
  takeMVar finished
  where
    packaged = case loaded of
      Homebrew _ _ -> Nothing
      Packaged game -> Just game

startBlocks :: Emulator -> Bool -> IO ()
startBlocks emulator traced = do
  offset <- allocate emulator size
  createKernel base offset traced
  record emulator base (Range size ThreadLocal ReadWrite)
  where
    base = 0x3080000000
    size = 0x40000

serve :: Emulator -> Sessions -> IO Word32 -> IO Word32
serve emulator sessions connect = next
  where
    next =
      nextRequest >>= \case
        SystemCall 0x1f registers thread -> do
          handle <- connect
          pokeElemOff registers 0 0
          pokeElemOff registers 1 (fromIntegral handle)
          finishRequest thread
          next
        SystemCall number registers thread -> do
          answerCall emulator number registers
          finishRequest thread
          next
        Message tag registers block thread -> do
          deliver sessions tag registers block thread
          next
        Closed tag -> closeSession sessions tag >> next
        Stop code -> pure code
