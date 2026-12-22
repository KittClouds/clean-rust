package abyss_a002

import "core:crypto/sha2"

// ── Project ÆON · ABYSS-a002 (`The Spider Who Learned to Knock` + Amendment A01) ──
// Zero floats (0 f16/f32/f64 tokens anywhere in Orraea-Odin/abyss-a002/).
// Zero specialist bright-Eye imports. Zero edits to any of the 28 frozen predecessor roots.
// Core state <= 32,768 B (#asserted).

AB2_POLICY_ID :: u32(0xAE06_0002)
AB2_HOLDOUT_LOCK_SHA256 :: "bba20aea4b5e5952c5a15a5c54a29a64dcab608e0244f8079ce99b7aa8ec41eb"

// Declared exchange rates (pre-committed in AB2-HOLDOUT-LOCK.json before sealed eval!)
COST_ROUND_R      :: u64(10)
COST_W_TOUCH      :: u64(1)
COST_N_FWD        :: u64(20)
COST_CPU_PER_100  :: u64(1)

// 4-column conserved cost ledger + synthesis/verification/recovery separation
Cost_Ledger :: struct {
	rounds_r:       u64,
	w_touch:        u64,
	n_fwd:          u64,
	c_cpu:          u64,
	synthesis_ops:  u64,
	verify_ops:     u64,
	recovery_ops:   u64,
	bytes_retained: u64,
	wrong_accepts:  u64,
	abstentions:    u64,
}

cost_scalar :: #force_inline proc "contextless" (c: Cost_Ledger) -> u64 {
	return c.rounds_r * COST_ROUND_R + c.w_touch * COST_W_TOUCH + c.n_fwd * COST_N_FWD + (c.c_cpu / 100) * COST_CPU_PER_100
}

// 64-byte compact knock code (packs up to 16 ternary/mixed symbols per codeword at 2 bits each)
Knock_Code_64 :: struct #align(64) {
	n_rounds:     u8,
	m_words:      u8,
	d_min:        u8,
	alph_kind:    u8,     // 0=binary, 1=ternary, 2=mixed_hetero, 3=quinary
	flags:        u16,    // bit 0: cliff_safe, bit 1: has_adaptive_confirm
	hollow_count: u16,
	total_space:  u32,
	codewords:    [9]u32, // 36 B (symbols: 0=0, 1=+1, 2=-1, 3=unused/erasure)
	cost_mask:    u32,
	digest_64:    u64,
}
#assert(size_of(Knock_Code_64) == 64 && align_of(Knock_Code_64) == 64)

// 1024-byte bounded Hollow Crown radius-1 lookup table (covers up to 3^6 = 729 words!)
// Entry value: codeword index 0..M-1, or -1 (.Unknown / hollow / ambiguous)
Hollow_Decoder_Tbl :: struct #align(64) {
	n_rounds: u8,
	m_words:  u8,
	d_min:    u8,
	radius:   u8,
	pad:      [60]u8,
	entries:  [729]i8,
	tail:     [231]u8, // exact 64 + 729 + 231 = 1024 B!
}
#assert(size_of(Hollow_Decoder_Tbl) == 1024 && align_of(Hollow_Decoder_Tbl) == 64)

// 32-byte Interrogator synthesis & verification plan
Interrogator_Plan_32 :: struct #align(32) {
	n_units:       u8,
	n_crit:        u8,
	n_rounds:      u8,
	d_min:         u8,
	w_touch:       u16,
	cliff_hits:    u16,
	synthesis_ops: u32,
	n_fwd:         u32,
	c_cpu:         u32,
	flags:         u32, // bit 0: cliff_safe, bit 1: optimal_proven, bit 2: used_court
	code_digest:   u64,
}
#assert(size_of(Interrogator_Plan_32) == 32 && align_of(Interrogator_Plan_32) == 32)

// 32-byte Sleeping Neuron 5-state diagnostic record (Amendment A01 §5 AB2-04)
Sleep_Status :: enum u8 {
	Observed_Active         = 0,
	Certified_Inactive      = 1,
	Dormant_Awakened        = 2,
	Unresolved_Shadowed     = 3,
	Functionally_Irrelevant = 4,
}

SLEEP_STATUS_NAMES := [5]string{
	"OBSERVED_ACTIVE",
	"CERTIFIED_INACTIVE",
	"DORMANT_AWAKENED",
	"UNRESOLVED_SHADOWED",
	"FUNCTIONALLY_IRRELEVANT",
}

Sleeping_Neuron_Diag_32 :: struct #align(32) {
	unit_id:         u16,
	status:          Sleep_Status,
	manifold_id:     u8,  // 0=box, 1=balanced_sign, 2=l1_budget, 3=quad_ball
	u_bound_q10:     i32,
	witness_val_q10: i32,
	probes_used:     u16,
	w2_l1_q10:       u16,
	witness_bits:    u32, // bit j = 1 if x*_j=+1 else 0
	flags:           u32,
	pad:             u64,
}
#assert(size_of(Sleeping_Neuron_Diag_32) == 32 && align_of(Sleeping_Neuron_Diag_32) == 32)

// 128-byte Cold-H Inheritance Capsule (zero weights, zero hidden answers!)
Inheritance_Capsule_128 :: struct #align(64) {
	code:        Knock_Code_64,        // 0..64 (64 B, align 64)
	plan:        Interrogator_Plan_32, // 64..96 (32 B, align 32)
	incarnation: u32,                  // 96..100
	policy_id:   u32,                  // 100..104
	acq_ops:     u32,                  // 104..108
	flags:       u32,                  // 108..112
	lineage_tag: u64,                  // 112..120
	pad:         u64,                  // 120..128
}
#assert(size_of(Inheritance_Capsule_128) == 128 && align_of(Inheritance_Capsule_128) == 64)

// Bounded Seeker ABYSS-a002 Core State (strictly <= 32,768 B!)
Abyss_A002_Core :: struct #align(64) {
	policy_id: u32,
	pad0:      [60]u8,
	code:      Knock_Code_64,              // 64 B
	decoder:   Hollow_Decoder_Tbl,         // 1024 B
	plan:      Interrogator_Plan_32,       // 32 B
	diags:     [32]Sleeping_Neuron_Diag_32,// 1024 B
	capsule:   Inheritance_Capsule_128,    // 128 B
	ledger:    Cost_Ledger,                // 80 B
	core_sha:  [32]u8,
}
#assert(size_of(Abyss_A002_Core) <= 32768)

// Canonical zero-float PRNG (SplitMix64)
AB2_Rng :: struct { state: u64 }
ab2_rng_init  :: #force_inline proc "contextless" (seed: u64) -> AB2_Rng { return AB2_Rng{state = seed ~ 0x9e37_79b9_7f4a_7c15} }
ab2_rng_next  :: #force_inline proc "contextless" (r: ^AB2_Rng) -> u64 {
	r.state += 0x9e37_79b9_7f4a_7c15
	z := r.state
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
ab2_rng_range :: #force_inline proc "contextless" (r: ^AB2_Rng, n: int) -> int { return int(ab2_rng_next(r) % u64(n)) }

// Symbol packing: 0 -> 0 (zero), 1 -> 1 (+1), 2 -> 2 (-1)
cw_pack :: #force_inline proc "contextless" (syms: []u8) -> u32 {
	w: u32 = 0
	for i in 0..<len(syms) { w |= u32(syms[i] & 3) << uint(2 * i) }
	return w
}
cw_get :: #force_inline proc "contextless" (w: u32, pos: int) -> u8 {
	return u8((w >> uint(2 * pos)) & 3)
}
cw_hamming :: #force_inline proc "contextless" (a, b: u32, n: int) -> int {
	d := 0
	for i in 0..<n { if cw_get(a, i) != cw_get(b, i) do d += 1 }
	return d
}
cw_weight :: #force_inline proc "contextless" (a: u32, n: int) -> int {
	wt := 0
	for i in 0..<n { if cw_get(a, i) != 0 do wt += 1 }
	return wt
}
// Base-3 index for words of length n <= 6 (0..728)
cw_to_b3 :: #force_inline proc "contextless" (w: u32, n: int) -> int {
	idx := 0; mul := 1
	for i in 0..<n {
		s := int(cw_get(w, i))
		if s > 2 do s = 0
		idx += s * mul
		mul *= 3
	}
	return idx
}
cw_from_b3 :: #force_inline proc "contextless" (idx_in: int, n: int) -> u32 {
	idx := idx_in; w: u32 = 0
	for i in 0..<n {
		w |= u32(idx % 3) << uint(2 * i)
		idx /= 3
	}
	return w
}

// Pure-integer BF16 primitives (for AB2-02 curvature, AB2-05 iso-marginals & AB2-06 Foreign Anatomy)
BF16_Dec :: struct { sign: u8, exp: u16, sig: u16 }
bf16_canon :: #force_inline proc "contextless" (b: u16) -> u16 { return 0 if ((b & 0x7FFF) == 0) else b }
bf16_decode :: #force_inline proc "contextless" (raw: u16) -> BF16_Dec {
	b := bf16_canon(raw); e := (b >> 7) & 0xFF
	if e == 0 do return BF16_Dec{0, 0, 0}
	return BF16_Dec{u8(b >> 15), e, 128 + (b & 0x7F)}
}
bf16_encode :: #force_inline proc "contextless" (sign: u8, exp: int, sig: int) -> u16 {
	if sig <= 0 || exp <= 0 do return 0
	e := exp; m := sig
	for m >= 256 { m = (m + 1) >> 1; e += 1 }
	for m < 128 && e > 1 { m <<= 1; e -= 1 }
	if e <= 0 || e >= 255 do return 0
	return (u16(sign & 1) << 15) | (u16(e & 0xFF) << 7) | u16(m & 0x7F)
}
bf16_neg :: #force_inline proc "contextless" (raw: u16) -> u16 { b := bf16_canon(raw); return 0 if b == 0 else (b ~ 0x8000) }
bf16_scale_pow2 :: #force_inline proc "contextless" (raw: u16, de: int) -> u16 {
	d := bf16_decode(raw); if d.exp == 0 do return 0
	ne := int(d.exp) + de; if ne <= 0 || ne >= 255 do return 0
	return (u16(d.sign) << 15) | (u16(ne) << 7) | (d.sig - 128)
}
bf16_add :: proc "contextless" (ar, br: u16) -> u16 {
	a := bf16_decode(ar); b := bf16_decode(br)
	if a.exp == 0 do return bf16_canon(br)
	if b.exp == 0 do return bf16_canon(ar)
	sa := i64(a.sig) << 12; if a.sign != 0 do sa = -sa
	sb := i64(b.sig) << 12; if b.sign != 0 do sb = -sb
	ea := int(a.exp); eb := int(b.exp); e: int; sum: i64
	if ea >= eb {
		sh := ea - eb; if sh > 24 { sb = 0 } else { sb >>= uint(sh) }
		e = ea; sum = sa + sb
	} else {
		sh := eb - ea; if sh > 24 { sa = 0 } else { sa >>= uint(sh) }
		e = eb; sum = sa + sb
	}
	if sum == 0 do return 0
	sgn: u8 = 0; if sum < 0 { sgn = 1; sum = -sum }
	e -= 12
	for sum >= 256 { sum = (sum + 1) >> 1; e += 1 }
	for sum < 128 && e > 1 { sum <<= 1; e -= 1 }
	if e <= 0 || e >= 255 do return 0
	return (u16(sgn) << 15) | (u16(e) << 7) | u16(sum - 128)
}
bf16_to_q16 :: #force_inline proc "contextless" (raw: u16) -> i64 {
	d := bf16_decode(raw); if d.exp == 0 do return 0
	sh := int(d.exp) - 118
	v: i64
	if sh >= 0 { v = i64(d.sig) << uint(min(sh, 40)) }
	else       { r := -sh; v = 0 if r >= 16 else (i64(d.sig) >> uint(r)) }
	return -v if d.sign != 0 else v
}
bf16_from_int_pow2 :: proc "contextless" (val: i64, pow2: int) -> u16 {
	if val == 0 do return 0
	sgn: u8 = 0; v := val; if v < 0 { sgn = 1; v = -v }
	e := 127 + 7 + pow2
	for v >= 256 { v = (v + 1) >> 1; e += 1 }
	for v < 128 && e > 1 { v <<= 1; e -= 1 }
	if e <= 0 || e >= 255 do return 0
	return (u16(sgn) << 15) | (u16(e) << 7) | u16(v - 128)
}
bf16_prod_i128 :: #force_inline proc "contextless" (ar, br: u16, rs: int) -> i128 {
	a := bf16_decode(ar); b := bf16_decode(br)
	if a.exp == 0 || b.exp == 0 do return 0
	sh := int(a.exp) + int(b.exp) - rs
	mag := i128(a.sig) * i128(b.sig)
	if sh >= 0 { mag <<= uint(min(sh, 96)) }
	else { r := -sh; if r >= 120 do return 0; mag >>= uint(r) }
	return -mag if ((a.sign ~ b.sign) != 0) else mag
}

// Pure-integer exp_q16 approx for SiLU curvature check (Padé / piecewise integer, zero floats!)
// sigmoid(x) in Q16: exact-monotonic rational (0.5 + 0.5*x/(1+|x|)) or sharper logistic LUT.
ab2_silu_q16 :: #force_inline proc "contextless" (x: i64) -> i64 {
	// Padé-style smooth sigmoid in Q16: 0.5 + 0.5 * x / (1 + |x|/2 + x^2/16)? Keep simple & strictly smooth:
	// Use 2-term logistic approximation at z in [0, 4]: sig = 32768 + (x * 16384) / (65536 + |x|/2) clamped [0,65536]
	ax := x if x >= 0 else -x
	// Exact integer e^(-z) at dyadic z = 0.5, 1.0, 2.0 via 32-step squaring:
	// exp2(-x) approx via (1 + |x|/(16*65536))^(-16) — smooth & monotone!
	base: i64 = 65536 + (ax >> 4) // 1 + |x|/16 in Q16
	inv: i64 = (i64(1) << 32) / base
	p := inv
	for _ in 0..<4 { p = (p * p) >> 16 } // p = (1 + |x|/16)^(-16) in Q16 ~= exp(-|x|)
	// sigmoid(x) = 1 / (1 + exp(-x))
	sig: i64
	if x >= 0 {
		sig = (i64(1) << 32) / (65536 + p)
	} else {
		sig = (p << 16) / (65536 + p)
	}
	return (x * sig) >> 16
}

iabs64  :: #force_inline proc "contextless" (x: i64) -> i64   { return -x if x < 0 else x }
iabs32  :: #force_inline proc "contextless" (x: i32) -> i32   { return -x if x < 0 else x }
iabs128 :: #force_inline proc "contextless" (x: i128) -> i128 { return -x if x < 0 else x }

ab2_sha256 :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256; sha2.init_256(&ctx)
	if len(data) > 0 do sha2.update(&ctx, data)
	sha2.final(&ctx, out[:]); return out
}
ab2_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0..<32 { hex[i*2] = alpha[d[i]>>4]; hex[i*2+1] = alpha[d[i]&0xF] }
	return hex
}
ab2_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v); dst[off+1] = u8(v>>8); dst[off+2] = u8(v>>16); dst[off+3] = u8(v>>24)
}
ab2_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 do dst[off+i] = u8(v >> uint(i*8))
}
ab2_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off+1])<<8) | (u32(src[off+2])<<16) | (u32(src[off+3])<<24)
}
ab2_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0; for i in 0..<8 do v |= u64(src[off+i]) << uint(i*8); return v
}
