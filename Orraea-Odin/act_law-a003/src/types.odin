// act-law-a001: conditional integer laws found, checked on unseen observations, and kept so that laws + residual == observations.
// No floats, no division. Authority: proposed. Qualification: HOLD.
package act_law

import "core:math/bits"

CAP :: 512 // observations held at once
MAX_LAWS :: 8

Grammar :: enum u8 {C0_HALFSPACE, C1_INTERVAL, C2_PARITY, C3_BILINEAR}
MDL_BITS := [Grammar]i64{.C0_HALFSPACE = 20, .C1_INTERVAL = 24, .C2_PARITY = 22, .C3_BILINEAR = 26}
MDL_AFFINE :: 12 // extra bits when C0 or C2 uses both a slope and a bias

// Eight bytes. code: variable in bit 0, then dir_lt (C0), parity (C2) or shift (C3) in bits 4..5.
Law_Atom :: struct {
	grammar: Grammar,
	code:    u8,
	mask:    u8, // C2: context bits
	m:       i8, // slope, or bilinear scale
	lo:      i8, // C0, C3: theta. C1: low end
	hi:      i8, // C1: high end, not included
	b:       i16, // bias, or the constant of C1
}
#assert(size_of(Law_Atom) == 8)

law_var :: #force_inline proc "contextless" (a: Law_Atom) -> int {return int(a.code & 1)}
law_flag :: #force_inline proc "contextless" (a: Law_Atom) -> u8 {return a.code >> 4}
law_code :: #force_inline proc "contextless" (var: int, flag: int) -> u8 {return u8(var) | u8(flag) << 4}

Obs :: struct {
	x:   [2]i32,
	ctx: u8, // four context bits
	y:   i32,
}

Organ :: enum u8 {LAW_DISCOVERY, SHELTER_WAKE, REEQUILIBRATE, TRANSMUTE, FOLD_SCREEN, BOUNDARY_AUDIT}
Status :: enum u8 {OK_EXACT, OK_PROMOTED, OK_SHELTERED, OK_WOKEN, OK_REFINED, OK_REFUSED_NOISE, REFUSED_OVERFLOW, REFUSED_CONSERVATION}

Act_Law_Receipt_64 :: struct #align (64) {
	result_u64:      u64, // hash of the active laws, or the organ's own result
	aux_u64:         u64,
	delta_l1_i64:    i64, // residual L1 removed by this operation
	resid_l1_i64:    i64,
	state_epoch:     u64,
	origin_root:     u64, // chain over every other field and the previous root
	active_laws_u8:  u8,
	sheltered_laws_u8: u8,
	grammar_u8:      u8, // one bit per grammar among the active laws
	organ:           Organ,
	status:          Status,
	reserved_u8:     u8,
	flags_u16:       u16,
	ops_u32:         u32,
	reserved_u32:    u32,
}
#assert(size_of(Act_Law_Receipt_64) == 64 && align_of(Act_Law_Receipt_64) == 64)
#assert(offset_of(Act_Law_Receipt_64, result_u64) == 0 && offset_of(Act_Law_Receipt_64, aux_u64) == 8)
#assert(offset_of(Act_Law_Receipt_64, delta_l1_i64) == 16 && offset_of(Act_Law_Receipt_64, resid_l1_i64) == 24)
#assert(offset_of(Act_Law_Receipt_64, state_epoch) == 32 && offset_of(Act_Law_Receipt_64, origin_root) == 40)
#assert(offset_of(Act_Law_Receipt_64, active_laws_u8) == 48 && offset_of(Act_Law_Receipt_64, organ) == 51)
#assert(offset_of(Act_Law_Receipt_64, status) == 52 && offset_of(Act_Law_Receipt_64, flags_u16) == 54)
#assert(offset_of(Act_Law_Receipt_64, ops_u32) == 56 && offset_of(Act_Law_Receipt_64, reserved_u32) == 60)

CHAIN_SEED :: u64(0xAC71_A001_0000_0001)

// SplitMix64 finalizer: a bijection of u64.
mix64 :: #force_inline proc "contextless" (v: u64) -> u64 {
	z := v
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

// Every field but the root enters in its own step, and each step is a bijection of the running value.
chain_root :: proc "contextless" (prev: u64, r: ^Act_Law_Receipt_64) -> u64 {
	words := transmute([8]u64)r^
	h := prev
	for w, i in words {
		if i == 5 {continue}
		h = mix64(h ~ w)
	}
	return h
}

Ledger :: struct {
	root:  u64,
	epoch: u64,
}

seal :: proc "contextless" (l: ^Ledger, r: ^Act_Law_Receipt_64) {
	l.epoch += 1
	r.state_epoch = l.epoch
	r.origin_root = chain_root(l.root, r)
	l.root = r.origin_root
}

// xorshift-free generator: a counter through mix64.
Rng :: struct {s: u64}
next :: proc "contextless" (r: ^Rng) -> u64 {
	r.s += 0x9e3779b97f4a7c15
	return mix64(r.s)
}
// 0 ..< n for n < 2^31, without division.
below :: proc "contextless" (r: ^Rng, n: int) -> int {return int((next(r) >> 32) * u64(n) >> 32)}
between :: proc "contextless" (r: ^Rng, lo, hi: i32) -> i32 {return lo + i32(below(r, int(hi - lo) + 1))}

popcount4 :: #force_inline proc "contextless" (v: u8) -> u8 {return u8(bits.count_ones(v))}
abs32 :: #force_inline proc "contextless" (v: i32) -> i32 {return -v if v < 0 else v}
