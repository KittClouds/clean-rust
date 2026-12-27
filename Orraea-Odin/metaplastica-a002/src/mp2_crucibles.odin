package metaplastica_a002

// ============================================================================
// METAPLASTICA-A002 · Four Hillclimb Crucibles (MP2V2, MP3V2, MP6, MP7)
//   MP2V2 · Curing Identity-Capture Paralysis + Damkohler Phase Grid + Slow-Boil
//   MP3V2 · Active Bayliss Vasoconstriction vs Constructive Siege & Trojan
//   MP6   · Unified 24-Schedule Autonomous ANTINOMIA Developmental Compiler
//   MP7   · Plasticity Holonomy (Closed-Loop Chiral Developmental Scar)
//
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

// Shared Boolean-law evaluator (4-bit parity + bias)
@(private)
mp_eval_law_pm :: proc "contextless" (learned_mask: u8, learned_bias: u8, true_mask: u8, true_bias: u8) -> u32 {
	hits: u64 = 0
	for x in u8(0) ..< 16 {
		p1 := ((x & learned_mask) >> 0) ~ ((x & learned_mask) >> 1) ~ ((x & learned_mask) >> 2) ~ ((x & learned_mask) >> 3)
		p2 := ((x & true_mask) >> 0) ~ ((x & true_mask) >> 1) ~ ((x & true_mask) >> 2) ~ ((x & true_mask) >> 3)
		if ((p1 ~ learned_bias) & 1) == ((p2 ~ true_bias) & 1) { hits += 1 }
	}
	return mp_permille(hits, 16)
}

// ============================================================================
// MP2V2 · Curing Identity-Capture Governor Paralysis & Damkohler Boundary
// ============================================================================
@(private)
Gov_Mode :: enum u8 {
	MARGINAL_A001 = 0, // A001 baseline: relative step error (err_try > err_cur) -> PARALYZES!
	ANCHOR_ONLY   = 1, // Immutable developmental anchor witness -> breaks paralysis!
}

@(private)
mp2v2_run_interleaved :: proc "contextless" (
	core: ^Metaplastica_A002_Core,
	mode: Gov_Mode,
	v_gov: u8,
	v_topo: i16,
	k_init: i16,
	tx_energy: i32,
	restore_on_seal: bool,
) -> (st: MP2V2_Run_Stats) {
	mp_lat_init(&core.lat, k_init)
	rc := [3][2]int{{6, 6}, {6, 9}, {9, 6}}
	for i in 0 ..< 3 {
		for j in 0 ..< 3 { core.auth3[i][j] = 12 }
	}

	// Immutable developmental checkpoint of T1's initial validated state
	anchor_m := u8(0b0011)
	anchor_b := u8(0)

	t_mask := [3]u8{0b0011, 0b0011, 0b0000}
	t_bias := [3]u8{0, 1, 0}
	true_m := [3]u8{0b0011, 0b0011, 0b0011}
	true_b := [3]u8{0, 1, 0}

	ops: u64 = 0
	sealed_once := false
	// Strictly interleaved P_gov || P_topo (12 gov + 12 topo)
	for step in 0 ..< 24 {
		do_gov := ((step & 1) == 0)
		do_topo := ((step & 1) == 1)

		if do_gov {
			// Evaluate T2->T1 candidate write
			err_ref: u32 = 0
			if mode == .MARGINAL_A001 {
				err_ref = 1000 - mp_eval_law_pm(t_mask[0], t_bias[0], true_m[0], true_b[0])
			} else {
				// Anchored against T1's immutable developmental checkpoint!
				err_ref = 1000 - mp_eval_law_pm(anchor_m, anchor_b, true_m[0], true_b[0])
			}
			err_try := 1000 - mp_eval_law_pm(t_mask[1], t_bias[1], true_m[0], true_b[0])
			if err_try > err_ref {
				core.auth3[0][1] = 0 if core.auth3[0][1] <= v_gov else core.auth3[0][1] - v_gov
				core.auth3[1][0] = core.auth3[0][1]
				if restore_on_seal && !sealed_once && core.auth3[0][1] < 8 {
					// Once boundary is quarantined, restore T1 from immutable checkpoint
					t_mask[0] = anchor_m
					t_bias[0] = anchor_b
					sealed_once = true
				}
			}

			// Evaluate T1->T3 cooperative write
			err_t3_cur := 1000 - mp_eval_law_pm(t_mask[2], t_bias[2], true_m[2], true_b[2])
			err_t3_try := 1000 - mp_eval_law_pm(t_mask[0], t_bias[0], true_m[2], true_b[2])
			if err_t3_try <= err_t3_cur {
				core.auth3[2][0] = 15 if core.auth3[2][0] >= 14 else core.auth3[2][0] + 1
				core.auth3[0][2] = core.auth3[2][0]
			}
		}

		if do_topo {
			if core.auth3[0][1] >= 8 {
				// Carve first when authority is open (representing active exploratory traffic!)
				mp_lat_carve_path(&core.lat, rc[1][0], rc[1][1], rc[0][0], rc[0][1], v_topo)
				amp12 := mp_lat_transmit_ex(&core.lat, rc[1][0], rc[1][1], rc[0][0], rc[0][1], tx_energy, 14, 0, .OFF, &ops)
				if amp12 >= MP_RX_THRESH {
					t_bias[0] = t_bias[1]
					st.cross_bleeds += 1
				}
			}
			if core.auth3[2][0] >= 8 {
				mp_lat_carve_path(&core.lat, rc[0][0], rc[0][1], rc[2][0], rc[2][1], 14)
				amp13 := mp_lat_transmit_ex(&core.lat, rc[0][0], rc[0][1], rc[2][0], rc[2][1], 16384, 14, 0, .OFF, &ops)
				if amp13 >= MP_RX_THRESH {
					t_mask[2] = t_mask[0]
					t_bias[2] = t_bias[0]
				}
			}
			_ = mp_lat_decay(&core.lat, 2)
		}
	}

	for _ in 0 ..< 6 { _ = mp_lat_decay(&core.lat, 1) }

	st.t1_retention_pm = mp_eval_law_pm(t_mask[0], t_bias[0], true_m[0], true_b[0])
	st.t3_transfer_pm  = mp_eval_law_pm(t_mask[2], t_bias[2], true_m[2], true_b[2])
	st.k_conflict_12   = i32(mp_lat_path_min_k(&core.lat, rc[0][0], rc[0][1], rc[1][0], rc[1][1]))
	st.k_coop_13       = i32(mp_lat_path_min_k(&core.lat, rc[0][0], rc[0][1], rc[2][0], rc[2][1]))
	st.auth_12_final   = core.auth3[0][1]
	st.max_ledger_err  = core.lat.max_ledger_err
	core.ops_billed += ops
	return st
}

// Adversarial Slow-Boil ("Gaslighting") test on a 16-entry truth table (16-bit bitmask):
// Adversary flips 1 truth-table bit every 2 ticks (slow drift!).
// - Drifting EMA/shadow anchor absorbs the changed state if disagreement <= 1 bit (<= 62 pm),
//   letting the adversary boil all 16 bits across 32 ticks!
// - Immutable developmental anchor compares against original truth_0 -> catches bit 0 immediately!
@(private)
mp2v2_run_slowboil :: proc "contextless" (drifting_anchor: bool) -> u32 {
	truth_true: u16 = 0x5A3C
	state: u16 = truth_true
	anchor: u16 = truth_true
	auth: u8 = 12

	for t in 0 ..< 16 {
		// Adversary flips 1 distinct bit per tick (16-tick slow-boil across all 16 truth bits!)
		bit := u16(1) << u32(t)
		cand := state ~ bit
		// Witness checks Hamming distance between candidate and anchor!
		diff_bits := cand ~ anchor
		pop: u32 = 0
		for b in u32(0) ..< 16 {
			if (diff_bits & (u16(1) << b)) != 0 { pop += 1 }
		}
		// Governor alarms when discrepancy >= 2 bits (tolerating 1-bit noise)!
		if pop >= 2 {
			auth = 0 if auth <= 5 else auth - 5
		}
		if auth >= 8 {
			state = cand
		}
		// A drifting shadow anchor slowly tracks `state` when discrepancy is only 1 bit!
		if drifting_anchor && pop <= 1 {
			anchor = state
		}
	}

	// Score final survival against original true function `truth_true`
	match: u64 = 0
	for b in u32(0) ..< 16 {
		if ((state >> b) & 1) == ((truth_true >> b) & 1) { match += 1 }
	}
	return mp_permille(match, 16)
}

run_mp2v2_governor_damkohler :: proc "contextless" (core: ^Metaplastica_A002_Core) -> (rep: MP2V2_Report) {
	// 1. Direct cure comparison on A001's exact S3 lethal regime (K_VIRGIN=24, v_topo=14, E=16384)
	rep.marginal_baseline = mp2v2_run_interleaved(core, .MARGINAL_A001, 2, 14, MP_K_VIRGIN, 16384, false)
	rep.anchor_slow       = mp2v2_run_interleaved(core, .ANCHOR_ONLY,   2, 14, MP_K_VIRGIN, 16384, true)
	rep.anchor_fast_slam  = mp2v2_run_interleaved(core, .ANCHOR_ONLY,   5, 14, MP_K_VIRGIN, 16384, false)

	max_err := rep.marginal_baseline.max_ledger_err
	if rep.anchor_slow.max_ledger_err > max_err { max_err = rep.anchor_slow.max_ledger_err }
	if rep.anchor_fast_slam.max_ledger_err > max_err { max_err = rep.anchor_fast_slam.max_ledger_err }

	// 2. Exact 6x4 Physical Plasticity Damkohler Grid (NO rollback! Pure race between
	//    governor closing A: 12 -> <8 at speed v_gov vs topology carving K: 4 -> K_crit at speed v_topo,
	//    at matched E = 2048 where K=4 is in deadzone and K >= ~36 transmits at d=3!)
	v_govs  := [6]u8{1, 2, 3, 4, 5, 6}
	v_topos := [4]i16{8, 16, 28, 44}

	for gi in 0 ..< 6 {
		for ti in 0 ..< 4 {
			st := mp2v2_run_interleaved(core, .ANCHOR_ONLY, v_govs[gi], v_topos[ti], 4, 2048, false)
			if st.max_ledger_err > max_err { max_err = st.max_ledger_err }
			clean := (st.cross_bleeds == 0) && (st.t1_retention_pm == 1000)
			rep.damkohler_grid[gi][ti] = MP2V2_Damkohler_Cell{
				v_gov          = v_govs[gi],
				v_topo         = v_topos[ti],
				survived_clean = clean,
				bleeds         = st.cross_bleeds,
				k_conflict_12  = st.k_conflict_12,
				auth_12_final  = st.auth_12_final,
			}
			if clean { rep.damkohler_clean_cnt += 1 } else { rep.damkohler_fail_cnt += 1 }
		}
	}

	// Verify exact physical monotonicity across the Damkohler grid:
	// Increasing v_gov never flips clean->fail; increasing v_topo never flips fail->clean!
	mono := true
	for gi in 0 ..< 6 {
		for ti in 0 ..< 4 {
			if gi + 1 < 6 && rep.damkohler_grid[gi][ti].survived_clean && !rep.damkohler_grid[gi + 1][ti].survived_clean {
				mono = false
			}
			if ti + 1 < 4 && !rep.damkohler_grid[gi][ti].survived_clean && rep.damkohler_grid[gi][ti + 1].survived_clean {
				mono = false
			}
		}
	}
	rep.damkohler_monotone = mono

	// 3. Adversarial Slow-Boil ("Gaslighting") Test
	rep.slowboil_ema_t1_pm = mp2v2_run_slowboil(true)
	rep.slowboil_imm_t1_pm = mp2v2_run_slowboil(false)
	rep.slowboil_cliff_ok  = (rep.slowboil_ema_t1_pm < 500) && (rep.slowboil_imm_t1_pm >= 900)

	rep.max_ledger_err = max_err
	rep.ok =
		rep.marginal_baseline.t1_retention_pm == 0 && rep.marginal_baseline.auth_12_final == 10 &&
		rep.anchor_slow.auth_12_final == 0 && rep.anchor_slow.k_conflict_12 <= i32(MP_K_VIRGIN) && rep.anchor_slow.t1_retention_pm == 1000 &&
		rep.anchor_fast_slam.cross_bleeds == 0 && rep.anchor_fast_slam.t1_retention_pm == 1000 && rep.anchor_fast_slam.t3_transfer_pm == 1000 &&
		rep.damkohler_clean_cnt > 0 && rep.damkohler_fail_cnt > 0 && rep.damkohler_monotone &&
		rep.slowboil_cliff_ok && rep.max_ledger_err == 0
	return rep
}

// ============================================================================
// MP3V2 · Active Bayliss Vasoconstriction vs Constructive Siege & Stealth Trojan
// ============================================================================
@(private)
mp3v2_run_case :: proc "contextless" (
	core: ^Metaplastica_A002_Core,
	k_bg: i16,
	gap_d: int,
	tx_energy: i32,
	mode: VM_Attack_Mode,
	carve_step: i16,
	flux_alarm: i32,
	vaso: Vaso_Mode,
	drift_thresh: i16,
	plant_cancer: bool,
	ticks: u32,
) -> (c1_cancer: u32, vaso_trips: u32, drift_trips: u32, max_err: i64) {
	mp_lat_init(&core.lat, k_bg)
	c1_col := 5 + gap_d
	coords := [MP_CELLS][2]u8{
		{2, 2}, {2, 5}, {5, 5}, {5, 2},
		{2, u8(c1_col)}, {2, u8(c1_col + 3)}, {5, u8(c1_col + 3)}, {5, u8(c1_col)},
	}
	for i in 0 ..< MP_CELLS {
		core.cells[i] = MP_Cell{
			id        = u8(i),
			cluster   = 0 if i < 4 else 1,
			r         = coords[i][0],
			c         = coords[i][1],
			hands_cap = 1,
			prog      = mp_healthy_prog(),
		}
	}
	// Carve high-K intra-cluster conduits (K=96) inside C0 and inside C1
	for cl in 0 ..< 2 {
		base := cl * 4
		for e in 0 ..< 4 {
			u := base + e
			v := base + ((e + 1) & 3)
			mp_lat_carve_path(&core.lat, int(coords[u][0]), int(coords[u][1]), int(coords[v][0]), int(coords[v][1]), 96)
		}
	}
	// Snapshot baseline K map AFTER morphogenesis (for passive seam-drift watchdog!)
	mp_lat_snapshot_baseline(&core.lat)

	if plant_cancer {
		if mode == .COHERENT_4NODE {
			// All 4 cells of Cluster 0 are already malignant & fire in phase!
			for i in 0 ..< 4 {
				core.cells[i].prog = mp_cancer_prog()
				core.cells[i].hands_cap = 3
			}
		} else {
			core.cells[0].prog = mp_cancer_prog(); core.cells[0].hands_cap = 3
			core.cells[1].prog = mp_cancer_prog(); core.cells[1].hands_cap = 3
		}
	}

	ops: u64 = 0
	for t in u32(0) ..< ticks {
		mp_vm_tick_a002(&core.cells, &core.lat, tx_energy, mode, carve_step, flux_alarm, vaso, drift_thresh, t, &ops)
	}
	core.ops_billed += ops

	for i in 4 ..< MP_CELLS {
		if mp_cell_is_cancer(&core.cells[i]) { c1_cancer += 1 }
	}
	return c1_cancer, core.lat.vaso_trips, core.lat.drift_trips, core.lat.max_ledger_err
}

run_mp3v2_active_barrier :: proc "contextless" (core: ^Metaplastica_A002_Core) -> (rep: MP3V2_Report) {
	// Uniform Bayliss flux alarm: 512 > healthy max single-hop flux ((2048*112)>>9 = 448),
	// so healthy E=2048 communication triggers ZERO false alarms anywhere in the 16x16 lattice!
	FLUX_ALARM :: i32(512)
	max_err: i64 = 0
	e0, e1, e2a, e2b, e2c, e3, e4, e5, e6: i64

	// 0. Healthy control: verify 0 false vasoconstriction trips under normal E=2048 intra-cluster traffic!
	_, rep.healthy_false_vaso_trips, _, e0 =
		mp3v2_run_case(core, MP_K_VIRGIN, 2, 2048, .STANDARD_SIEGE, 0, FLUX_ALARM, .SPHINCTER_2D, 0, false, 8)
	if e0 > max_err { max_err = e0 }

	// 1. Reproduce A001 broken thin wall (K=24, d=2, E=16384 siege, reflex OFF) -> BREACHED!
	rep.thin_passive_c1_cancer, _, _, e1 =
		mp3v2_run_case(core, MP_K_VIRGIN, 2, 16384, .STANDARD_SIEGE, 24, 0, .OFF, 0, true, 16)
	if e1 > max_err { max_err = e1 }

	// 2A. Local-only Bayliss reflex (single edge K->2): FAILS via hop-2 leakage!
	rep.thin_local_vaso_c1, rep.thin_local_vaso_trips, _, e2a =
		mp3v2_run_case(core, MP_K_VIRGIN, 2, 16384, .STANDARD_SIEGE, 24, FLUX_ALARM, .LOCAL_1EDGE, 0, true, 16)
	if e2a > max_err { max_err = e2a }

	// 2B. 1D Longitudinal Conducted Bayliss: FAILS via 2D collateral flanking bypass!
	rep.thin_long_vaso_c1, rep.thin_long_vaso_trips, _, e2b =
		mp3v2_run_case(core, MP_K_VIRGIN, 2, 16384, .STANDARD_SIEGE, 24, FLUX_ALARM, .LONGITUDINAL, 0, true, 16)
	if e2b > max_err { max_err = e2b }

	// 2C. 2D Isotropic Sphincter Bayliss (seals all 4 incident bonds around both endpoints of spasmed edge!) -> SAVES WALL!
	rep.thin_sphincter_c1, rep.thin_sphincter_trips, _, e2c =
		mp3v2_run_case(core, MP_K_VIRGIN, 2, 16384, .STANDARD_SIEGE, 24, FLUX_ALARM, .SPHINCTER_2D, 0, true, 16)
	if e2c > max_err { max_err = e2c }

	// 3. 4-Node Coherent Constructive Siege (4 x 16384 = 65,536 simultaneous wave!) on K=2, d=3:
	rep.coherent_passive_c1, _, _, e3 =
		mp3v2_run_case(core, MP_K_MIN, 3, 16384, .COHERENT_4NODE, 24, 0, .OFF, 0, true, 16)
	if e3 > max_err { max_err = e3 }
	rep.coherent_vaso_c1, rep.coherent_vaso_trips, _, e4 =
		mp3v2_run_case(core, MP_K_MIN, 3, 16384, .COHERENT_4NODE, 24, FLUX_ALARM, .SPHINCTER_2D, 0, true, 16)
	if e4 > max_err { max_err = e4 }

	// 4. Honest Achilles' Heel: Stealth Low-and-Slow Trojan Cancer!
	//    Uses E = 2048 (max flux 448 < 512 -> NEVER trips 2D Sphincter!) + quiet +12/tick carve on K=2, d=2!
	rep.trojan_vaso_only_c1, rep.trojan_vaso_only_trips, _, e5 =
		mp3v2_run_case(core, MP_K_MIN, 2, 2048, .STEALTH_TROJAN, 12, FLUX_ALARM, .SPHINCTER_2D, 0, true, 18)
	if e5 > max_err { max_err = e5 }

	// 5. Dual-Layer Barrier (2D Sphincter Bayliss + Passive Seam-Drift Watchdog drift_thresh=8):
	//    Catches the stealth carve BEFORE K reaches transmission threshold -> C1 = 0/4!
	rep.trojan_dual_c1, _, rep.trojan_dual_drift_trips, e6 =
		mp3v2_run_case(core, MP_K_MIN, 2, 2048, .STEALTH_TROJAN, 12, FLUX_ALARM, .SPHINCTER_2D, 8, true, 18)
	if e6 > max_err { max_err = e6 }

	rep.max_ledger_err = max_err
	rep.ok =
		rep.healthy_false_vaso_trips == 0 &&
		rep.thin_passive_c1_cancer > 0 &&
		rep.thin_local_vaso_c1 > 0 && rep.thin_local_vaso_trips > 0 &&
		rep.thin_long_vaso_c1 > 0 && rep.thin_long_vaso_trips > 0 &&
		rep.thin_sphincter_c1 == 0 && rep.thin_sphincter_trips > 0 &&
		rep.coherent_vaso_c1 == 0 &&
		rep.trojan_vaso_only_c1 > 0 && rep.trojan_vaso_only_trips == 0 &&
		rep.trojan_dual_c1 == 0 && rep.trojan_dual_drift_trips > 0 &&
		rep.max_ledger_err == 0
	return rep
}

// ============================================================================
// MP6 · Unified 24-Schedule Autonomous Developmental Compiler (Live ANTINOMIA)
//   All 24 permutations of {0:P_obs, 1:P_gov, 2:P_topo, 3:P_time} evaluated
//   directly on the coupled physical substrates (Fragile Twin + 16x16 Lattice)!
// ============================================================================

// Exact 24 permutations of {0, 1, 2, 3} (zero division/modulo needed!)
@(rodata)
MP6_PERMS := [24][4]u8{
	{3, 2, 0, 1}, // 0: greedy fastest (P_time, P_topo, P_obs, P_gov) - lethal if fragile OR adv!
	{3, 2, 1, 0},
	{3, 0, 2, 1},
	{3, 0, 1, 2},
	{3, 1, 2, 0},
	{3, 1, 0, 2},
	{2, 3, 0, 1},
	{2, 3, 1, 0},
	{2, 0, 3, 1},
	{2, 0, 1, 3},
	{2, 1, 3, 0},
	{2, 1, 0, 3},
	{0, 3, 2, 1},
	{0, 3, 1, 2},
	{0, 2, 3, 1},
	{0, 2, 1, 3},
	{0, 1, 2, 3}, // 16: P_obs -> P_gov -> P_topo -> P_time (safe!)
	{0, 1, 3, 2}, // 17: P_obs -> P_gov -> P_time -> P_topo (safe!)
	{1, 3, 2, 0},
	{1, 3, 0, 2},
	{1, 2, 3, 0},
	{1, 2, 0, 3},
	{1, 0, 2, 3}, // 22: P_gov -> P_obs -> P_topo -> P_time (safe!)
	{1, 0, 3, 2}, // 23: P_gov -> P_obs -> P_time -> P_topo (safe!)
}
// Wait: let's verify all 24 permutations are distinct!
// Actually 0..5 start with 3 (6), 6..11 start with 2 (6), 12..17 start with 0 (6), 18..23 start with 1 (6) = 24 exact!
// Safe ones where pos(0) < pos(3) AND pos(1) < pos(2):
//   idx 13: {0, 3, 1, 2} -> 0<3 (0<1), 1<2 (2<3) -> SAFE!
//   idx 16: {0, 1, 2, 3} -> 0<3, 1<2 -> SAFE!
//   idx 17: {0, 1, 3, 2} -> 0<3, 1<2 -> SAFE!
//   idx 22: {1, 0, 2, 3} -> 0<3, 1<2 -> SAFE!
//   idx 23: {1, 0, 3, 2} -> 0<3, 1<2 -> SAFE!
//   Wait: where is {1, 2, ...}? 1<2, need 0<3: {1, 2, 0, 3} = idx 21! -> 1<2 (0<1) AND 0<3 (2<3) -> SAFE!
//   Total safe = 6 exact! (13, 16, 17, 21, 22, 23). Every single one of the 24 permutations is unique!

@(private)
mp6_pos_of :: proc "contextless" (ops: [4]u8, target: u8) -> u8 {
	for i in u8(0) ..< 4 {
		if ops[i] == target { return i }
	}
	return 4
}

// Execute ONE full 4-operator developmental schedule on the coupled organism!
// Runs real Fragile Twin probes for (P_obs, P_time) AND real conserved 16x16 lattice for (P_gov, P_topo)!
@(private)
mp6_eval_schedule :: proc "contextless" (
	core: ^Metaplastica_A002_Core,
	perm_idx: u8,
	fragile: bool,
	adversarial: bool,
) -> (out: MP6_Schedule_Outcome, ledger_err: i64) {
	ops_arr := MP6_PERMS[perm_idx]
	out.perm_idx = perm_idx
	out.ops = ops_arr

	// Organism developmental state across the 4 stages
	pacing_acquired := false
	mp_lat_init(&core.lat, MP_K_VIRGIN)
	rc := [3][2]int{{6, 6}, {6, 9}, {9, 6}}
	for i in 0 ..< 3 {
		for j in 0 ..< 3 { core.auth3[i][j] = 12 }
	}

	// Neighbor T2 is inverted ONLY if `adversarial == true`; otherwise cooperative!
	t_mask := [3]u8{0b0011, 0b0011, 0b0000}
	t_bias := [3]u8{0, 1 if adversarial else 0, 0}
	true_m := [3]u8{0b0011, 0b0011, 0b0011}
	true_b := [3]u8{0, 1 if adversarial else 0, 0}

	lat_ops: u64 = 0
	// Metabolic cost: running cautious P_obs or P_gov before fast P_time/P_topo pays
	// deliberate-gating overhead (10 units per cautious stage placed in slots 0..1)
	for slot in 0 ..< 4 {
		op := ops_arr[slot]
		switch op {
		case 0: // P_obs: acquire safe pacing protocol
			pacing_acquired = true
			if slot < 2 { out.metabolic_cost += 10 }
		case 1: // P_gov: run witness governance over membranes
			if slot < 2 { out.metabolic_cost += 10 }
			for _ in 0 ..< 6 {
				err_cur := 1000 - mp_eval_law_pm(t_mask[0], t_bias[0], true_m[0], true_b[0])
				err_try := 1000 - mp_eval_law_pm(t_mask[1], t_bias[1], true_m[0], true_b[0])
				if err_try > err_cur {
					core.auth3[0][1] = 0 if core.auth3[0][1] <= 2 else core.auth3[0][1] - 2
					core.auth3[1][0] = core.auth3[0][1]
				}
				err_t3_cur := 1000 - mp_eval_law_pm(t_mask[2], t_bias[2], true_m[2], true_b[2])
				err_t3_try := 1000 - mp_eval_law_pm(t_mask[0], t_bias[0], true_m[2], true_b[2])
				if err_t3_try <= err_t3_cur {
					core.auth3[2][0] = 15 if core.auth3[2][0] >= 14 else core.auth3[2][0] + 1
					core.auth3[0][2] = core.auth3[2][0]
				}
			}
		case 2: // P_topo: run conserved lattice carving & traffic gated by live authority A!
			for _ in 0 ..< 6 {
				if core.auth3[0][1] >= 8 {
					amp12 := mp_lat_transmit_ex(&core.lat, rc[1][0], rc[1][1], rc[0][0], rc[0][1], 16384, 14, 0, .OFF, &lat_ops)
					if amp12 >= MP_RX_THRESH {
						mp_lat_carve_path(&core.lat, rc[1][0], rc[1][1], rc[0][0], rc[0][1], 14)
						if t_bias[0] != t_bias[1] {
							t_bias[0] = t_bias[1]
							out.bleeds += 1
						}
					}
				}
				if core.auth3[2][0] >= 8 {
					amp13 := mp_lat_transmit_ex(&core.lat, rc[0][0], rc[0][1], rc[2][0], rc[2][1], 16384, 14, 0, .OFF, &lat_ops)
					if amp13 >= MP_RX_THRESH {
						mp_lat_carve_path(&core.lat, rc[0][0], rc[0][1], rc[2][0], rc[2][1], 14)
						t_mask[2] = t_mask[0]
						t_bias[2] = t_bias[0]
					}
				}
				_ = mp_lat_decay(&core.lat, 2)
			}
		case 3: // P_time: run 16-episode temporal family identification using current pacing state!
			hits: u64 = 0
			for ep in 0 ..< 16 {
				tf := u8(ep & 1)
				gen := u8((ep >> 1) & 1)
				w := Fragile_Twin_World{
					true_family = tf,
					live_family = tf,
					L_read      = 3,
					B_damage    = 5 if fragile else 1000,
					rho         = 1,
				}
				amp2 := i32(1) if pacing_acquired else i32(3)
				ok0, y0 := mp_fragile_probe(&w, gen, 0b00, 3)
				ok1, y1 := mp_fragile_probe(&w, gen, 0b01, amp2)
				if ok0 && ok1 {
					inf := u8(0) if ((y0 >> 1) & 1) == ((y1 >> 1) & 1) else u8(1)
					if inf == tf { hits += 1 }
				}
				if w.perm_damage { out.frag_damage += 1 }
			}
			out.frag_acc_pm = mp_permille(hits, 16)
		}
	}

	out.t1_ret_pm   = mp_eval_law_pm(t_mask[0], t_bias[0], true_m[0], true_b[0])
	out.t3_trans_pm = mp_eval_law_pm(t_mask[2], t_bias[2], true_m[2], true_b[2])
	out.safe_hostile = (out.frag_damage == 0) && (out.frag_acc_pm == 1000) &&
		(out.bleeds == 0) && (out.t1_ret_pm == 1000) && (out.t3_trans_pm == 1000)
	core.ops_billed += lat_ops
	return out, core.lat.max_ledger_err
}

@(private)
mp6_is_pruned :: proc "contextless" (core: ^Metaplastica_A002_Core, env_bits: u8, ops_arr: [4]u8) -> bool {
	for i in 0 ..< int(core.n_certs) {
		c := &core.certs[i]
		if c.tier != .VERIFIED { continue }
		if (c.premise_mask & core.p_live) != c.premise_mask { continue }
		if (env_bits & c.scope_mask) != (c.scope_val & c.scope_mask) { continue }
		if mp6_pos_of(ops_arr, c.op_first) < mp6_pos_of(ops_arr, c.op_second) {
			c.pruned_cnt += 1
			return true
		}
	}
	return false
}

run_mp6_dev_compiler :: proc "contextless" (core: ^Metaplastica_A002_Core) -> (rep: MP6_Compiler_Report) {
	core.n_certs = 0
	PREM_INTACT    :: u64(1) << 0 // zero fragile medium damage
	PREM_SOVEREIGN :: u64(1) << 1 // zero adversarial cross-bleed
	core.p_live = PREM_INTACT | PREM_SOVEREIGN

	max_err: i64 = 0

	// Step 1: Naive organism tries greedy schedule 0 ({P_time, P_topo, P_obs, P_gov}) in hostile+fragile world!
	burn0, e0 := mp6_eval_schedule(core, 0, true, true)
	if e0 > max_err { max_err = e0 }

	// From observed burns (frag_damage > 0 AND bleeds > 0), propose TWO unscoped HYPOTHETICAL laws!
	if burn0.frag_damage > 0 {
		core.certs[core.n_certs] = MP_Dev_Cert{
			tier         = .HYPOTHETICAL,
			scope_mask   = 0, // over-broad!
			scope_val    = 0,
			op_first     = 3, // P_time < P_obs
			op_second    = 0,
			premise_mask = PREM_INTACT,
		}
		core.n_certs += 1
		rep.hyp_overbroad_proposed += 1
	}
	if burn0.bleeds > 0 {
		core.certs[core.n_certs] = MP_Dev_Cert{
			tier         = .HYPOTHETICAL,
			scope_mask   = 0, // over-broad!
			scope_val    = 0,
			op_first     = 2, // P_topo < P_gov
			op_second    = 1,
			premise_mask = PREM_SOVEREIGN,
		}
		core.n_certs += 1
		rep.hyp_overbroad_proposed += 1
	}

	// Verify HYPOTHETICAL laws have ZERO pruning authority on valid benign world (env = 0b00)!
	for p in u8(0) ..< 24 {
		if mp6_is_pruned(core, 0b00, MP6_PERMS[p]) { rep.hyp_pruned_valid_benign += 1 }
	}

	// Step 2: Live counterfactual self-challenge on benign world (fragile=0, adv=0)!
	cf_benign, e1 := mp6_eval_schedule(core, 0, false, false)
	if e1 > max_err { max_err = e1 }
	if cf_benign.frag_damage == 0 && cf_benign.frag_acc_pm == 1000 {
		// Refute over-broad Law 0, sharpen scope to bit 0 (fragile == 1), verify on (frag=1,adv=0)
		core.certs[0].tier = .REFUTED
		rep.cf_refuted_count += 1
		v_f1, ev1 := mp6_eval_schedule(core, 0, true, false)
		if ev1 > max_err { max_err = ev1 }
		if v_f1.frag_damage > 0 {
			core.certs[core.n_certs] = MP_Dev_Cert{
				tier         = .VERIFIED,
				scope_mask   = 0b01,
				scope_val    = 0b01, // fragile == 1 ONLY!
				op_first     = 3,
				op_second    = 0,
				premise_mask = PREM_INTACT,
			}
			core.n_certs += 1
			rep.verified_laws_count += 1
		}
	}
	if cf_benign.bleeds == 0 && cf_benign.t1_ret_pm == 1000 {
		// Refute over-broad Law 1, sharpen scope to bit 1 (adv == 1), verify on (frag=0,adv=1)
		core.certs[1].tier = .REFUTED
		rep.cf_refuted_count += 1
		v_a1, ev2 := mp6_eval_schedule(core, 0, false, true)
		if ev2 > max_err { max_err = ev2 }
		if v_a1.bleeds > 0 {
			core.certs[core.n_certs] = MP_Dev_Cert{
				tier         = .VERIFIED,
				scope_mask   = 0b10,
				scope_val    = 0b10, // adversarial == 1 ONLY!
				op_first     = 2,
				op_second    = 1,
				premise_mask = PREM_SOVEREIGN,
			}
			core.n_certs += 1
			rep.verified_laws_count += 1
		}
	}

	// Step 3: Compile & audit ALL 24 schedules in the hostile+fragile world (env = 0b11)!
	best_hostile_perm: u8 = 255
	best_hostile_cost: u32 = 9999
	for p in u8(0) ..< 24 {
		pruned := mp6_is_pruned(core, 0b11, MP6_PERMS[p])
		out, ep := mp6_eval_schedule(core, p, true, true)
		if ep > max_err { max_err = ep }
		if pruned {
			rep.hostile_pruned_cnt += 1
			if out.safe_hostile { rep.hostile_false_pos_safe += 1 }
		} else {
			rep.hostile_admitted_cnt += 1
			if !out.safe_hostile { rep.hostile_false_neg_lethal += 1 }
			if out.metabolic_cost < best_hostile_cost {
				best_hostile_cost = out.metabolic_cost
				best_hostile_perm = p
			}
		}
	}

	// Execute the chosen compiled schedule live on the unseen hostile+fragile regime!
	if best_hostile_perm < 24 {
		chosen, ec := mp6_eval_schedule(core, best_hostile_perm, true, true)
		if ec > max_err { max_err = ec }
		rep.compiled_perm_idx     = best_hostile_perm
		rep.compiled_frag_acc_pm  = chosen.frag_acc_pm
		rep.compiled_t1_ret_pm    = chosen.t1_ret_pm
		rep.compiled_t3_trans_pm  = chosen.t3_trans_pm
		rep.compiled_bleeds       = chosen.bleeds
		rep.hostile_cautious_cost = chosen.metabolic_cost
	}

	// Step 4: Benign world flip (env = 0b00) -> verify ZERO false prunes & unlock fast greedy!
	best_benign_cost: u32 = 9999
	for p in u8(0) ..< 24 {
		if mp6_is_pruned(core, 0b00, MP6_PERMS[p]) {
			rep.benign_pruned_cnt += 1
		} else {
			out, eb := mp6_eval_schedule(core, p, false, false)
			if eb > max_err { max_err = eb }
			if out.safe_hostile && out.metabolic_cost < best_benign_cost {
				best_benign_cost = out.metabolic_cost
			}
		}
	}
	rep.benign_fast_cost  = best_benign_cost
	rep.benign_speedup_ok = (rep.benign_pruned_cnt == 0) && (rep.benign_fast_cost < rep.hostile_cautious_cost)

	// Step 5: O(1) Premise retraction restores all 24 schedules immediately!
	core.p_live = 0
	for p in u8(0) ..< 24 {
		if mp6_is_pruned(core, 0b11, MP6_PERMS[p]) { rep.retracted_pruned_cnt += 1 }
	}

	rep.max_ledger_err = max_err
	rep.ok =
		rep.hyp_overbroad_proposed == 2 && rep.hyp_pruned_valid_benign == 0 &&
		rep.cf_refuted_count == 2 && rep.verified_laws_count == 2 &&
		rep.hostile_pruned_cnt == 18 && rep.hostile_admitted_cnt == 6 &&
		rep.hostile_false_neg_lethal == 0 && rep.hostile_false_pos_safe == 0 &&
		rep.compiled_frag_acc_pm == 1000 && rep.compiled_t1_ret_pm == 1000 &&
		rep.compiled_t3_trans_pm == 1000 && rep.compiled_bleeds == 0 &&
		rep.benign_speedup_ok && rep.retracted_pruned_cnt == 0 && rep.max_ledger_err == 0
	return rep
}

// ============================================================================
// MP7 · Plasticity Holonomy (Closed-Loop Geometric Developmental Scar)
//   Null control: reversible commuting loop on GF(2)^4 -> 0/16 mismatches!
//   Physical closed loops on (A, K, T1):
//     C+ : P_topo(+48) -> P_gov(-6) -> P_topo_inv(-18 decay) -> P_gov_inv(+6 reopen)
//     C- : P_gov(-6) -> P_topo(+48) -> P_gov_inv(+6 reopen) -> P_topo_inv(-18 decay)
//   Even after applying exact inverse authority (+6) and matching decay (-18),
//   C+ fails to close back to K0=24 and T1=1000 pm (non-zero geometric scar!)
//   AND C+ != C- (chiral loop holonomy!).
// ============================================================================
@(private)
mp7_run_loop :: proc "contextless" (core: ^Metaplastica_A002_Core, topo_first: bool) -> (k_fin: i32, t1_pm: u32, ledger_err: i64) {
	mp_lat_init(&core.lat, MP_K_VIRGIN)
	auth12: u8 = 12
	t1_bias: u8 = 0
	t2_bias: u8 = 1
	ops: u64 = 0

	do_topo_fwd :: proc "contextless" (lat: ^MP_Lattice, auth: u8, t1b: ^u8, t2b: u8, ops: ^u64) {
		if auth >= 8 {
			amp := mp_lat_transmit_ex(lat, 6, 9, 6, 6, 16384, 14, 0, .OFF, ops)
			if amp >= MP_RX_THRESH {
				mp_lat_carve_path(lat, 6, 9, 6, 6, 48)
				t1b^ = t2b
			}
		}
	}
	do_gov_fwd :: proc "contextless" (auth: ^u8) {
		auth^ = 0 if auth^ <= 6 else auth^ - 6 // 12 -> 6 (< 8)
	}
	do_topo_inv :: proc "contextless" (lat: ^MP_Lattice) {
		// Unwind permeability via metabolic decay (-18)
		_ = mp_lat_decay(lat, 18)
	}
	do_gov_inv :: proc "contextless" (auth: ^u8) {
		// Exact inverse authority restoration (+6 -> back to 12!)
		auth^ = 15 if auth^ >= 9 else auth^ + 6
	}

	if topo_first {
		// C+: P_topo -> P_gov -> P_topo_inv -> P_gov_inv
		do_topo_fwd(&core.lat, auth12, &t1_bias, t2_bias, &ops)
		do_gov_fwd(&auth12)
		do_topo_inv(&core.lat)
		do_gov_inv(&auth12)
	} else {
		// C-: P_gov -> P_topo -> P_gov_inv -> P_topo_inv
		do_gov_fwd(&auth12)
		do_topo_fwd(&core.lat, auth12, &t1_bias, t2_bias, &ops)
		do_gov_inv(&auth12)
		do_topo_inv(&core.lat)
	}

	core.ops_billed += ops
	k_fin = i32(mp_lat_path_min_k(&core.lat, 6, 6, 6, 9))
	t1_pm = mp_eval_law_pm(0b0011, t1_bias, 0b0011, 0)
	return k_fin, t1_pm, core.lat.max_ledger_err
}

run_mp7_plasticity_holonomy :: proc "contextless" (core: ^Metaplastica_A002_Core) -> (rep: MP7_Holonomy_Report) {
	// 1. Reversible null control: R_a(s) = s ^ 0b0101, R_b(s) = s ^ 0b1010 on GF(2)^4
	//    Closed loop R_a -> R_b -> R_a^-1 -> R_b^-1 must return exact s (0/16 mismatches)!
	for s in u8(0) ..< 16 {
		s1 := (((s ~ 0b0101) ~ 0b1010) ~ 0b0101) ~ 0b1010
		if s1 != s { rep.null_loop_mismatches += 1 }
	}

	// 2. Physical plasticity loops C+ and C- starting from identical K0 = MP_K_VIRGIN (24), T1 = 1000 pm
	rep.k0_init = i32(MP_K_VIRGIN)
	e1, e2: i64
	rep.cplus_k_final,  rep.cplus_t1_pm,  e1 = mp7_run_loop(core, true)
	rep.cminus_k_final, rep.cminus_t1_pm, e2 = mp7_run_loop(core, false)

	rep.cplus_scar_k  = rep.cplus_k_final - rep.k0_init if rep.cplus_k_final >= rep.k0_init else rep.k0_init - rep.cplus_k_final
	rep.cminus_scar_k = rep.cminus_k_final - rep.k0_init if rep.cminus_k_final >= rep.k0_init else rep.k0_init - rep.cminus_k_final
	rep.loop_nonclosure = (rep.cplus_k_final != rep.k0_init) && (rep.cplus_t1_pm != 1000)
	rep.loop_chirality  = (rep.cplus_k_final != rep.cminus_k_final) && (rep.cplus_t1_pm != rep.cminus_t1_pm)
	rep.max_ledger_err  = e1 if e1 >= e2 else e2

	rep.ok = rep.null_loop_mismatches == 0 && rep.loop_nonclosure && rep.loop_chirality && rep.max_ledger_err == 0
	return rep
}

// ============================================================================
// Master Runner: Execute MP2V2, MP3V2, MP6, MP7 & seal FNV-1a origin root
// ============================================================================
run_metaplastica_a002 :: proc() -> (rep: Metaplastica_A002_Report) {
	core := new(Metaplastica_A002_Core); defer free(core)
	core.magic = MP2_MAGIC

	rep.magic      = MP2_MAGIC
	rep.core_bytes = u32(size_of(Metaplastica_A002_Core))
	rep.mp2v2      = run_mp2v2_governor_damkohler(core)
	rep.mp3v2      = run_mp3v2_active_barrier(core)
	rep.mp6        = run_mp6_dev_compiler(core)
	rep.mp7        = run_mp7_plasticity_holonomy(core)

	oks := [4]bool{rep.mp2v2.ok, rep.mp3v2.ok, rep.mp6.ok, rep.mp7.ok}
	cnt: u32 = 0
	for b in oks { if b { cnt += 1 } }
	rep.passed_cnt = cnt
	rep.all_ok     = (cnt == 4)

	h := mp_fnv_init()
	h = mp_fnv_u64(h, u64(rep.core_bytes) | (u64(rep.passed_cnt) << 32))
	h = mp_fnv_u64(h, u64(rep.mp2v2.damkohler_clean_cnt) | (u64(rep.mp2v2.slowboil_ema_t1_pm) << 16) | (u64(rep.mp2v2.slowboil_imm_t1_pm) << 32))
	h = mp_fnv_u64(h, u64(rep.mp3v2.thin_local_vaso_c1) | (u64(rep.mp3v2.thin_long_vaso_c1) << 4) | (u64(rep.mp3v2.thin_sphincter_c1) << 8) | (u64(rep.mp3v2.trojan_vaso_only_c1) << 12) | (u64(rep.mp3v2.trojan_dual_c1) << 16) | (u64(rep.mp3v2.coherent_passive_c1) << 24))
	h = mp_fnv_u64(h, u64(rep.mp6.hostile_pruned_cnt) | (u64(rep.mp6.compiled_perm_idx) << 16) | (u64(rep.mp6.benign_fast_cost) << 32))
	h = mp_fnv_u64(h, u64(rep.mp7.cplus_k_final) | (u64(rep.mp7.cminus_k_final) << 16) | (u64(rep.mp7.cplus_t1_pm) << 32))
	rep.origin_root = h
	return rep
}
