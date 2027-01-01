{-# LANGUAGE UndecidableInstances #-}

module Durian.Kernel.Handler
  ( At (..),
    Attempt,
    Commands,
    Failure (..),
    Parameter (..),
    Result (..),
    Source (..),
    aligned,
    word32,
    word64,
    (~>),
    (~>>),
  )
where

import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.State.Strict (StateT (..), modify')
import Data.Foldable (fold)
import Data.IntMap.Strict qualified as IntMap
import Data.Proxy (Proxy (..))
import Durian.Common
import Foreign (Storable, alignment, sizeOf)
import GHC.TypeLits (KnownNat, Nat, natVal)

type Commands source = IntMap (source -> IO (Outcome source, source))

class (Monoid (Outcome source)) => Source source where
  type Outcome source
  seek :: Int -> source -> source
  load :: (Storable a) => StateT source IO a
  store :: (Storable a) => a -> StateT source IO (Outcome source)
  refuse :: Word32 -> StateT source IO (Outcome source)

newtype At (offset :: Nat) a = At a

newtype Failure = Failure Word32

type Attempt a = IO (Either Failure a)

class Parameter source a where
  parameter :: StateT source IO a

class Result source a where
  result :: a -> StateT source IO (Outcome source)

infix 1 ~>, ~>>

(~>) :: (Result source a) => Int -> a -> Commands source
number ~> handler = [number] ~>> handler
{-# INLINE (~>) #-}

(~>>) :: (Result source a) => [Int] -> a -> Commands source
numbers ~>> handler = IntMap.fromList ((,run) <$> numbers)
  where
    run = runStateT (result handler)
{-# INLINE (~>>) #-}

word32 :: Word32 -> Word32
word32 = id

word64 :: Word64 -> Word64
word64 = id

aligned ::
  forall a s.
  (Storable a, Source s) =>
  (s -> Int) -> (s -> Int -> IO a) -> StateT s IO a
aligned position access = StateT \source ->
  let unit = undefined :: a
      start = roundUp (alignment unit) (position source)
   in (,seek (start + sizeOf unit) source) <$> access source start
{-# INLINE aligned #-}

jump :: (KnownNat n, Source s) => Proxy n -> StateT s IO ()
jump = modify' . seek . fromIntegral . natVal
{-# INLINE jump #-}

instance (Parameter s a, Result s b) => Result s (a -> b) where
  result f = parameter >>= result . f
  {-# INLINE result #-}

instance (Result s a) => Result s (IO a) where
  result action = lift action >>= result
  {-# INLINE result #-}

instance {-# OVERLAPPABLE #-} (Source s, Storable a) => Parameter s a where
  parameter = load
  {-# INLINE parameter #-}

instance
  (KnownNat n, Source s, Parameter s a) =>
  Parameter s (At n a)
  where
  parameter = At <$> (jump (Proxy @n) *> parameter)
  {-# INLINE parameter #-}

instance (Parameter s a, Parameter s b) => Parameter s (a, b) where
  parameter = (,) <$> parameter <*> parameter
  {-# INLINE parameter #-}

instance {-# OVERLAPPABLE #-} (Source s, Storable a) => Result s a where
  result = store
  {-# INLINE result #-}

instance (KnownNat n, Source s, Result s a) => Result s (At n a) where
  result (At value) = jump (Proxy @n) *> result value
  {-# INLINE result #-}

instance (Source s) => Result s Failure where
  result (Failure code) = refuse code

instance (Source s) => Result s () where
  result () = pure mempty

instance (Result s a, Result s b) => Result s (Either a b) where
  result = either result result
  {-# INLINE result #-}

instance (Source s, Result s a) => Result s [a] where
  result values = fold <$> traverse result values

instance (Source s, Result s a, Result s b) => Result s (a, b) where
  result (a, b) = (<>) <$> result a <*> result b
  {-# INLINE result #-}
