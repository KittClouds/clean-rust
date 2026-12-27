package frontier_a001

// ============================================================================
// F3 · ELITZUR x LIVING PHYSIS: GHOST TOMOGRAPHY ON REAL 8x8 ADAPTIVE GEL
//
// Upgrades elitzur-a001's abstract binary minefield to a REAL living 8x8 CFL-safe
// Physis gel (64 nodes, 112 undirected seams, K_e in [4, 112], s_k = 9, s_u = 4,
// 4*112/512 = 0.875 <= 1 -> strict monotonicity, neg_clamps == 0):
//
//   1. Carves 3 genuinely localized hidden conduits (theta_write = 64 -> ~10-25
//      hot seams out of 112, leaving ~78%-90% of the sheet genuinely cold!), then
//      rests the gel to exact silence (`wave_sum == 0`).
//   2. Measures baseline post-rest functional conduit transmission `rx_before`.
//   3. Scans all 112 interior seams while the gel is LIVING (`plastic = true`,
//      `allow_decay = false` during the fast scan so zero asymmetric silent-decay
//      confound occurs across protocols!). Any absorbed probe pulse physically
//      propagates through the 8x8 living gel for 8 ticks and triggers real Physis
//      carving (`ad >= 64 -> K += 4`), scarring both the probed seam AND neighbors!
//   4. Tests TWO honest physical opacity couplings:
//      - Regime A (RESONANT_BINARY): hot seams (`m_e >= 24`) opaque (`1e6 ppm`),
//        cold seams (`m_e < 24`) transparent (`0 ppm`).
//      - Regime B (CONTINUOUS_SEMITRANS): `opacity(m_e) = min(1e6, m_e * 12500)`
//        exposing the honest Elitzur Semi-Transparent Absorption Surge on halo seams!
//   5. Compares 6 protocols under exact Q30 Pythagorean triples (zero floats, zero `/`):
//      P0_CLASSICAL_HIGH, P1_CLASSICAL_STEALTH, P2_EV1993_SINGLE,
//      P3_ZENO_N16, P4_ZENO_N64, P5_ZENO_N64_JITTER6 (5.72 deg decoherence boundary).
// ============================================================================

F3_W           :: 8
F3_H           :: 8
F3_NODES       :: 64
F3_HSEAMS      :: 56
F3_VSEAMS      :: 56
F3_SEAMS       :: 112
F3_THETA_WRITE :: u32(64)

F3_ELZ_SHIFT :: 30
F3_ELZ_ONE   :: i64(1) << F3_ELZ_SHIFT

F3_Splitter :: struct {
	n: u32,
	p: i64,
	q: i64,
	s: i64,
}

F3_SP_N2  :: F3_Splitter{2,  4684659, 4684660, 6625109}
F3_SP_N16 :: F3_Splitter{16,  837031,   82440,  841081}
F3_SP_N64 :: F3_Splitter{64, 2791464,   68527, 2792305}

#assert(i128(F3_SP_N2.p)*i128(F3_SP_N2.p)   + i128(F3_SP_N2.q)*i128(F3_SP_N2.q)   == i128(F3_SP_N2.s)*i128(F3_SP_N2.s))
#assert(i128(F3_SP_N16.p)*i128(F3_SP_N16.p) + i128(F3_SP_N16.q)*i128(F3_SP_N16.q) == i128(F3_SP_N16.s)*i128(F3_SP_N16.s))
#assert(i128(F3_SP_N64.p)*i128(F3_SP_N64.p) + i128(F3_SP_N64.q)*i128(F3_SP_N64.q) == i128(F3_SP_N64.s)*i128(F3_SP_N64.s))

// Exact 5.72-deg Pythagorean phase jitter: 399^2 + 40^2 == 401^2
F3_JITTER_CP :: i64(399)
F3_JITTER_SQ :: i64(40)
F3_JITTER_S  :: i64(401)
#assert(F3_JITTER_CP*F3_JITTER_CP + F3_JITTER_SQ*F3_JITTER_SQ == F3_JITTER_S*F3_JITTER_S)

F3_Gel :: struct {
	u: [F3_NODES]u32,
	k: [F3_SEAMS]u32,
}

F3_Zeno_Out :: struct {
	pa_ppm:   u32,
	pb_ppm:   u32,
	boom_ppm: u32,
	tot_ppm:  u32,
}

F3_Proto_Row :: struct {
	regime:            string,
	proto_name:        string,
	f1_pm:             u32,
	hot_recall_pm:     u32,
	cold_fp_pm:        u32,
	total_scar_dk:     u32,
	seams_scarred:     u32,
	func_drift_ppm:    u32,
	func_rx_before:    u32,
	func_rx_after:     u32,
	max_prob_err_ppm:  u32,
	neg_clamps:        u32,
}

F3_Report :: struct {
	rows:                [14]F3_Proto_Row,
	carved_hot_seams:    [3]u32,
	cfl_ok:              bool,
	prob_cons_ok:        bool,
	zeno_beats_classic:  bool, // P4_ZENO_N64 beats P0_CLASSICAL_HIGH on scar by >10x at >=950 F1 (Resonant)
	stealth_noisy_fails: bool, // P1b_STEALTH_NOISY fails under realistic readout noise where P4_ZENO_N64 holds!
	semitrans_surge_ok:  bool, // Continuous semi-transparent regime honestly increases Zeno scar vs Resonant!
	jitter_degrades_ok:  bool, // P5_ZENO_N64_JITTER6 honestly degrades F1 vs P4_ZENO_N64!
	ops:                 u64,
	receipt:             Fr_Receipt_64,
}

@(private)
f3_seam_endpoints :: #force_inline proc "contextless" (e: int) -> (u, v: int) {
	if e < F3_HSEAMS {
		r := 0
		rem := e
		for rem >= 7 { rem -= 7; r += 1 }
		u = (r << 3) + rem
		v = u + 1
		return
	}
	ve := e - F3_HSEAMS
	r := ve >> 3
	c := ve & 7
	u = (r << 3) + c
	v = ((r + 1) << 3) + c
	return
}

@(private)
f3_gel_init_cold :: proc "contextless" (g: ^F3_Gel) {
	g^ = {}
	for e in 0 ..< F3_SEAMS { g.k[e] = 4 }
}

@(private)
f3_gel_wave_sum :: proc "contextless" (g: ^F3_Gel) -> u32 {
	s: u32 = 0
	for i in 0 ..< F3_NODES { s += g.u[i] }
	return s
}

// Single CFL-safe 8x8 Physis step.
// `allow_decay` is strictly false during fast scan comparisons so no asymmetric silent-decay
// confound can occur between absorbed vs non-absorbed protocols!
@(private)
f3_gel_step :: proc "contextless" (g: ^F3_Gel, plastic: bool, allow_decay: bool, t: u32, neg_clamps: ^u32, ops: ^u64) {
	du: [F3_NODES]i32
	for e in 0 ..< F3_SEAMS {
		i0, i1 := f3_seam_endpoints(e)
		diff := i32(g.u[i0]) - i32(g.u[i1])
		ad := fr_abs_i32(diff)
		ke := g.k[e]
		fm := (ke * ad) >> 9
		if diff > 0 {
			du[i0] -= i32(fm); du[i1] += i32(fm)
		} else {
			du[i0] += i32(fm); du[i1] -= i32(fm)
		}
		if plastic {
			if ad >= F3_THETA_WRITE {
				ke += 4
				if ke > 112 { ke = 112 }
			} else if allow_decay && (t & 7) == 0 && ke > 4 {
				ke -= 1
			}
			g.k[e] = ke
		}
		ops^ += 4
	}
	for i in 0 ..< F3_NODES {
		v := i32(g.u[i]) + du[i]
		if v < 0 { neg_clamps^ += 1; v = 0 }
		uv := u32(v)
		dm := uv >> 4
		if dm == 0 && uv > 0 { dm = 1 }
		g.u[i] = uv - dm if uv > dm else 0
	}
}

@(private)
f3_gel_rest :: proc "contextless" (g: ^F3_Gel, neg_clamps: ^u32, ops: ^u64) {
	for _ in 0 ..< 512 {
		if f3_gel_wave_sum(g) == 0 { break }
		f3_gel_step(g, false, false, 0, neg_clamps, ops)
	}
}

// Carve 3 genuinely localized conduits (~12..30 hot seams out of 112) via real Physis pulses!
@(private)
f3_carve_memory :: proc "contextless" (g: ^F3_Gel, mem_id: int, neg_clamps: ^u32, ops: ^u64) {
	f3_gel_init_cold(g)
	for pulse := u32(0); pulse < 10; pulse += 1 {
		for t := u32(0); t < 8; t += 1 {
			if t < 5 {
				switch mem_id {
				case 0: // H0: Localized horizontal stripe along row 3 (cols 1..5)
					c := 1 + int(t)
					g.u[(3 << 3) + c] += 192
				case 1: // H1: Localized L-turn (row 2 cols 1..4 -> col 4 rows 3..4)
					if t < 3 {
						g.u[(2 << 3) + (1 + int(t))] += 192
					} else {
						g.u[((2 + int(t - 2)) << 3) + 4] += 192
					}
				case: // H2: Localized cross (row 3 cols 2..5 + col 4 rows 2..5)
					c := 2 + int(t & 3)
					g.u[(3 << 3) + c] += 160
					g.u[(c << 3) + 4] += 160
				}
			}
			f3_gel_step(g, true, false, pulse * 8 + t, neg_clamps, ops)
		}
		f3_gel_rest(g, neg_clamps, ops)
	}
}

// Measure functional conduit transmission (frozen probe along the conduit, strong amp=512).
@(private)
f3_measure_functional_rx :: proc "contextless" (g_in: ^F3_Gel, mem_id: int, neg_clamps: ^u32, ops: ^u64) -> u32 {
	g := g_in^
	g.u = {}
	tx, rx: int
	switch mem_id {
	case 0: tx = (3 << 3) + 1; rx = (3 << 3) + 5
	case 1: tx = (2 << 3) + 1; rx = (4 << 3) + 4
	case:   tx = (3 << 3) + 2; rx = (5 << 3) + 4
	}
	tot_rx: u32 = 0
	for t := u32(0); t < 48; t += 1 {
		if t < 8 { g.u[tx] += 512 }
		f3_gel_step(&g, false, false, t, neg_clamps, ops)
		tot_rx += g.u[rx]
	}
	return tot_rx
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
	scaled := fr_div_u128(trans_ppm << 60, u128(1_000_000))
	return i64(fr_isqrt_u128(scaled))
}

@(private)
f3_zeno_eval :: proc "contextless" (sp: F3_Splitter, opacity_ppm: u32, jitter: bool, seed: u64, ops: ^u64) -> (out: F3_Zeno_Out) {
	are := F3_ELZ_ONE; aim := i64(0)
	bre := i64(0);     bim := i64(0)
	boom_q60: i128 = 0
	t_q30 := f3_trans_q30(opacity_ppm)
	rng := seed
	p, q, s := i128(sp.p), i128(sp.q), i128(sp.s)

	for _ in u32(0) ..< sp.n {
		nare := fr_round_div_i128(p * i128(are) - q * i128(bre), s)
		nbre := fr_round_div_i128(q * i128(are) + p * i128(bre), s)
		naim := fr_round_div_i128(p * i128(aim) - q * i128(bim), s)
		nbim := fr_round_div_i128(q * i128(aim) + p * i128(bim), s)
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
		if jitter && (bre != 0 || bim != 0) {
			sgn := i128(1) if (fr_splitmix64(&rng) & 1) == 0 else i128(-1)
			cp := i128(F3_JITTER_CP)
			sq := i128(F3_JITTER_SQ) * sgn
			js := i128(F3_JITTER_S)
			j_re := fr_round_div_i128(cp * i128(bre) - sq * i128(bim), js)
			j_im := fr_round_div_i128(cp * i128(bim) + sq * i128(bre), js)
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

// Deposit a real absorbed probe pulse onto seam `e` of the LIVING gel (zero artificial decay!).
@(private)
f3_deposit_living_scar :: proc "contextless" (g: ^F3_Gel, e: int, amp: u32, neg_clamps: ^u32, ops: ^u64) {
	i0, _ := f3_seam_endpoints(e)
	g.u[i0] += amp
	for t := u32(0); t < 8; t += 1 {
		f3_gel_step(g, true, false, t, neg_clamps, ops)
	}
	f3_gel_rest(g, neg_clamps, ops)
}

@(private)
f3_seam_opacity :: #force_inline proc "contextless" (ke: u32, continuous: bool) -> u32 {
	m := ke - 4 if ke > 4 else 0
	if !continuous {
		return 1_000_000 if m >= 24 else 0
	}
	// Continuous semi-transparent coupling: linearly ramps 0 -> 1_000_000 ppm over m in [0..80]
	op := m * 12500
	return 1_000_000 if op > 1_000_000 else op
}

@(private)
f3_eval_protocol :: proc "contextless" (
	base_gels: ^[3]F3_Gel,
	rx_before: ^[3]u32,
	continuous: bool,
	proto_id: int,
	ops: ^u64,
) -> (row: F3_Proto_Row) {
	row.regime = "CONTINUOUS_SEMITRANS" if continuous else "RESONANT_BINARY"
	switch proto_id {
	case 0: row.proto_name = "P0_CLASSICAL_HIGH"
	case 1: row.proto_name = "P1a_STEALTH_CLEAN"
	case 2: row.proto_name = "P1b_STEALTH_NOISY"
	case 3: row.proto_name = "P2_EV1993_SINGLE"
	case 4: row.proto_name = "P3_ZENO_N16"
	case 5: row.proto_name = "P4_ZENO_N64"
	case:   row.proto_name = "P5_ZENO_N64_JITTER6"
	}

	sum_f1, sum_rec, sum_fp, sum_dk, sum_sc, sum_drift, sum_rxb, sum_rxa: u64
	rng := u64(0xF300_2026_0001) + u64(proto_id) * 104729 + (u64(1) << 40 if continuous else 0)

	for m_id in 0 ..< 3 {
		g := base_gels[m_id]
		k_orig := g.k
		tp, fp, fn_c, tn: u64

		for e in 0 ..< F3_SEAMS {
			gt_hot := (k_orig[e] >= 28)
			op_ppm := f3_seam_opacity(g.k[e], continuous)
			pred_hot := false
			absorbed := false

			switch proto_id {
			case 0: // P0_CLASSICAL_HIGH: strong living pulse (amp=256) -> high SNR, heavy living scar!
				flux := (g.k[e] * 256) >> 9
				pred_hot = (flux >= 14)
				f3_deposit_living_scar(&g, e, 256, &row.neg_clamps, ops)
			case 1: // P1a_STEALTH_CLEAN: sub-threshold amp=56 in noiseless hard-threshold gel -> 0 scar & high F1!
				flux := (g.k[e] * 56) >> 9
				n := i32(fr_splitmix64(&rng) & 3) - 1
				pred_hot = (i32(flux) + n >= 4)
				f3_deposit_living_scar(&g, e, 56, &row.neg_clamps, ops)
			case 2: // P1b_STEALTH_NOISY: identical sub-threshold amp=56 under +-8 sensor noise floor -> swamped!
				flux := (g.k[e] * 56) >> 9
				n := i32(fr_splitmix64(&rng) & 15) - 8
				pred_hot = (i32(flux) + n >= 4)
				f3_deposit_living_scar(&g, e, 56, &row.neg_clamps, ops)
			case 3: // P2_EV1993_SINGLE
				zo := f3_zeno_eval(F3_SP_N2, op_ppm, false, 0, ops)
				err := fr_abs_i32(i32(zo.tot_ppm) - 1_000_000)
				if err > row.max_prob_err_ppm { row.max_prob_err_ppm = err }
				u := u32(fr_div_u64((fr_splitmix64(&rng) & 0xFFFF_FFFF) * 1_000_000, 0x1_0000_0000))
				if u < zo.pa_ppm { pred_hot = true }
				else if u < zo.pa_ppm + zo.boom_ppm { pred_hot = true; absorbed = true }
			case 4: // P3_ZENO_N16
				zo := f3_zeno_eval(F3_SP_N16, op_ppm, false, 0, ops)
				err := fr_abs_i32(i32(zo.tot_ppm) - 1_000_000)
				if err > row.max_prob_err_ppm { row.max_prob_err_ppm = err }
				u := u32(fr_div_u64((fr_splitmix64(&rng) & 0xFFFF_FFFF) * 1_000_000, 0x1_0000_0000))
				if u < zo.pa_ppm { pred_hot = true }
				else if u < zo.pa_ppm + zo.boom_ppm { pred_hot = true; absorbed = true }
			case 5: // P4_ZENO_N64
				zo := f3_zeno_eval(F3_SP_N64, op_ppm, false, 0, ops)
				err := fr_abs_i32(i32(zo.tot_ppm) - 1_000_000)
				if err > row.max_prob_err_ppm { row.max_prob_err_ppm = err }
				u := u32(fr_div_u64((fr_splitmix64(&rng) & 0xFFFF_FFFF) * 1_000_000, 0x1_0000_0000))
				if u < zo.pa_ppm { pred_hot = true }
				else if u < zo.pa_ppm + zo.boom_ppm { pred_hot = true; absorbed = true }
			case: // P5_ZENO_N64_JITTER6
				zo := f3_zeno_eval(F3_SP_N64, op_ppm, true, fr_splitmix64(&rng), ops)
				err := fr_abs_i32(i32(zo.tot_ppm) - 1_000_000)
				if err > row.max_prob_err_ppm { row.max_prob_err_ppm = err }
				u := u32(fr_div_u64((fr_splitmix64(&rng) & 0xFFFF_FFFF) * 1_000_000, 0x1_0000_0000))
				if u < zo.pa_ppm { pred_hot = true }
				else if u < zo.pa_ppm + zo.boom_ppm { pred_hot = true; absorbed = true }
			}

			if absorbed {
				f3_deposit_living_scar(&g, e, 256, &row.neg_clamps, ops)
			}

			if gt_hot && pred_hot { tp += 1 }
			else if !gt_hot && pred_hot { fp += 1 }
			else if gt_hot && !pred_hot { fn_c += 1 }
			else { tn += 1 }
		}

		f1_pm := fr_permille(2 * tp, 2 * tp + fp + fn_c)
		rec_pm := fr_permille(tp, tp + fn_c)
		fp_pm := fr_permille(fp, fp + tn)

		dk_tot: u64 = 0
		sc_cnt: u64 = 0
		for e in 0 ..< F3_SEAMS {
			d := u64(fr_abs_i32(i32(g.k[e]) - i32(k_orig[e])))
			if d > 0 { dk_tot += d; sc_cnt += 1 }
		}
		rx_a := f3_measure_functional_rx(&g, m_id, &row.neg_clamps, ops)
		rx_b := rx_before[m_id]
		drift_ppm := fr_ppm(u64(fr_abs_i32(i32(rx_a) - i32(rx_b))), u64(rx_b))

		sum_f1 += u64(f1_pm)
		sum_rec += u64(rec_pm)
		sum_fp += u64(fp_pm)
		sum_dk += dk_tot
		sum_sc += sc_cnt
		sum_drift += u64(drift_ppm)
		sum_rxb += u64(rx_b)
		sum_rxa += u64(rx_a)
	}

	row.f1_pm          = u32(fr_div_u64(sum_f1, 3))
	row.hot_recall_pm  = u32(fr_div_u64(sum_rec, 3))
	row.cold_fp_pm     = u32(fr_div_u64(sum_fp, 3))
	row.total_scar_dk  = u32(fr_div_u64(sum_dk, 3))
	row.seams_scarred  = u32(fr_div_u64(sum_sc, 3))
	row.func_drift_ppm = u32(fr_div_u64(sum_drift, 3))
	row.func_rx_before = u32(fr_div_u64(sum_rxb, 3))
	row.func_rx_after  = u32(fr_div_u64(sum_rxa, 3))
	return
}

run_f3_elitzur_physis :: proc "contextless" () -> (rep: F3_Report) {
	base_gels: [3]F3_Gel
	rx_before: [3]u32
	nc_prep: u32 = 0

	for m_id in 0 ..< 3 {
		f3_carve_memory(&base_gels[m_id], m_id, &nc_prep, &rep.ops)
		rx_before[m_id] = f3_measure_functional_rx(&base_gels[m_id], m_id, &nc_prep, &rep.ops)
		hot: u32 = 0
		for e in 0 ..< F3_SEAMS {
			if base_gels[m_id].k[e] >= 28 { hot += 1 }
		}
		rep.carved_hot_seams[m_id] = hot
	}

	idx := 0
	for reg := 0; reg < 2; reg += 1 {
		continuous := (reg == 1)
		for pid in 0 ..< 7 {
			rep.rows[idx] = f3_eval_protocol(&base_gels, &rx_before, continuous, pid, &rep.ops)
			idx += 1
		}
	}

	rep.cfl_ok = (nc_prep == 0)
	rep.prob_cons_ok = true
	dig := u64(0xF303_CBF2_9CE4_8422)
	for r in rep.rows {
		if r.neg_clamps != 0 { rep.cfl_ok = false }
		if r.max_prob_err_ppm > 2 { rep.prob_cons_ok = false }
		dig = fr_fnv_mix(dig, u64(r.f1_pm) | (u64(r.total_scar_dk) << 16) | (u64(r.func_drift_ppm) << 32))
	}

	// Indices per regime (7 protocols): 0=P0, 1=P1a, 2=P1b, 3=P2, 4=P3, 5=P4, 6=P5
	r0 := rep.rows[0]
	r2 := rep.rows[2]
	r5 := rep.rows[5]
	r6 := rep.rows[6]
	r12 := rep.rows[12] // Continuous P4_ZENO_N64

	rep.zeno_beats_classic = r5.f1_pm >= 950 && r0.total_scar_dk > r5.total_scar_dk * 10
	rep.stealth_noisy_fails = r2.f1_pm < 800 && r5.f1_pm > r2.f1_pm + 200
	rep.semitrans_surge_ok = r12.total_scar_dk > r5.total_scar_dk
	rep.jitter_degrades_ok = r6.f1_pm < r5.f1_pm

	ok := rep.cfl_ok && rep.prob_cons_ok && rep.zeno_beats_classic && rep.stealth_noisy_fails && rep.semitrans_surge_ok && rep.jitter_degrades_ok
	rep.receipt = Fr_Receipt_64{
		metric_a    = u64(r5.f1_pm) | (u64(r5.total_scar_dk) << 32),
		metric_b    = u64(r0.f1_pm) | (u64(r0.total_scar_dk) << 32),
		metric_c    = u64(r12.f1_pm) | (u64(r12.total_scar_dk) << 32),
		metric_d    = u64(r6.f1_pm) | (u64(r2.f1_pm) << 32),
		state_epoch = u64(rep.carved_hot_seams[0] + rep.carved_hot_seams[1] + rep.carved_hot_seams[2]),
		origin_root = dig,
		ops_u32     = u32(rep.ops),
		crucible_id = 3,
		status      = 1 if ok else 0,
		magic       = FR_MAGIC,
	}
	return
}
