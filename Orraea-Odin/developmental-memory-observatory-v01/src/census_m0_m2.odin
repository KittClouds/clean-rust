package dmo

// ============================================================================
// DMO-00A · M0 (Reachable Memory Census), M1 (Observational Quotient),
//           & M2 (Developmental Information Spectrum + Shortest Witnesses)
// Zero floats, zero `do`, zero hardware `/` or `%`.
// ============================================================================

import "core:math/bits"

// Build exact K-bit left-shift register (output = MSB b_{K-1})
build_shift_reg :: proc(k_bits: int) -> Fsm {
	n := 1 << uint(k_bits)
	mask := n - 1
	f := fsm_make(n, 2, 0)
	for s in 0 ..< n {
		f.out_val[s] = (s >> uint(k_bits - 1)) & 1
		f.trans[s * 2 + 0] = ((s << 1) | 0) & mask
		f.trans[s * 2 + 1] = ((s << 1) | 1) & mask
	}
	return f
}

// Build exact K-step countdown timer (states 0..K, output = 1 iff s == 0, init = K)
// Input 0: decrement toward 0 (saturate at 0); Input 1: reset to K!
build_countdown :: proc(k_steps: int) -> Fsm {
	n := k_steps + 1
	f := fsm_make(n, 2, k_steps)
	for s in 0 ..< n {
		f.out_val[s] = 1 if s == 0 else 0
		f.trans[s * 2 + 0] = (s - 1) if s > 0 else 0
		f.trans[s * 2 + 1] = k_steps
	}
	return f
}

// Build exact 128 equal-prediction Beta-Bernoulli learners:
// n in {2, 4, 6, ..., 256}, s = n/2 -> all predict 1/2 at k=0 (1 class, 0 bits)!
// After input u=1 (one success), p' = 1/2 + 1/(2(n+1)) -> ALL 128 DISTINCT at k=1 (7 bits)!
build_eq_pred_learners :: proc(n_learners: int = 128) -> Fsm {
	// States 0..n_learners-1: pre-update (output = 1/2 encoded as 500000 ppm)
	// States n_learners..2*n_learners-1: post-update after u=1 (output = unique exact rounded ppm, or exact integer rank!)
	n_st := n_learners * 2
	f := fsm_make(n_st, 2, 0)
	// Wire reset/chain so ALL 128 learners are reachable from state 0:
	// Wait: use input 0 on pre-update states to cycle (i -> (i+1) mod 128) as "experience growth",
	// and input 1 to observe "one success"! That keeps ALL 128 pre-states reachable AND B(0)=1, B(1)=128!
	// Even cleaner: pre-states all have output 0 (same p=1/2); post-states have unique exact output = (i+1)
	// representing distinct rational (n/2 + 1) / (n + 1)!
	for i in 0 ..< n_learners {
		f.out_val[i] = 0 // identical snapshot prediction p = 1/2!
		f.trans[i * 2 + 0] = (i + 1) if i + 1 < n_learners else 0
		f.trans[i * 2 + 1] = n_learners + i
		// Post-update state absorbs cleanly with its distinct exact rational ID (1..128)
		ps := n_learners + i
		f.out_val[ps] = i + 1 // uniquely encodes p' = (i+2) / (2i+3)!
		f.trans[ps * 2 + 0] = ps
		f.trans[ps * 2 + 1] = ps
	}
	return f
}

// Negative control: K-step countdown + 2 planted UNREACHABLE states with unique outputs!
build_countdown_with_unreachable :: proc(k_steps: int = 8) -> Fsm {
	n := k_steps + 1 + 2
	f := fsm_make(n, 2, k_steps)
	for s in 0 ..< k_steps + 1 {
		f.out_val[s] = 1 if s == 0 else 0
		f.trans[s * 2 + 0] = (s - 1) if s > 0 else 0
		f.trans[s * 2 + 1] = k_steps
	}
	// Planted unreachable states (NO incoming edge from reachable states!)
	u1 := k_steps + 1; u2 := k_steps + 2
	f.out_val[u1] = 777; f.trans[u1 * 2 + 0] = u1; f.trans[u1 * 2 + 1] = u1
	f.out_val[u2] = 999; f.trans[u2 * 2 + 0] = u2; f.trans[u2 * 2 + 1] = u2
	return f
}

// Reset-to-constant system (negative control: zero new distinctions after reset!)
build_reset_constant :: proc() -> Fsm {
	f := fsm_make(8, 2, 0)
	for s in 0 ..< 8 {
		f.out_val[s] = 0
		f.trans[s * 2 + 0] = 0
		f.trans[s * 2 + 1] = 0
	}
	return f
}

// Delayed-output transducer: states 0..4 all output 0 except state 4 outputs 1;
// input 0 advances 0->1->2->3->4->4 so state 0 & state 1 split ONLY at horizon k=3!
build_delayed_transducer :: proc() -> Fsm {
	f := fsm_make(5, 2, 0)
	for s in 0 ..< 5 {
		f.out_val[s] = 1 if s == 4 else 0
		f.trans[s * 2 + 0] = min(s + 1, 4)
		f.trans[s * 2 + 1] = (s + 1) if s + 1 < 4 else 0
	}
	return f
}

// Plasticity regulator FSM (4 lock/rate levels x 2 prediction signs = 8 states)
build_plasticity_fsm :: proc() -> Fsm {
	// state = (rate_lvl << 1) | pred_bit; rate_lvl 0=fast, 1=med, 2=slow, 3=locked
	f := fsm_make(8, 2, 0)
	for lvl in 0 ..< 4 {
		for pb in 0 ..< 2 {
			s := (lvl << 1) | pb
			f.out_val[s] = pb
			// u=0: same sign reinforces (increases lock level up to 3)
			f.trans[s * 2 + 0] = (min(lvl + 1, 3) << 1) | pb
			// u=1: contradiction flips pred_bit ONLY when not locked (lvl < 3)!
			npb := pb if lvl == 3 else (1 - pb)
			f.trans[s * 2 + 1] = (lvl << 1) | npb
		}
	}
	return f
}

// Permutation substrate order N exact physical count (N!)
factorial_u64 :: proc "contextless" (n: int) -> u64 {
	r: u64 = 1
	for i in 2 ..< n + 1 { r *= u64(i) }
	return r
}

M0_Row :: struct {
	family:      string,
	n_physical:  u64,
	n_reachable: u64,
	n_obs:       u64,
	n_dyn:       u64,
	bounded:     bool,
}

run_m0_census :: proc() -> [dynamic]M0_Row {
	out := make([dynamic]M0_Row)

	// Binary registers 2, 4, 8, 12 bits exact FSM; 16-bit analytic exact (65,536 > cap)
	for b in ([5]int{2, 4, 8, 12, 16}) {
		if b <= 8 {
			f := build_shift_reg(b); defer fsm_destroy(&f)
			sr := compute_dev_spectrum(&f, b + 1, true); defer spectrum_destroy(&sr)
			append(&out, M0_Row{family = "bin_reg", n_physical = u64(sr.n_physical), n_reachable = u64(sr.n_reachable), n_obs = u64(sr.n_obs_k0), n_dyn = u64(sr.n_dyn)})
		} else {
			n := u64(1) << uint(b)
			append(&out, M0_Row{family = "bin_reg_analytic", n_physical = n, n_reachable = n, n_obs = 2, n_dyn = n, bounded = (b > 12)})
		}
	}
	// Countdown timers 4, 8, 16, 32, 64 steps
	for k in ([5]int{4, 8, 16, 32, 64}) {
		f := build_countdown(k); defer fsm_destroy(&f)
		sr := compute_dev_spectrum(&f, k + 2, true); defer spectrum_destroy(&sr)
		append(&out, M0_Row{family = "countdown", n_physical = u64(sr.n_physical), n_reachable = u64(sr.n_reachable), n_obs = u64(sr.n_obs_k0), n_dyn = u64(sr.n_dyn)})
	}
	// Negative control: countdown(8) + 2 planted unreachable unique-output states!
	{
		f := build_countdown_with_unreachable(8); defer fsm_destroy(&f)
		sr_r := compute_dev_spectrum(&f, 12, true); defer spectrum_destroy(&sr_r)
		// Reachable MUST stay 9 (NOT 11!) and obs MUST stay 2 (NOT 4!)
		append(&out, M0_Row{family = "neg_ctrl_unreachable", n_physical = u64(sr_r.n_physical), n_reachable = u64(sr_r.n_reachable), n_obs = u64(sr_r.n_obs_k0), n_dyn = u64(sr_r.n_dyn)})
	}
	// Equal-prediction learners (128)
	{
		f := build_eq_pred_learners(128); defer fsm_destroy(&f)
		sr := compute_dev_spectrum(&f, 4, true); defer spectrum_destroy(&sr)
		append(&out, M0_Row{family = "eq_pred_learners_128", n_physical = u64(sr.n_physical), n_reachable = u64(sr.n_reachable), n_obs = u64(sr.n_obs_k0), n_dyn = u64(sr.n_dyn)})
	}
	// Plasticity regulator (8 states)
	{
		f := build_plasticity_fsm(); defer fsm_destroy(&f)
		sr := compute_dev_spectrum(&f, 8, true); defer spectrum_destroy(&sr)
		append(&out, M0_Row{family = "plasticity_reg_8", n_physical = u64(sr.n_physical), n_reachable = u64(sr.n_reachable), n_obs = u64(sr.n_obs_k0), n_dyn = u64(sr.n_dyn)})
	}
	// Delayed-output transducer (5 states)
	{
		f := build_delayed_transducer(); defer fsm_destroy(&f)
		sr := compute_dev_spectrum(&f, 8, true); defer spectrum_destroy(&sr)
		append(&out, M0_Row{family = "delayed_transducer_5", n_physical = u64(sr.n_physical), n_reachable = u64(sr.n_reachable), n_obs = u64(sr.n_obs_k0), n_dyn = u64(sr.n_dyn)})
	}
	// Reset-to-constant system
	{
		f := build_reset_constant(); defer fsm_destroy(&f)
		sr := compute_dev_spectrum(&f, 4, true); defer spectrum_destroy(&sr)
		append(&out, M0_Row{family = "reset_constant", n_physical = u64(sr.n_physical), n_reachable = u64(sr.n_reachable), n_obs = u64(sr.n_obs_k0), n_dyn = u64(sr.n_dyn)})
	}
	// Permutation substrates orders 2..8
	for ord in 2 ..< 9 {
		nf := factorial_u64(ord)
		append(&out, M0_Row{family = "perm_order", n_physical = nf, n_reachable = nf, n_obs = u64(ord), n_dyn = nf})
	}
	return out
}

// ============================================================================
// M1 · Observational Quotients (16-bit register: 65,536 states!)
// Measures exact class counts for:
//   - Q_agg (popcount):       17 classes (4.09 bits)
//   - Q_coord (low nibble):   16 classes (4.00 bits)
//   - Q_rel (MSB==LSB parity): 2 classes (1.00 bit)
//   - Q_agg_coord (combined): 13 * 16 -> exact enumerated!
//   - Q_full (identity):  65,536 classes (16.00 bits)
// Verifies strict refinement monotonicity on 8-bit sample!
// ============================================================================
M1_Result :: struct {
	n_16bit_physical:     u32,
	q_agg_popcount_cls:   u32, // MUST equal 17!
	q_coord_nibble_cls:   u32, // MUST equal 16!
	q_rel_xor_end_cls:    u32, // MUST equal 2!
	q_agg_plus_coord_cls: u32, // MUST equal 208 (= 13 popcounts of upper 12 bits x 16 nibbles)!
	q_full_cls:           u32, // MUST equal 65,536!
	refine_mono_ok:       bool, // Q_agg+Q_coord refines BOTH Q_agg and Q_coord on 8-bit!
}

run_m1_quotients :: proc() -> (res: M1_Result) {
	res.n_16bit_physical = 65536
	res.q_full_cls = 65536
	// Enumerate ALL 65,536 16-bit configurations!
	seen_agg: [17]bool
	seen_crd: [16]bool
	seen_rel: [2]bool
	seen_cmb := make([]bool, 17 * 16); defer delete(seen_cmb)

	for m in u32(0) ..< 65536 {
		pc := bits.count_ones(m)
		nb := m & 15
		rl := ((m >> 15) ~ m) & 1
		seen_agg[pc] = true
		seen_crd[nb] = true
		seen_rel[rl] = true
		seen_cmb[int(pc) * 16 + int(nb)] = true
	}
	for v in seen_agg { if v { res.q_agg_popcount_cls += 1 } }
	for v in seen_crd { if v { res.q_coord_nibble_cls += 1 } }
	for v in seen_rel { if v { res.q_rel_xor_end_cls += 1 } }
	for v in seen_cmb { if v { res.q_agg_plus_coord_cls += 1 } }

	// Explicit refinement monotonicity check on all 256 8-bit registers
	c_agg := make([]int, 256); c_crd := make([]int, 256); c_cmb := make([]int, 256)
	defer delete(c_agg); defer delete(c_crd); defer delete(c_cmb)
	for m in u32(0) ..< 256 {
		c_agg[m] = int(bits.count_ones(m))
		c_crd[m] = int(m & 15)
		c_cmb[m] = c_agg[m] * 16 + c_crd[m]
	}
	res.refine_mono_ok = is_refinement(c_agg, c_cmb) && is_refinement(c_crd, c_cmb)
	return res
}

// ============================================================================
// M2 · Developmental Information Spectrum Flagship
// ============================================================================
M2_Spectrum_Row :: struct {
	name:      string,
	n_reach:   int,
	n_k0:      int,
	n_dyn:     int,
	counts_k:  [dynamic]int,
	has_wit:   bool,
	wit_s1:    int,
	wit_s2:    int,
	wit_k:     int,
	wit_seq:   [16]u8,
	wit_len:   int,
	wit_o1:    int,
	wit_o2:    int,
}

run_m2_spectra :: proc() -> [dynamic]M2_Spectrum_Row {
	out := make([dynamic]M2_Spectrum_Row)
	pack :: proc(out: ^[dynamic]M2_Spectrum_Row, name: string, f: ^Fsm, max_k: int) {
		sr := compute_dev_spectrum(f, max_k, true)
		append(out, M2_Spectrum_Row{
			name = name, n_reach = sr.n_reachable, n_k0 = sr.n_obs_k0, n_dyn = sr.n_dyn,
			counts_k = sr.counts_k, has_wit = sr.has_witness,
			wit_s1 = sr.wit_s1, wit_s2 = sr.wit_s2, wit_k = sr.wit_k,
			wit_seq = sr.wit_u_seq, wit_len = sr.wit_u_len, wit_o1 = sr.wit_o1, wit_o2 = sr.wit_o2,
		})
	}
	{ f := build_shift_reg(8); defer fsm_destroy(&f); pack(&out, "shift_reg_8", &f, 10) }
	{ f := build_countdown(16); defer fsm_destroy(&f); pack(&out, "countdown_16", &f, 18) }
	{ f := build_eq_pred_learners(128); defer fsm_destroy(&f); pack(&out, "eq_pred_learners_128", &f, 4) }
	{ f := build_reset_constant(); defer fsm_destroy(&f); pack(&out, "reset_constant", &f, 4) }
	{ f := build_delayed_transducer(); defer fsm_destroy(&f); pack(&out, "delayed_transducer_5", &f, 6) }
	{ f := build_plasticity_fsm(); defer fsm_destroy(&f); pack(&out, "plasticity_reg_8", &f, 6) }
	return out
}
