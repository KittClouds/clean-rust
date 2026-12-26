// xbar-law-a002: small integer laws wired into larger ones, checked before use, so that composition + residual == observations.
// No floats, no division, no heap. Authority: proposed. Qualification: HOLD.
package xbar_law

import "core:math/bits"

MAX_N :: 256 // observations held at once
MAX_LAWS :: 8
MAX_BNDS :: 8

SAFE_VAL_CEIL :: i64(1 << 20) // no value on a wire may be larger than this
XBAR_MAGIC :: u32(0x5842_4C31) // "XBL1"
CHAIN_SEED :: u64(0xB4A2_A002_0000_0001)

GRAM_C0_HALFSPACE :: u8(0) // m*x + b where x >= lo (x < lo with flag 1)
GRAM_C1_INTERVAL :: u8(1) // b where lo <= x < hi
GRAM_C2_PARITY :: u8(2) // m*x + b where the parity of ctx & mask is flag
GRAM_C3_BILINEAR :: u8(3) // (m*x0*x1) >> flag where x0 >= lo

Law_Atom :: struct {
	grammar: u8,
	var_idx: u8, // which of x0, x1 the law reads (C3 reads both)
	flag:    u8,
	mask:    u8,
	lo:      i8,
	hi:      i8,
	m:       i8,
	b:       i8,
}
#assert(size_of(Law_Atom) == 8)

BND_B0_AXIS :: u8(0) // x[p0] >= theta
BND_B1_OBLIQUE :: u8(1) // p0*x0 + p1*x1 >= theta
BND_B2_OUT_BAND :: u8(2) // theta <= x[p0] < theta + p1: the safe inside of a band
BND_B5_OUT_CIRC :: u8(5) // (x0-p0)^2 + (x1-p1)^2 <= theta: the safe inside of a circle

Sub_Bnd_Atom :: struct {
	grammar: u8,
	p0:      i8, // axis (B0, B2), normal (B1) or centre (B5)
	p1:      i16, // normal (B1), width (B2) or centre (B5)
	theta:   i32, // threshold (B0, B1), low end (B2) or squared radius (B5)
}
#assert(size_of(Sub_Bnd_Atom) == 8 && offset_of(Sub_Bnd_Atom, theta) == 4)

BELNAP_UNKNOWN :: u8(0)
BELNAP_TRUE :: u8(1)
BELNAP_FALSE :: u8(2)
BELNAP_CONTESTED :: u8(3)

Interval_16 :: struct #align (16) {
	lo: i64,
	hi: i64,
}
#assert(size_of(Interval_16) == 16 && align_of(Interval_16) == 16)

Comp_Kind :: enum u8 {
	COMP_ABSTAIN,
	COMP_SINGLE,
	COMP_LOCAL_SUB,
	COMP_ADD,
	COMP_CHAIN2,
	COMP_MODULATE,
	COMP_SWITCH,
	COMP_CHAIN3,
}
COST_OF := [Comp_Kind]u8{.COMP_ABSTAIN = 0, .COMP_SINGLE = 1, .COMP_LOCAL_SUB = 2, .COMP_ADD = 3, .COMP_CHAIN2 = 4, .COMP_MODULATE = 4, .COMP_SWITCH = 5, .COMP_CHAIN3 = 6}

Drc_Status :: enum u8 {
	DRC_OK,
	DRC_REFUSED_CYCLE,
	DRC_REFUSED_OVERFLOW,
	DRC_REFUSED_DEAD_WIRE,
	DRC_DOWNGRADE_SWITCH,
}

Organ :: enum u8 {INTERVAL_DRC, COMMUTATOR, INTERFERENCE, LOCAL_SUB, POOL_COMPILE, NOISE_AUDIT, BOUNDARY_ABSTAIN}

Status :: enum u8 {
	OK_EXACT, // nothing is left over
	OK_LOCAL_SUB,
	OK_DOWNGRADED,
	OK_ABSTAIN,
	REFUSED_DRC,
	REFUSED_CONSERVATION,
	OK_WITH_RESIDUAL, // a composition was accepted and something is left over: noise, or a law not found
}

FLAG_RESIDUAL_HAS_SHAPE :: u16(1) // the leftovers do not look like noise
FLAG_SPIDER_SAFE :: u16(2) // every order gives the same values on the observations
FLAG_DOWNGRADE :: u16(4) // the two laws mostly cancel each other

Xbar_Law_Receipt_64 :: struct #align (64) {
	result_u64:    u64, // packed composition or boundary, or safe coverage
	aux_u64:       u64, // defect, amortization, packed switch boundary or another second figure
	delta_l1_i64:  i64,
	resid_l1_i64:  i64,
	state_epoch:   u64,
	origin_root:   u64, // chain over every other field and the previous root
	comp_kind_u8:  Comp_Kind,
	drc_status_u8: Drc_Status,
	cost_u8:       u8,
	organ:         Organ,
	status:        Status,
	reserved_u8:   u8,
	flags_u16:     u16,
	ops_u32:       u32,
	magic_u32:     u32,
}
#assert(size_of(Xbar_Law_Receipt_64) == 64 && align_of(Xbar_Law_Receipt_64) == 64)
#assert(offset_of(Xbar_Law_Receipt_64, result_u64) == 0 && offset_of(Xbar_Law_Receipt_64, aux_u64) == 8)
#assert(offset_of(Xbar_Law_Receipt_64, delta_l1_i64) == 16 && offset_of(Xbar_Law_Receipt_64, resid_l1_i64) == 24)
#assert(offset_of(Xbar_Law_Receipt_64, state_epoch) == 32 && offset_of(Xbar_Law_Receipt_64, origin_root) == 40)
#assert(offset_of(Xbar_Law_Receipt_64, comp_kind_u8) == 48 && offset_of(Xbar_Law_Receipt_64, drc_status_u8) == 49)
#assert(offset_of(Xbar_Law_Receipt_64, cost_u8) == 50 && offset_of(Xbar_Law_Receipt_64, organ) == 51)
#assert(offset_of(Xbar_Law_Receipt_64, status) == 52 && offset_of(Xbar_Law_Receipt_64, reserved_u8) == 53)
#assert(offset_of(Xbar_Law_Receipt_64, flags_u16) == 54 && offset_of(Xbar_Law_Receipt_64, ops_u32) == 56)
#assert(offset_of(Xbar_Law_Receipt_64, magic_u32) == 60)

// SplitMix64 finalizer: a bijection of u64.
mix64 :: #force_inline proc "contextless" (v: u64) -> u64 {
	z := v
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

// Every field but the root enters in its own step, and each step is a bijection of the running value.
chain_root :: proc "contextless" (prev: u64, r: ^Xbar_Law_Receipt_64) -> u64 {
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

seal :: proc "contextless" (l: ^Ledger, receipt: Xbar_Law_Receipt_64) -> Xbar_Law_Receipt_64 {
	r := receipt
	l.epoch += 1
	r.state_epoch = l.epoch
	r.magic_u32 = XBAR_MAGIC
	r.origin_root = chain_root(l.root, &r)
	l.root = r.origin_root
	return r
}

abs64 :: #force_inline proc "contextless" (v: i64) -> i64 {return -v if v < 0 else v}
diff32 :: #force_inline proc "contextless" (a, b: i32) -> i64 {return abs64(i64(a) - i64(b))}
parity_of :: #force_inline proc "contextless" (v: u8) -> u8 {return u8(bits.count_ones(v)) & 1}
