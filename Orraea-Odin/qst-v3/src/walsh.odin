package qst_v3

import "core:math/bits"
import "core:simd"

@(private)
Row :: #simd[16]i16
@(private)
Bits :: #simd[16]u16

@(private)
BASIS := [6]u64{0xAAAA_AAAA_AAAA_AAAA, 0xCCCC_CCCC_CCCC_CCCC, 0xF0F0_F0F0_F0F0_F0F0, 0xFF00_FF00_FF00_FF00, 0xFFFF_0000_FFFF_0000, 0xFFFF_FFFF_0000_0000}

walsh_code :: proc "contextless" (key: u16, $K, $W: int) -> (code: [W]u64) {
	line := u64(0)
	for b, i in BASIS { line ~= b & -u64(key >> uint(i) & 1) }
	for &c, w in code { c = line ~ -u64(bits.count_ones((key >> 6) & u16(w)) & 1) }
	when K < 64 { code[0] &= 1 << uint(K) - 1 }
	return
}

// Negates the lanes named in LANES.
@(private)
flip :: #force_inline proc "contextless" (x: Row, $LANES: u16) -> Row {
	M :: Row{-i16(LANES >> 0 & 1), -i16(LANES >> 1 & 1), -i16(LANES >> 2 & 1), -i16(LANES >> 3 & 1), -i16(LANES >> 4 & 1), -i16(LANES >> 5 & 1), -i16(LANES >> 6 & 1), -i16(LANES >> 7 & 1), -i16(LANES >> 8 & 1), -i16(LANES >> 9 & 1), -i16(LANES >> 10 & 1), -i16(LANES >> 11 & 1), -i16(LANES >> 12 & 1), -i16(LANES >> 13 & 1), -i16(LANES >> 14 & 1), -i16(LANES >> 15 & 1)}
	return (x ~ M) - M
}

// Row agreement of the observed signs with every Walsh row.
spectrum :: proc "contextless" ($K, $W: int, mask: [W]u64, out: ^[K]i16) {
	BITS :: Bits{1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048, 4096, 8192, 16384, 32768}
	v: [K >> 4]Row = ---
	for &x, i in v {
		on := transmute(Row)simd.lanes_ne(Bits(u16(mask[i >> 2] >> (uint(i & 3) << 4))) & BITS, Bits(0)) // minus one where set
		x = Row(1) + on + on
		x = simd.shuffle(x, x, 0, 0, 2, 2, 4, 4, 6, 6, 8, 8, 10, 10, 12, 12, 14, 14) + flip(simd.shuffle(x, x, 1, 1, 3, 3, 5, 5, 7, 7, 9, 9, 11, 11, 13, 13, 15, 15), 0xAAAA)
		x = simd.shuffle(x, x, 0, 1, 0, 1, 4, 5, 4, 5, 8, 9, 8, 9, 12, 13, 12, 13) + flip(simd.shuffle(x, x, 2, 3, 2, 3, 6, 7, 6, 7, 10, 11, 10, 11, 14, 15, 14, 15), 0xCCCC)
		x = simd.shuffle(x, x, 0, 1, 2, 3, 0, 1, 2, 3, 8, 9, 10, 11, 8, 9, 10, 11) + flip(simd.shuffle(x, x, 4, 5, 6, 7, 4, 5, 6, 7, 12, 13, 14, 15, 12, 13, 14, 15), 0xF0F0)
		x = simd.shuffle(x, x, 0, 1, 2, 3, 4, 5, 6, 7, 0, 1, 2, 3, 4, 5, 6, 7) + flip(simd.shuffle(x, x, 8, 9, 10, 11, 12, 13, 14, 15, 8, 9, 10, 11, 12, 13, 14, 15), 0xFF00)
	}
	for h := 1; h < len(v); h <<= 1 {
		for i := 0; i < len(v); i += h << 1 {
			for j in i ..< i + h { v[j], v[j + h] = v[j] + v[j + h], v[j] - v[j + h] }
		}
	}
	out^ = transmute([K]i16)v
}
