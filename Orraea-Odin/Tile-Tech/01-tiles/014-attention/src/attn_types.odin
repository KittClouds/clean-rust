package attention

// ============================================================================
// ATTENTION · attention-a001 (Tile 03 · The Contextual Computational Cell)
// Zero-float pure-integer bare-metal contextual computation substrate:
//   - Distinct typed contracts: VALUE, BOUND, OBLIGATION, STATE, RANK, REFINE, STREAM
//   - Distinct attention families (zero semantic substitution!):
//       STANDARD, BCA_PLAIN, BCA_GLA_GATED (arXiv:2612.22625v1), BCA_SW,
//       GDA2_RECURRENT, GDA2_CHUNK_WY (arXiv:2605.22791v2), CANONICAL_DELTA_CANDIDATE
//   - Proven wide arithmetic (i128 + exact 256-bit cross-multiplier!)
//   - Zero floats, zero `do`, zero bright-eye, zero new ocellus_abi_v2 slots
//   - Authority: proposed / Qualification: HOLD (ai_only_self_audit)
// ============================================================================

import "core:crypto/sha2"

ATTN_POLICY_ID :: u32(0x4154_0001) // "AT" v1
ATTN_MAGIC     :: u32(0x4154_0001)
ATTN_FMT_VER   :: u16(1)

ATTN_Q20_SHIFT :: uint(20)
ATTN_Q20_ONE   :: i64(1 << 20) // 1,048,576
ATTN_Q12_SHIFT :: uint(12)
ATTN_Q12_ONE   :: i64(1 << 12) // 4,096

Attn_Contract :: enum u8 {
	VALUE      = 0, // Complete declared numerical result
	BOUND      = 1, // Sound enclosure [lo, hi]
	OBLIGATION = 2, // Certified requested predicate (strict or non-strict)
	STATE      = 3, // Recurrent continuation semantics (cannot be skipped!)
	RANK       = 4, // Ordered top-k attention weights/keys
	REFINE     = 5, // Progressive refinement step
	STREAM     = 6, // Online streaming softmax / scan execution
}

Attn_Family :: enum u8 {
	STANDARD                  = 0, // Scaled dot-product softmax attention
	BCA_PLAIN                 = 1, // arXiv:2612.22625v1 Eqs. 1-4, 9-11
	BCA_GLA_GATED             = 2, // arXiv:2612.22625v1 Eqs. 5-7, 12-14, 21 (vector-gated)
	BCA_SW                    = 3, // arXiv:2612.22625v1 Sec. 2.6 sliding-window BCA
	GDA2_RECURRENT            = 4, // arXiv:2605.22791v2 Eqs. 8-10, 30
	GDA2_CHUNK_WY             = 5, // arXiv:2605.22791v2 Eqs. 18-25, 31-47
	CANONICAL_DELTA_CANDIDATE = 6, // Pre-acquisition exploratory delta candidate (distinct!)
}

Attn_Status :: enum u8 {
	OK             = 0,
	UNRESOLVED     = 1,
	ALL_MASKED     = 2,
	INVALID_INPUT  = 3,
	OVERFLOW_GUARD = 4,
	HOLD_UNPROVEN  = 5,
}

Attn_Exp_Mode :: enum u8 {
	TAYLOR3 = 0,
	TAYLOR4 = 1,
	LUT8    = 2,
	LUT16   = 3,
}

ATTN_BELNAP_UNKNOWN   :: u8(0)
ATTN_BELNAP_TRUE      :: u8(1)
ATTN_BELNAP_FALSE     :: u8(2)
ATTN_BELNAP_CONTESTED :: u8(3)

ATTN_FLAG_ZERO_FLOAT   :: u8(1 << 0)
ATTN_FLAG_BOUND_SOUND  :: u8(1 << 1)
ATTN_FLAG_DIVFREE      :: u8(1 << 2)
ATTN_FLAG_SPEC_BOUND   :: u8(1 << 3)
ATTN_FLAG_STATE_KEPT   :: u8(1 << 4)
ATTN_FLAG_FALLBACK_HIT :: u8(1 << 5)

// ---- Frozen Zero-Padding ABI Structs (with full offset #asserts) ----

Attn_Interval_16 :: struct #align(16) {
	lo: i64, // 0..8
	hi: i64, // 8..16
}
#assert(size_of(Attn_Interval_16) == 16 && align_of(Attn_Interval_16) == 16)
#assert(offset_of(Attn_Interval_16, lo) == 0)
#assert(offset_of(Attn_Interval_16, hi) == 8)

Attn_Rat_32 :: struct #align(16) {
	num: i128, // 0..16
	den: i128, // 16..32
}
#assert(size_of(Attn_Rat_32) == 32 && align_of(Attn_Rat_32) == 16)
#assert(offset_of(Attn_Rat_32, num) == 0)
#assert(offset_of(Attn_Rat_32, den) == 16)

Attn_Context_Epoch_32 :: struct #align(16) {
	epoch_id:       u32, // 0..4
	epoch_len:      u32, // 4..8
	seq_len:        u32, // 8..12
	head_dim:       u16, // 12..14
	sla_rank_r:     u8,  // 14
	sla_val_m:      u8,  // 15
	scale_mul_q20:  u32, // 16..20
	scale_shift:    u16, // 20..22
	family:         u8,  // 22
	exp_mode:       u8,  // 23
	eta_gate_q20:   u32, // 24..28
	rate_cap_q20:   u32, // 28..32
}
#assert(size_of(Attn_Context_Epoch_32) == 32 && align_of(Attn_Context_Epoch_32) == 16)
#assert(offset_of(Attn_Context_Epoch_32, epoch_id) == 0)
#assert(offset_of(Attn_Context_Epoch_32, epoch_len) == 4)
#assert(offset_of(Attn_Context_Epoch_32, seq_len) == 8)
#assert(offset_of(Attn_Context_Epoch_32, head_dim) == 12)
#assert(offset_of(Attn_Context_Epoch_32, sla_rank_r) == 14)
#assert(offset_of(Attn_Context_Epoch_32, sla_val_m) == 15)
#assert(offset_of(Attn_Context_Epoch_32, scale_mul_q20) == 16)
#assert(offset_of(Attn_Context_Epoch_32, scale_shift) == 20)
#assert(offset_of(Attn_Context_Epoch_32, family) == 22)
#assert(offset_of(Attn_Context_Epoch_32, exp_mode) == 23)
#assert(offset_of(Attn_Context_Epoch_32, eta_gate_q20) == 24)
#assert(offset_of(Attn_Context_Epoch_32, rate_cap_q20) == 28)

Attn_Receipt_64 :: struct #align(64) {
	magic_ver:      u32, // 0..4
	contract:       u8,  // 4
	family:         u8,  // 5
	belnap:         u8,  // 6
	flags:          u8,  // 7
	status:         u8,  // 8
	exp_mode:       u8,  // 9
	batch_b:        u16, // 10..12
	n_tokens:       u32, // 12..16
	planes_used:    u32, // 16..20
	planes_total:   u32, // 20..24
	exp_evals:      u32, // 24..28
	mismatches:     u32, // 28..32
	rom_bytes:      u32, // 32..36
	state_bytes:    u32, // 36..40
	meta_bytes:     u32, // 40..44
	checksum_crc32: u32, // 44..48
	elapsed_ns:     u64, // 48..56
	custody_digest: u64, // 56..64
}
#assert(size_of(Attn_Receipt_64) == 64 && align_of(Attn_Receipt_64) == 64)
#assert(offset_of(Attn_Receipt_64, magic_ver) == 0)
#assert(offset_of(Attn_Receipt_64, contract) == 4)
#assert(offset_of(Attn_Receipt_64, family) == 5)
#assert(offset_of(Attn_Receipt_64, belnap) == 6)
#assert(offset_of(Attn_Receipt_64, flags) == 7)
#assert(offset_of(Attn_Receipt_64, status) == 8)
#assert(offset_of(Attn_Receipt_64, exp_mode) == 9)
#assert(offset_of(Attn_Receipt_64, batch_b) == 10)
#assert(offset_of(Attn_Receipt_64, n_tokens) == 12)
#assert(offset_of(Attn_Receipt_64, planes_used) == 16)
#assert(offset_of(Attn_Receipt_64, planes_total) == 20)
#assert(offset_of(Attn_Receipt_64, exp_evals) == 24)
#assert(offset_of(Attn_Receipt_64, mismatches) == 28)
#assert(offset_of(Attn_Receipt_64, rom_bytes) == 32)
#assert(offset_of(Attn_Receipt_64, state_bytes) == 36)
#assert(offset_of(Attn_Receipt_64, meta_bytes) == 40)
#assert(offset_of(Attn_Receipt_64, checksum_crc32) == 44)
#assert(offset_of(Attn_Receipt_64, elapsed_ns) == 48)
#assert(offset_of(Attn_Receipt_64, custody_digest) == 56)

Attn_Mother_64 :: struct #align(64) {
	policy_id:           u32,    // 0..4
	format_ver:          u16,    // 4..6
	zero_float_locked:   u8,     // 6
	zero_warm_alloc:     u8,     // 7
	constitutional_salt: u64,    // 8..16
	no_silent_overflow:  u8,     // 16
	contracts_distinct:  u8,     // 17
	families_distinct:   u8,     // 18
	cold_h_integrity:    u8,     // 19
	ocellus_slots_used:  u8,     // 20 (MUST stay 0)
	bca_spec_bound:      u8,     // 21 (arXiv:2612.22625v1)
	gda2_spec_bound:     u8,     // 22 (arXiv:2605.22791v2)
	reserved_align:      [41]u8, // 23..64
}
#assert(size_of(Attn_Mother_64) == 64 && align_of(Attn_Mother_64) == 64)

attn_make_mother :: proc "contextless" () -> Attn_Mother_64 {
	return Attn_Mother_64{
		policy_id           = ATTN_POLICY_ID,
		format_ver          = ATTN_FMT_VER,
		zero_float_locked   = 1,
		zero_warm_alloc     = 1,
		constitutional_salt = 0x5EED_4154_CA11_2026,
		no_silent_overflow  = 1,
		contracts_distinct  = 1,
		families_distinct   = 1,
		cold_h_integrity    = 1,
		ocellus_slots_used  = 0,
		bca_spec_bound      = 1,
		gda2_spec_bound     = 1,
	}
}

// ---- Exact Pure-Integer Division, Rounding & Wide 256-Bit Comparison ----

attn_floor_div_i128 :: #force_inline proc "contextless" (num, den: i128) -> i128 {
	// den > 0 assumed by callers (checked at API boundary!)
	q := num / den
	r := num % den
	if r < 0 { q -= 1 }
	return q
}

attn_ceil_div_i128 :: #force_inline proc "contextless" (num, den: i128) -> i128 {
	// den > 0 assumed by callers
	q := num / den
	r := num % den
	if r > 0 { q += 1 }
	return q
}

attn_ceil_div_i64 :: #force_inline proc "contextless" (num, den: i64) -> i64 {
	q := num / den
	r := num % den
	if r > 0 { q += 1 }
	return q
}

attn_floor_div_i64 :: #force_inline proc "contextless" (num, den: i64) -> i64 {
	q := num / den
	r := num % den
	if r < 0 { q -= 1 }
	return q
}

attn_round_rshift_sym_i128 :: #force_inline proc "contextless" (val: i128, shift: uint) -> i128 {
	if shift == 0 { return val }
	half := i128(1) << (shift - 1)
	if val >= 0 { return (val + half) >> shift }
	return -((-val + half) >> shift)
}

attn_round_div_sym_i128 :: #force_inline proc "contextless" (num, den: i128) -> i128 {
	if num >= 0 { return (num + (den >> 1)) / den }
	return -((-num + (den >> 1)) / den)
}

attn_abs_i128 :: #force_inline proc "contextless" (x: i128) -> u128 {
	if x >= 0 { return u128(x) }
	return u128(-(x + 1)) + 1 // safe even for min(i128)!
}

// Exact unsigned 64x64 -> 128 helper and 128x128 -> 256-bit product (hi, lo: u128)
attn_mul_u128_wide :: proc "contextless" (a, b: u128) -> (hi: u128, lo: u128) {
	mask64 :: u128(0xFFFF_FFFF_FFFF_FFFF)
	a_lo := a & mask64
	a_hi := a >> 64
	b_lo := b & mask64
	b_hi := b >> 64

	p0 := a_lo * b_lo
	p1 := a_lo * b_hi
	p2 := a_hi * b_lo
	p3 := a_hi * b_hi

	mid := (p0 >> 64) + (p1 & mask64) + (p2 & mask64)
	lo = (p0 & mask64) | (mid << 64)
	hi = p3 + (p1 >> 64) + (p2 >> 64) + (mid >> 64)
	return hi, lo
}

// Exact overflow-free comparison of signed rational n1/d1 vs n2/d2 (d1 > 0, d2 > 0).
// Returns -1 if n1/d1 < n2/d2, 0 if equal, +1 if >.
attn_cmp_rat_i128 :: proc "contextless" (n1, d1, n2, d2: i128) -> int {
	neg1 := n1 < 0
	neg2 := n2 < 0
	if neg1 && !neg2 { return -1 }
	if !neg1 && neg2 { return 1 }
	// Same sign: compare |n1|*d2 vs |n2|*d1 in exact 256 bits
	hi1, lo1 := attn_mul_u128_wide(attn_abs_i128(n1), u128(d2))
	hi2, lo2 := attn_mul_u128_wide(attn_abs_i128(n2), u128(d1))
	cmp := 0
	if hi1 < hi2 || (hi1 == hi2 && lo1 < lo2) {
		cmp = -1
	} else if hi1 > hi2 || (hi1 == hi2 && lo1 > lo2) {
		cmp = 1
	}
	return -cmp if neg1 else cmp
}

// Checked i128 addition: returns (sum, ok)
attn_checked_add_i128 :: #force_inline proc "contextless" (a, b: i128) -> (i128, bool) {
	maxv :: i128((~u128(0)) >> 1)
	minv :: -maxv - 1
	if b > 0 && a > maxv - b { return 0, false }
	if b < 0 && a < minv - b { return 0, false }
	return a + b, true
}

// Safe i128 saturating/checked multiplication check (fits in signed i128)
attn_mul_fits_i128 :: #force_inline proc "contextless" (a, b: i128) -> (i128, bool) {
	if a == 0 || b == 0 { return 0, true }
	neg := (a < 0) != (b < 0)
	hi, lo := attn_mul_u128_wide(attn_abs_i128(a), attn_abs_i128(b))
	if hi != 0 { return 0, false }
	max_pos :: u128(1) << 127
	if !neg {
		if lo >= max_pos { return 0, false }
		return i128(lo), true
	}
	if lo > max_pos { return 0, false }
	if lo == max_pos { return -i128(max_pos - 1) - 1, true }
	return -i128(lo), true
}

// Exact signed integer floor sqrt via Newton/binary search (for 1/sqrt(d_k) checks)
attn_isqrt_u64 :: proc "contextless" (n: u64) -> u64 {
	if n < 2 { return n }
	lo: u64 = 1
	hi: u64 = min(n, u64(0xFFFF_FFFF))
	ans: u64 = 1
	for lo <= hi {
		mid := lo + ((hi - lo) >> 1)
		if mid <= n / mid {
			ans = mid
			lo = mid + 1
		} else {
			hi = mid - 1
		}
	}
	return ans
}

// Compute exact outward-rounded Q20 multiplier bounds for 1/sqrt(d_k):
//   floor(2^20 / sqrt(d_k)) and ceil(2^20 / sqrt(d_k))
attn_inv_sqrt_q20_bounds :: proc "contextless" (d_k: u64) -> (lo_q20: i64, hi_q20: i64) {
	if d_k == 0 { return 0, 0 }
	num := u128(1) << 40 // (2^20)^2
	// floor(sqrt(num / d_k)) = floor(2^20 / sqrt(d_k))
	q_fl := num / u128(d_k)
	// binary search exact u128 isqrt
	lo: u128 = 0
	hi: u128 = u128(1) << 21
	for lo < hi {
		mid := (lo + hi + 1) >> 1
		if mid * mid <= q_fl { lo = mid } else { hi = mid - 1 }
	}
	lo_q20 = i64(lo)
	if lo * lo * u128(d_k) == num {
		hi_q20 = lo_q20
	} else {
		hi_q20 = lo_q20 + 1
	}
	return lo_q20, hi_q20
}

attn_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
	crc := u32(0xFFFF_FFFF)
	for b in data {
		crc ~= u32(b)
		for _ in 0 ..< 8 {
			mask := -(crc & 1)
			crc = (crc >> 1) ~ (0xEDB8_8320 & mask)
		}
	}
	return ~crc
}

ATTN_Rng :: struct { s: u64 }

attn_rng_seed :: #force_inline proc "contextless" (seed: u64) -> ATTN_Rng {
	return ATTN_Rng{s = seed * 0x9E37_79B9_7F4A_7C15 + 0xBF58_476D_1CE4_E5B9}
}

attn_rng_u64 :: #force_inline proc "contextless" (r: ^ATTN_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

attn_rng_range_i64 :: #force_inline proc "contextless" (r: ^ATTN_Rng, lo, hi: i64) -> i64 {
	span := u64(hi - lo + 1)
	return lo + i64(attn_rng_u64(r) % span)
}

attn_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	if len(data) > 0 { sha2.update(&ctx, data) }
	sha2.final(&ctx, out[:])
	return out
}

attn_hex32 :: proc "contextless" (d: [32]u8) -> (hex: [64]u8) {
	alpha := "0123456789abcdef"
	for i in 0 ..< 32 {
		hex[i * 2]     = alpha[d[i] >> 4]
		hex[i * 2 + 1] = alpha[d[i] & 0xF]
	}
	return hex
}
