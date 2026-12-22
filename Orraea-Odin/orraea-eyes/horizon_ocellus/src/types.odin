package horizon_ocellus

import "core:math"
import "core:simd"
import ar "../../eye_arith"
import abi "../../ocellus_abi"

// ============================================================================
// Eye II: The Horizon Eye (horizon-ocellus-a001)
// Cache-line aligned types, zero heap pointers, and certified directed-rounding
// interval arithmetic primitives (reusing eye_arith.Interval_F64 & next_up/down).
// ============================================================================

Interval_F64 :: ar.Interval_F64

// Exact IEEE-754 binary64 power of 2 for exp in [-1022, 1023] (no C99 0x1pN literals).
pow2_f64 :: #force_inline proc "contextless" (exp: int) -> f64 {
	return transmute(f64)(u64(1023 + exp) << 52)
}

// Certified tight IEEE-754 adjacent bounds verified by Python mpmath (80 dps):
// ln2_lo() < ln(2) < ln2_hi()
LN2_LO_BITS       :: u64(0x3fe6_2e42_fefa_39ef) // 0.6931471805599453
LN2_HI_BITS       :: u64(0x3fe6_2e42_fefa_39f0) // 0.6931471805599454
PI_LO_BITS        :: u64(0x4009_21fb_5444_2d18) // 3.141592653589793
PI_HI_BITS        :: u64(0x4009_21fb_5444_2d19) // 3.1415926535897936
MIN_SUBNORMAL_BIT :: u64(1)                     // 2^-1074
SQRT2_BITS        :: u64(0x3ff6_a09e_667f_3bcd)
INV_SQRT2_BITS    :: u64(0x3fe6_a09e_667f_3bcd)

ln2_lo            :: #force_inline proc "contextless" () -> f64 { return transmute(f64)LN2_LO_BITS }
ln2_hi            :: #force_inline proc "contextless" () -> f64 { return transmute(f64)LN2_HI_BITS }
pi_lo             :: #force_inline proc "contextless" () -> f64 { return transmute(f64)PI_LO_BITS }
pi_hi             :: #force_inline proc "contextless" () -> f64 { return transmute(f64)PI_HI_BITS }
min_subnormal_f64 :: #force_inline proc "contextless" () -> f64 { return transmute(f64)MIN_SUBNORMAL_BIT }
sqrt2_f64         :: #force_inline proc "contextless" () -> f64 { return transmute(f64)SQRT2_BITS }
inv_sqrt2_f64     :: #force_inline proc "contextless" () -> f64 { return transmute(f64)INV_SQRT2_BITS }

// Probe cost schedule (Law 3: explicit physical billing, never free).
COST_SATURATION_CEIL  :: u32(2)
COST_SHELL_LAPSE      :: u32(2)
COST_TWO_RADIUS_DRIFT :: u32(2)
COST_LADDER_VALIDATE  :: u32(1)
COST_LADDER_PIN       :: u32(1)
COST_BIT_AUDIT        :: u32(1)
COST_OOD_CALIB        :: u32(4)
COST_OOD_VEC_SCAN     :: u32(2)
COST_JOIN_CHECK       :: u32(1)

// External Lean constant control status (see scale_pin.odin & NEGATIVE-RESULTS.md).
CENTER_RECORD_BITS_1000_CONTROL  :: u64(288012)
CENTER_RECORD_BITS_SOURCE_VERIFIED :: false

Horizon_Error :: enum u8 {
	None                 = 0,
	Non_Finite_Input     = 1,
	Inverted_Interval    = 2,
	Invalid_A1           = 3,
	Invalid_A2_Low       = 4,
	Invalid_A2_Horizon   = 5,
	Invalid_Lapse_A      = 6,
	Invalid_Lapse_Z      = 7,
	Invalid_Drift_Param  = 8,
	Ladder_Empty         = 9,
	Ladder_Not_Antitone  = 10,
	Ladder_Out_Of_Range  = 11,
	Cardinality_Zero     = 12,
	Bit_Width_Range      = 13,
	Invalid_OOD_Dim      = 14,
	Invalid_OOD_Alpha    = 15,
	Invalid_OOD_Score    = 16,
	Invalid_OOD_Vector   = 17,
	Length_Mismatch      = 18,
	Causal_Violation     = 19,
	Overflow_Bound       = 20,
	Contradiction        = 21,
}

Horizon_Verdict :: enum u8 {
	Certified   = 0,
	Unresolved  = 1,
	Refused     = 2,
	Bit_Starved = 3,
	Contested   = 4,
}

SAT_MODE_SCALE_DOUBLING   :: u8(0)
SAT_MODE_SHELL_LAPSE      :: u8(1)
SAT_MODE_TWO_RADIUS_DRIFT :: u8(2)

BIT_MODE_EXACT_POW2      :: u8(0)
BIT_MODE_ENTROPY_LN      :: u8(1)
BIT_MODE_CONTROL_RECORD  :: u8(2)

// 64 B exact (1 cache line). Zero heap pointers.
Saturation_Ceiling :: struct #align(64) {
	h_lo:       f64,             // offset 0
	h_hi:       f64,             // offset 8
	r_lo:       f64,             // offset 16: A_2/(4*A_1) lower bound (0 for non-doubling modes)
	r_hi:       f64,             // offset 24: A_2/(4*A_1) upper bound
	deficit_hi: f64,             // offset 32: certified upper bound on 1 - r
	f_hi:       f64,             // offset 40: certified upper bound on A_1/H
	mode:       u8,              // offset 48
	verdict:    Horizon_Verdict, // offset 49
	err:        Horizon_Error,   // offset 50
	belnap:     abi.Belnap_Val,  // offset 51
	flags:      u32,             // offset 52
	probe_cost: u32,             // offset 56
	_pad:       u32,             // offset 60
}

#assert(size_of(Saturation_Ceiling) == 64)
#assert(align_of(Saturation_Ceiling) == 64)

// 64 B exact (1 cache line). Zero heap pointers.
Ladder_Pin :: struct #align(64) {
	query_lo:    f64,                 // offset 0
	query_hi:    f64,                 // offset 8
	rate_k:      f64,                 // offset 16: rate[k*] when certified
	bound_span:  f64,                 // offset 24: hi - lo certified width (0 when refused)
	level_k:     i32,                 // offset 32: certified k* or -1
	ladder_len:  u32,                 // offset 36
	straddle_lo: i32,                 // offset 40: lowest bracket index in [lo, hi]
	straddle_hi: i32,                 // offset 44: highest bracket index in [lo, hi]
	verdict:     Horizon_Verdict,     // offset 48
	err:         Horizon_Error,       // offset 49
	belnap:      abi.Belnap_Val,      // offset 50
	identity:    abi.Identity_Status, // offset 51
	probe_cost:  u32,                 // offset 52
	flags:       u32,                 // offset 56
	_pad:        u32,                 // offset 60
}

#assert(size_of(Ladder_Pin) == 64)
#assert(align_of(Ladder_Pin) == 64)

// 64 B exact (1 cache line). Zero heap pointers.
Bit_Audit :: struct #align(64) {
	cardinality: u64,             // offset 0: exact |M| for pow2 mode (0 for entropy-only)
	log_m_lo:    f64,             // offset 8: ln|M| lower bound
	log_m_hi:    f64,             // offset 16: ln|M| upper bound
	cap_ln_lo:   f64,             // offset 24: b * ln(2) lower bound
	cap_ln_hi:   f64,             // offset 32: b * ln(2) upper bound
	bit_budget:  u64,             // offset 40: b
	bit_deficit: u64,             // offset 48: max(0, ceil(log2 |M|) - b)
	mode:        u8,              // offset 56
	verdict:     Horizon_Verdict, // offset 57
	err:         Horizon_Error,   // offset 58
	belnap:      abi.Belnap_Val,  // offset 59
	probe_cost:  u32,             // offset 60
}

#assert(size_of(Bit_Audit) == 64)
#assert(align_of(Bit_Audit) == 64)

// 128 B exact (2 cache lines). Zero heap pointers.
OOD_Calib :: struct #align(64) {
	mu:                f64,                 // offset 0: m / d
	variance:          f64,                 // offset 8: 2*m*(d-m) / (d^2*(d+2))
	cantelli_q_hi:     f64,                 // offset 16: loose Cantelli upper tail quantile
	beta_q_lo:         f64,                 // offset 24: tight outward-safe Beta quantile lo
	beta_q_hi:         f64,                 // offset 32: tight outward-safe Beta quantile hi
	p_upper_hi:        f64,                 // offset 40: upper bound on P(X >= obs_score)
	obs_score:         f64,                 // offset 48: observed projection ratio ||P_W v||^2 / ||v||^2
	m:                 u32,                 // offset 56
	d:                 u32,                 // offset 60
	alpha:             f64,                 // offset 64
	raw_threshold:     f64,                 // offset 72
	score_margin:      f64,                 // offset 80
	min_margin:        f64,                 // offset 88
	participation:     f64,                 // offset 96: effective dimension (||v||_2^2)^2 / ||v||_4^4
	min_participation: f64,                 // offset 104
	probe_cost:        u32,                 // offset 112
	bulk_collision:    bool,                // offset 116: raw_threshold <= beta_q_hi
	accepted_ood:      bool,                // offset 117
	verdict:           Horizon_Verdict,     // offset 118
	err:               Horizon_Error,       // offset 119
	belnap:            abi.Belnap_Val,      // offset 120
	identity:          abi.Identity_Status, // offset 121
	_pad:              [6]u8,               // offset 122..127
}

#assert(size_of(OOD_Calib) == 128)
#assert(align_of(OOD_Calib) == 64)

// ============================================================================
// Directed-rounding interval primitives (sound without altering MXCSR).
// ============================================================================

interval_nan :: #force_inline proc "contextless" () -> Interval_F64 {
	nan := transmute(f64)u64(0x7ff8_0000_0000_0000)
	return Interval_F64{lo = nan, hi = nan}
}

interval_point :: #force_inline proc "contextless" (x: f64) -> Interval_F64 {
	return Interval_F64{lo = x, hi = x}
}

f64_biased_exp :: #force_inline proc "contextless" (x: f64) -> int {
	return int((transmute(u64)x >> 52) & 0x7ff)
}

// Conservative outward rounding of a single finite f64 sum/diff/mul/div/sqrt.
iv_add :: proc "contextless" (a, b: Interval_F64) -> Interval_F64 {
	if !ar.interval_valid(a) || !ar.interval_valid(b) {
		return interval_nan()
	}
	lo := ar.f64_next_down(a.lo + b.lo)
	hi := ar.f64_next_up(a.hi + b.hi)
	if a.lo == 0.0 && b.lo == 0.0 {
		lo = 0.0
	}
	if a.hi == 0.0 && b.hi == 0.0 {
		hi = 0.0
	}
	// If rounding overflowed to Inf, return NaN interval to fail closed.
	if !ar.f64_is_finite_bits(lo) || !ar.f64_is_finite_bits(hi) {
		return interval_nan()
	}
	return Interval_F64{lo = lo, hi = hi}
}

iv_sub :: proc "contextless" (a, b: Interval_F64) -> Interval_F64 {
	if !ar.interval_valid(a) || !ar.interval_valid(b) {
		return interval_nan()
	}
	if a.lo == a.hi && b.lo == b.hi && a.lo == b.lo {
		return Interval_F64{lo = 0.0, hi = 0.0}
	}
	lo := ar.f64_next_down(a.lo - b.hi)
	hi := ar.f64_next_up(a.hi - b.lo)
	if !ar.f64_is_finite_bits(lo) || !ar.f64_is_finite_bits(hi) {
		return interval_nan()
	}
	return Interval_F64{lo = lo, hi = hi}
}

// Directed multiplication of two non-negative intervals with subnormal-underflow safety:
// if exact product > 0 underflows to 0.0, hi is kept >= MIN_SUBNORMAL_F64.
iv_mul_nonneg :: proc "contextless" (a, b: Interval_F64) -> Interval_F64 {
	if !ar.interval_valid(a) || !ar.interval_valid(b) || a.lo < 0.0 || b.lo < 0.0 {
		return interval_nan()
	}
	if a.hi == 0.0 || b.hi == 0.0 {
		return Interval_F64{lo = 0.0, hi = 0.0}
	}
	lo := 0.0
	if a.lo > 0.0 && b.lo > 0.0 {
		p := a.lo * b.lo
		if p == 0.0 {
			lo = 0.0
		} else {
			lo = max(0.0, ar.f64_next_down(p))
		}
	}
	p_hi := a.hi * b.hi
	hi := ar.f64_next_up(p_hi)
	if p_hi == 0.0 {
		hi = min_subnormal_f64()
	}
	if !ar.f64_is_finite_bits(lo) || !ar.f64_is_finite_bits(hi) {
		return interval_nan()
	}
	return Interval_F64{lo = lo, hi = hi}
}

// Directed division a / b for a >= 0, b.lo > 0 using FMA residual refinement in normal range.
iv_div_nonneg_pos :: proc "contextless" (a, b: Interval_F64) -> Interval_F64 {
	if !ar.interval_valid(a) || !ar.interval_valid(b) || a.lo < 0.0 || b.lo <= 0.0 {
		return interval_nan()
	}
	// Exact zero numerator stays exact [0, 0].
	if a.lo == 0.0 && a.hi == 0.0 {
		return Interval_F64{lo = 0.0, hi = 0.0}
	}
	lo := 0.0
	if a.lo > 0.0 {
		q := a.lo / b.hi
		if !ar.f64_is_finite_bits(q) {
			return interval_nan()
		}
		eq := f64_biased_exp(q)
		eb := f64_biased_exp(b.hi)
		if eq > 1 && eb > 1 && (eq - 1023) + (eb - 1023) >= -960 && (eq - 1023) + (eb - 1023) <= 1020 {
			rem := simd.extract(simd.fused_mul_add(simd.f64x4(-q), simd.f64x4(b.hi), simd.f64x4(a.lo)), 0)
			if rem >= 0.0 {
				lo = q
			} else {
				lo = max(0.0, ar.f64_next_down(q))
			}
		} else {
			lo = 0.0 if q == 0.0 else max(0.0, ar.f64_next_down(q))
		}
	}
	hi := 0.0
	if a.hi > 0.0 {
		q := a.hi / b.lo
		if !ar.f64_is_finite_bits(q) {
			return interval_nan()
		}
		if q == 0.0 {
			hi = min_subnormal_f64()
		} else {
			eq := f64_biased_exp(q)
			eb := f64_biased_exp(b.lo)
			if eq > 1 && eb > 1 && (eq - 1023) + (eb - 1023) >= -960 && (eq - 1023) + (eb - 1023) <= 1020 {
				rem := simd.extract(simd.fused_mul_add(simd.f64x4(-q), simd.f64x4(b.lo), simd.f64x4(a.hi)), 0)
				if rem <= 0.0 {
					hi = q
				} else {
					hi = ar.f64_next_up(q)
				}
			} else {
				hi = ar.f64_next_up(q)
			}
		}
	}
	if !ar.f64_is_finite_bits(lo) || !ar.f64_is_finite_bits(hi) {
		return interval_nan()
	}
	return Interval_F64{lo = lo, hi = hi}
}

// Directed division for signed numerator a and strictly positive denominator b.
iv_div_signed_pos :: proc "contextless" (a: Interval_F64, b: Interval_F64) -> Interval_F64 {
	if !ar.interval_valid(a) || !ar.interval_valid(b) || b.lo <= 0.0 {
		return interval_nan()
	}
	// lo endpoint: minimize a / b
	q_lo := a.lo / b.hi if a.lo >= 0.0 else a.lo / b.lo
	// hi endpoint: maximize a / b
	q_hi := a.hi / b.lo if a.hi >= 0.0 else a.hi / b.hi
	if !ar.f64_is_finite_bits(q_lo) || !ar.f64_is_finite_bits(q_hi) {
		return interval_nan()
	}
	lo := ar.f64_next_down(q_lo)
	hi := ar.f64_next_up(q_hi)
	if a.lo == 0.0 { lo = 0.0 }
	if a.hi == 0.0 { hi = 0.0 }
	if !ar.f64_is_finite_bits(lo) || !ar.f64_is_finite_bits(hi) {
		return interval_nan()
	}
	return Interval_F64{lo = lo, hi = hi}
}

// Directed sqrt for non-negative interval with FMA residual refinement in normal range.
iv_sqrt :: proc "contextless" (a: Interval_F64) -> Interval_F64 {
	if !ar.interval_valid(a) || a.lo < 0.0 {
		return interval_nan()
	}
	lo := 0.0
	if a.lo > 0.0 {
		s := math.sqrt(a.lo)
		if !ar.f64_is_finite_bits(s) {
			return interval_nan()
		}
		if s >= pow2_f64(-480) && s <= pow2_f64(500) {
			rem := simd.extract(simd.fused_mul_add(simd.f64x4(-s), simd.f64x4(s), simd.f64x4(a.lo)), 0)
			lo = s if rem >= 0.0 else max(0.0, ar.f64_next_down(s))
		} else {
			lo = max(0.0, ar.f64_next_down(s))
		}
	}
	hi := 0.0
	if a.hi > 0.0 {
		s := math.sqrt(a.hi)
		if !ar.f64_is_finite_bits(s) {
			return interval_nan()
		}
		if s >= pow2_f64(-480) && s <= pow2_f64(500) {
			rem := simd.extract(simd.fused_mul_add(simd.f64x4(-s), simd.f64x4(s), simd.f64x4(a.hi)), 0)
			hi = s if rem <= 0.0 else ar.f64_next_up(s)
		} else {
			hi = ar.f64_next_up(s)
		}
	}
	if !ar.f64_is_finite_bits(lo) || !ar.f64_is_finite_bits(hi) {
		return interval_nan()
	}
	return Interval_F64{lo = lo, hi = hi}
}

// Certified interval ln(x) for positive finite scalar x using exact binary exponent
// reduction + atanh series with explicit remainder bound (zero libm accuracy trust!).
iv_ln_scalar :: proc "contextless" (x: f64) -> Interval_F64 {
	if !ar.f64_is_finite_bits(x) || x <= 0.0 {
		return interval_nan()
	}
	if x == 1.0 {
		return Interval_F64{lo = 0.0, hi = 0.0}
	}
	// Extract exact x = m * 2^k with m in [1, 2) (handles subnormals via scaling by 2^54).
	scaled := x
	k := 0
	if f64_biased_exp(scaled) == 0 {
		scaled *= pow2_f64(54)
		k -= 54
	}
	bits := transmute(u64)scaled
	exp_raw := int((bits >> 52) & 0x7ff) - 1023
	k += exp_raw
	m := transmute(f64)((bits & 0x000f_ffff_ffff_ffff) | (u64(1023) << 52))
	if m > sqrt2_f64() {
		m *= 0.5
		k += 1
	}
	// Now x == m * 2^k EXACTLY, with m in [1/sqrt(2), sqrt(2)] (~[0.7071, 1.4143]).
	// Compute u = (m - 1) / (m + 1) in interval arithmetic; |u| <= 0.1716.
	mv := interval_point(m)
	num := iv_sub(mv, interval_point(1.0))
	den := iv_add(mv, interval_point(1.0))
	u := iv_div_signed_pos(num, den)
	if !ar.interval_valid(u) {
		return interval_nan()
	}
	u_abs := max(abs(u.lo), abs(u.hi))
	u2 := ar.interval_mul(u, u)
	// ln(m) = 2 * sum_{j=0}^{12} u^(2j+1)/(2j+1) + R_13
	// |R_13| <= 2 * u_abs^27 / (27 * (1 - u_abs^2))
	term := u
	sum := u
	for j := 1; j <= 12; j += 1 {
		term = ar.interval_mul(term, u2)
		scaled_t := iv_div_signed_pos(term, interval_point(f64(2*j + 1)))
		sum = iv_add(sum, scaled_t)
	}
	// Conservative remainder bound
	u2_hi := max(u2.hi, 0.0)
	// u_abs <= 0.172 -> u2_hi < 0.03 -> 2 * u_abs^27 / (27 * (1 - u2_hi)) < 1e-21
	rem_iv := interval_point(u_abs)
	for _ in 0 ..< 26 {
		rem_iv = iv_mul_nonneg(rem_iv, interval_point(u_abs))
	}
	one_minus := iv_sub(interval_point(1.0), interval_point(u2_hi))
	rem_bound := iv_div_nonneg_pos(iv_mul_nonneg(interval_point(2.0), rem_iv), iv_mul_nonneg(interval_point(27.0), one_minus)).hi
	ln_m := iv_mul_signed_scalar(sum, 2.0)
	ln_m.lo = ar.f64_next_down(ln_m.lo - rem_bound)
	ln_m.hi = ar.f64_next_up(ln_m.hi + rem_bound)

	if k == 0 {
		return ln_m
	}
	ln2 := Interval_F64{lo = ln2_lo(), hi = ln2_hi()}
	kf := f64(k)
	k_ln2 := iv_mul_signed_scalar_iv(kf, ln2)
	return iv_add(k_ln2, ln_m)
}

iv_ln :: proc "contextless" (x: Interval_F64) -> Interval_F64 {
	if !ar.interval_valid(x) || x.lo <= 0.0 {
		return interval_nan()
	}
	lo_iv := iv_ln_scalar(x.lo)
	hi_iv := iv_ln_scalar(x.hi)
	if !ar.interval_valid(lo_iv) || !ar.interval_valid(hi_iv) {
		return interval_nan()
	}
	return Interval_F64{lo = lo_iv.lo, hi = hi_iv.hi}
}

iv_mul_signed_scalar :: proc "contextless" (a: Interval_F64, s: f64) -> Interval_F64 {
	return iv_mul_signed_scalar_iv(s, a)
}

iv_mul_signed_scalar_iv :: proc "contextless" (s: f64, a: Interval_F64) -> Interval_F64 {
	if !ar.f64_is_finite_bits(s) || !ar.interval_valid(a) {
		return interval_nan()
	}
	if s == 0.0 {
		return Interval_F64{lo = 0.0, hi = 0.0}
	}
	res := ar.interval_mul(interval_point(s), a)
	if !ar.interval_valid(res) {
		return interval_nan()
	}
	return res
}

// Certified interval exp(x) using exact reduction x = k*ln(2) + r (|r| <= ln(2)/2)
// and Taylor order 22 with explicit Lagrange remainder bound.
iv_exp_scalar :: proc "contextless" (x: f64) -> Interval_F64 {
	if !ar.f64_is_finite_bits(x) {
		return interval_nan()
	}
	if x == 0.0 {
		return Interval_F64{lo = 1.0, hi = 1.0}
	}
	// Underflow/overflow guard
	if x < -745.2 {
		return Interval_F64{lo = 0.0, hi = min_subnormal_f64()}
	}
	if x > 709.78 {
		return interval_nan()
	}
	k_f := math.round_f64(x / ln2_lo())
	k := int(k_f)
	if k < -1075 {
		return Interval_F64{lo = 0.0, hi = min_subnormal_f64()}
	}
	if k > 1023 {
		return interval_nan()
	}
	ln2 := Interval_F64{lo = ln2_lo(), hi = ln2_hi()}
	r := iv_sub(interval_point(x), iv_mul_signed_scalar_iv(f64(k), ln2))
	if !ar.interval_valid(r) {
		return interval_nan()
	}
	r_abs := max(abs(r.lo), abs(r.hi))
	// Taylor sum_{n=0}^{22} r^n / n!
	sum := interval_point(1.0)
	term := interval_point(1.0)
	fact_inv := interval_point(1.0)
	r_pow := interval_point(1.0)
	for n := 1; n <= 22; n += 1 {
		r_pow = ar.interval_mul(r_pow, r)
		fact_inv = iv_div_nonneg_pos(fact_inv, interval_point(f64(n)))
		term = ar.interval_mul(r_pow, fact_inv)
		sum = iv_add(sum, term)
	}
	// Remainder: |R_22| <= exp(r_abs) * r_abs^23 / 23! <= 2.0 * r_abs^23 / 23! (since r_abs < 0.35 -> exp < 1.42 < 2.0)
	rem_p := interval_point(1.0)
	rem_f := interval_point(1.0)
	for n := 1; n <= 23; n += 1 {
		rem_p = iv_mul_nonneg(rem_p, interval_point(r_abs))
		rem_f = iv_div_nonneg_pos(rem_f, interval_point(f64(n)))
	}
	rem_b := iv_mul_nonneg(interval_point(2.0), iv_mul_nonneg(rem_p, rem_f)).hi
	exp_r := Interval_F64{
		lo = max(0.0, ar.f64_next_down(sum.lo - rem_b)),
		hi = ar.f64_next_up(sum.hi + rem_b),
	}
	if !ar.interval_valid(exp_r) {
		return interval_nan()
	}
	// Scale by exact 2^k (handles subnormal k in [-1074, -1023] cleanly).
	if k >= -1022 {
		scale := pow2_f64(k)
		return iv_mul_nonneg(exp_r, interval_point(scale))
	}
	// k in [-1075, -1023]: split into 2^-1022 * 2^(k+1022)
	s1 := pow2_f64(-1022)
	s2 := pow2_f64(k + 1022)
	return iv_mul_nonneg(iv_mul_nonneg(exp_r, interval_point(s1)), interval_point(s2))
}

iv_exp :: proc "contextless" (x: Interval_F64) -> Interval_F64 {
	if !ar.interval_valid(x) {
		return interval_nan()
	}
	lo_iv := iv_exp_scalar(x.lo)
	hi_iv := iv_exp_scalar(x.hi)
	if !ar.interval_valid(lo_iv) || !ar.interval_valid(hi_iv) {
		return interval_nan()
	}
	return Interval_F64{lo = lo_iv.lo, hi = hi_iv.hi}
}

// Certified interval power a^n for non-negative interval a and non-negative integer n.
iv_pow_u32 :: proc "contextless" (a: Interval_F64, n: u32) -> Interval_F64 {
	if !ar.interval_valid(a) || a.lo < 0.0 {
		return interval_nan()
	}
	if n == 0 {
		return Interval_F64{lo = 1.0, hi = 1.0}
	}
	res := Interval_F64{lo = 1.0, hi = 1.0}
	base := a
	exp := n
	for exp > 0 {
		if (exp & 1) != 0 {
			res = iv_mul_nonneg(res, base)
			if !ar.interval_valid(res) {
				return interval_nan()
			}
		}
		exp >>= 1
		if exp > 0 {
			base = iv_mul_nonneg(base, base)
			if !ar.interval_valid(base) {
				return interval_nan()
			}
		}
	}
	return res
}

// Exact outward interval enclosure of u64 integer (for u64 > 2^53).
iv_from_u64 :: proc "contextless" (v: u64) -> Interval_F64 {
	f := f64(v)
	if v <= (u64(1) << 53) {
		return Interval_F64{lo = f, hi = f}
	}
	return Interval_F64{lo = ar.f64_next_down(f), hi = ar.f64_next_up(f)}
}
