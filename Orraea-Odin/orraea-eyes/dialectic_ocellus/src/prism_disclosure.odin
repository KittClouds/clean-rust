package dialectic_ocellus

import "core:math"
import "core:math/bits"
import ar "../../eye_arith"
import abi "../../ocellus_abi"

// ============================================================================
// Blade 1 · Proposition Membrane, Belnap+Narcissus Adjudicator,
// Zero-libm u128 Microbit log2 & Chained Disclosure Firewall
// ============================================================================

// Exact IEEE-754 certified constants (verified against mpmath 80 dps in verify_dialectic.py):
// 1 / ln(2) = 1.4426950408889634073599246810018921374266459541529859341354494069...
INV_LN2_LO_BITS :: u64(0x3FF7_1547_652B_82FE) // strict lower bound <= 1/ln(2)
INV_LN2_HI_BITS :: u64(0x3FF7_1547_652B_82FF) // strict upper bound >= 1/ln(2)

U64_MAX :: u64(0xFFFF_FFFF_FFFF_FFFF)

pow2_f64 :: #force_inline proc "contextless" (exp: int) -> f64 {
	return transmute(f64)(u64(1023 + exp) << 52)
}

inv_ln2_lo :: #force_inline proc "contextless" () -> f64 { return transmute(f64)INV_LN2_LO_BITS }
inv_ln2_hi :: #force_inline proc "contextless" () -> f64 { return transmute(f64)INV_LN2_HI_BITS }

// Normalizes and compares two Proposition_Keys before joining evidence.
prop_keys_relation :: proc "contextless" (target, candidate: Proposition_Key) -> Prop_Relation {
	if target.prop_id != candidate.prop_id ||
	   target.subject_a != candidate.subject_a ||
	   target.subject_b != candidate.subject_b {
		return .Distinct_Proposition
	}
	if target.temporal_scope != candidate.temporal_scope ||
	   target.intervention_ctx != candidate.intervention_ctx ||
	   target.obs_semantics != candidate.obs_semantics ||
	   target.gen_epoch != candidate.gen_epoch {
		return .Modal_Complementarity
	}
	return .Same_Proposition
}

Witness_Entry :: struct {
	key:      Proposition_Key,
	evidence: Optic_Evidence,
}

Adjudication_Result :: struct {
	verdict:               abi.Belnap_Val,
	d_support_origins:     u32,
	d_oppose_origins:      u32,
	modal_complement_skip: u32,
	invalid_excluded:      u32,
	raw_support_witnesses: u32,
}

// Belnap + VINCULUM Narcissus adjudicator:
// - Modal complementarity witnesses are cleanly excluded from contradiction.
// - Invalid (valid_mask == 0) or suspect (suspect_mask != 0) witnesses are excluded.
// - Witnesses sharing origin_root collapse to d_testimony = 1 per polarity (echoes never outvote dissent!).
adjudicate_optic_evidence :: proc "contextless" (
	target:    Proposition_Key,
	witnesses: []Witness_Entry,
) -> Adjudication_Result {
	res := Adjudication_Result{verdict = .Neither}
	sup_roots: [64]u64
	opp_roots: [64]u64
	sup_n := 0
	opp_n := 0

	for w in witnesses {
		rel := prop_keys_relation(target, w.key)
		if rel == .Distinct_Proposition {
			continue
		}
		if rel == .Modal_Complementarity {
			res.modal_complement_skip += 1
			continue
		}
		ev := w.evidence
		if ev.valid_mask == 0 || ev.suspect_mask != 0 {
			res.invalid_excluded += 1
			continue
		}
		has_sup := (ev.support_mask & ev.valid_mask) != 0
		has_opp := (ev.oppose_mask & ev.valid_mask) != 0
		root := w.key.origin_root

		if has_sup {
			res.raw_support_witnesses += 1
			seen := false
			for i := 0; i < sup_n; i += 1 {
				if sup_roots[i] == root { seen = true; break }
			}
			if !seen && sup_n < len(sup_roots) {
				sup_roots[sup_n] = root
				sup_n += 1
			}
		}
		if has_opp {
			seen := false
			for i := 0; i < opp_n; i += 1 {
				if opp_roots[i] == root { seen = true; break }
			}
			if !seen && opp_n < len(opp_roots) {
				opp_roots[opp_n] = root
				opp_n += 1
			}
		}
	}

	res.d_support_origins = u32(sup_n)
	res.d_oppose_origins  = u32(opp_n)
	if sup_n > 0 && opp_n > 0 {
		res.verdict = .Contested
	} else if sup_n > 0 {
		res.verdict = .True
	} else if opp_n > 0 {
		res.verdict = .False
	} else {
		res.verdict = .Neither
	}
	return res
}

// ============================================================================
// Exact u128 helpers for zero-libm microbit log2(num / den)
// ============================================================================

// Returns floor(log2(num / den)) for num >= den >= 1 without shifting past 127 bits.
@(private="file")
floor_log2_ratio_u128 :: proc "contextless" (num, den: u128) -> u32 {
	bl_n := 128 - int(bits.leading_zeros(num))
	bl_d := 128 - int(bits.leading_zeros(den))
	k := bl_n - bl_d
	if k <= 0 {
		return 0
	}
	// Check if den << k <= num (without overflowing u128).
	if (den << u32(k)) > num {
		k -= 1
	}
	return u32(k)
}

// Computes floor(2^52 * (a / b)) and whether there is a nonzero remainder,
// for 0 <= a < b < 2^128, without overflow using exact long division (52 steps).
@(private="file")
div_scaled_q52_u128 :: proc "contextless" (a_in, b: u128) -> (q: u64, has_rem: bool) {
	rem := a_in
	q = 0
	for _ in 0 ..< 52 {
		q <<= 1
		// Compute 2*rem >= b without u128 overflow:
		high_bit := (rem >> 127) != 0
		rem2 := rem << 1
		if high_bit || rem2 >= b {
			rem = rem2 - b
			q |= 1
		} else {
			rem = rem2
		}
	}
	return q, rem != 0
}

// Computes outward-rounded [lo, hi] for x = d / s in [0, 1/3] where 0 <= d < s < 2^129
// (actually passes exact d = num - scaled_den and s_half = (num + scaled_den)/2 with carry).
@(private="file")
ratio_bracket_x :: proc "contextless" (num, scaled_den: u128) -> (x_lo, x_hi: f64) {
	d := num - scaled_den // exact, 0 <= d < scaled_den <= num < 2^128
	if d == 0 {
		return 0.0, 0.0
	}
	// Exact sum s = num + scaled_den can carry into bit 128; track via (s_hi_bit, s_lo).
	// Use 53-bit long division directly against (num + scaled_den):
	// First check if s overflows u128.
	s_lo := num + scaled_den
	s_carry := s_lo < num
	if !s_carry {
		q, rem := div_scaled_q52_u128(d, s_lo)
		x_lo = f64(q) * pow2_f64(-52)
		x_hi = f64(q + (1 if rem else 0)) * pow2_f64(-52)
		return ar.f64_next_down(x_lo), ar.f64_next_up(x_hi)
	}
	// Exact overflow-free division when s = 2^128 + s_lo:
	// Shift both d and s right by 1, preserving exact sticky remainder in s_rem_bit!
	d_shr := d >> 1
	d_rem := (d & 1) != 0
	s_shr := (u128(1) << 127) | (s_lo >> 1)
	s_rem := (s_lo & 1) != 0
	q_lo: u64
	if s_rem && s_shr == ~u128(0) {
		q_lo = u64(d_shr >> 76) // floor(2^52 * d_shr / 2^128)
	} else {
		q_lo, _ = div_scaled_q52_u128(d_shr, s_shr + (1 if s_rem else 0))
	}
	q_hi, rem_hi := div_scaled_q52_u128(d_shr + (1 if d_rem else 0), s_shr)
	x_lo = ar.f64_next_down(f64(q_lo) * pow2_f64(-52))
	x_hi = ar.f64_next_up(f64(q_hi + (1 if rem_hi else 0)) * pow2_f64(-52))
	return max(0.0, x_lo), x_hi
}

// Zero-libm-trust outward-rounded u128 microbit log2(num / den):
//   - Exact power-of-2 fast path
//   - Exact 52-bit outward bracket on x = (r - 1)/(r + 1) in [0, 1/3]
//   - 8-term atanh(x) series + rigorous geometric tail x^17 / (17 * (1 - x^2))
//   - Certified INV_LN2_LO / INV_LN2_HI constants
// Guarantees: lo_microbits <= 1e6 * log2(num / den) <= hi_microbits for all 1 <= den <= num < 2^128.
log2_ratio_microbits_u128 :: proc "contextless" (num, den: u128) -> (lo_mb, hi_mb: u64, err: Dialectic_Error) {
	if den == 0 || num < den {
		return 0, 0, .Invalid_Parameter
	}
	if num == den {
		return 0, 0, .None
	}
	// Exact power-of-2 fast path: num = den * 2^k
	k := floor_log2_ratio_u128(num, den)
	scaled_den := den << k
	if num == scaled_den {
		exact_mb := u64(k) * 1_000_000
		return exact_mb, exact_mb, .None
	}

	// Bracket x = (r - 1) / (r + 1) in [0, 1/3]
	x_lo, x_hi := ratio_bracket_x(num, scaled_den)

	// Guard ultra-tiny ratios near 1 (e.g., (2^127 - 1)/(2^127 - 2)) via direct exact bound!
	// If d > 0, then x > 0 strictly, so log2(r) > 0 strictly -> lo_mb >= 0, hi_mb >= 1.
	x2_lo := max(0.0, ar.f64_next_down(x_lo * x_lo))
	x2_hi := ar.f64_next_up(x_hi * x_hi)

	// 8-term atanh(x) = sum_{j=0..7} x^(2j+1) / (2j+1)
	sum_lo := x_lo
	sum_hi := x_hi
	pow_lo := x_lo
	pow_hi := x_hi
	for j := 1; j < 8; j += 1 {
		denom := f64(2*j + 1)
		pow_lo = max(0.0, ar.f64_next_down(pow_lo * x2_lo))
		pow_hi = ar.f64_next_up(pow_hi * x2_hi)
		sum_lo = ar.f64_next_down(sum_lo + ar.f64_next_down(pow_lo / denom))
		sum_hi = ar.f64_next_up(sum_hi + ar.f64_next_up(pow_hi / denom))
	}
	// Rigorous geometric tail bound: sum_{j>=8} x^(2j+1)/(2j+1) <= x^17 / (17 * (1 - x^2))
	next_pow_hi := ar.f64_next_up(pow_hi * x2_hi)
	one_minus_lo := max(pow2_f64(-10), ar.f64_next_down(1.0 - x2_hi))
	tail_hi := ar.f64_next_up(next_pow_hi / ar.f64_next_down(17.0 * one_minus_lo))
	sum_hi = ar.f64_next_up(sum_hi + tail_hi)

	// log2(r) = 2 * atanh(x) * (1 / ln(2))
	frac_lo := max(0.0, ar.f64_next_down(2.0 * sum_lo * inv_ln2_lo()))
	frac_hi := min(1.0, ar.f64_next_up(2.0 * sum_hi * inv_ln2_hi()))

	mb_lo_f := math.floor_f64(ar.f64_next_down(frac_lo * 1_000_000.0))
	mb_hi_f := math.ceil_f64(ar.f64_next_up(frac_hi * 1_000_000.0))
	if mb_lo_f < 0.0 { mb_lo_f = 0.0 }
	if mb_hi_f < 1.0 { mb_hi_f = 1.0 }

	lo_mb = u64(k)*1_000_000 + u64(mb_lo_f)
	hi_mb = u64(k)*1_000_000 + u64(mb_hi_f)
	return lo_mb, hi_mb, .None
}

// Chained Disclosure Step: Phi_o^(k) = Phi_o^(k-1) & psi_k.
// - If L_post == 0, saturates fail-closed to U64_MAX.
// - If secret_mask splits cleanly across a protected secret bit (every surviving world
//   has the same secret bit value), returns secret_leak = true (SAT guard!).
Chained_Disclosure_State :: struct {
	phi_mask:         u64,
	universe_mask:    u64,
	secret_bit_mask:  u64, // bit i = 1 iff world i carries secret = 1
	total_lo_mb:      u64,
	total_hi_mb:      u64,
	step_count:       u32,
	saturated:        bool,
	secret_leaked:    bool,
}

disclosure_init :: proc "contextless" (universe_mask, secret_bit_mask: u64) -> Chained_Disclosure_State {
	return Chained_Disclosure_State{
		phi_mask        = universe_mask,
		universe_mask   = universe_mask,
		secret_bit_mask = secret_bit_mask,
	}
}

disclosure_apply_step :: proc "contextless" (
	st:       ^Chained_Disclosure_State,
	psi_mask: u64,
) -> (Disclosure_Interval, Dialectic_Error) {
	if st.saturated {
		return Disclosure_Interval{lo_microbits = U64_MAX, hi_microbits = U64_MAX, saturated = true}, .Disclosure_Exhausted
	}
	l_pre := bits.count_ones(st.phi_mask)
	next_phi := st.phi_mask & psi_mask
	l_post := bits.count_ones(next_phi)
	st.phi_mask = next_phi
	st.step_count += 1

	if l_post == 0 {
		st.saturated = true
		st.total_lo_mb = U64_MAX
		st.total_hi_mb = U64_MAX
		return Disclosure_Interval{lo_microbits = U64_MAX, hi_microbits = U64_MAX, saturated = true}, .Disclosure_Exhausted
	}

	lo_mb, hi_mb, err := log2_ratio_microbits_u128(u128(l_pre), u128(l_post))
	if err != .None {
		return {}, err
	}
	st.total_lo_mb += lo_mb
	st.total_hi_mb += hi_mb

	// Split-secret SAT guard: check if surviving worlds force the secret bit constant
	// when the universe originally contained both secret=0 and secret=1 worlds.
	orig_ones  := (st.universe_mask & st.secret_bit_mask) != 0
	orig_zeros := (st.universe_mask & ~st.secret_bit_mask) != 0
	if orig_ones && orig_zeros {
		surv_ones  := (next_phi & st.secret_bit_mask) != 0
		surv_zeros := (next_phi & ~st.secret_bit_mask) != 0
		if surv_ones != surv_zeros {
			st.secret_leaked = true
			return Disclosure_Interval{
				lo_microbits = lo_mb,
				hi_microbits = hi_mb,
				secret_leak  = true,
			}, .Split_Secret_Leak
		}
	}
	return Disclosure_Interval{lo_microbits = lo_mb, hi_microbits = hi_mb}, .None
}
