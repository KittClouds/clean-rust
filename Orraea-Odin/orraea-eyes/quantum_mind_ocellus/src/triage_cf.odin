package quantum_mind_ocellus

import "core:math"
import "core:math/bits"
import cbwa "../../wave2_bedrock/cbwa-v2/src"

// ============================================================================
// Blade 2: 4-Way Contextuality Triage Firewall + O(k) Dual-Core CF Bound +
// Zero-Libm Joint Hoeffding Guard + Small-Scenario Weak-Duality Verifier.
// Zero heap allocations on hot paths.
// ============================================================================

// Exact IEEE-754 nextafter toward +inf / -inf (zero libm calls).
next_up_f64 :: proc "contextless" (x: f64) -> f64 {
	if math.is_nan(x) || math.is_inf(x, 1) {
		return x
	}
	if x == 0.0 {
		return transmute(f64)u64(1)
	}
	u := transmute(u64)x
	if x > 0.0 {
		u += 1
	} else {
		u -= 1
	}
	return transmute(f64)u
}

next_down_f64 :: proc "contextless" (x: f64) -> f64 {
	if math.is_nan(x) || math.is_inf(x, -1) {
		return x
	}
	if x == 0.0 {
		return transmute(f64)(u64(1) | (u64(1) << 63))
	}
	u := transmute(u64)x
	if x > 0.0 {
		u -= 1
	} else {
		u += 1
	}
	return transmute(f64)u
}

// Certified upper bound on sqrt(x) for finite x >= 0.
sqrt_hi_f64 :: proc "contextless" (x: f64) -> f64 {
	if x <= 0.0 {
		return 0.0
	}
	s := math.sqrt(x)
	// IEEE-754 sqrt is correctly rounded (<= 0.5 ulp); two steps guarantee s_hi >= exact sqrt(x).
	return next_up_f64(next_up_f64(s))
}

certified_half_ln_1e4_hi :: #force_inline proc "contextless" () -> f64 {
	return transmute(f64)HALF_LN_1E4_BITS
}

// Computes exact outward-rounded joint Hoeffding radius eps_hi >= sqrt(c_hi * sum(1/N_i)).
joint_hoeffding_eps_hi :: proc "contextless" (shots: []u32, dual_mask: u64, n_ctx: int) -> (eps_hi: f64, ok: bool) {
	inv_sum_hi: f64 = 0.0
	k := 0
	for i in 0 ..< min(n_ctx, min(len(shots), MAX_QM_CONTEXTS)) {
		if ((dual_mask >> u64(i)) & 1) == 0 {
			continue
		}
		if shots[i] == 0 {
			return math.inf_f64(1), false
		}
		inv_hi := next_up_f64(1.0 / f64(shots[i]))
		inv_sum_hi = next_up_f64(inv_sum_hi + inv_hi)
		k += 1
	}
	if k == 0 {
		return 0.0, false
	}
	c_hi := certified_half_ln_1e4_hi()
	arg_hi := next_up_f64(c_hi * inv_sum_hi)
	return sqrt_hi_f64(arg_hi), true
}

// Computes O(k) Dual-Core Contextual Fraction lower bound (outward rounded DOWN):
//   CF_dual_lo = max(0, sum_{i in dual_mask} s_{i,lo} - (k - 1))
//   CF_emp_lo  = next_down(sum_{i in dual_mask} s_{i,lo} - (k - 1) - eps_hi)
dual_core_cf_lower :: proc "contextless" (
	sat_lo:    []f64,
	shots:     []u32,
	dual_mask: u64,
	n_ctx:     int,
) -> (cf_dual_lo: f64, eps_hi: f64, cf_emp_lo: f64, ok: bool) {
	k := 0
	s_sum_lo: f64 = 0.0
	limit := min(n_ctx, min(len(sat_lo), MAX_QM_CONTEXTS))
	for i in 0 ..< limit {
		if ((dual_mask >> u64(i)) & 1) == 0 {
			continue
		}
		v := sat_lo[i]
		if math.is_nan(v) || math.is_inf(v, 0) || v < 0.0 || v > 1.0 {
			return 0.0, math.inf_f64(1), -1.0, false
		}
		s_sum_lo = next_down_f64(s_sum_lo + v)
		k += 1
	}
	if k == 0 {
		return 0.0, math.inf_f64(1), -1.0, false
	}
	raw_cf := next_down_f64(s_sum_lo - f64(k - 1))
	cf_dual_lo = max(0.0, raw_cf)
	eps, eps_ok := joint_hoeffding_eps_hi(shots, dual_mask, n_ctx)
	if !eps_ok {
		return cf_dual_lo, math.inf_f64(1), -1.0, false
	}
	cf_emp_lo = next_down_f64(raw_cf - eps)
	return cf_dual_lo, eps, cf_emp_lo, true
}

// Checks whether partitioning the active equations by history_id makes EVERY stratum F2-SAT.
@(private)
history_stratification_resolves :: proc "contextless" (sys: ^Context_System_64) -> bool {
	if !sys.has_history_tags || sys.n_ctx == 0 {
		return false
	}
	n := int(sys.n_ctx)
	visited: u64 = 0
	distinct_strata := 0
	for i in 0 ..< n {
		if ((visited >> u64(i)) & 1) != 0 {
			continue
		}
		hid := sys.history_id[i]
		stratum_mask: u64 = 0
		for j in i ..< n {
			if sys.history_id[j] == hid {
				stratum_mask |= u64(1) << u64(j)
				visited |= u64(1) << u64(j)
			}
		}
		distinct_strata += 1
		r := gf2_solve_masked(sys.rows[:n], sys.rhs[:n], stratum_mask)
		if r.status != .SAT {
			return false
		}
	}
	return distinct_strata >= 2
}

// Checks causal ordering between conflicting equations using real CBWA Causal_Clock comparison
// when clock slices are provided (zero allocations).
cbwa_clocks_show_causal_order :: proc(clocks: []cbwa.Causal_Clock, dual_mask: u64, n_ctx: int) -> bool {
	limit := min(n_ctx, min(len(clocks), MAX_QM_CONTEXTS))
	for i in 0 ..< limit {
		if ((dual_mask >> u64(i)) & 1) == 0 {
			continue
		}
		for j := i + 1; j < limit; j += 1 {
			if ((dual_mask >> u64(j)) & 1) == 0 {
				continue
			}
			a_le_b := cbwa.clock_leq(clocks[i], clocks[j])
			b_le_a := cbwa.clock_leq(clocks[j], clocks[i])
			if a_le_b != b_le_a {
				return true
			}
		}
	}
	return false
}

// Strict ordered 4-way contextuality triage firewall.
// Lossy summaries are rejected unconditionally BEFORE any contextuality check.
// Overlap No-Disturbance and CBWA Causal_Clock MUST clear BEFORE CF_dual fires!
triage_context_system :: proc(
	sys:           ^Context_System_64,
	lossy_summary: bool = false,
	cbwa_clocks:   []cbwa.Causal_Clock = nil,
) -> Triage_Result {
	if sys == nil || sys.n_ctx == 0 || sys.n_ctx > MAX_QM_CONTEXTS || sys.n_vars == 0 || sys.n_vars > MAX_QM_VARS {
		return Triage_Result{verdict = .Invalid_Input}
	}
	if lossy_summary {
		return Triage_Result{verdict = .Refused_Lossy_Summary, lossy_summary = true}
	}
	if math.is_nan(sys.nd_max_drift) || math.is_inf(sys.nd_max_drift, 0) ||
		math.is_nan(sys.nd_tol) || math.is_inf(sys.nd_tol, 0) || sys.nd_tol < 0.0 ||
		math.is_nan(sys.causal_drift) || math.is_inf(sys.causal_drift, 0) {
		return Triage_Result{verdict = .Invalid_Input}
	}

	n := int(sys.n_ctx)
	f2 := gf2_solve_or_dual(sys.rows[:n], sys.rhs[:n])
	if f2.status == .SAT {
		return Triage_Result{verdict = .Classical_Consistent, min_splits = 0}
	}

	core := minimize_dual_core(sys.rows[:n], sys.rhs[:n], f2.dual_mask)
	if core == 0 {
		return Triage_Result{verdict = .Invalid_Input}
	}

	// Gate 1: CBWA Causal_Clock ordering check with intervening drift.
	has_order := sys.causal_order_edge
	if !has_order && cbwa_clocks != nil {
		has_order = cbwa_clocks_show_causal_order(cbwa_clocks, core, n)
	}
	if has_order && sys.causal_drift > sys.nd_tol {
		return Triage_Result{
			verdict   = .Causal_Disturbance_Or_Drift,
			dual_mask = core,
			core_size = u8(bits.count_ones(core)),
		}
	}

	// Gate 2: Overlap No-Disturbance check BEFORE CF_dual is ever evaluated.
	if sys.nd_max_drift > sys.nd_tol {
		return Triage_Result{
			verdict   = .Observer_Disturbance_Signaling,
			dual_mask = core,
			core_size = u8(bits.count_ones(core)),
		}
	}

	// Gate 3: CBWA history_digest / epoch split check (T15 mirror).
	if history_stratification_resolves(sys) {
		return Triage_Result{
			verdict   = .Hidden_History_Stratified,
			dual_mask = core,
			core_size = u8(bits.count_ones(core)),
		}
	}

	// Gate 4: Enumerate multiple minimal dual cores and pick tightest CF_emp_lo.
	cores := enumerate_minimal_dual_cores(sys.rows[:n], sys.rhs[:n], MAX_QM_CORES)
	best_mask := core
	best_cf_dual: f64 = 0.0
	best_eps: f64 = math.inf_f64(1)
	best_cf_emp: f64 = -1.0
	found_any := false

	for ci in 0 ..< int(cores.count) {
		cm := cores.masks[ci]
		cf_d, eps_h, cf_e, ok := dual_core_cf_lower(sys.sat_lo[:n], sys.shots[:n], cm, n)
		if !ok {
			continue
		}
		if !found_any || cf_e > best_cf_emp || (cf_e == best_cf_emp && cf_d > best_cf_dual) {
			best_mask = cm
			best_cf_dual = cf_d
			best_eps = eps_h
			best_cf_emp = cf_e
			found_any = true
		}
	}
	if !found_any {
		return Triage_Result{verdict = .Invalid_Input}
	}

	verdict := Triage_Verdict.Noisy_Classical_Consistent
	if best_cf_emp > 0.0 {
		verdict = .Impossible_Tapestry_Certified
	}
	ms, _ := min_context_splits(sys.rows[:n], sys.rhs[:n])
	return Triage_Result{
		verdict          = verdict,
		dual_mask        = best_mask,
		core_size        = u8(bits.count_ones(best_mask)),
		cf_dual_lo       = best_cf_dual,
		hoeffding_eps_hi = best_eps,
		cf_emp_lo        = best_cf_emp,
		cores_checked    = cores.count,
		min_splits       = i32(ms),
	}
}

// Expansion #2: Stack-allocated Weak-Duality LP verifier for small scenarios (n <= 6).
// For the Abramsky-Brandenburger primal LP:
//   max 1^T w  s.t.  M w <= e, w >= 0  (NCF = opt, CF = 1 - NCF)
// Any dual vector y >= 0 satisfying M^T y >= 1 certifies NCF <= y^T e,
// hence CF_LP = 1 - NCF >= 1 - y^T e (zero-trust weak duality, zero heap allocs).
cf_weak_dual_verify_n6 :: proc "contextless" (
	n_vars:      int,
	ctx_vars:    [][]u8,
	e_vec:       []f64,
	ctx_offsets: []int,
	y_dual:      []f64,
) -> (cf_lb: f64, valid: bool) {
	if n_vars <= 0 || n_vars > 6 || len(ctx_vars) != len(ctx_offsets) || len(e_vec) != len(y_dual) {
		return 0.0, false
	}
	for v in y_dual {
		if math.is_nan(v) || math.is_inf(v, 0) || v < 0.0 {
			return 0.0, false
		}
	}
	n_cols := 1 << uint(n_vars)
	for g in 0 ..< n_cols {
		col_sum_lo: f64 = 0.0
		for ci in 0 ..< len(ctx_vars) {
			cv := ctx_vars[ci]
			out_idx := 0
			for v_idx in cv {
				out_idx = (out_idx << 1) | ((g >> uint(v_idx)) & 1)
			}
			row := ctx_offsets[ci] + out_idx
			if row < 0 || row >= len(y_dual) {
				return 0.0, false
			}
			yv := y_dual[row]
			if yv != 0.0 {
				if col_sum_lo == 0.0 {
					col_sum_lo = yv
				} else {
					col_sum_lo = next_down_f64(col_sum_lo + yv)
				}
			}
		}
		if col_sum_lo < 1.0 {
			return 0.0, false
		}
	}
	obj_hi: f64 = 0.0
	for i in 0 ..< len(e_vec) {
		if math.is_nan(e_vec[i]) || math.is_inf(e_vec[i], 0) || e_vec[i] < 0.0 {
			return 0.0, false
		}
		if y_dual[i] != 0.0 && e_vec[i] != 0.0 {
			prod_hi := next_up_f64(y_dual[i] * e_vec[i])
			obj_hi = next_up_f64(obj_hi + prod_hi)
		}
	}
	return max(0.0, next_down_f64(1.0 - obj_hi)), true
}
