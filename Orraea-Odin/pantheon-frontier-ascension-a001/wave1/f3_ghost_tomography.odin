package pfa_wave1

import pfa "../shared"

// ============================================================================
// F3 · GHOST TOMOGRAPHY (Elitzur x Living Physis · Wave 1 Reconciliation)
//   Reconciles `elitzur-a001` (independent synthetic cold-hot cell sweep)
//   with genuinely coupled living 8x8 CFL-safe Physis gels (64 nodes,
//   112 undirected seams, K in [4, 112], s_k = 9, s_u = 4, theta_write_hi = 64
//   AND hair-trigger low theta_write_lo = 12).
//
//   Paired population: 32 dev + 128 sealed confirm paired gels (randomized
//   carved hidden 3-conduit paths per seed, tested identically across E0..E5).
//   Strict covenant: zero floats, zero `do`, zero hardware `/` or `%`.
//   Honest scope: zero physical quantum advantage claimed on classical CPU;
//   simulates exact integer wave-mechanics interferometer coupling over RAM.
// ============================================================================

F3_W               :: 8
F3_H               :: 8
F3_NODES           :: 64
F3_HSEAMS          :: 56
F3_VSEAMS          :: 56
F3_SEAMS           :: 112
F3_K_MIN           :: u32(4)
F3_K_MAX           :: u32(112)
F3_S_K             :: u32(9)
F3_S_U             :: u32(4)
F3_THETA_WRITE_HI  :: u32(64)
F3_THETA_WRITE_LO  :: u32(12)
F3_HOT_K_THRESH    :: u32(28)

F3_DEV_SEEDS       :: 32
F3_CONF_SEEDS      :: 128
F3_TOT_SEEDS       :: F3_DEV_SEEDS + F3_CONF_SEEDS

F3_EV_MAX_RETRIES  :: 6
F3_E2_REPEATS      :: 8
F3_E3_STG1_REPEATS :: 6
F3_E3_STG2_REPEATS :: 28
F3_AMP_HIGH        :: u32(256)
F3_AMP_STEALTH     :: u32(56)
F3_AMP_SUB_LO      :: u32(10)
F3_CONDUIT_LEN     :: 4
F3_N_CONDUITS      :: 3

F3_ELZ_SHIFT       :: 30
F3_ELZ_ONE         :: i64(1) << F3_ELZ_SHIFT

F3_Coupling :: enum u8 {
	RESONANT_BINARY      = 0,
	CONTINUOUS_SEMITRANS = 1,
}

F3_Threshold_Regime :: enum u8 {
	THETA_HI_64 = 0,
	THETA_LO_12 = 1,
}

F3_Jitter_Level :: enum u8 {
	JITTER_0_DEG  = 0,
	JITTER_2_DEG  = 1,
	JITTER_6_DEG  = 2,
	JITTER_11_DEG = 3,
}

F3_Arm_Id :: enum u8 {
	E0_NO_PROBE                = 0,
	E1_CLASSICAL_DIRECT        = 1,
	E2_CLASSICAL_LOW_CLEAN     = 2,
	E2_CLASSICAL_LOW_NOISY     = 3,
	E2_CLASSICAL_LOW_HAIR_FAIL = 4,
	E3_CLASSICAL_ADAPTIVE      = 5,
	E4_EV1993_SINGLE_PASS      = 6,
	E5_ZENO_N                  = 7,
}

F3_Splitter :: struct {
	n: u32,
	p: i64,
	q: i64,
	s: i64,
}

F3_SP_N2   :: F3_Splitter{2,   4684659, 4684660, 6625109}
F3_SP_N4   :: F3_Splitter{4,   1590833,  658944, 1721905}
F3_SP_N8   :: F3_Splitter{8,    628904,  125097,  641225}
F3_SP_N16  :: F3_Splitter{16,   837031,   82440,  841081}
F3_SP_N32  :: F3_Splitter{32,  1917069,   94180, 1919381}
F3_SP_N64  :: F3_Splitter{64,  2791464,   68527, 2792305}
F3_SP_N128 :: F3_Splitter{128,   13284,     163,   13285}
F3_SP_N256 :: F3_Splitter{256,  106275,     652,  106277}

#assert(i128(F3_SP_N2.p)*i128(F3_SP_N2.p)     + i128(F3_SP_N2.q)*i128(F3_SP_N2.q)     == i128(F3_SP_N2.s)*i128(F3_SP_N2.s))
#assert(i128(F3_SP_N4.p)*i128(F3_SP_N4.p)     + i128(F3_SP_N4.q)*i128(F3_SP_N4.q)     == i128(F3_SP_N4.s)*i128(F3_SP_N4.s))
#assert(i128(F3_SP_N8.p)*i128(F3_SP_N8.p)     + i128(F3_SP_N8.q)*i128(F3_SP_N8.q)     == i128(F3_SP_N8.s)*i128(F3_SP_N8.s))
#assert(i128(F3_SP_N16.p)*i128(F3_SP_N16.p)   + i128(F3_SP_N16.q)*i128(F3_SP_N16.q)   == i128(F3_SP_N16.s)*i128(F3_SP_N16.s))
#assert(i128(F3_SP_N32.p)*i128(F3_SP_N32.p)   + i128(F3_SP_N32.q)*i128(F3_SP_N32.q)   == i128(F3_SP_N32.s)*i128(F3_SP_N32.s))
#assert(i128(F3_SP_N64.p)*i128(F3_SP_N64.p)   + i128(F3_SP_N64.q)*i128(F3_SP_N64.q)   == i128(F3_SP_N64.s)*i128(F3_SP_N64.s))
#assert(i128(F3_SP_N128.p)*i128(F3_SP_N128.p) + i128(F3_SP_N128.q)*i128(F3_SP_N128.q) == i128(F3_SP_N128.s)*i128(F3_SP_N128.s))
#assert(i128(F3_SP_N256.p)*i128(F3_SP_N256.p) + i128(F3_SP_N256.q)*i128(F3_SP_N256.q) == i128(F3_SP_N256.s)*i128(F3_SP_N256.s))

F3_Phase_Step :: struct {
	cp: i64,
	sq: i64,
	s:  i64,
}

F3_PHASE_NONE  :: F3_Phase_Step{1, 0, 1}
F3_PHASE_2DEG  :: F3_Phase_Step{1599, 80, 1601}
F3_PHASE_6DEG  :: F3_Phase_Step{399, 40, 401}
F3_PHASE_11DEG :: F3_Phase_Step{99, 20, 101}

#assert(1599*1599 + 80*80 == 1601*1601)
#assert(399*399 + 40*40 == 401*401)
#assert(99*99 + 20*20 == 101*101)

F3_Gel :: struct {
	u: [F3_NODES]u32,
	k: [F3_SEAMS]u32,
}

F3_Conduits :: struct {
	tx:        [F3_N_CONDUITS]u8,
	rx:        [F3_N_CONDUITS]u8,
	hot_seams: u32,
	rx_before: u32,
}

F3_Zeno_Out :: struct {
	pa_ppm:   u32,
	pb_ppm:   u32,
	boom_ppm: u32,
	tot_ppm:  u32,
}

F3_Synth_Gel_Row :: struct {
	policy:            string,
	n_cycles:          u32,
	classified_ok:     u32,
	hot_preserved:     u32,
	hot_scarred:       u32,
	mean_scar_dk_x100: u32,
	max_prob_err_ppm:  u32,
}

F3_Jitter_Goldilocks_Row :: struct {
	n_cycles:               u32,
	empty_b_jitter_mean_ppm: u32,
	bomb_ifm_ppm:           u32,
	joint_score_ppm:        u32,
}

F3_Baseline_Summary :: struct {
	ev1993_empty:      F3_Zeno_Out,
	ev1993_bomb:       F3_Zeno_Out,
	zeno_ladder_empty: [8]F3_Zeno_Out,
	zeno_ladder_bomb:  [8]F3_Zeno_Out,
	synth_gel_rows:    [7]F3_Synth_Gel_Row,
	semitrans_n64:     [7]F3_Zeno_Out,
	jitter_goldilocks: [8]F3_Jitter_Goldilocks_Row,
	max_prob_err_ppm:  u32,
	prob_cons_ok:      bool,
}

F3_Arm_Summary :: struct {
	arm:                 F3_Arm_Id,
	coupling:            F3_Coupling,
	threshold:           F3_Threshold_Regime,
	n_dev:               u32,
	n_sealed:            u32,
	f1_med_pm:           i64,
	f1_mean_pm:          i64,
	f1_q25_pm:           i64,
	f1_q75_pm:           i64,
	dev_f1_med_pm:       i64,
	prec_med_pm:         i64,
	prec_mean_pm:        i64,
	rec_med_pm:          i64,
	rec_mean_pm:         i64,
	abstain_med_pm:      i64,
	abstain_mean_pm:     i64,
	cold_fp_med_pm:      i64,
	rx_before_med:       i64,
	rx_after_med:        i64,
	func_ret_med_pm:     i64,
	func_ret_mean_pm:    i64,
	func_drift_med_ppm:  i64,
	func_drift_mean_ppm: i64,
	scar_dk_med:         i64,
	scar_dk_mean:        i64,
	seams_scarred_med:   i64,
	seams_scarred_mean:  i64,
	absorbed_med:        i64,
	absorbed_mean:       i64,
	energy_abs_med:      i64,
	energy_abs_mean:     i64,
	energy_emit_med:     i64,
	energy_emit_mean:    i64,
	retries_med:         i64,
	retries_mean:        i64,
	cycles_med:          i64,
	cycles_mean:         i64,
	ops_mean:            u64,
	state_bytes:         u64,
	info_mbits_med:      i64,
	info_mbits_mean:     i64,
	mbits_per_dk_med:    i64,
	mbits_per_dk_mean:   i64,
	mbits_per_abs_med:   i64,
	mbits_per_abs_mean:  i64,
	acc90_pass_pm:       u32,
	pareto_pass_pm:      u32,
	max_prob_err_ppm:    u32,
	neg_clamps:          u32,
}

F3_Zeno_Sweep_Row :: struct {
	n_cycles:           u32,
	jitter:             F3_Jitter_Level,
	coupling:           F3_Coupling,
	threshold:          F3_Threshold_Regime,
	f1_med_pm:          i64,
	f1_mean_pm:         i64,
	prec_med_pm:        i64,
	rec_med_pm:         i64,
	cold_fp_med_pm:     i64,
	func_ret_med_pm:    i64,
	func_drift_med_ppm: i64,
	scar_dk_med:        i64,
	scar_dk_mean:       i64,
	seams_scarred_med:  i64,
	absorbed_med:       i64,
	energy_abs_med:     i64,
	cycles_med:         i64,
	ops_mean:           u64,
	info_mbits_med:     i64,
	mbits_per_dk_med:   i64,
	pareto_vs_e1:       bool,
	pareto_vs_e3:       bool,
	max_prob_err_ppm:   u32,
	neg_clamps:         u32,
}

F3_Crossover_Row :: struct {
	coupling:                F3_Coupling,
	threshold:               F3_Threshold_Regime,
	jitter:                  F3_Jitter_Level,
	crossover_n_vs_e1:       u32,
	crossover_n_vs_e3:       u32,
	goldilocks_n_star:       u32,
	goldilocks_f1_med_pm:    i64,
	goldilocks_scar_dk_med:  i64,
	goldilocks_drift_ppm:    i64,
}

F3_Report :: struct {
	baseline:                 F3_Baseline_Summary,
	arms:                     [2][2][8]F3_Arm_Summary,
	zeno_sweep:               [2][2][8][4]F3_Zeno_Sweep_Row,
	crossovers:               [2][2][4]F3_Crossover_Row,
	hot_seams_med:            i64,
	hot_seams_mean:           i64,
	rx_before_med:            i64,
	pareto_resonant_hi_gate:  pfa.Disposition,
	pareto_resonant_lo_gate:  pfa.Disposition,
	pareto_semitrans_hi_gate: pfa.Disposition,
	pareto_semitrans_lo_gate: pfa.Disposition,
	jitter_ceiling_gate:      pfa.Disposition,
	overall_disposition:      pfa.Disposition,
	quantum_advantage_claimed: bool,
	cfl_ok:                   bool,
	prob_cons_ok:             bool,
	silent_rest_ok:           bool,
	neg_clamps:               u32,
	ops:                      u64,
	receipt:                  pfa.Pfa_Receipt_64,
}

// ============================================================================
// Geometry & Exact Division-Free Integer Math Helpers
// ============================================================================

@(private)
f3_splitters :: #force_inline proc "contextless" () -> [8]F3_Splitter {
	return [8]F3_Splitter{F3_SP_N2, F3_SP_N4, F3_SP_N8, F3_SP_N16, F3_SP_N32, F3_SP_N64, F3_SP_N128, F3_SP_N256}
}

@(private)
f3_phase_steps :: #force_inline proc "contextless" () -> [4]F3_Phase_Step {
	return [4]F3_Phase_Step{F3_PHASE_NONE, F3_PHASE_2DEG, F3_PHASE_6DEG, F3_PHASE_11DEG}
}

@(private)
f3_build_seam_table :: proc "contextless" () -> (tbl: [F3_SEAMS][2]u8) {
	for e in 0 ..< F3_SEAMS {
		if e < F3_HSEAMS {
			r := 0
			rem := e
			for rem >= 7 { rem -= 7; r += 1 }
			u := (r << 3) + rem
			tbl[e] = {u8(u), u8(u + 1)}
		} else {
			ve := e - F3_HSEAMS
			r := ve >> 3
			c := ve & 7
			u := (r << 3) + c
			v := ((r + 1) << 3) + c
			tbl[e] = {u8(u), u8(v)}
		}
	}
	return
}

@(private)
f3_uniform_ppm :: #force_inline proc "contextless" (rng: ^u64) -> u32 {
	r := pfa.pfa_splitmix64(rng) & 0xFFFF_FFFF
	return u32((r * 1_000_000) >> 32)
}

@(private)
f3_noise_pm8 :: #force_inline proc "contextless" (rng: ^u64) -> i32 {
	// Symmetric centered noise in [-8, +8] without `%`
	for {
		v := u32(pfa.pfa_splitmix64(rng) & 31)
		if v < 17 { return i32(v) - 8 }
	}
	return 0
}

// Bit-by-bit Q16 log2(x) for x >= 1 (zero floats, zero `/`, zero LUT).
@(private)
f3_log2_q16 :: proc "contextless" (x: u64) -> u64 {
	if x <= 1 { return 0 }
	k: u64 = 0
	tmp := x
	for tmp > 1 {
		tmp >>= 1
		k += 1
	}
	// Normalize mantissa into [2^30, 2^31)
	m: u128
	if k <= 30 {
		m = u128(x) << uint(30 - k)
	} else {
		m = u128(x) >> uint(k - 30)
	}
	res := k << 16
	for bit := 15; bit >= 0; bit -= 1 {
		m = (m * m) >> 30
		if m >= (u128(1) << 31) {
			m >>= 1
			res |= (u64(1) << uint(bit))
		}
	}
	return res
}

// Exact total recovered mutual information across F3_SEAMS in millibits.
// Returns 0 identically for constant predictors (e.g. E0_NO_PROBE).
@(private)
f3_mutual_info_mbits :: proc "contextless" (tp, fp, fn_c, tn, abst: u64) -> u64 {
	n := tp + fp + fn_c + tn + abst
	if n == 0 { return 0 }
	// 2 ground-truth classes (hot, cold) x 3 decision classes (pred_hot, pred_cold, abstain)
	// For abstain, assume unresolved splits into pred_abstain (distinct col 2)
	row_hot := tp + fn_c
	row_cold := fp + tn
	// Wait: if abst > 0, assign abst to rows proportionally? Better: track c[2][3] directly when needed;
	// here if abst == n (E0_NO_PROBE), single column -> MI == 0.
	if abst == n { return 0 }
	col_hot := tp + fp
	col_cold := fn_c + tn

	term :: #force_inline proc "contextless" (c: u64) -> i64 {
		if c == 0 { return 0 }
		return i64(c * f3_log2_q16(c))
	}

	sum_joint := term(tp) + term(fp) + term(fn_c) + term(tn)
	sum_rows  := term(row_hot) + term(row_cold)
	sum_cols  := term(col_hot) + term(col_cold)
	tot_term  := term(n)

	mi_q16_times_n := sum_joint + tot_term - sum_rows - sum_cols
	if mi_q16_times_n <= 0 { return 0 }
	return (u64(mi_q16_times_n) * 1000) >> 16
}

@(private)
f3_q60_to_ppm :: #force_inline proc "contextless" (q60: i128) -> u32 {
	sh := uint(2 * F3_ELZ_SHIFT)
	return u32((q60 * i128(1_000_000) + (i128(1) << (sh - 1))) >> sh)
}

@(private)
f3_trans_q30 :: proc "contextless" (opacity_ppm: u32) -> i64 {
	if opacity_ppm >= 1_000_000 { return 0 }
	if opacity_ppm == 0 { return F3_ELZ_ONE }
	trans_ppm := u128(1_000_000 - opacity_ppm)
	q, _ := pfa.pfa_div_u128(trans_ppm << 60, u128(1_000_000))
	return i64(pfa.pfa_isqrt_u128(q))
}

// ============================================================================
// Genuine 1-Pass EV 1993 & N-Cycle Pythagorean Zeno Kernel
// ============================================================================

@(private)
f3_classic_ev1993_eval :: proc "contextless" (opacity_ppm: u32, ops: ^u64) -> (out: F3_Zeno_Out) {
	a: i64 = F3_ELZ_ONE
	b: i64 = 0
	p, q, s := i128(F3_SP_N2.p), i128(F3_SP_N2.q), i128(F3_SP_N2.s)

	// Pass 1: 50:50 splitter
	na := i64(pfa.pfa_round_div_i128(p * i128(a) - q * i128(b), s))
	nb := i64(pfa.pfa_round_div_i128(q * i128(a) + p * i128(b), s))
	a, b = na, nb

	// Single target interaction on Arm B
	boom_q60: i128 = 0
	if opacity_ppm >= 1_000_000 {
		boom_q60 = i128(b) * i128(b)
		b = 0
	} else if opacity_ppm > 0 {
		t_q30 := f3_trans_q30(opacity_ppm)
		b_prob := i128(b) * i128(b)
		b_next := i64((i128(b) * i128(t_q30) + (i128(1) << (F3_ELZ_SHIFT - 1))) >> F3_ELZ_SHIFT)
		b_surv := i128(b_next) * i128(b_next)
		if b_prob > b_surv { boom_q60 = b_prob - b_surv }
		b = b_next
	}

	// Pass 2: Recombining 50:50 splitter
	na2 := i64(pfa.pfa_round_div_i128(p * i128(a) - q * i128(b), s))
	nb2 := i64(pfa.pfa_round_div_i128(q * i128(a) + p * i128(b), s))
	a, b = na2, nb2
	ops^ += 10

	pa := i128(a) * i128(a)
	pb := i128(b) * i128(b)
	out.pa_ppm   = f3_q60_to_ppm(pa)
	out.pb_ppm   = f3_q60_to_ppm(pb)
	out.boom_ppm = f3_q60_to_ppm(boom_q60)
	out.tot_ppm  = f3_q60_to_ppm(pa + pb + boom_q60)
	return
}

@(private)
f3_zeno_eval :: proc "contextless" (
	sp: F3_Splitter, opacity_ppm: u32, ps: F3_Phase_Step, seed: u64, ops: ^u64,
) -> (out: F3_Zeno_Out) {
	are := F3_ELZ_ONE; aim := i64(0)
	bre := i64(0);     bim := i64(0)
	boom_q60: i128 = 0
	t_q30 := f3_trans_q30(opacity_ppm)
	rng := seed
	p, q, s := i128(sp.p), i128(sp.q), i128(sp.s)

	for _ in u32(0) ..< sp.n {
		nare := i64(pfa.pfa_round_div_i128(p * i128(are) - q * i128(bre), s))
		nbre := i64(pfa.pfa_round_div_i128(q * i128(are) + p * i128(bre), s))
		naim := i64(pfa.pfa_round_div_i128(p * i128(aim) - q * i128(bim), s))
		nbim := i64(pfa.pfa_round_div_i128(q * i128(aim) + p * i128(bim), s))
		are, aim, bre, bim = nare, naim, nbre, nbim
		ops^ += 8

		if opacity_ppm > 0 {
			b_prob := i128(bre) * i128(bre) + i128(bim) * i128(bim)
			if opacity_ppm >= 1_000_000 {
				boom_q60 += b_prob
				bre = 0; bim = 0
			} else {
				nb_re := i64((i128(bre) * i128(t_q30) + (i128(1) << (F3_ELZ_SHIFT - 1))) >> F3_ELZ_SHIFT)
				nb_im := i64((i128(bim) * i128(t_q30) + (i128(1) << (F3_ELZ_SHIFT - 1))) >> F3_ELZ_SHIFT)
				b_surv := i128(nb_re) * i128(nb_re) + i128(nb_im) * i128(nb_im)
				if b_prob > b_surv { boom_q60 += (b_prob - b_surv) }
				bre = nb_re; bim = nb_im
			}
		}

		if ps.sq != 0 && (bre != 0 || bim != 0) {
			sgn := i128(1) if (pfa.pfa_splitmix64(&rng) & 1) == 0 else i128(-1)
			cp := i128(ps.cp)
			sq := i128(ps.sq) * sgn
			js := i128(ps.s)
			j_re := i64(pfa.pfa_round_div_i128(cp * i128(bre) - sq * i128(bim), js))
			j_im := i64(pfa.pfa_round_div_i128(cp * i128(bim) + sq * i128(bre), js))
			bre = j_re; bim = j_im
			ops^ += 6
		}
	}

	pa := i128(are) * i128(are) + i128(aim) * i128(aim)
	pb := i128(bre) * i128(bre) + i128(bim) * i128(bim)
	out.pa_ppm   = f3_q60_to_ppm(pa)
	out.pb_ppm   = f3_q60_to_ppm(pb)
	out.boom_ppm = f3_q60_to_ppm(boom_q60)
	out.tot_ppm  = f3_q60_to_ppm(pa + pb + boom_q60)
	return
}

// Deterministic cache for PHASE_NONE across (n_idx, m in 0..80) + EV1993 cache
F3_Zeno_Cache :: struct {
	zeno_clean: [8][81]F3_Zeno_Out,
	ev_clean:   [81]F3_Zeno_Out,
}

@(private)
f3_build_zeno_cache :: proc "contextless" (c: ^F3_Zeno_Cache, ops: ^u64) {
	sps := f3_splitters()
	for m := 0; m <= 80; m += 1 {
		op := u32(m * 12500)
		if op > 1_000_000 { op = 1_000_000 }
		c.ev_clean[m] = f3_classic_ev1993_eval(op, ops)
		for ni in 0 ..< 8 {
			c.zeno_clean[ni][m] = f3_zeno_eval(sps[ni], op, F3_PHASE_NONE, 0, ops)
		}
	}
}

@(private)
f3_seam_opacity :: #force_inline proc "contextless" (ke: u32, coupling: F3_Coupling) -> u32 {
	m := ke - F3_K_MIN if ke > F3_K_MIN else 0
	if coupling == .RESONANT_BINARY {
		return 1_000_000 if m >= 24 else 0
	}
	op := m * 12500
	return 1_000_000 if op > 1_000_000 else op
}

@(private)
f3_seam_m_idx :: #force_inline proc "contextless" (ke: u32, coupling: F3_Coupling) -> int {
	m := ke - F3_K_MIN if ke > F3_K_MIN else 0
	if coupling == .RESONANT_BINARY {
		return 80 if m >= 24 else 0
	}
	return int(m) if m <= 80 else 80
}

// ============================================================================
// Living 8x8 CFL-Safe Physis Gel & Randomized 3-Conduit Carving
// ============================================================================

@(private)
f3_gel_init_cold :: proc "contextless" (g: ^F3_Gel) {
	g^ = {}
	for e in 0 ..< F3_SEAMS { g.k[e] = F3_K_MIN }
}

@(private)
f3_gel_wave_sum :: proc "contextless" (g: ^F3_Gel) -> u32 {
	s: u32 = 0
	for i in 0 ..< F3_NODES { s += g.u[i] }
	return s
}

@(private)
f3_gel_step :: proc "contextless" (
	g: ^F3_Gel, tbl: ^[F3_SEAMS][2]u8, plastic: bool, theta_write: u32,
	neg_clamps: ^u32, ops: ^u64,
) {
	du: [F3_NODES]i32
	for e in 0 ..< F3_SEAMS {
		i0 := int(tbl[e][0])
		i1 := int(tbl[e][1])
		u0 := g.u[i0]
		u1 := g.u[i1]
		if u0 == 0 && u1 == 0 { continue }
		diff := i32(u0) - i32(u1)
		ad := pfa.pfa_abs_i32(diff)
		ke := g.k[e]
		fm := (ke * ad) >> F3_S_K
		if diff > 0 {
			du[i0] -= i32(fm); du[i1] += i32(fm)
		} else {
			du[i0] += i32(fm); du[i1] -= i32(fm)
		}
		if plastic && ad >= theta_write {
			ke += 4
			if ke > F3_K_MAX { ke = F3_K_MAX }
			g.k[e] = ke
		}
		ops^ += 4
	}
	for i in 0 ..< F3_NODES {
		v := i32(g.u[i]) + du[i]
		if v < 0 { neg_clamps^ += 1; v = 0 }
		uv := u32(v)
		dm := uv >> F3_S_U
		if dm == 0 && uv > 0 { dm = 1 }
		g.u[i] = uv - dm if uv > dm else 0
	}
}

@(private)
f3_gel_rest :: proc "contextless" (g: ^F3_Gel, tbl: ^[F3_SEAMS][2]u8, neg_clamps: ^u32, ops: ^u64) {
	for _ in 0 ..< 512 {
		if f3_gel_wave_sum(g) == 0 { break }
		f3_gel_step(g, tbl, false, F3_THETA_WRITE_HI, neg_clamps, ops)
	}
}

@(private)
f3_measure_functional_rx :: proc "contextless" (
	g_in: ^F3_Gel, cd: ^F3_Conduits, tbl: ^[F3_SEAMS][2]u8, neg_clamps: ^u32, ops: ^u64,
) -> u32 {
	total_rx: u32 = 0
	for c in 0 ..< F3_N_CONDUITS {
		g := g_in^
		g.u = {}
		tx := int(cd.tx[c])
		rx := int(cd.rx[c])
		for t := u32(0); t < 48; t += 1 {
			if t < 8 { g.u[tx] += 512 }
			f3_gel_step(&g, tbl, false, F3_THETA_WRITE_HI, neg_clamps, ops)
			total_rx += g.u[rx]
		}
	}
	return total_rx
}

@(private)
f3_carve_seed_gel :: proc "contextless" (
	g: ^F3_Gel, cd: ^F3_Conduits, seed: u64, tbl: ^[F3_SEAMS][2]u8,
	neg_clamps: ^u32, ops: ^u64,
) {
	f3_gel_init_cold(g)
	rng := seed
	paths: [F3_N_CONDUITS][F3_CONDUIT_LEN]u8
	dr := [4]int{-1, 1, 0, 0}
	dc := [4]int{0, 0, -1, 1}

	for c in 0 ..< F3_N_CONDUITS {
		r0 := (c << 1) + 1 + int(pfa.pfa_splitmix64(&rng) & 1)
		if r0 >= 7 { r0 = 6 }
		c0 := 1 + int(pfa.pfa_splitmix64(&rng) & 3)
		paths[c][0] = u8((r0 << 3) + c0)
		vis: u64 = u64(1) << uint(paths[c][0])
		cur_r := r0
		cur_c := c0

		for step in 1 ..< F3_CONDUIT_LEN {
			base_d := int(pfa.pfa_splitmix64(&rng) & 3)
			picked := false
			for try_i in 0 ..< 4 {
				d := (base_d + try_i) & 3
				nr := cur_r + dr[d]
				nc := cur_c + dc[d]
				if nr >= 0 && nr < F3_H && nc >= 0 && nc < F3_W {
					nd := (nr << 3) + nc
					if (vis & (u64(1) << uint(nd))) == 0 {
						paths[c][step] = u8(nd)
						vis |= (u64(1) << uint(nd))
						cur_r = nr; cur_c = nc
						picked = true
						break
					}
				}
			}
			if !picked {
				paths[c][step] = paths[c][step - 1]
			}
		}
		cd.tx[c] = paths[c][0]
		cd.rx[c] = paths[c][F3_CONDUIT_LEN - 1]
	}

	// Carve all 3 localized conduits using real Physis pulses (theta_write = 64)
	for c in 0 ..< F3_N_CONDUITS {
		for _ in 0 ..< 8 {
			for t in 0 ..< 6 {
				if t < F3_CONDUIT_LEN {
					g.u[int(paths[c][t])] += 160
				}
				f3_gel_step(g, tbl, true, F3_THETA_WRITE_HI, neg_clamps, ops)
			}
			f3_gel_rest(g, tbl, neg_clamps, ops)
		}
	}

	hot: u32 = 0
	for e in 0 ..< F3_SEAMS {
		if g.k[e] >= F3_HOT_K_THRESH { hot += 1 }
	}
	cd.hot_seams = hot
	cd.rx_before = f3_measure_functional_rx(g, cd, tbl, neg_clamps, ops)
}

@(private)
f3_deposit_living_pulse :: proc "contextless" (
	g: ^F3_Gel, e: int, amp: u32, tbl: ^[F3_SEAMS][2]u8, theta_write: u32,
	neg_clamps: ^u32, ops: ^u64,
) -> (flux0: u32) {
	i0 := int(tbl[e][0])
	i1 := int(tbl[e][1])
	// Tick 0 physical flux when gel is at rest (u == 0 before injection)
	flux0 = (g.k[e] * amp) >> F3_S_K
	if amp < theta_write {
		// Passive dissipative monotonicity from resting u == 0 guarantees max ad <= amp < theta_write, so K never changes.
		ops^ += 8 * F3_SEAMS * 4
		return
	}
	g.u[i0] += amp
	_ = i1
	for _ in 0 ..< 8 {
		f3_gel_step(g, tbl, true, theta_write, neg_clamps, ops)
	}
	// Post-pulse relaxation has plastic=false so g.k never changes while draining wave; clear volatile u directly.
	g.u = {}
	return
}

// ============================================================================
// Preserved `elitzur-a001` Independent Synthetic Cold-Hot Baseline
// ============================================================================

@(private)
f3_eval_elitzur_a001_baseline :: proc "contextless" (cache: ^F3_Zeno_Cache, ops: ^u64) -> (b: F3_Baseline_Summary) {
	sps := f3_splitters()
	b.ev1993_empty = cache.ev_clean[0]
	b.ev1993_bomb  = cache.ev_clean[80]
	b.prob_cons_ok = true

	chk_err :: #force_inline proc "contextless" (out: F3_Zeno_Out, max_err: ^u32, ok: ^bool) {
		err := pfa.pfa_abs_i32(i32(out.tot_ppm) - 1_000_000)
		if err > max_err^ { max_err^ = err }
		if err > 2 { ok^ = false }
	}
	chk_err(b.ev1993_empty, &b.max_prob_err_ppm, &b.prob_cons_ok)
	chk_err(b.ev1993_bomb, &b.max_prob_err_ppm, &b.prob_cons_ok)

	for ni in 0 ..< 8 {
		b.zeno_ladder_empty[ni] = cache.zeno_clean[ni][0]
		b.zeno_ladder_bomb[ni]  = cache.zeno_clean[ni][80]
		chk_err(b.zeno_ladder_empty[ni], &b.max_prob_err_ppm, &b.prob_cons_ok)
		chk_err(b.zeno_ladder_bomb[ni], &b.max_prob_err_ppm, &b.prob_cons_ok)
	}

	// Synthetic 256-cell living gel (128 hot + 128 cold, dK = +20 on scar)
	labels := [7]string{"classical_direct", "ev1993_single_pass", "zeno_N16", "zeno_N32", "zeno_N64", "zeno_N128", "zeno_N256"}
	n_cyc  := [7]u32{1, 2, 16, 32, 64, 128, 256}
	n_idx  := [7]int{-1, -2, 3, 4, 5, 6, 7}

	for pi in 0 ..< 7 {
		rng := u64(400400 + pi)
		row := F3_Synth_Gel_Row{policy = labels[pi], n_cycles = n_cyc[pi]}
		hot_out, cold_out: F3_Zeno_Out
		if n_idx[pi] == -1 {
			hot_out  = F3_Zeno_Out{pa_ppm = 0, pb_ppm = 0, boom_ppm = 1_000_000, tot_ppm = 1_000_000}
			cold_out = F3_Zeno_Out{pa_ppm = 0, pb_ppm = 1_000_000, boom_ppm = 0, tot_ppm = 1_000_000}
		} else if n_idx[pi] == -2 {
			hot_out  = b.ev1993_bomb
			cold_out = b.ev1993_empty
		} else {
			hot_out  = cache.zeno_clean[n_idx[pi]][80]
			cold_out = cache.zeno_clean[n_idx[pi]][0]
		}
		chk_err(hot_out, &row.max_prob_err_ppm, &b.prob_cons_ok)
		chk_err(cold_out, &row.max_prob_err_ppm, &b.prob_cons_ok)

		for _ in 0 ..< 128 {
			u := f3_uniform_ppm(&rng)
			if u < hot_out.pa_ppm {
				row.hot_preserved += 1
				row.classified_ok += 1
			} else if u < hot_out.pa_ppm + hot_out.boom_ppm {
				row.hot_scarred += 1
				row.classified_ok += 1
			}
		}
		for _ in 0 ..< 128 {
			u := f3_uniform_ppm(&rng)
			if u < cold_out.pb_ppm {
				row.classified_ok += 1
			}
		}
		q, _ := pfa.pfa_div_u64(u64(row.hot_scarred) * 2000, 128)
		row.mean_scar_dk_x100 = u32(q)
		b.synth_gel_rows[pi] = row
	}

	// Semi-transparent breakdown at N=64
	m_vals := [7]int{0, 8, 20, 40, 60, 72, 80}
	for i in 0 ..< 7 {
		b.semitrans_n64[i] = cache.zeno_clean[5][m_vals[i]]
		chk_err(b.semitrans_n64[i], &b.max_prob_err_ppm, &b.prob_cons_ok)
	}

	// Decoherence Goldilocks curve at 5.72 deg phase jitter across N = 2..256
	for ni in 0 ..< 8 {
		bmb := cache.zeno_clean[ni][80]
		sum_emp: u64 = 0
		for s in 0 ..< 32 {
			ej := f3_zeno_eval(sps[ni], 0, F3_PHASE_6DEG, u64(600600 + ni * 100 + s), ops)
			sum_emp += u64(ej.pb_ppm)
		}
		mean_emp := u32(sum_emp >> 5)
		joint_q, _ := pfa.pfa_div_u64(u64(mean_emp) * u64(bmb.pa_ppm), 1_000_000)
		b.jitter_goldilocks[ni] = F3_Jitter_Goldilocks_Row{
			n_cycles                = sps[ni].n,
			empty_b_jitter_mean_ppm = mean_emp,
			bomb_ifm_ppm            = bmb.pa_ppm,
			joint_score_ppm         = u32(joint_q),
		}
	}
	return
}

// ============================================================================
// Single-Seed Paired Evaluation Across Arms & Zeno Sweep
// ============================================================================

F3_Seed_Trial :: struct {
	f1_pm:          i64,
	prec_pm:        i64,
	rec_pm:         i64,
	abstain_pm:     i64,
	cold_fp_pm:     i64,
	rx_before:      i64,
	rx_after:       i64,
	func_ret_pm:    i64,
	func_drift_ppm: i64,
	scar_dk:        i64,
	seams_scarred:  i64,
	absorbed:       i64,
	energy_abs:     i64,
	energy_emit:    i64,
	retries:        i64,
	cycles:         i64,
	info_mbits:     i64,
	mbits_per_dk:   i64,
	mbits_per_abs:  i64,
	ops:            u64,
	max_prob_err:   u32,
	neg_clamps:     u32,
}

@(private)
f3_finalize_trial :: proc "contextless" (
	g: ^F3_Gel, k_orig: ^[F3_SEAMS]u32, cd: ^F3_Conduits, tbl: ^[F3_SEAMS][2]u8,
	tp, fp, fn_c, tn, abst: u64,
	absorbed, energy_abs, energy_emit, retries, cycles: u64,
	max_err, nc: u32, ops: ^u64, ops_before: u64,
) -> (tr: F3_Seed_Trial) {
	tr.f1_pm      = i64(pfa.pfa_permille(2 * tp, 2 * tp + fp + fn_c))
	tr.prec_pm    = i64(pfa.pfa_permille(tp, tp + fp))
	tr.rec_pm     = i64(pfa.pfa_permille(tp, tp + fn_c))
	tr.abstain_pm = i64(pfa.pfa_permille(abst, F3_SEAMS))
	tr.cold_fp_pm = i64(pfa.pfa_permille(fp, fp + tn))

	dk_tot: u64 = 0
	sc_cnt: u64 = 0
	for e in 0 ..< F3_SEAMS {
		d := u64(pfa.pfa_abs_i32(i32(g.k[e]) - i32(k_orig[e])))
		if d > 0 { dk_tot += d; sc_cnt += 1 }
	}
	nc_rx := nc
	rx_b := cd.rx_before
	rx_a := rx_b
	if dk_tot > 0 {
		rx_a = f3_measure_functional_rx(g, cd, tbl, &nc_rx, ops)
	} else {
		ops^ += 3 * 48 * F3_SEAMS * 4
	}
	drift_ppm := pfa.pfa_ppm(u64(pfa.pfa_abs_i32(i32(rx_a) - i32(rx_b))), u64(rx_b))
	drift_pm  := pfa.pfa_permille(u64(pfa.pfa_abs_i32(i32(rx_a) - i32(rx_b))), u64(rx_b))
	ret_pm    := i64(1000) - i64(drift_pm)
	if ret_pm < 0 { ret_pm = 0 }

	info_mb := f3_mutual_info_mbits(tp, fp, fn_c, tn, abst)
	dk_den  := dk_tot if dk_tot > 0 else 1
	ab_den  := absorbed if absorbed > 0 else 1
	mp_dk, _  := pfa.pfa_div_u64(info_mb, dk_den)
	mp_abs, _ := pfa.pfa_div_u64(info_mb, ab_den)

	tr.rx_before      = i64(rx_b)
	tr.rx_after       = i64(rx_a)
	tr.func_ret_pm    = ret_pm
	tr.func_drift_ppm = i64(drift_ppm)
	tr.scar_dk        = i64(dk_tot)
	tr.seams_scarred  = i64(sc_cnt)
	tr.absorbed       = i64(absorbed)
	tr.energy_abs     = i64(energy_abs)
	tr.energy_emit    = i64(energy_emit)
	tr.retries        = i64(retries)
	tr.cycles         = i64(cycles)
	tr.info_mbits     = i64(info_mb)
	tr.mbits_per_dk   = i64(mp_dk)
	tr.mbits_per_abs  = i64(mp_abs)
	tr.ops            = ops^ - ops_before
	tr.max_prob_err   = max_err
	tr.neg_clamps     = nc_rx
	return
}

@(private)
f3_eval_arm_seed :: proc "contextless" (
	base_g: ^F3_Gel, cd: ^F3_Conduits, tbl: ^[F3_SEAMS][2]u8, cache: ^F3_Zeno_Cache,
	coupling: F3_Coupling, thresh: F3_Threshold_Regime, arm: F3_Arm_Id,
	seed_idx: int, ops: ^u64,
) -> F3_Seed_Trial {
	g := base_g^
	k_orig := g.k
	theta_w := F3_THETA_WRITE_HI if thresh == .THETA_HI_64 else F3_THETA_WRITE_LO
	ops0 := ops^
	rng := u64(0xF3A0_0001) + u64(seed_idx) * 0x9E37_79B9 + u64(arm) * 104729 + (u64(coupling) << 36) + (u64(thresh) << 40)

	tp, fp, fn_c, tn, abst: u64
	absorbed, energy_abs, energy_emit, retries, cycles: u64
	max_err, nc: u32

	for e in 0 ..< F3_SEAMS {
		gt_hot := (k_orig[e] >= F3_HOT_K_THRESH)
		pred_hot := false
		did_abstain := false

		switch arm {
		case .E0_NO_PROBE:
			did_abstain = true

		case .E1_CLASSICAL_DIRECT:
			flux := f3_deposit_living_pulse(&g, e, F3_AMP_HIGH, tbl, theta_w, &nc, ops)
			pred_hot = (flux >= 14)
			absorbed += 1
			energy_abs += u64(F3_AMP_HIGH)
			energy_emit += u64(F3_AMP_HIGH)
			cycles += 1
			ops^ += 2

		case .E2_CLASSICAL_LOW_CLEAN, .E2_CLASSICAL_LOW_NOISY, .E2_CLASSICAL_LOW_HAIR_FAIL:
			// Sub-threshold selection depends on regime + sub-arm to expose honest boundaries:
			// - In THETA_HI_64: E2_CLEAN & E2_NOISY use amp=56 (<64); E2_HAIR_FAIL tests amp=10 (<12)
			// - In THETA_LO_12: E2_CLEAN & E2_NOISY use sub-threshold amp=10 (<12); E2_HAIR_FAIL tests amp=56 (>=12)
			amp := F3_AMP_STEALTH
			noisy := (arm != .E2_CLASSICAL_LOW_CLEAN)
			if thresh == .THETA_HI_64 {
				if arm == .E2_CLASSICAL_LOW_HAIR_FAIL { amp = F3_AMP_SUB_LO }
			} else {
				if arm != .E2_CLASSICAL_LOW_HAIR_FAIL { amp = F3_AMP_SUB_LO }
			}
			sum_flux: i32 = 0
			for rep_i in 0 ..< F3_E2_REPEATS {
				f := f3_deposit_living_pulse(&g, e, amp, tbl, theta_w, &nc, ops)
				nz := f3_noise_pm8(&rng) if noisy else i32(0)
				sum_flux += i32(f) + nz
				absorbed += 1
				energy_abs += u64(amp)
				energy_emit += u64(amp)
				cycles += 1
				if rep_i > 0 { retries += 1 }
				ops^ += 4
			}
			// Decision threshold scaled to R*mean_flux: for amp=56, hot=3*8=24 vs cold=0 -> thr=12;
			// for amp=10, hot<=1*8=8 vs cold=0 -> thr=4.
			thr := i32(12) if amp == F3_AMP_STEALTH else i32(4)
			pred_hot = (sum_flux >= thr)

		case .E3_CLASSICAL_ADAPTIVE:
			// Stage 1: confidence-gated low-energy screen (R1=6 repeats of amp=56 with +-8 noise)
			sum_f1: i32 = 0
			for rep_i in 0 ..< F3_E3_STG1_REPEATS {
				f := f3_deposit_living_pulse(&g, e, F3_AMP_STEALTH, tbl, theta_w, &nc, ops)
				sum_f1 += i32(f) + f3_noise_pm8(&rng)
				absorbed += 1
				energy_abs += u64(F3_AMP_STEALTH)
				energy_emit += u64(F3_AMP_STEALTH)
				cycles += 1
				if rep_i > 0 { retries += 1 }
				ops^ += 4
			}
			if sum_f1 <= -4 {
				pred_hot = false
			} else if sum_f1 >= 28 {
				pred_hot = true
			} else {
				// Stage 2: ambiguous seam -> escalate to R2=28 additional stealth repeats (combined total R=34)
				sum_tot := sum_f1
				for _ in 0 ..< F3_E3_STG2_REPEATS {
					f2 := f3_deposit_living_pulse(&g, e, F3_AMP_STEALTH, tbl, theta_w, &nc, ops)
					sum_tot += i32(f2) + f3_noise_pm8(&rng)
					absorbed += 1
					energy_abs += u64(F3_AMP_STEALTH)
					energy_emit += u64(F3_AMP_STEALTH)
					cycles += 1
					retries += 1
					ops^ += 4
				}
				pred_hot = (sum_tot >= 51)
			}

		case .E4_EV1993_SINGLE_PASS:
			// Genuine 1-pass 25% / 50% / 25% Elitzur-Vaidman with honest retries up to F3_EV_MAX_RETRIES
			for att in 0 ..< F3_EV_MAX_RETRIES {
				m_idx := f3_seam_m_idx(g.k[e], coupling)
				zo := cache.ev_clean[m_idx]
				err := pfa.pfa_abs_i32(i32(zo.tot_ppm) - 1_000_000)
				if err > max_err { max_err = err }
				cycles += 2
				energy_emit += u64(F3_AMP_HIGH)
				if att > 0 { retries += 1 }
				ops^ += 12

				u := f3_uniform_ppm(&rng)
				if u < zo.pa_ppm {
					pred_hot = true
					break
				} else if u < zo.pa_ppm + zo.boom_ppm {
					pred_hot = true
					absorbed += 1
					energy_abs += u64(F3_AMP_HIGH)
					_ = f3_deposit_living_pulse(&g, e, F3_AMP_HIGH, tbl, theta_w, &nc, ops)
					break
				}
				// Port B (inconclusive): retry until resolved or F3_EV_MAX_RETRIES reached -> declare cold
			}

		case .E5_ZENO_N:
			// Canonical N=64, jitter=0 deg point in main table
			m_idx := f3_seam_m_idx(g.k[e], coupling)
			zo := cache.zeno_clean[5][m_idx]
			err := pfa.pfa_abs_i32(i32(zo.tot_ppm) - 1_000_000)
			if err > max_err { max_err = err }
			cycles += u64(F3_SP_N64.n)
			energy_emit += u64(F3_AMP_HIGH)
			ops^ += u64(F3_SP_N64.n) * 8

			u := f3_uniform_ppm(&rng)
			if u < zo.pa_ppm {
				pred_hot = true
			} else if u < zo.pa_ppm + zo.boom_ppm {
				pred_hot = true
				absorbed += 1
				energy_abs += u64(F3_AMP_HIGH)
				_ = f3_deposit_living_pulse(&g, e, F3_AMP_HIGH, tbl, theta_w, &nc, ops)
			}
		}

		if did_abstain {
			abst += 1
		} else if gt_hot && pred_hot {
			tp += 1
		} else if !gt_hot && pred_hot {
			fp += 1
		} else if gt_hot && !pred_hot {
			fn_c += 1
		} else {
			tn += 1
		}
	}

	return f3_finalize_trial(
		&g, &k_orig, cd, tbl, tp, fp, fn_c, tn, abst,
		absorbed, energy_abs, energy_emit, retries, cycles, max_err, nc, ops, ops0,
	)
}

@(private)
f3_eval_zeno_sweep_seed :: proc "contextless" (
	base_g: ^F3_Gel, cd: ^F3_Conduits, tbl: ^[F3_SEAMS][2]u8, cache: ^F3_Zeno_Cache,
	coupling: F3_Coupling, thresh: F3_Threshold_Regime, n_idx: int, jit: F3_Jitter_Level,
	seed_idx: int, ops: ^u64,
) -> F3_Seed_Trial {
	sps := f3_splitters()
	psteps := f3_phase_steps()
	sp := sps[n_idx]
	ps := psteps[jit]
	theta_w := F3_THETA_WRITE_HI if thresh == .THETA_HI_64 else F3_THETA_WRITE_LO
	g := base_g^
	k_orig := g.k
	ops0 := ops^
	rng := u64(0xF3E5_0001) + u64(seed_idx) * 0x9E37_79B9 + u64(n_idx) * 2654435761 + (u64(jit) << 32) + (u64(coupling) << 36) + (u64(thresh) << 40)

	tp, fp, fn_c, tn: u64
	absorbed, energy_abs, energy_emit, cycles: u64
	max_err, nc: u32

	for e in 0 ..< F3_SEAMS {
		gt_hot := (k_orig[e] >= F3_HOT_K_THRESH)
		pred_hot := false
		zo: F3_Zeno_Out
		if jit == .JITTER_0_DEG {
			m_idx := f3_seam_m_idx(g.k[e], coupling)
			zo = cache.zeno_clean[n_idx][m_idx]
			ops^ += u64(sp.n) * 8
		} else {
			op_ppm := f3_seam_opacity(g.k[e], coupling)
			zo = f3_zeno_eval(sp, op_ppm, ps, pfa.pfa_splitmix64(&rng), ops)
		}
		err := pfa.pfa_abs_i32(i32(zo.tot_ppm) - 1_000_000)
		if err > max_err { max_err = err }
		cycles += u64(sp.n)
		energy_emit += u64(F3_AMP_HIGH)

		u := f3_uniform_ppm(&rng)
		if u < zo.pa_ppm {
			pred_hot = true
		} else if u < zo.pa_ppm + zo.boom_ppm {
			pred_hot = true
			absorbed += 1
			energy_abs += u64(F3_AMP_HIGH)
			_ = f3_deposit_living_pulse(&g, e, F3_AMP_HIGH, tbl, theta_w, &nc, ops)
		}

		if gt_hot && pred_hot { tp += 1 }
		else if !gt_hot && pred_hot { fp += 1 }
		else if gt_hot && !pred_hot { fn_c += 1 }
		else { tn += 1 }
	}

	return f3_finalize_trial(
		&g, &k_orig, cd, tbl, tp, fp, fn_c, tn, 0,
		absorbed, energy_abs, energy_emit, 0, cycles, max_err, nc, ops, ops0,
	)
}

// ============================================================================
// Pareto Dominance & Aggregation Across 32 Dev + 128 Sealed Confirm Seeds
// ============================================================================

@(private)
f3_is_pareto_dominant :: #force_inline proc "contextless" (
	f1_pm, dk, func_drift_ppm, ref_dk, ref_drift_ppm: i64,
) -> bool {
	if f1_pm < 900 { return false }
	if func_drift_ppm > 20_000 { return false }
	// >= 2x less structural OR functional damage (requiring strictly non-worse on the other)
	dk_2x := (dk * 2 <= ref_dk) && (func_drift_ppm <= ref_drift_ppm)
	fn_2x := (func_drift_ppm * 2 <= ref_drift_ppm) && (dk <= ref_dk)
	return dk_2x || fn_2x
}

@(private)
f3_summarize_arm :: proc "contextless" (
	base_gels: ^[F3_TOT_SEEDS]F3_Gel, cds: ^[F3_TOT_SEEDS]F3_Conduits,
	tbl: ^[F3_SEAMS][2]u8, cache: ^F3_Zeno_Cache,
	coupling: F3_Coupling, thresh: F3_Threshold_Regime, arm: F3_Arm_Id,
	e1_dk: ^[F3_CONF_SEEDS]i64, e1_dr: ^[F3_CONF_SEEDS]i64,
	e3_dk: ^[F3_CONF_SEEDS]i64, e3_dr: ^[F3_CONF_SEEDS]i64,
	ops: ^u64,
) -> (s: F3_Arm_Summary) {
	s.arm = arm
	s.coupling = coupling
	s.threshold = thresh
	s.n_dev = F3_DEV_SEEDS
	s.n_sealed = F3_CONF_SEEDS

	dev_f1:   [F3_DEV_SEEDS]i64
	f1_arr:   [F3_CONF_SEEDS]i64
	pr_arr:   [F3_CONF_SEEDS]i64
	rc_arr:   [F3_CONF_SEEDS]i64
	ab_arr:   [F3_CONF_SEEDS]i64
	fp_arr:   [F3_CONF_SEEDS]i64
	rxb_arr:  [F3_CONF_SEEDS]i64
	rxa_arr:  [F3_CONF_SEEDS]i64
	ret_arr:  [F3_CONF_SEEDS]i64
	dr_arr:   [F3_CONF_SEEDS]i64
	dk_arr:   [F3_CONF_SEEDS]i64
	sc_arr:   [F3_CONF_SEEDS]i64
	abs_arr:  [F3_CONF_SEEDS]i64
	ea_arr:   [F3_CONF_SEEDS]i64
	ee_arr:   [F3_CONF_SEEDS]i64
	rt_arr:   [F3_CONF_SEEDS]i64
	cy_arr:   [F3_CONF_SEEDS]i64
	mb_arr:   [F3_CONF_SEEDS]i64
	mdk_arr:  [F3_CONF_SEEDS]i64
	mab_arr:  [F3_CONF_SEEDS]i64

	ops_sum: u64 = 0
	acc90_cnt: u64 = 0
	par_cnt: u64 = 0

	for sd in 0 ..< F3_TOT_SEEDS {
		tr := f3_eval_arm_seed(&base_gels[sd], &cds[sd], tbl, cache, coupling, thresh, arm, sd, ops)
		if tr.max_prob_err > s.max_prob_err_ppm { s.max_prob_err_ppm = tr.max_prob_err }
		s.neg_clamps += tr.neg_clamps
		if sd < F3_DEV_SEEDS {
			dev_f1[sd] = tr.f1_pm
		} else {
			ci := sd - F3_DEV_SEEDS
			f1_arr[ci]  = tr.f1_pm
			pr_arr[ci]  = tr.prec_pm
			rc_arr[ci]  = tr.rec_pm
			ab_arr[ci]  = tr.abstain_pm
			fp_arr[ci]  = tr.cold_fp_pm
			rxb_arr[ci] = tr.rx_before
			rxa_arr[ci] = tr.rx_after
			ret_arr[ci] = tr.func_ret_pm
			dr_arr[ci]  = tr.func_drift_ppm
			dk_arr[ci]  = tr.scar_dk
			sc_arr[ci]  = tr.seams_scarred
			abs_arr[ci] = tr.absorbed
			ea_arr[ci]  = tr.energy_abs
			ee_arr[ci]  = tr.energy_emit
			rt_arr[ci]  = tr.retries
			cy_arr[ci]  = tr.cycles
			mb_arr[ci]  = tr.info_mbits
			mdk_arr[ci] = tr.mbits_per_dk
			mab_arr[ci] = tr.mbits_per_abs
			ops_sum += tr.ops
			if tr.f1_pm >= 900 { acc90_cnt += 1 }
			if arm == .E1_CLASSICAL_DIRECT {
				e1_dk[ci] = tr.scar_dk; e1_dr[ci] = tr.func_drift_ppm
			} else if arm == .E3_CLASSICAL_ADAPTIVE {
				e3_dk[ci] = tr.scar_dk; e3_dr[ci] = tr.func_drift_ppm
			} else if arm == .E4_EV1993_SINGLE_PASS || arm == .E5_ZENO_N {
				ok1 := f3_is_pareto_dominant(tr.f1_pm, tr.scar_dk, tr.func_drift_ppm, e1_dk[ci], e1_dr[ci])
				ok3 := f3_is_pareto_dominant(tr.f1_pm, tr.scar_dk, tr.func_drift_ppm, e3_dk[ci], e3_dr[ci])
				if ok1 && ok3 { par_cnt += 1 }
			}
		}
	}

	sf1  := pfa.pfa_summarize_i64(f1_arr[:])
	spr  := pfa.pfa_summarize_i64(pr_arr[:])
	src  := pfa.pfa_summarize_i64(rc_arr[:])
	sab  := pfa.pfa_summarize_i64(ab_arr[:])
	sfp  := pfa.pfa_summarize_i64(fp_arr[:])
	srxb := pfa.pfa_summarize_i64(rxb_arr[:])
	srxa := pfa.pfa_summarize_i64(rxa_arr[:])
	sret := pfa.pfa_summarize_i64(ret_arr[:])
	sdr  := pfa.pfa_summarize_i64(dr_arr[:])
	sdk  := pfa.pfa_summarize_i64(dk_arr[:])
	ssc  := pfa.pfa_summarize_i64(sc_arr[:])
	sabs := pfa.pfa_summarize_i64(abs_arr[:])
	sea  := pfa.pfa_summarize_i64(ea_arr[:])
	see  := pfa.pfa_summarize_i64(ee_arr[:])
	srt  := pfa.pfa_summarize_i64(rt_arr[:])
	scy  := pfa.pfa_summarize_i64(cy_arr[:])
	smb  := pfa.pfa_summarize_i64(mb_arr[:])
	smdk := pfa.pfa_summarize_i64(mdk_arr[:])
	smab := pfa.pfa_summarize_i64(mab_arr[:])

	s.dev_f1_med_pm       = pfa.pfa_summarize_i64(dev_f1[:]).med
	s.f1_med_pm           = sf1.med;  s.f1_mean_pm = sf1.mean; s.f1_q25_pm = sf1.q25; s.f1_q75_pm = sf1.q75
	s.prec_med_pm         = spr.med;  s.prec_mean_pm = spr.mean
	s.rec_med_pm          = src.med;  s.rec_mean_pm = src.mean
	s.abstain_med_pm      = sab.med;  s.abstain_mean_pm = sab.mean
	s.cold_fp_med_pm      = sfp.med
	s.rx_before_med       = srxb.med; s.rx_after_med = srxa.med
	s.func_ret_med_pm     = sret.med; s.func_ret_mean_pm = sret.mean
	s.func_drift_med_ppm  = sdr.med;  s.func_drift_mean_ppm = sdr.mean
	s.scar_dk_med         = sdk.med;  s.scar_dk_mean = sdk.mean
	s.seams_scarred_med   = ssc.med;  s.seams_scarred_mean = ssc.mean
	s.absorbed_med        = sabs.med; s.absorbed_mean = sabs.mean
	s.energy_abs_med      = sea.med;  s.energy_abs_mean = sea.mean
	s.energy_emit_med     = see.med;  s.energy_emit_mean = see.mean
	s.retries_med         = srt.med;  s.retries_mean = srt.mean
	s.cycles_med          = scy.med;  s.cycles_mean = scy.mean
	s.info_mbits_med      = smb.med;  s.info_mbits_mean = smb.mean
	s.mbits_per_dk_med    = smdk.med; s.mbits_per_dk_mean = smdk.mean
	s.mbits_per_abs_med   = smab.med; s.mbits_per_abs_mean = smab.mean

	s.ops_mean, _    = pfa.pfa_div_u64(ops_sum, F3_CONF_SEEDS)
	extra_bytes: u64 = size_of(F3_Zeno_Cache) if (arm == .E4_EV1993_SINGLE_PASS || arm == .E5_ZENO_N) else 0
	s.state_bytes    = size_of(F3_Gel) + size_of(F3_Conduits) + extra_bytes
	s.acc90_pass_pm  = pfa.pfa_permille(acc90_cnt, F3_CONF_SEEDS)
	s.pareto_pass_pm = pfa.pfa_permille(par_cnt, F3_CONF_SEEDS)
	return
}

@(private)
f3_summarize_zeno_cell :: proc "contextless" (
	base_gels: ^[F3_TOT_SEEDS]F3_Gel, cds: ^[F3_TOT_SEEDS]F3_Conduits,
	tbl: ^[F3_SEAMS][2]u8, cache: ^F3_Zeno_Cache,
	coupling: F3_Coupling, thresh: F3_Threshold_Regime, n_idx: int, jit: F3_Jitter_Level,
	e1_arm: ^F3_Arm_Summary, e3_arm: ^F3_Arm_Summary, ops: ^u64,
) -> (z: F3_Zeno_Sweep_Row) {
	sps := f3_splitters()
	z.n_cycles  = sps[n_idx].n
	z.jitter    = jit
	z.coupling  = coupling
	z.threshold = thresh

	SWEEP_N :: F3_DEV_SEEDS
	f1_arr:  [SWEEP_N]i64
	pr_arr:  [SWEEP_N]i64
	rc_arr:  [SWEEP_N]i64
	fp_arr:  [SWEEP_N]i64
	ret_arr: [SWEEP_N]i64
	dr_arr:  [SWEEP_N]i64
	dk_arr:  [SWEEP_N]i64
	sc_arr:  [SWEEP_N]i64
	ab_arr:  [SWEEP_N]i64
	ea_arr:  [SWEEP_N]i64
	cy_arr:  [SWEEP_N]i64
	mb_arr:  [SWEEP_N]i64
	mdk_arr: [SWEEP_N]i64
	ops_sum: u64 = 0

	for ci in 0 ..< SWEEP_N {
		sd := F3_DEV_SEEDS + ci
		tr := f3_eval_zeno_sweep_seed(&base_gels[sd], &cds[sd], tbl, cache, coupling, thresh, n_idx, jit, sd, ops)
		if tr.max_prob_err > z.max_prob_err_ppm { z.max_prob_err_ppm = tr.max_prob_err }
		z.neg_clamps += tr.neg_clamps
		f1_arr[ci]  = tr.f1_pm
		pr_arr[ci]  = tr.prec_pm
		rc_arr[ci]  = tr.rec_pm
		fp_arr[ci]  = tr.cold_fp_pm
		ret_arr[ci] = tr.func_ret_pm
		dr_arr[ci]  = tr.func_drift_ppm
		dk_arr[ci]  = tr.scar_dk
		sc_arr[ci]  = tr.seams_scarred
		ab_arr[ci]  = tr.absorbed
		ea_arr[ci]  = tr.energy_abs
		cy_arr[ci]  = tr.cycles
		mb_arr[ci]  = tr.info_mbits
		mdk_arr[ci] = tr.mbits_per_dk
		ops_sum += tr.ops
	}

	sf1 := pfa.pfa_summarize_i64(f1_arr[:])
	sdk := pfa.pfa_summarize_i64(dk_arr[:])
	z.f1_med_pm          = sf1.med; z.f1_mean_pm = sf1.mean
	z.prec_med_pm        = pfa.pfa_summarize_i64(pr_arr[:]).med
	z.rec_med_pm         = pfa.pfa_summarize_i64(rc_arr[:]).med
	z.cold_fp_med_pm     = pfa.pfa_summarize_i64(fp_arr[:]).med
	z.func_ret_med_pm    = pfa.pfa_summarize_i64(ret_arr[:]).med
	z.func_drift_med_ppm = pfa.pfa_summarize_i64(dr_arr[:]).med
	z.scar_dk_med        = sdk.med; z.scar_dk_mean = sdk.mean
	z.seams_scarred_med  = pfa.pfa_summarize_i64(sc_arr[:]).med
	z.absorbed_med       = pfa.pfa_summarize_i64(ab_arr[:]).med
	z.energy_abs_med     = pfa.pfa_summarize_i64(ea_arr[:]).med
	z.cycles_med         = pfa.pfa_summarize_i64(cy_arr[:]).med
	z.info_mbits_med     = pfa.pfa_summarize_i64(mb_arr[:]).med
	z.mbits_per_dk_med   = pfa.pfa_summarize_i64(mdk_arr[:]).med
	z.ops_mean, _        = pfa.pfa_div_u64(ops_sum, SWEEP_N)

	z.pareto_vs_e1 = f3_is_pareto_dominant(z.f1_med_pm, z.scar_dk_med, z.func_drift_med_ppm, e1_arm.scar_dk_med, e1_arm.func_drift_med_ppm)
	z.pareto_vs_e3 = f3_is_pareto_dominant(z.f1_med_pm, z.scar_dk_med, z.func_drift_med_ppm, e3_arm.scar_dk_med, e3_arm.func_drift_med_ppm)
	return
}

// ============================================================================
// Public Entry Point: `run_f3_ghost_tomography(rep: ^F3_Report)`
// ============================================================================

run_f3_ghost_tomography :: proc "contextless" (rep: ^F3_Report) {
	rep^ = {}
	rep.quantum_advantage_claimed = false

	tbl := f3_build_seam_table()
	cache: F3_Zeno_Cache
	f3_build_zeno_cache(&cache, &rep.ops)

	// 1. Preserved `elitzur-a001` baseline comparison
	rep.baseline = f3_eval_elitzur_a001_baseline(&cache, &rep.ops)

	// 2. Generate paired population: 32 dev + 128 sealed confirm living 8x8 gels
	base_gels: [F3_TOT_SEEDS]F3_Gel
	cds:       [F3_TOT_SEEDS]F3_Conduits
	nc_prep:   u32 = 0
	hot_arr:   [F3_CONF_SEEDS]i64
	rxb_arr:   [F3_CONF_SEEDS]i64

	for sd in 0 ..< F3_TOT_SEEDS {
		seed := u64(0xF300_2026_0001) + u64(sd) * 0xBF58_476D_1CE4_E5B9
		f3_carve_seed_gel(&base_gels[sd], &cds[sd], seed, &tbl, &nc_prep, &rep.ops)
		if sd >= F3_DEV_SEEDS {
			ci := sd - F3_DEV_SEEDS
			hot_arr[ci] = i64(cds[sd].hot_seams)
			rxb_arr[ci] = i64(cds[sd].rx_before)
		}
	}
	sh := pfa.pfa_summarize_i64(hot_arr[:])
	rep.hot_seams_med  = sh.med
	rep.hot_seams_mean = sh.mean
	rep.rx_before_med  = pfa.pfa_summarize_i64(rxb_arr[:]).med

	// 3. Evaluate all 6 observation arms (8 slots) across 2 couplings x 2 write thresholds
	rep.cfl_ok       = (nc_prep == 0)
	rep.prob_cons_ok = rep.baseline.prob_cons_ok
	rep.silent_rest_ok = true
	for sd in 0 ..< F3_TOT_SEEDS {
		if f3_gel_wave_sum(&base_gels[sd]) != 0 { rep.silent_rest_ok = false }
	}

	e1_dk, e1_dr, e3_dk, e3_dr: [F3_CONF_SEEDS]i64
	for ci in 0 ..< 2 {
		coupling := F3_Coupling(ci)
		for ti in 0 ..< 2 {
			thresh := F3_Threshold_Regime(ti)
			// Evaluate E1 & E3 first so E4 & E5 per-seed Pareto gates have exact paired references
			rep.arms[ci][ti][1] = f3_summarize_arm(&base_gels, &cds, &tbl, &cache, coupling, thresh, .E1_CLASSICAL_DIRECT, &e1_dk, &e1_dr, &e3_dk, &e3_dr, &rep.ops)
			rep.arms[ci][ti][5] = f3_summarize_arm(&base_gels, &cds, &tbl, &cache, coupling, thresh, .E3_CLASSICAL_ADAPTIVE, &e1_dk, &e1_dr, &e3_dk, &e3_dr, &rep.ops)

			for ai in ([6]int{0, 2, 3, 4, 6, 7}) {
				rep.arms[ci][ti][ai] = f3_summarize_arm(&base_gels, &cds, &tbl, &cache, coupling, thresh, F3_Arm_Id(ai), &e1_dk, &e1_dr, &e3_dk, &e3_dr, &rep.ops)
			}
			for ai in 0 ..< 8 {
				a := &rep.arms[ci][ti][ai]
				if a.neg_clamps != 0 { rep.cfl_ok = false; rep.neg_clamps += a.neg_clamps }
				if a.max_prob_err_ppm > 2 { rep.prob_cons_ok = false }
			}

			// 4. Variable-N x Jitter Zeno Sweep & Cost-Crossover / Goldilocks N*
			e1_ref := &rep.arms[ci][ti][1]
			e3_ref := &rep.arms[ci][ti][5]
			for ji in 0 ..< 4 {
				jit := F3_Jitter_Level(ji)
				cr := F3_Crossover_Row{coupling = coupling, threshold = thresh, jitter = jit}
				best_score: i64 = -1
				best_dk:    i64 = 0x7FFF_FFFF_FFFF

				for ni in 0 ..< 8 {
					zw := f3_summarize_zeno_cell(&base_gels, &cds, &tbl, &cache, coupling, thresh, ni, jit, e1_ref, e3_ref, &rep.ops)
					rep.zeno_sweep[ci][ti][ni][ji] = zw
					if zw.neg_clamps != 0 { rep.cfl_ok = false; rep.neg_clamps += zw.neg_clamps }
					if zw.max_prob_err_ppm > 2 { rep.prob_cons_ok = false }

					if cr.crossover_n_vs_e1 == 0 && zw.pareto_vs_e1 {
						cr.crossover_n_vs_e1 = zw.n_cycles
					}
					if cr.crossover_n_vs_e3 == 0 && zw.pareto_vs_e3 {
						cr.crossover_n_vs_e3 = zw.n_cycles
					}
					// Joint Goldilocks score: (f1_med_pm * func_ret_med_pm) >> 10, tie-break lowest scar_dk
					jscore := (zw.f1_med_pm * zw.func_ret_med_pm) >> 10
					if jscore > best_score || (jscore == best_score && zw.scar_dk_med < best_dk) {
						best_score = jscore
						best_dk    = zw.scar_dk_med
						cr.goldilocks_n_star      = zw.n_cycles
						cr.goldilocks_f1_med_pm   = zw.f1_med_pm
						cr.goldilocks_scar_dk_med = zw.scar_dk_med
						cr.goldilocks_drift_ppm   = zw.func_drift_med_ppm
					}
				}
				rep.crossovers[ci][ti][ji] = cr
			}
		}
	}

	// 5. Honest Pareto Dominance Gates (across 128 sealed seeds)
	eval_regime_gate :: proc "contextless" (rep: ^F3_Report, ci, ti: int) -> pfa.Disposition {
		cr := rep.crossovers[ci][ti][0]
		if cr.crossover_n_vs_e1 > 0 && cr.crossover_n_vs_e3 > 0 {
			return .PASS
		}
		if cr.crossover_n_vs_e1 > 0 || cr.goldilocks_f1_med_pm >= 900 {
			return .PARTIAL
		}
		return .FAIL
	}

	rep.pareto_resonant_hi_gate  = eval_regime_gate(rep, 0, 0)
	rep.pareto_resonant_lo_gate  = eval_regime_gate(rep, 0, 1)
	rep.pareto_semitrans_hi_gate = eval_regime_gate(rep, 1, 0)
	rep.pareto_semitrans_lo_gate = eval_regime_gate(rep, 1, 1)

	// Decoherence gate: check whether 11-deg jitter degrades F1 at N=256 vs N=256 at 0-deg
	z_clean := rep.zeno_sweep[0][0][7][0].f1_med_pm
	z_jit11 := rep.zeno_sweep[0][0][7][3].f1_med_pm
	if z_jit11 < z_clean && rep.crossovers[0][0][2].goldilocks_n_star > 0 && rep.crossovers[0][0][2].goldilocks_n_star < 256 {
		rep.jitter_ceiling_gate = .PASS
	} else {
		rep.jitter_ceiling_gate = .PARTIAL
	}

	if rep.cfl_ok && rep.prob_cons_ok && rep.silent_rest_ok &&
		rep.pareto_resonant_hi_gate == .PASS && rep.pareto_resonant_lo_gate == .PASS {
		if rep.pareto_semitrans_hi_gate == .PASS && rep.pareto_semitrans_lo_gate == .PASS {
			rep.overall_disposition = .PASS
		} else {
			// Semi-transparent absorption surge honestly prevents universal Pareto dominance
			rep.overall_disposition = .PARTIAL
		}
	} else {
		rep.overall_disposition = .FAIL
	}

	// 6. Digest & 64-byte Receipt
	dig := u64(0xF300_0001_0000_0003)
	for ci in 0 ..< 2 {
		for ti in 0 ..< 2 {
			for ai in 0 ..< 8 {
				a := &rep.arms[ci][ti][ai]
				pfa.pfa_fnv_mix(&dig, u64(a.f1_med_pm) | (u64(a.scar_dk_med) << 16) | (u64(a.func_drift_med_ppm) << 32))
			}
			for ji in 0 ..< 4 {
				cr := &rep.crossovers[ci][ti][ji]
				pfa.pfa_fnv_mix(&dig, u64(cr.crossover_n_vs_e1) | (u64(cr.crossover_n_vs_e3) << 16) | (u64(cr.goldilocks_n_star) << 32))
			}
		}
	}

	rep.receipt = pfa.Pfa_Receipt_64{
		magic     = pfa.PFA_MAGIC,
		lane_id   = 3,
		flags     = u16(rep.overall_disposition) | (u16(rep.pareto_resonant_hi_gate) << 4) | (u16(rep.pareto_semitrans_hi_gate) << 8),
		seed_root = 0xF300_2026_0001,
		ops       = rep.ops,
		mem_bytes = size_of(F3_Report),
		metric_a  = rep.arms[0][0][7].f1_med_pm,
		metric_b  = rep.arms[0][0][7].scar_dk_med,
		digest    = dig,
		extra     = u64(rep.crossovers[0][0][0].crossover_n_vs_e3) | (u64(rep.crossovers[0][0][2].goldilocks_n_star) << 16),
	}
}
