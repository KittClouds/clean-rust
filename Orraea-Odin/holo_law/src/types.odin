// holo-law-a001: executable laws tied together by exact integer relations that are kept in a damaged-tolerant memory,
// so that erased laws can be rebuilt from surviving ones, and every rebuilt law says what it rests on.
// No floats, no division, no heap. Authority: proposed. Qualification: HOLD.
package holo_law

import "core:math/bits"

MAX_NODES :: 64 // one bit of a root mask each
MAX_EDGES :: 64 // one bit of an edge mask each
MAX_MORPHS :: 64
MAX_BANKS :: 32
MAX_WORDS :: 32 // 2,048 bits
MAX_WITNESSES :: 12 // of one target

HOLO_MAGIC :: u32(0x484F_4C31) // "HOL1"
CHAIN_SEED :: u64(0x484F_A001_0000_0001)

GRAM_C0_HALFSPACE :: u8(0) // p = (dir_lt, th, m, b): m*x + b where x >= th (x < th with dir_lt 1)
GRAM_C1_INTERVAL :: u8(1) // p = (lo, hi, c, 0): c where lo <= x < hi
GRAM_C2_PARITY :: u8(2) // p = (cmask, par, m, b): m*x + b where the parity of ctx & cmask is par

Law_Atom :: struct {
	gram: u8,
	feat: u8, // which of x0, x1 the law reads
	p:    [4]i8,
	pad:  [2]u8, // zero in a valid law, so that equal laws are equal bytes
}
#assert(size_of(Law_Atom) == 8)

// The relation between two laws of one grammar: p[0] flips the feature, p[1] and p[2] move the region, p[3] and p[4] are
// added to the two output parameters after flip has turned their signs or not.
Morph_Atom :: struct {
	gram: u8,
	flip: u8,
	p:    [5]i16,
}
#assert(size_of(Morph_Atom) == 12)

Belnap :: enum u8 {UNKNOWN, TRUE, FALSE, CONTESTED}

Tier :: enum u8 {
	NONE,
	DERIVED, // unanimous, but the evidence shares origins: never quarantines anyone
	INDEP_INTERNAL, // a strict majority with separate origins
	EXT_VERIFIED, // agreed with informative observations from outside
}

Status :: enum u8 {
	OK,
	RESURRECTED_INDEP,
	RESURRECTED_DERIVED,
	RESURRECTED_UNMASKED,
	ANALOGY_CERTIFIED,
	AMBIGUOUS_MORPHISM,
	CONTESTED_PLURALITY,
	CONTESTED_SHARED_ROOT,
	CONTESTED_TIE,
	ORPHAN_UNRECOVERABLE,
	REFUSED_CIRCULAR,
	REFUSED_GRAMMAR_MISMATCH,
	REFUSED_DOMAIN_INVALID,
	REFUSED_VACUOUS_PROBES,
	REFUSED_INACTIVE_PROBES,
	REFUSED_NON_DISCRIM,
	REFUSED_CONTRADICTION,
	OBS_EQUIVALENT,
	REFUSED_CROSS_WORLD,
}
#assert(int(Status.REFUSED_CIRCULAR) == 10 && int(Status.REFUSED_CROSS_WORLD) == 18)

Organ :: enum u8 {
	MORPH_ALGEBRA,
	HOLO_SNAP,
	TRIANGULATE,
	CASCADE_FIREWALL,
	PROBE_GATE,
	ACTIVE_DISCRIM,
	ANALOGY_SYNTH,
	CROSS_WORLD,
	SWEEP_AUDIT,
	STORAGE_AUDIT,
}

FLAG_NO_ORIGIN :: u16(1) // a witness that names no origin was left out
FLAG_LAW_OR_EDGE :: u16(2) // someone was accused; one vote cannot tell a bad law from a bad relation
FLAG_TOO_MANY :: u16(4) // more than MAX_WITNESSES votes: not decided
FLAG_EDGE_BLAMED :: u16(8) // a dissent was laid on the relation, not on the witness
FLAG_WITHDRAWN :: u16(16) // something accepted earlier was taken back
FLAG_UNSETTLED :: u16(32) // the waves ran out before nothing changed any more

Holo_Law_Receipt_64 :: struct #align (64) {
	result_u64:   u64, // law hash, root mask or byte count
	aux_u64:      u64, // edge mask, unmasked nodes or a hit count
	metric_a_i64: i64, // best dot, largest difference or burned count
	metric_b_i64: i64, // margin, waves or exactly restored count
	state_epoch:  u64,
	origin_root:  u64, // chain over every other field and the previous root
	status_u8:    Status,
	belnap_u8:    Belnap,
	tier_u8:      Tier,
	organ:        Organ,
	gram_u8:      u8,
	reserved_u8:  u8,
	flags_u16:    u16,
	ops_u32:      u32,
	magic_u32:    u32,
}
#assert(size_of(Holo_Law_Receipt_64) == 64 && align_of(Holo_Law_Receipt_64) == 64)
#assert(offset_of(Holo_Law_Receipt_64, result_u64) == 0 && offset_of(Holo_Law_Receipt_64, aux_u64) == 8)
#assert(offset_of(Holo_Law_Receipt_64, metric_a_i64) == 16 && offset_of(Holo_Law_Receipt_64, metric_b_i64) == 24)
#assert(offset_of(Holo_Law_Receipt_64, state_epoch) == 32 && offset_of(Holo_Law_Receipt_64, origin_root) == 40)
#assert(offset_of(Holo_Law_Receipt_64, status_u8) == 48 && offset_of(Holo_Law_Receipt_64, belnap_u8) == 49)
#assert(offset_of(Holo_Law_Receipt_64, tier_u8) == 50 && offset_of(Holo_Law_Receipt_64, organ) == 51)
#assert(offset_of(Holo_Law_Receipt_64, gram_u8) == 52 && offset_of(Holo_Law_Receipt_64, reserved_u8) == 53)
#assert(offset_of(Holo_Law_Receipt_64, flags_u16) == 54 && offset_of(Holo_Law_Receipt_64, ops_u32) == 56)
#assert(offset_of(Holo_Law_Receipt_64, magic_u32) == 60)

Law_Record :: struct {
	law:         Law_Atom,
	root_mask:   u64, // the original laws this one rests on
	edge_mask:   u64, // the relations it was carried over, all the way back
	tier:        Tier,
	active:      bool,
	quarantined: bool,
}

Holo_Vec_Max :: [MAX_WORDS]u64

// SplitMix64 finalizer: a bijection of u64.
scramble :: #force_inline proc "contextless" (v: u64) -> u64 {
	z := v
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}
mix64 :: #force_inline proc "contextless" (v: u64) -> u64 {return scramble(v + 0x9e3779b97f4a7c15)}

// Every field but the root enters in its own step, and each step is a bijection of the running value.
chain_root :: proc "contextless" (prev: u64, r: ^Holo_Law_Receipt_64) -> u64 {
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

seal :: proc "contextless" (l: ^Ledger, receipt: Holo_Law_Receipt_64) -> Holo_Law_Receipt_64 {
	r := receipt
	l.epoch += 1
	r.state_epoch = l.epoch
	r.magic_u32 = HOLO_MAGIC
	r.origin_root = chain_root(l.root, &r)
	l.root = r.origin_root
	return r
}

bit :: #force_inline proc "contextless" (i: int) -> u64 {return u64(1) << uint(i)}
ones :: #force_inline proc "contextless" (v: u64) -> int {return int(bits.count_ones(v))}
abs64 :: #force_inline proc "contextless" (v: i64) -> i64 {return -v if v < 0 else v}
