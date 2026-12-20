package grimoire_trace_ad

// Shared constants, deterministic RNG, hashing and the cost meter.
// GR06 Wave 1 (exposed only). Everything here is deterministic given a seed.

import "core:math/bits"

// ---- entity types -------------------------------------------------------------------------
NTYPE :: 6
T_PERSON :: u8(0)
T_VESSEL :: u8(1)
T_PLACE :: u8(2)
T_ORG :: u8(3)
T_SOFT :: u8(4)
T_SUBST :: u8(5)
T_NONE :: u8(6)  // not an entity
T_UNRES :: u8(7) // unresolved / abstain

// ---- footprint resource layout (fast path bits 0..63) -------------------------------------
RES_SLOT_BASE :: 0 // 0..31: one register per surface in the document
RES_REG :: 32 // last-mentioned register: the discourse analogue of last_op
RES_REL :: 33 // role log
RES_OBJ_BASE :: 40 // 40..47 physical objects
MAX_SLOTS :: 32
MAX_PARAS :: 8
MAX_OBJS :: 8
ALL_BITS :: ~u64(0)

slot_bit :: #force_inline proc "contextless" (s: u8) -> u64 {return u64(1) << u64(s)}
obj_bit :: #force_inline proc "contextless" (o: u8) -> u64 {return u64(1) << u64(RES_OBJ_BASE + int(o))}
REG_BIT :: u64(1) << RES_REG
REL_BIT :: u64(1) << RES_REL
SLOT_MASK :: u64(0xFFFF_FFFF)
OBJ_MASK :: u64(0xFF) << RES_OBJ_BASE

// Extended resource id of the lane (surface s, paragraph p). Lanes are what really conflicts.
lane_res :: #force_inline proc "contextless" (s, p: u8) -> u64 {
	return 64 + u64(s) * 16 + u64(p)
}

// ---- RNG (splitmix64) ----------------------------------------------------------------------
Rng :: struct {
	s: u64,
}

rng_make :: proc "contextless" (seed: u64, stream: u64 = 0) -> Rng {
	r := Rng{s = seed * 0x9E3779B97F4A7C15 + stream * 0xD1B54A32D192ED03 + 0x1234567}
	_ = rng_next(&r)
	return r
}

rng_next :: proc "contextless" (r: ^Rng) -> u64 {
	r.s += 0x9E3779B97F4A7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ~ (z >> 27)) * 0x94D049BB133111EB
	return z ~ (z >> 31)
}

rng_below :: proc "contextless" (r: ^Rng, n: int) -> int {
	if n <= 1 {return 0}
	return int(rng_next(r) % u64(n))
}

// true with probability num/den
rng_chance :: proc "contextless" (r: ^Rng, num, den: int) -> bool {
	return int(rng_next(r) % u64(den)) < num
}

rng_range :: proc "contextless" (r: ^Rng, lo, hi: int) -> int {
	return lo + rng_below(r, hi - lo + 1)
}

// ---- hashing -------------------------------------------------------------------------------
FNV_OFFSET :: u64(0xcbf29ce484222325)
FNV_PRIME :: u64(0x100000001b3)

hash_u64 :: #force_inline proc "contextless" (h: u64, v: u64) -> u64 {
	x := h
	for i in 0 ..< 8 {
		x = (x ~ ((v >> u64(i * 8)) & 0xFF)) * FNV_PRIME
	}
	return x
}

hash_mix :: #force_inline proc "contextless" (a, b: u64) -> u64 {
	x := a ~ (b + 0x9E3779B97F4A7C15 + (a << 6) + (a >> 2))
	x *= 0xBF58476D1CE4E5B9
	return x ~ (x >> 29)
}

popcount64 :: #force_inline proc "contextless" (x: u64) -> int {
	return int(bits.count_ones(x))
}

// ---- cost meter ----------------------------------------------------------------------------
// Every counted unit is real work performed by the code that increments it.
Cost_Kind :: enum u8 {
	Scan_Token, // a token passed through a Dragonfly scan
	Dispatch, // a rule dispatched at a token
	Fnf_Edge, // an FNF edge / layer lookup
	Relax, // one pomset relaxation
	Rollback, // one rollback flip
	Verify, // one concrete verification step
	Servois_Split, // one Servois guard split
	Confluence, // one exact diamond check
	Hyp_Update, // one hypothesis-registry update
	Bank_Op, // one witness-bank probe
	Oracle_Probe, // one labelled observation requested from the oracle
	Index_Update, // one index write
	Evidence_Read, // one evidence event read while answering a query
	Match_Attempt, // one law match attempt
	Cone_Read, // one causal-ancestor event of a query cone (sensitivity counter, weight 0 in the primary utility)
}

Meter :: struct {
	n: [Cost_Kind]u64,
}

// Fixed unit weights, documented in the receipts. Wall-clock is reported separately.
COST_WEIGHT :: [Cost_Kind]u64 {
	.Scan_Token    = 1,
	.Dispatch      = 2,
	.Fnf_Edge      = 2,
	.Relax         = 4,
	.Rollback      = 4,
	.Verify        = 8,
	.Servois_Split = 20,
	.Confluence    = 10,
	.Hyp_Update    = 2,
	.Bank_Op       = 1,
	.Oracle_Probe  = 40,
	.Index_Update  = 1,
	.Evidence_Read = 1,
	.Match_Attempt = 1,
	.Cone_Read     = 0,
}

// sensitivity: bill every causal-ancestor event of every query cone instead of a summary descent
meter_units_cone :: proc "contextless" (m: Meter) -> u64 {
	return meter_units(m) + m.n[.Cone_Read]
}

meter_add :: #force_inline proc "contextless" (m: ^Meter, k: Cost_Kind, n: u64 = 1) {
	if m != nil {m.n[k] += n}
}

meter_units :: proc "contextless" (m: Meter) -> u64 {
	w := COST_WEIGHT
	t: u64
	for k in Cost_Kind {
		t += m.n[k] * w[k]
	}
	return t
}

meter_sub :: proc "contextless" (a, b: Meter) -> Meter {
	r: Meter
	for k in Cost_Kind {
		r.n[k] = a.n[k] - b.n[k]
	}
	return r
}
