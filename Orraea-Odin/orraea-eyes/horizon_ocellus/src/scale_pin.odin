package horizon_ocellus

import "core:math"
import "core:math/bits"
import ar "../../eye_arith"
import abi "../../ocellus_abi"

// ============================================================================
// Scale-Ladder Pinning (O(log n) binary search on strict-antitone rates)
// and Exact / Entropy Bit-Record Audits.
//
// NOTE on centerRecordBits(1000) == 288012:
//   A read-only search across C:\code land\clean-rust found zero .lean files
//   and no definition of ObservedSphere.lean / centerRecordBits (only a doc
//   comment in ocellus_abi/ocellus_abi.odin:13). Therefore the closed-form
//   formula is NOT fabricated or assumed here. CENTER_RECORD_BITS_1000_CONTROL
//   records the external constant 288012 explicitly flagged unverified, and
//   bit_record_entropy_bound accepts arbitrary bit budgets including b=288012.
// ============================================================================

@(private="file")
refuse_pin :: proc "contextless" (q: Interval_F64, n: int, err: Horizon_Error, cost: u32) -> Ladder_Pin {
	return Ladder_Pin{
		query_lo    = q.lo if ar.f64_is_finite_bits(q.lo) else 0.0,
		query_hi    = q.hi if ar.f64_is_finite_bits(q.hi) else 0.0,
		level_k     = -1,
		ladder_len  = u32(max(n, 0)),
		straddle_lo = -1,
		straddle_hi = -1,
		verdict     = .Refused,
		err         = err,
		belnap      = .Neither,
		identity    = .Refused_Fail_Closed,
		probe_cost  = cost,
		flags       = abi.OCELLUS_FLAG_SLIP_QUARANTINED,
	}
}

// Validates that rate[0..<n] is non-empty, all finite, and strictly antitone: rate[k+1] < rate[k].
ladder_validate_strict_antitone :: proc "contextless" (rate: []f64) -> Horizon_Error {
	n := len(rate)
	if n == 0 {
		return .Ladder_Empty
	}
	if !ar.f64_is_finite_bits(rate[0]) {
		return .Non_Finite_Input
	}
	for k := 0; k < n - 1; k += 1 {
		if !ar.f64_is_finite_bits(rate[k + 1]) {
			return .Non_Finite_Input
		}
		if rate[k + 1] >= rate[k] {
			return .Ladder_Not_Antitone
		}
	}
	return .None
}

// Zero-alloc O(log n) binary search on a PRE-VALIDATED strictly antitone rate[0..<n].
// Certifies unique k* iff rate[k*+1] < lo <= rate[k*] <= hi < rate[k*-1]
// (edge boundaries k=0 and k=n-1 omit the absent outer neighbor cleanly).
// Straddling (>=2 rungs in [lo, hi]) -> .Unresolved / .Unresolved_Identity.
// Zero rungs in [lo, hi] / inverted / NaN / Inf -> .Refused / .Refused_Fail_Closed.
ladder_pin_prevalidated :: proc "contextless" (rate: []f64, q: Interval_F64, extra_cost: u32 = 0) -> Ladder_Pin {
	cost := COST_LADDER_PIN + extra_cost
	n := len(rate)
	if n == 0 {
		return refuse_pin(q, 0, .Ladder_Empty, cost)
	}
	if !ar.f64_is_finite_bits(q.lo) || !ar.f64_is_finite_bits(q.hi) {
		return refuse_pin(q, n, .Non_Finite_Input, cost)
	}
	if q.lo > q.hi {
		return refuse_pin(q, n, .Inverted_Interval, cost)
	}
	// Fast out-of-range check against antitone extremes
	if q.hi < rate[n - 1] || q.lo > rate[0] {
		return refuse_pin(q, n, .Ladder_Out_Of_Range, cost)
	}

	// Binary search 1: k_first = smallest index k in [0, n) with rate[k] <= q.hi.
	lo_idx := 0
	hi_idx := n
	for lo_idx < hi_idx {
		mid := lo_idx + ((hi_idx - lo_idx) >> 1)
		if rate[mid] <= q.hi {
			hi_idx = mid
		} else {
			lo_idx = mid + 1
		}
	}
	k_first := lo_idx

	// Binary search 2: k_last = largest index k in [0, n) with rate[k] >= q.lo
	// (equivalently: (first index with rate[k] < q.lo) - 1).
	lo_idx = 0
	hi_idx = n
	for lo_idx < hi_idx {
		mid := lo_idx + ((hi_idx - lo_idx) >> 1)
		if rate[mid] < q.lo {
			hi_idx = mid
		} else {
			lo_idx = mid + 1
		}
	}
	k_last := lo_idx - 1

	// Case 1: Zero ladder levels lie in [q.lo, q.hi] (strictly between two rungs).
	if k_first > k_last || k_first >= n || k_last < 0 {
		return refuse_pin(q, n, .Ladder_Out_Of_Range, cost)
	}

	span_iv := iv_sub(interval_point(q.hi), interval_point(q.lo))
	span := span_iv.hi if ar.interval_valid(span_iv) else 0.0

	// Case 2: Multiple ladder levels fall inside [q.lo, q.hi] -> straddling!
	if k_first < k_last {
		return Ladder_Pin{
			query_lo    = q.lo,
			query_hi    = q.hi,
			bound_span  = span,
			level_k     = -1,
			ladder_len  = u32(n),
			straddle_lo = i32(k_first),
			straddle_hi = i32(k_last),
			verdict     = .Unresolved,
			err         = .None,
			belnap      = .Neither,
			identity    = .Unresolved_Identity,
			probe_cost  = cost,
			flags       = abi.OCELLUS_FLAG_IS_DERIVED,
		}
	}

	// Case 3: Unique rung k* = k_first == k_last! Double-check strict boundary contract.
	k := k_first
	if !(q.lo <= rate[k] && rate[k] <= q.hi) {
		return refuse_pin(q, n, .Ladder_Out_Of_Range, cost)
	}
	if k > 0 && !(q.hi < rate[k - 1]) {
		return refuse_pin(q, n, .Ladder_Not_Antitone, cost)
	}
	if k + 1 < n && !(rate[k + 1] < q.lo) {
		return refuse_pin(q, n, .Ladder_Not_Antitone, cost)
	}

	return Ladder_Pin{
		query_lo    = q.lo,
		query_hi    = q.hi,
		rate_k      = rate[k],
		bound_span  = span,
		level_k     = i32(k),
		ladder_len  = u32(n),
		straddle_lo = i32(k),
		straddle_hi = i32(k),
		verdict     = .Certified,
		err         = .None,
		belnap      = .True,
		identity    = .Confirmed_Tie, // uniquely pinned to rung k* (no raw-handle tiebreak)
		probe_cost  = cost,
		flags       = abi.OCELLUS_FLAG_IS_DERIVED,
	}
}

// Validates strict antitonicity O(n) AND pins q in O(log n).
ladder_validate_and_pin :: proc "contextless" (rate: []f64, q: Interval_F64) -> Ladder_Pin {
	err := ladder_validate_strict_antitone(rate)
	if err != .None {
		return refuse_pin(q, len(rate), err, COST_LADDER_VALIDATE)
	}
	return ladder_pin_prevalidated(rate, q, COST_LADDER_VALIDATE)
}

// Exact integer ceil(log2(m)) for m >= 1.
ceil_log2_u64 :: #force_inline proc "contextless" (m: u64) -> u64 {
	if m <= 1 {
		return 0
	}
	return u64(64 - bits.leading_zeros(m - 1))
}

// Exact integer code-record boundary audit: |M| <= 2^b for b in 1..63.
// Bit-starved sidecars emit Belnap .False with exact bit deficit ceil(log2 |M|) - b.
bit_record_code_bound :: proc "contextless" (cardinality: u64, bit_budget: u8) -> Bit_Audit {
	if cardinality == 0 {
		return Bit_Audit{
			bit_budget = u64(bit_budget),
			mode       = BIT_MODE_EXACT_POW2,
			verdict    = .Refused,
			err        = .Cardinality_Zero,
			belnap     = .Neither,
			probe_cost = COST_BIT_AUDIT,
		}
	}
	if bit_budget < 1 || bit_budget > 63 {
		return Bit_Audit{
			cardinality = cardinality,
			bit_budget  = u64(bit_budget),
			mode        = BIT_MODE_EXACT_POW2,
			verdict     = .Refused,
			err         = .Bit_Width_Range,
			belnap      = .Neither,
			probe_cost  = COST_BIT_AUDIT,
		}
	}
	b := u64(bit_budget)
	cap_val := u64(1) << b
	need_bits := ceil_log2_u64(cardinality)
	// Also record certified ln|M| and b*ln(2) enclosures for audit readability.
	log_m := iv_ln(iv_from_u64(cardinality))
	cap_ln := iv_mul_nonneg(interval_point(f64(b)), Interval_F64{lo = ln2_lo(), hi = ln2_hi()})

	if cardinality <= cap_val {
		return Bit_Audit{
			cardinality = cardinality,
			log_m_lo    = log_m.lo,
			log_m_hi    = log_m.hi,
			cap_ln_lo   = cap_ln.lo,
			cap_ln_hi   = cap_ln.hi,
			bit_budget  = b,
			bit_deficit = 0,
			mode        = BIT_MODE_EXACT_POW2,
			verdict     = .Certified,
			err         = .None,
			belnap      = .True,
			probe_cost  = COST_BIT_AUDIT,
		}
	}
	return Bit_Audit{
		cardinality = cardinality,
		log_m_lo    = log_m.lo,
		log_m_hi    = log_m.hi,
		cap_ln_lo   = cap_ln.lo,
		cap_ln_hi   = cap_ln.hi,
		bit_budget  = b,
		bit_deficit = need_bits - b,
		mode        = BIT_MODE_EXACT_POW2,
		verdict     = .Bit_Starved,
		err         = .None,
		belnap      = .False,
		probe_cost  = COST_BIT_AUDIT,
	}
}

// Big-width entropy audit: ln|M| <= b * ln(2) outward-rounded.
// Works for arbitrary b >= 1 (including b >= 64 such as b = 288012).
// Admissible iff log_m.hi <= cap_ln.lo; bit-starved iff log_m.lo > cap_ln.hi;
// overlapping boundary -> .Unresolved / .Neither (fail-closed honesty).
bit_record_entropy_bound :: proc "contextless" (log_m: Interval_F64, bit_budget: u64) -> Bit_Audit {
	if !ar.f64_is_finite_bits(log_m.lo) || !ar.f64_is_finite_bits(log_m.hi) {
		return Bit_Audit{
			bit_budget = bit_budget,
			mode       = BIT_MODE_ENTROPY_LN,
			verdict    = .Refused,
			err        = .Non_Finite_Input,
			belnap     = .Neither,
			probe_cost = COST_BIT_AUDIT,
		}
	}
	if log_m.lo > log_m.hi || log_m.lo < 0.0 {
		return Bit_Audit{
			bit_budget = bit_budget,
			mode       = BIT_MODE_ENTROPY_LN,
			verdict    = .Refused,
			err        = .Inverted_Interval,
			belnap     = .Neither,
			probe_cost = COST_BIT_AUDIT,
		}
	}
	if bit_budget == 0 {
		return Bit_Audit{
			log_m_lo   = log_m.lo,
			log_m_hi   = log_m.hi,
			mode       = BIT_MODE_ENTROPY_LN,
			verdict    = .Refused,
			err        = .Bit_Width_Range,
			belnap     = .Neither,
			probe_cost = COST_BIT_AUDIT,
		}
	}
	b_iv := iv_from_u64(bit_budget)
	cap_ln := iv_mul_nonneg(b_iv, Interval_F64{lo = ln2_lo(), hi = ln2_hi()})
	if !ar.interval_valid(cap_ln) {
		return Bit_Audit{
			log_m_lo   = log_m.lo,
			log_m_hi   = log_m.hi,
			bit_budget = bit_budget,
			mode       = BIT_MODE_ENTROPY_LN,
			verdict    = .Refused,
			err        = .Overflow_Bound,
			belnap     = .Neither,
			probe_cost = COST_BIT_AUDIT,
		}
	}

	if log_m.hi <= cap_ln.lo {
		return Bit_Audit{
			log_m_lo    = log_m.lo,
			log_m_hi    = log_m.hi,
			cap_ln_lo   = cap_ln.lo,
			cap_ln_hi   = cap_ln.hi,
			bit_budget  = bit_budget,
			bit_deficit = 0,
			mode        = BIT_MODE_ENTROPY_LN,
			verdict     = .Certified,
			err         = .None,
			belnap      = .True,
			probe_cost  = COST_BIT_AUDIT,
		}
	}
	if log_m.lo > cap_ln.hi {
		// Lower bound on exact ceil(log2|M|) - b so deficit is never overstated.
		need_lo_iv := iv_div_nonneg_pos(interval_point(log_m.lo), interval_point(ln2_hi()))
		deficit := u64(1)
		if ar.interval_valid(need_lo_iv) {
			if need_lo_iv.lo >= f64(max(u64)) {
				deficit = max(u64) - bit_budget
			} else {
				need_ceil := u64(math.ceil_f64(need_lo_iv.lo))
				if need_ceil > bit_budget {
					deficit = need_ceil - bit_budget
				}
			}
		}
		return Bit_Audit{
			log_m_lo    = log_m.lo,
			log_m_hi    = log_m.hi,
			cap_ln_lo   = cap_ln.lo,
			cap_ln_hi   = cap_ln.hi,
			bit_budget  = bit_budget,
			bit_deficit = deficit,
			mode        = BIT_MODE_ENTROPY_LN,
			verdict     = .Bit_Starved,
			err         = .None,
			belnap      = .False,
			probe_cost  = COST_BIT_AUDIT,
		}
	}
	// Straddles boundary: fail closed honestly as Unresolved / Neither.
	return Bit_Audit{
		log_m_lo    = log_m.lo,
		log_m_hi    = log_m.hi,
		cap_ln_lo   = cap_ln.lo,
		cap_ln_hi   = cap_ln.hi,
		bit_budget  = bit_budget,
		bit_deficit = 0,
		mode        = BIT_MODE_ENTROPY_LN,
		verdict     = .Unresolved,
		err         = .None,
		belnap      = .Neither,
		probe_cost  = COST_BIT_AUDIT,
	}
}
