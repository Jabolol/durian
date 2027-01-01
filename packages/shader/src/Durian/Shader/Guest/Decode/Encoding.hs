module Durian.Shader.Guest.Decode.Encoding
  ( Row (..),
    rows,
  )
where

import Durian.Shader.Guest.Decode.Opcode (Form (..), Opcode (..))

data Row = Row
  { name :: !Opcode,
    form :: !Form,
    digits :: !String
  }

two :: (Opcode, String) -> [Row]
two (name, suffix) =
  [ Row name Registers ("01011100" ++ suffix),
    Row name Immediate ("0011100x" ++ suffix),
    Row name Constants ("01001100" ++ suffix)
  ]

three :: (Opcode, String, String) -> [Row]
three (name, group, suffix) =
  [ Row name Registers ("010110" ++ group ++ suffix),
    Row name Immediate ("00110" ++ group ++ "x" ++ suffix),
    Row name Constants ("010010" ++ group ++ suffix)
  ]

four :: (Opcode, String, String) -> [Row]
four row@(name, group, suffix) =
  Row name Swapped ("010100" ++ group ++ suffix) : three row

half :: (Opcode, String, String) -> [Row]
half (name, register, packed) =
  [ Row name Registers ("0101110100" ++ register),
    Row name Immediate (packed ++ "x0"),
    Row name Constants (packed ++ "x1")
  ]

only :: Form -> [(Opcode, String)] -> [Row]
only form = map \(name, digits) -> Row {..}

rows :: [Row]
rows = grouped ++ operands ++ memory ++ flow ++ texturing ++ others

grouped :: [Row]
grouped =
  concat
    [ foldMap
        two
        [ (Bfe, "00000"),
          (Dadd, "01110"),
          (Dmnmx, "01010"),
          (Dmul, "10000"),
          (F2f, "10101"),
          (F2i, "10110"),
          (Fadd, "01011"),
          (Fchk, "10001"),
          (Flo, "00110"),
          (Fmnmx, "01100"),
          (Fmul, "01101"),
          (I2f, "10111"),
          (I2i, "11100"),
          (Iadd, "00010"),
          (Iadd3, "1100"),
          (Imnmx, "00100"),
          (Imul, "00111"),
          (Iscadd, "00011"),
          (Lop, "01000"),
          (Mov, "10011"),
          (P2r, "11101"),
          (Popc, "00001"),
          (R2p, "11110"),
          (Rro, "10010"),
          (Sel, "10100"),
          (Shl, "01001"),
          (Shr, "00101")
        ],
      foldMap
        three
        [ (Dset, "01", "0"),
          (Dsetp, "11", "1000"),
          (Fset, "00", ""),
          (Fsetp, "11", "1011"),
          (Iset, "11", "0101"),
          (Isetp, "11", "0110"),
          (Lea, "11", "11010")
        ],
      foldMap
        four
        [ (Bfi, "11", "11110"),
          (Dfma, "11", "0111"),
          (Fcmp, "11", "1010"),
          (Ffma, "01", "1"),
          (Icmp, "11", "0100"),
          (Imad, "10", "0"),
          (Imadsp, "10", "1"),
          (Prmt, "11", "1100")
        ],
      foldMap
        half
        [ (Hadd2, "010", "0111101"),
          (Hmul2, "001", "0111100"),
          (Hset2, "011", "0111110"),
          (Hsetp2, "100", "0111111")
        ]
    ]

operands :: [Row]
operands =
  concat
    [ only
        Registers
        [ (Hfma2, "0101110100000"),
          (Idp, "0101001111111"),
          (LeaHi, "0101101111011"),
          (Lop3, "0101101111100"),
          (ShfLeft, "0101101111111"),
          (ShfRight, "0101110011111"),
          (Xmad, "0101101100")
        ],
      only
        Immediate
        [ (Hfma2, "01110xxx0"),
          (Lop3, "001111"),
          (ShfLeft, "0011011x11111"),
          (ShfRight, "0011100x11111"),
          (Xmad, "0011011x00")
        ],
      only
        Constants
        [ (Hfma2, "01110xxx1"),
          (Idp, "0101001111011"),
          (LeaHi, "000110"),
          (Lop3, "0000001"),
          (Xmad, "0100111")
        ],
      only Swapped [(Hfma2, "01100xxx1"), (Xmad, "010100010")],
      only
        Wide
        [ (Fadd, "000010"),
          (Ffma, "000011"),
          (Fmul, "00011110"),
          (Hadd2, "0010110"),
          (Hfma2, "0010100"),
          (Hmul2, "0010101"),
          (Iadd, "0001110"),
          (Imad, "000100"),
          (Imul, "00011111"),
          (Iscadd, "000101"),
          (Lop, "000001"),
          (Mov, "000000010000")
        ]
    ]

memory :: [Row]
memory =
  only
    Plain
    [ (Al2p, "1110111110100"),
      (Ald, "1110111111011"),
      (Ast, "1110111111110"),
      (Atom, "11101101"),
      (AtomCas, "111011101111"),
      (Cctl, "11101111011"),
      (Cctll, "1110111110000"),
      (Cctlt, "111010111110"),
      (Cctlt, "1110101111101"),
      (Ipa, "11100000"),
      (Ld, "100"),
      (Ldc, "1110111110010"),
      (Ldg, "1110111011010"),
      (Ldl, "1110111101000"),
      (Membar, "1110111110011"),
      (Pixld, "1110111111101"),
      (Red, "1110101111111"),
      (St, "101"),
      (Stg, "1110111011011"),
      (Stl, "1110111101010"),
      (Stp, "1110111010100")
    ]

flow :: [Row]
flow =
  only
    Plain
    [ (Bpt, "111000111010"),
      (Bra, "111000100100"),
      (Brk, "111000110100"),
      (Brx, "111000100101"),
      (Cal, "111000100110"),
      (Cont, "111000110101"),
      (Exit, "111000110000"),
      (Ide, "111000111001"),
      (Jcal, "111000100010"),
      (Jmp, "111000100001"),
      (Jmx, "111000100000"),
      (Kil, "111000110011"),
      (Longjmp, "111000110001"),
      (Pbk, "111000101010"),
      (Pcnt, "111000101011"),
      (Pexit, "111000100011"),
      (Plongjmp, "111000101000"),
      (Pret, "111000100111"),
      (Ram, "111000111000"),
      (Ret, "111000110010"),
      (Rtt, "111000110110"),
      (Sam, "111000110111"),
      (Ssy, "111000101001"),
      (Sync, "1111000011111")
    ]

texturing :: [Row]
texturing =
  only
    Plain
    [ (Suatom, "1110101001110"),
      (Suatom, "1110101001111"),
      (Suatom, "1110101000"),
      (Suatom, "1110101110"),
      (SuatomCas, "1110101011010"),
      (SuatomCas, "1110101x1"),
      (Suld, "11101011000"),
      (Sured, "111010110101"),
      (Sust, "11101011001"),
      (Tex, "11000"),
      (TexBindless, "1101111010"),
      (Texs, "1101x00"),
      (Tld, "11011100"),
      (TldBindless, "11011101"),
      (Tlds, "1101x01"),
      (Tld4, "110010"),
      (Tld4Bindless, "1101111011"),
      (Tld4s, "11011111x0"),
      (Tmml, "1101111101011"),
      (TmmlBindless, "1101111101100"),
      (Txa, "1101111101000"),
      (Txd, "110111100"),
      (TxdBindless, "1101111001"),
      (Txq, "1101111101001"),
      (TxqBindless, "1101111101010")
    ]

others :: [Row]
others =
  only
    Plain
    [ (B2r, "1111000010111"),
      (Cs2r, "0101000011001"),
      (Cset, "0101000010011"),
      (Csetp, "0101000010100"),
      (Depbar, "1111000011110"),
      (Fswzadd, "0101000011111"),
      (Getcrsptr, "111000101100"),
      (Getlmembase, "111000101101"),
      (Lepc, "0101000011010"),
      (Mufu, "0101000010000"),
      (Nop, "0101000010110"),
      (Pset, "0101000010001"),
      (Psetp, "0101000010010"),
      (R2b, "1111000011000"),
      (S2r, "1111000011001"),
      (Setcrsptr, "111000101110"),
      (Setlmembase, "111000101111"),
      (Shfl, "1110111100010"),
      (Vabsdiff, "01010100"),
      (Vabsdiff4, "010100000"),
      (Vadd, "001000"),
      (Vmad, "01011111"),
      (Vmnmx, "0011101"),
      (Vote, "0101000011011"),
      (Votevtg, "0101000011100"),
      (Vset, "0100000"),
      (Vsetp, "0101000011110"),
      (Vshl, "01010111"),
      (Vshr, "01010110")
    ]
