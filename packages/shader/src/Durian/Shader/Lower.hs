module Durian.Shader.Lower (lower) where

import Durian.Shader.Graph.Build (beginInstruction)
import Durian.Shader.Guest.Decode (Instruction (..), Opcode (..))
import Durian.Shader.Lower.Attribute
import Durian.Shader.Lower.Common
import Durian.Shader.Lower.Control
import Durian.Shader.Lower.Float.Arithmetic qualified as Float
import Durian.Shader.Lower.Float.Convert
import Durian.Shader.Lower.Float.Half qualified as Half
import Durian.Shader.Lower.Integer.Add
import Durian.Shader.Lower.Integer.Bits
import Durian.Shader.Lower.Integer.Logic
import Durian.Shader.Lower.Integer.Multiply
import Durian.Shader.Lower.Memory
import Durian.Shader.Lower.Texture.Compact
import Durian.Shader.Lower.Texture.Image
import Durian.Shader.Lower.Texture.Sample
import Durian.Shader.Lower.Video.Instruction qualified as Video

lower :: Context -> Instruction -> Build ()
lower context instruction =
  getPredicate (field 16 3) (on 19) >>= \case
    Truth False -> pure ()
    chosen -> do
      beginInstruction (address instruction) case opcode instruction of
        Kil -> Truth True
        _ -> chosen
      handle (opcode instruction)
  where
    ?context = context
    ?instruction = instruction

handle,
  handleInteger,
  handleVideo,
  handleMemory,
  handleTexture,
  handleControl ::
    (Decoded, Staged) => Opcode -> Build ()
handle = \case
  Fadd -> Float.add
  Fmul -> Float.multiply
  Ffma -> Float.fusedAdd
  Fmnmx ->
    leastOrMost Minimum Maximum (signedA operandA) (signedB floatB)
      >>= storeFloat
  Fcmp -> chooseBySign Float.relation floatB
  Fset -> Float.compareToMask operandA floatB >>= storeInteger
  Fsetp -> Float.compareToPredicates operandA floatB
  Fchk -> Float.checkDivision
  Mufu -> Float.curve
  Rro -> signedB floatB >>= store
  Fswzadd -> Float.swizzledAdd
  F2f -> floatToFloat
  F2i -> floatToInteger
  I2f -> integerToFloat
  Hadd2 -> Half.add
  Hmul2 -> Half.multiply
  Hfma2 -> Half.fusedAdd
  Hset2 -> Half.compareToMask
  Hsetp2 -> Half.compareToPredicates
  Dadd -> binary Add (signedA doubleA) (signedB doubleB) >>= storeDouble
  Dmul ->
    binary Multiply doubleA (applyIf (on 48) Negate doubleB) >>= storeDouble
  Dfma -> Float.fusedAddDouble
  Dmnmx ->
    leastOrMost Minimum Maximum (signedA doubleA) (signedB doubleB)
      >>= storeDouble
  Dset -> Float.compareToMask doubleA doubleB >>= store
  Dsetp -> Float.compareToPredicates doubleA doubleB
  code -> handleInteger code
handleInteger = \case
  Iadd -> add
  Iadd3 -> addThree
  Iscadd -> scaledAdd
  Lea -> loadAddress
  LeaHi -> loadAddressHigh
  Imul -> multiply
  Imad -> multiplyAdd
  Imadsp -> multiplyParts
  Xmad -> multiplyShort
  Idp -> dotProduct
  Imnmx ->
    leastOrMost (IntMinimum sign) (IntMaximum sign) operandA integerB
      >>= storeInteger
  Icmp -> chooseBySign (IntCompare sign relation) integerB
  Iset -> compared >>= maskOf 44 >>= storeInteger
  Isetp -> compared >>= storePredicates
  Lop -> logic
  Lop3 -> logicTable
  Shl -> shiftLeft
  Shr -> shiftRight
  ShfLeft -> funnelLeft
  ShfRight -> funnelRight
  Bfe -> extractField
  Bfi -> insertField
  Flo -> findLeading
  Popc -> unary CountBits (applyIf (on 40) Not integerB) >>= store
  Prmt -> permuteBytes
  I2i -> convert
  code -> handleVideo code
  where
    sign = signAt 48
handleVideo = \case
  Vmad -> Video.multiplyAdd
  Vadd -> Video.add
  Vmnmx -> Video.minimumMaximum
  Vabsdiff -> Video.difference
  Vabsdiff4 -> Video.differences
  Vset -> Video.compareToRegister
  Vsetp -> Video.compareToPredicates
  Vshl -> Video.shiftBy LongShiftLeft
  Vshr -> Video.shiftBy (LongShiftRight (signAt 48))
  code -> handleMemory code
handleMemory = \case
  Ldc -> loadConstant
  Ldg -> globalAddress 20 24 45 >>= load Global 48
  Stg -> globalAddress 20 24 45 >>= keep Global 48
  Ld -> globalAddress 20 32 52 >>= load Global 53
  St -> globalAddress 20 32 52 >>= keep Global 53
  Ldl -> loadLocal
  Stl -> keepLocal
  Atom -> atomic
  AtomCas -> exchange
  Red -> reduce
  code -> handleTexture code
handleTexture = \case
  Tex -> sample 55 False
  TexBindless -> sample 37 True
  Texs -> sampleCompact
  Txd -> sampleGradient False
  TxdBindless -> sampleGradient True
  Tld -> fetch False
  TldBindless -> fetch True
  Tlds -> fetchCompact
  Tld4 -> gather 54 False
  Tld4Bindless -> gather 36 True
  Tld4s -> gatherCompact
  Tmml -> queryLevel False
  TmmlBindless -> queryLevel True
  Txq -> queryShape False
  TxqBindless -> queryShape True
  Suld -> loadImage
  Sust -> storeImage
  Suatom -> atomicImage
  SuatomCas -> exchangeImage
  Sured -> reduceImage
  code -> handleControl code
handleControl = \case
  Ipa -> interpolate
  Al2p -> operandA .+. number (signedField 20 11) >>= store
  Ald -> loadAttributes
  Ast -> storeAttributes
  Mov -> integerB >>= store
  Sel -> operandsAB >>= \(a, b) -> select predicateC a b >>= store
  Psetp -> combined >>= storePredicates
  Pset -> combined >>= maskOf 44 >>= store
  Csetp -> tested >>= storePredicates
  Cset -> tested >>= maskOf 44 >>= store
  R2p -> toPredicates
  P2r -> fromPredicates
  Kil -> discard
  (S2r; Cs2r) -> readSpecial
  Vote -> vote
  Shfl -> shuffle
  Pixld -> readPixel
  Membar -> emit Fence []
  (Nop; Depbar; Cctl; Cctll; Cctlt; Sam; Ram; Ide; Bpt; Stp) -> pure ()
  (Getcrsptr; Setcrsptr; Getlmembase; Setlmembase; Votevtg) -> pure ()
  _ -> refuse
