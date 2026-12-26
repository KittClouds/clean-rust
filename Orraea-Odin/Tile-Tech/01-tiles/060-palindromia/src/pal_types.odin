// PALINDROMIA: a 16x16 periodic Margolus block automaton in four u64 bitplanes.
// Integer only, no heap, no division, no table inside the 128-byte cell.
package palindromia

import "core:math/bits"

// planes[0..3] = top-left, top-right, bottom-left, bottom-right cell of each even 2x2 block.
// Bit r*8+c of a plane is block row r, block column c.
Planes :: [4]u64

Rule_Mode :: enum u8 {
	HPP        = 0,
	BBM        = 1,
	ROT90      = 2,
	CRITTERS   = 3,
	FEISTEL2X2 = 4,
}

CONTRACT_BIJECTIVE   :: u16(1 << 0)
CONTRACT_INVOLUTION  :: u16(1 << 1)
CONTRACT_MASS_STEP   :: u16(1 << 2)
CONTRACT_MASS_EVEN_T :: u16(1 << 3)
CONTRACT_EVEN_PARITY :: u16(1 << 4)
CONTRACT_MOMENTUM_XY :: u16(1 << 5)

// What each rule promises, and nothing more.
@(rodata)
RULE_CONTRACT := [Rule_Mode]u16 {
	.HPP        = CONTRACT_BIJECTIVE | CONTRACT_INVOLUTION | CONTRACT_MASS_STEP | CONTRACT_EVEN_PARITY | CONTRACT_MOMENTUM_XY,
	.BBM        = CONTRACT_BIJECTIVE | CONTRACT_INVOLUTION | CONTRACT_MASS_STEP | CONTRACT_EVEN_PARITY,
	.ROT90      = CONTRACT_BIJECTIVE | CONTRACT_MASS_STEP,
	.CRITTERS   = CONTRACT_BIJECTIVE | CONTRACT_MASS_EVEN_T,
	.FEISTEL2X2 = CONTRACT_BIJECTIVE,
}

Palindromia_Status :: enum u8 {
	UNSET                  = 0, // never valid: a zeroed receipt, or a call whose arguments made no sense
	OK_EVOLVED             = 1,
	OK_REVERSED            = 2,
	OK_ORIGIN_VALID        = 3,
	REPAIRED_WITHIN_RADIUS = 4,
	REFUSED_CORRUPTED      = 5,
	REFUSED_OUTSIDE_RADIUS = 6,
	REFUSED_AMBIGUOUS_TIE  = 7,
	REFUSED_FIBER_OPEN     = 8,
}

FLAG_CACHED_BOOK    :: u8(1 << 0) // the decoder read a caller-owned codebook instead of streaming
FLAG_NOT_ENUMERATED :: u8(1 << 1) // too many erased bits: fiber_count is unknown, not zero

NO_INDEX :: u32(0xFFFF_FFFF)
NO_QUERY :: u16(0xFFFF)

Palindromia_Receipt_64 :: struct #align(64) {
	tick_u64:       u64,
	state_digest:   u64,                // digest of the planes the receipt describes
	origin_root:    u64,                // digest of the previous root and every other field
	rule_mode:      Rule_Mode,
	phase:          u8,
	status:         Palindromia_Status,
	flags:          u8,
	contract_mask:  u16,
	mass_n:         u16,
	momentum_px:    i16,
	momentum_py:    i16,
	vault_leak:     u16,
	decode_dist:    u16,
	fiber_count:    u32,
	best_query_bit: u16,                // plane*64 + bit, or NO_QUERY
	sublattice_par: u8,
	_pad0:          u8,
	origin_index:   u32,
	eval_cost:      u32,
	aux_digest:     u64,                // digest of the planes the call was given
}
#assert(size_of(Palindromia_Receipt_64) == 64 && align_of(Palindromia_Receipt_64) == 64)

Palindromia_Cell_128 :: struct #align(64) {
	planes:     Planes,
	vault_mask: Planes,
	last:       Palindromia_Receipt_64,
}
#assert(size_of(Palindromia_Cell_128) == 128 && align_of(Palindromia_Cell_128) == 64)

// ---- small plane helpers ----

popcount :: #force_inline proc "contextless" (p: Planes) -> int {
	return int(bits.count_ones(p[0]) + bits.count_ones(p[1]) + bits.count_ones(p[2]) + bits.count_ones(p[3]))
}

distance :: #force_inline proc "contextless" (x, y: Planes) -> int { return popcount(x ~ y) }

// Grid cell (row, column), both 0..15, to (plane, bit).
cell_locate :: #force_inline proc "contextless" (row, col: int) -> (plane: int, bit: uint) {
	return ((row & 1) << 1) | (col & 1), uint(((row >> 1) << 3) | (col >> 1))
}

cell_mask :: proc "contextless" (row, col: int) -> (p: Planes) {
	plane, bit := cell_locate(row, col)
	p[plane] = u64(1) << bit
	return p
}

mix64 :: #force_inline proc "contextless" (x: u64) -> u64 {
	z := x
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

absorb :: #force_inline proc "contextless" (h, word: u64) -> u64 { return mix64((h ~ word) + 0x9E37_79B9_7F4A_7C15) }

planes_digest :: proc "contextless" (p: Planes) -> u64 {
	h: u64 = 0x5041_4C49_4E44_524F
	for w in p { h = absorb(h, w) }
	return h
}

// ---- receipts ----

// Every field except origin_root, chained onto the previous root.
receipt_root :: proc "contextless" (r: Palindromia_Receipt_64, previous_root: u64) -> u64 {
	w := transmute([8]u64)r
	h := absorb(0x524F_4F54_5041_4C31, previous_root)
	for i in 0 ..< 8 {
		if i != 2 { h = absorb(h, w[i]) }
	}
	return h
}

receipt_seal :: proc "contextless" (r: ^Palindromia_Receipt_64, previous_root: u64) { r.origin_root = receipt_root(r^, previous_root) }

receipt_verify :: proc "contextless" (r: Palindromia_Receipt_64, previous_root: u64) -> bool {
	return r.status != .UNSET && r._pad0 == 0 && r.origin_root == receipt_root(r, previous_root)
}

// A receipt with the measured facts about `state` filled in. The caller sets the verdict and seals it.
receipt_describe :: proc "contextless" (state, given: Planes, mode: Rule_Mode, tick: u64) -> (r: Palindromia_Receipt_64) {
	px, py := momentum(state, u8(tick & 1))
	r.tick_u64 = tick
	r.state_digest = planes_digest(state)
	r.rule_mode = mode
	r.phase = u8(tick & 1)
	r.contract_mask = RULE_CONTRACT[mode]
	r.mass_n = u16(popcount(state))
	r.momentum_px = i16(px)
	r.momentum_py = i16(py)
	r.sublattice_par = even_sublattice_parity(state)
	r.best_query_bit = NO_QUERY
	r.origin_index = NO_INDEX
	r.aux_digest = planes_digest(given)
	return r
}

// ---- vaults and the 12,870 origins ----

VAULT_4X4 :: Planes{0x0303, 0x0303, 0x0303, 0x0303}
VAULT_8X8 :: Planes{0x0F0F_0F0F, 0x0F0F_0F0F, 0x0F0F_0F0F, 0x0F0F_0F0F}

ORIGIN_COUNT :: 12_870 // C(16, 8)
ORIGIN_MASS  :: 8

// CHOOSE[n][k] for n in 0..15, k in 0..8
@(rodata)
CHOOSE := [16][9]u16 {
	{1, 0, 0, 0, 0, 0, 0, 0, 0},
	{1, 1, 0, 0, 0, 0, 0, 0, 0},
	{1, 2, 1, 0, 0, 0, 0, 0, 0},
	{1, 3, 3, 1, 0, 0, 0, 0, 0},
	{1, 4, 6, 4, 1, 0, 0, 0, 0},
	{1, 5, 10, 10, 5, 1, 0, 0, 0},
	{1, 6, 15, 20, 15, 6, 1, 0, 0},
	{1, 7, 21, 35, 35, 21, 7, 1, 0},
	{1, 8, 28, 56, 70, 56, 28, 8, 1},
	{1, 9, 36, 84, 126, 126, 84, 36, 9},
	{1, 10, 45, 120, 210, 252, 210, 120, 45},
	{1, 11, 55, 165, 330, 462, 462, 330, 165},
	{1, 12, 66, 220, 495, 792, 924, 792, 495},
	{1, 13, 78, 286, 715, 1287, 1716, 1716, 1287},
	{1, 14, 91, 364, 1001, 2002, 3003, 3432, 3003},
	{1, 15, 105, 455, 1365, 3003, 5005, 6435, 6435},
}

// Vault slot s = plane*4 + (0,1,2,3 for bits 0,1,8,9). An origin is a 16-bit word with slot s at bit 15-s,
// so the lexicographic order of slot sets is the ascending order of the word's complement.
FIRST_UNUSED :: u16(0x00FF)

// Next larger word with the same number of ones (Gosper's hack, with a shift where it usually divides).
next_same_weight :: #force_inline proc "contextless" (x: u32) -> u32 {
	low := x & -x
	ripple := x + low
	return ripple | (((x ~ ripple) >> 2) >> bits.count_trailing_zeros(x))
}

unused_to_planes :: #force_inline proc "contextless" (unused: u16) -> (p: Planes) {
	word := u64(~unused)
	for k in 0 ..< 4 {
		n := (word >> uint(12 - 4 * k)) & 15
		p[k] = (n >> 3) | (((n >> 2) & 1) << 1) | (((n >> 1) & 1) << 8) | ((n & 1) << 9)
	}
	return p
}

origin_index_to_planes :: proc "contextless" (index: u32) -> (p: Planes, ok: bool) {
	if index >= ORIGIN_COUNT { return {}, false }
	rest := u16(index)
	unused: u16 = 0
	n := 15
	for k := 8; k > 0; k -= 1 {
		for CHOOSE[n][k] > rest { n -= 1 }
		rest -= CHOOSE[n][k]
		unused |= u16(1) << uint(n)
		n -= 1
	}
	return unused_to_planes(unused), true
}

planes_to_origin_index :: proc "contextless" (p: Planes) -> (index: u32, ok: bool) {
	word: u64 = 0
	for k in 0 ..< 4 {
		if p[k] & ~u64(0x0303) != 0 { return NO_INDEX, false }
		n := ((p[k] & 1) << 3) | (((p[k] >> 1) & 1) << 2) | (((p[k] >> 8) & 1) << 1) | ((p[k] >> 9) & 1)
		word |= n << uint(12 - 4 * k)
	}
	if bits.count_ones(word) != ORIGIN_MASS { return NO_INDEX, false }
	unused := u32(~u16(word))
	for k in 1 ..= 8 {
		index += u32(CHOOSE[bits.count_trailing_zeros(unused)][k])
		unused &= unused - 1
	}
	return index, true
}
