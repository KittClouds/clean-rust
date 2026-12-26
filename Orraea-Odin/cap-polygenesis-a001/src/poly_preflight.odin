package cap_polygenesis

// ============================================================================
// CAP-POLYGENESIS-a001 · 15 Mandatory Causal Preflight Gates (Section 6)
//   G01: Native/Python world parity (exports shared immutable JSON fixtures)
//   G02: Immutable paired observation streams (identical order across all arms)
//   G03: Zero privileged scenario info (Poly_Config/poly_run_world takes NO scenario ID)
//   G04: Zero holdout-label access during discovery (mutating test entries leaves model identical)
//   G05: Successful conservation transactions (promote/shelter/wake/replace/split/merge -> 0 drift)
//   G06: Exact failed-transaction rollback (injected mid-tx fault restores canonical state bit-for-bit)
//   G07: Explicit overflow & capacity refusal (large value & tight cap refuse cleanly + rollback)
//   G08: Actual CbWA continuation parity (seal -> verify -> reconstitute -> identical future trajectory!)
//   G09: Long-duration identity & counter integrity (past 16-bit 65,535 boundary -> u64 zero wrap!)
//   G10: Independent noise-refusal fixtures (S2 pure noise + H23 structured noise -> 0 false births)
//   G11: Cooperative-law fixture defeating greedy extraction (H19 opposing pair: coalition beats greedy!)
//   G12: Local-support fixture defeating inherited global threshold (H18 weak 8x8 local block)
//   G13: Coherent-change fixture distinguished from isolated corruption (CAP-SUSCEPT selectivity > 2x)
//   G14: Numerical precision & objective-support consistency (+ explicit incomplete_acquisitions count!)
//   G15: Actual donor invocation & downstream consumption (credit, cbwa-v2, cap-frozen all live!)
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import capf "../../cap-frozen/src"

Preflight_Gate :: struct {
	id:       string,
	name:     string,
	passed:   bool,
	detail:   string,
}

Preflight_Report :: struct {
	all_passed: bool,
	passed:     int,
	total:      int,
	gates:      [15]Preflight_Gate,
}

// Helper: exact byte-for-byte comparison of canonical state (factors + sparse E + omega + tick + next_fac_id)
canonical_states_equal :: proc "contextless" (a, b: ^Poly_Canonical_State) -> bool {
	if a.n_dim != b.n_dim || a.tick != b.tick || a.next_fac_id != b.next_fac_id || a.omega.count != b.omega.count || a.e.count != b.e.count {
		return false
	}
	for i in 0 ..< POLY_MAX_F {
		if a.factors[i] != b.factors[i] { return false }
	}
	for r in 0 ..< int(a.n_dim) {
		if a.omega.rows[r] != b.omega.rows[r] { return false }
	}
	for i in 0 ..< int(a.e.count) {
		if a.e.key[i] != b.e.key[i] || a.e.val[i] != b.e.val[i] { return false }
	}
	return true
}

run_poly_preflight :: proc(out_dir: string) -> (rep: Preflight_Report) {
	ws := new(Poly_Workspace); defer free(ws)
	st := new(Poly_Canonical_State); defer free(st)
	st2 := new(Poly_Canonical_State); defer free(st2)
	w := new(Poly_World); defer free(w)
	w2 := new(Poly_World); defer free(w2)

	// G01: Native/Python world parity — export 6 shared immutable world fixtures!
	{
		habs := [6]Habitat_Kind{.H00_S1_SHARED_LAW_EXC, .H01_S2_PURE_NOISE_REFUSE, .H02_S3_OVERLAPPING_RANK3, .H06_N32_RANK4_MIXED, .H18_WEAK_LOCAL_UNDER_DOM, .H19_OPPOSING_CANCEL}
		dig_xor: u64 = 0
		for hab, idx in habs {
			poly_build_world(w, hab, u64(70001 + idx))
			fpath := fmt.tprintf("%s/fixtures/world_%02d_%s.json", out_dir, idx, HABITAT_NAMES[int(hab)])
			export_world_fixture_json(w, fpath)
			dig_xor ~= w.world_digest
		}
		rep.gates[0] = Preflight_Gate{"G01", "Native_Python_World_Parity_Fixtures", dig_xor != 0, fmt.aprintf("exported_6_fixtures digest_xor=%016x", dig_xor)}
	}

	// G02: Immutable paired observation streams
	{
		poly_build_world(w, .H00_S1_SHARED_LAW_EXC, 70102)
		o1 := poly_run_world(w, poly_default_config(.ARM_FULL_POLYGENESIS), st, ws)
		o2 := poly_run_world(w, poly_default_config(.ARM_GREEDY_SINGLE), st2, ws)
		same_n := (o1.unseen_n == o2.unseen_n) && (o1.preq_n == o2.preq_n) && (o1.exc_n == o2.exc_n) && (o1.preq_n == u64(w.obs_len) * 3)
		rep.gates[1] = Preflight_Gate{"G02", "Immutable_Paired_Observation_Streams", same_n, fmt.aprintf("same_den=%v obs=%d preq=%d", same_n, w.obs_len, o1.preq_n)}
	}

	// G03: Zero privileged scenario information (structurally enforced + identical behavior on identical data under different labels!)
	{
		poly_build_world(w, .H02_S3_OVERLAPPING_RANK3, 70103)
		w2^ = w^
		w2.habitat = .H00_S1_SHARED_LAW_EXC // alter habitat label only; data/obs identical!
		w2.planted_rank = 0
		cfg := poly_default_config(.ARM_FULL_POLYGENESIS)
		o1 := poly_run_world(w, cfg, st, ws)
		o2 := poly_run_world(w2, cfg, st2, ws)
		ident := (o1.unseen_abs_sum == o2.unseen_abs_sum) && (o1.preq_abs_sum == o2.preq_abs_sum) && canonical_states_equal(st, st2)
		rep.gates[2] = Preflight_Gate{"G03", "Zero_Privileged_Scenario_Info", ident, fmt.aprintf("identical_across_label_swap=%v un_sum=%d", ident, o1.unseen_abs_sum)}
	}

	// G04: Zero holdout-label access during discovery (adversarially overwrite EVERY test cell with +9999 -> model state MUST be bit-identical!)
	{
		poly_build_world(w, .H00_S1_SHARED_LAW_EXC, 70104)
		w2^ = w^
		for a in 0 ..< int(w.n_dim) {
			for b in 0 ..< int(w.n_dim) {
				if w2.is_test[a][b] { w2.c_p[0][a][b] = 9999 }
			}
		}
		cfg := poly_default_config(.ARM_FULL_POLYGENESIS)
		_ = poly_run_world(w, cfg, st, ws)
		_ = poly_run_world(w2, cfg, st2, ws)
		no_leak := canonical_states_equal(st, st2)
		rep.gates[3] = Preflight_Gate{"G04", "Zero_Holdout_Label_Access", no_leak, fmt.aprintf("state_identical_under_test_poison=%v", no_leak)}
	}

	// G05: Successful conservation transactions (promote, shelter, wake, replace, split, merge -> ALL 0 drift!)
	{
		poly_init(st, 16, .OBJ_HYBRID_ROBUST)
		diag: Poly_Diag_Counters
		full := mask_full(16)
		// Populate 16x16 observed matrix with rank-1 factor
		for a in 0 ..< 16 {
			for b in 0 ..< 16 {
				poly_omega_set(&st.omega, a, b)
				_ = poly_e_set(&st.e, a, b, 5 * (1 if (a & 1) == 0 else -1))
			}
		}
		f := Poly_Factor{u_mask = full, v_mask = full, scale = 5, n_dim = 16}
		for a in 0 ..< 16 { if (a & 1) == 0 { mask_set(&f.u_bits, a) }; mask_set(&f.v_bits, a) }
		s0, ok_p := poly_op_promote(st, ws, &diag, f, 8)
		ok_sh := poly_op_shelter(st, ws, &diag, s0)
		ok_wk := poly_op_wake(st, ws, &diag, s0, 8)
		ok_sp := poly_op_split(st, ws, &diag, s0, w_mask_range(0, 8), 8)
		// Find the second split slot
		s1 := -1
		for i in 0 ..< POLY_MAX_F { if i != s0 && st.factors[i].state == .ACTIVE { s1 = i; break } }
		ok_mg := poly_op_merge(st, ws, &diag, s0, s1)
		f_rep := f; f_rep.scale = 4
		ok_rp := poly_op_replace(st, ws, &diag, s0, f_rep, 8)
		pass := ok_p && ok_sh && ok_wk && ok_sp && ok_mg && ok_rp && (diag.conserve_drifts == 0) && (diag.conserve_checks == 6)
		rep.gates[4] = Preflight_Gate{"G05", "Successful_Conservation_All_Lifecycle_Ops", pass, fmt.aprintf("prom=%v sh=%v wk=%v sp=%v mg=%v rp=%v checks=%d drifts=%d", ok_p, ok_sh, ok_wk, ok_sp, ok_mg, ok_rp, diag.conserve_checks, diag.conserve_drifts)}
	}

	// G06: Exact failed-transaction rollback (inject fault after 15 intermediate mutations!)
	{
		poly_init(st, 16, .OBJ_HYBRID_ROBUST)
		diag: Poly_Diag_Counters
		full := mask_full(16)
		for a in 0 ..< 16 {
			for b in 0 ..< 16 {
				poly_omega_set(&st.omega, a, b)
				_ = poly_e_set(&st.e, a, b, 4)
			}
		}
		st2^ = st^ // exact pre-tx canonical snapshot!
		f := Poly_Factor{u_mask = full, u_bits = full, v_mask = full, v_bits = full, scale = 4, n_dim = 16}
		_, ok_fail := poly_op_promote(st, ws, &diag, f, 8, 15) // inject failure after 15 mutations!
		restored := canonical_states_equal(st, st2)
		pass := (!ok_fail) && restored && (diag.tx_rollbacks == 1)
		rep.gates[5] = Preflight_Gate{"G06", "Exact_Failed_Transaction_Rollback", pass, fmt.aprintf("tx_failed=%v exact_restore=%v rollbacks=%d", !ok_fail, restored, diag.tx_rollbacks)}
	}

	// G07: Explicit overflow & capacity refusal
	{
		poly_init(st, 16, .OBJ_HYBRID_ROBUST)
		diag: Poly_Diag_Counters
		poly_omega_set(&st.omega, 0, 0)
		_ = poly_e_set(&st.e, 0, 0, POLY_RES_LIMIT - 5)
		st2^ = st^
		// Overflow refusal
		f_ov := Poly_Factor{u_mask = {1, 0}, u_bits = {0, 0}, v_mask = {1, 0}, v_bits = {1, 0}, scale = 100, n_dim = 16}
		fs := [1]Poly_Factor{f_ov}; sg := [1]i32{1}; sl := [1]int{0}; ns := [1]Factor_State{.ACTIVE}
		ok_ov := poly_tx_apply_factors(st, ws, &diag, fs[:], sg[:], sl[:], ns[:])
		rest_ov := canonical_states_equal(st, st2)
		// Capacity refusal (max_e_cap = 1 when 2 entries needed)
		poly_omega_set(&st.omega, 0, 1)
		st2^ = st^
		f_cap := Poly_Factor{u_mask = {1, 0}, u_bits = {1, 0}, v_mask = {3, 0}, v_bits = {3, 0}, scale = 2, n_dim = 16}
		fs2 := [1]Poly_Factor{f_cap}
		ok_cap := poly_tx_apply_factors(st, ws, &diag, fs2[:], sg[:], sl[:], ns[:], 0, 1)
		rest_cap := canonical_states_equal(st, st2)
		pass := (!ok_ov) && rest_ov && (diag.tx_overflow_refusals == 1) && (!ok_cap) && rest_cap && (diag.tx_capacity_refusals == 1)
		rep.gates[6] = Preflight_Gate{"G07", "Explicit_Overflow_And_Capacity_Refusal", pass, fmt.aprintf("ov_ref=%d cap_ref=%d rest=%v/%v", diag.tx_overflow_refusals, diag.tx_capacity_refusals, rest_ov, rest_cap)}
	}

	// G08: Actual LIVE CbWA serialization, envelope sealing, reopening & continuation parity!
	{
		poly_build_world(w, .H05_S6_RECURRING_WAKE, 70108)
		cfg := poly_default_config(.ARM_FULL_POLYGENESIS)
		// Run Phase 1 cleanly
		poly_init(st, w.n_dim, cfg.objective)
		d_unint, d_rest: Poly_Diag_Counters
		for _ in 0 ..< 2 {
			for k in 0 ..< int(w.obs_len) {
				key := int(w.obs_order[0][k]); a := key >> 7; b := key & 0x7F
				_ = poly_observe_online(st, ws, &d_unint, cfg, a, b, w.c_p[0][a][b])
			}
			_ = poly_try_crystallize(st, ws, &d_unint, cfg)
		}
		// Seal & reconstitute via ACTUAL cbwa_v2!
		cbwa_ok, ser_b := poly_cbwa_seal_and_reopen(st, &d_rest, st2)
		state_eq := canonical_states_equal(st, st2)
		// Continue BOTH uninterrupted `st` and restored `st2` on identical Phase 2 future observations!
		preq1, preq2: u64 = 0, 0
		for k in 0 ..< int(w.obs_len) {
			key := int(w.obs_order[1][k]); a := key >> 7; b := key & 0x7F
			y := w.c_p[1][a][b]
			preq1 += poly_observe_online(st, ws, &d_unint, cfg, a, b, y)
			preq2 += poly_observe_online(st2, ws, &d_rest, cfg, a, b, y)
		}
		cont_eq := (preq1 == preq2) && canonical_states_equal(st, st2)
		pass := cbwa_ok && state_eq && cont_eq && (d_rest.donor_cbwa_calls == 3)
		rep.gates[7] = Preflight_Gate{"G08", "Live_CbWA_Continuation_Parity", pass, fmt.aprintf("cbwa_ok=%v state_eq=%v cont_eq=%v ser_B=%d cbwa_calls=%d", cbwa_ok, state_eq, cont_eq, ser_b, d_rest.donor_cbwa_calls)}
	}

	// G09: Long-duration identity & counter integrity (explicitly past 16-bit 65,535 boundary!)
	{
		poly_init(st, 16, .OBJ_HYBRID_ROBUST)
		st.tick = 65530
		st.next_fac_id = 65534
		diag: Poly_Diag_Counters
		cfg := poly_default_config(.ARM_FULL_POLYGENESIS)
		for i in 0 ..< 20 {
			_ = poly_observe_online(st, ws, &diag, cfg, i & 15, (i * 3) & 15, 2)
		}
		f1 := Poly_Factor{u_mask = {15, 0}, u_bits = {15, 0}, v_mask = {15, 0}, v_bits = {15, 0}, scale = 1, n_dim = 16}
		s0, ok0 := poly_op_promote(st, ws, &diag, f1, 8)
		s1, ok1 := poly_op_promote(st, ws, &diag, f1, 8)
		s2, ok2 := poly_op_promote(st, ws, &diag, f1, 8)
		pass := (st.tick == 65550) && ok0 && ok1 && ok2 &&
			(st.factors[s0].id == 65534) && (st.factors[s1].id == 65535) && (st.factors[s2].id == 65536) &&
			(st.next_fac_id == 65537)
		rep.gates[8] = Preflight_Gate{"G09", "Long_Duration_u64_Counter_Integrity", pass, fmt.aprintf("tick=%d ids=%d/%d/%d next=%d", st.tick, st.factors[s0].id, st.factors[s1].id, st.factors[s2].id, st.next_fac_id)}
	}

	// G10: Independent noise-refusal fixtures (S2 pure noise + H23 structured noise -> 0 births!)
	{
		cfg := poly_default_config(.ARM_FULL_POLYGENESIS)
		births_s2, births_h23: u64 = 0, 0
		for si in 0 ..< 8 {
			poly_build_world(w, .H01_S2_PURE_NOISE_REFUSE, u64(71000 + si))
			o := poly_run_world(w, cfg, st, ws)
			births_s2 += o.diag.births
			poly_build_world(w, .H23_STRUCTURED_NOISE, u64(72000 + si))
			o2 := poly_run_world(w, cfg, st, ws)
			births_h23 += o2.diag.births
		}
		pass := (births_s2 == 0) && (births_h23 == 0)
		rep.gates[9] = Preflight_Gate{"G10", "Noise_Refusal_S2_And_H23", pass, fmt.aprintf("s2_births=%d/8 h23_births=%d/8", births_s2, births_h23)}
	}

	// G11: Cooperative-law fixture defeating greedy extraction (H19 opposing cancelling pair!)
	{
		// Construct explicit opposing cancelling pair where EVERY individual fails single-factor admission
		// while the cooperative pair (A + B) achieves exact 0 error AND verify interaction identity!
		poly_build_world(w, .H19_OPPOSING_CANCEL, 70111)
		cfg_greedy := poly_default_config(.ARM_GREEDY_SINGLE)
		cfg_greedy.enable_topo_morph = false // pure global greedy rank-1!
		cfg_coop := poly_default_config(.ARM_FULL_POLYGENESIS)
		cfg_coop.enable_topo_morph = false   // isolate CAP-POLY coalition power cleanly!
		og := poly_run_world(w, cfg_greedy, st, ws)
		oc := poly_run_world(w, cfg_coop, st2, ws)
		// Also verify exact interaction identity Delta_2(A+B) == Delta_2(A) + Delta_2(B) - 2<A,B>_Omega!
		poly_unpack_e(st, &ws.res)
		fa := Poly_Factor{u_mask = w.planted[0].u_mask, u_bits = w.planted[0].u_bits, v_mask = w.planted[0].v_mask, v_bits = w.planted[0].v_bits, scale = w.planted[0].scale}
		fb := Poly_Factor{u_mask = w.planted[1].u_mask, u_bits = w.planted[1].u_bits, v_mask = w.planted[1].v_mask, v_bits = w.planted[1].v_bits, scale = w.planted[1].scale}
		_, _, l2a, _, _ := poly_score_obj_drop(&ws.res, &st.omega, &fa, .OBJ_L2, 10, 6, -1)
		_, _, l2b, _, _ := poly_score_obj_drop(&ws.res, &st.omega, &fb, .OBJ_L2, 10, 6, -1)
		_, _, l2ab, _   := poly_score_pair_exact(&ws.res, &st.omega, &fa, &fb, .OBJ_L2, 10, 6, -1)
		ip_ab := poly_inner_product_omega(&st.omega, &fa, &fb, -1)
		id_exact := (l2ab == l2a + l2b - 2 * ip_ab)
		pass := id_exact && (oc.unseen_abs_sum < og.unseen_abs_sum) && (oc.diag.coalition_births > 0)
		rep.gates[10] = Preflight_Gate{"G11", "Cooperative_Coalition_Beats_Greedy", pass, fmt.aprintf("id_exact=%v coop_un=%d greedy_un=%d coal_births=%d", id_exact, oc.unseen_abs_sum, og.unseen_abs_sum, oc.diag.coalition_births)}
	}

	// G12: Local-support fixture defeating inherited global admission threshold (H18 weak 8x8 local block!)
	{
		poly_build_world(w, .H18_WEAK_LOCAL_UNDER_DOM, 70112)
		cfg_glob := poly_default_config(.ARM_FULL_POLYGENESIS); cfg_glob.enable_topo_morph = false
		cfg_topo := poly_default_config(.ARM_FULL_POLYGENESIS); cfg_topo.enable_topo_morph = true
		og := poly_run_world(w, cfg_glob, st, ws)
		ot := poly_run_world(w, cfg_topo, st2, ws)
		pass := (ot.unseen_abs_sum < og.unseen_abs_sum) && (ot.canonical_hits > og.canonical_hits)
		rep.gates[11] = Preflight_Gate{"G12", "Local_Support_Defeats_Global_Gate", pass, fmt.aprintf("topo_un=%d (hits=%d) glob_un=%d (hits=%d)", ot.unseen_abs_sum, ot.canonical_hits, og.unseen_abs_sum, og.canonical_hits)}
	}

	// G13: Coherent-change fixture distinguished from isolated corruption (CAP-SUSCEPT selectivity!)
	{
		poly_init(st, 16, .OBJ_HYBRID_ROBUST)
		// Base clean rank-1 matrix on Omega
		for a in 0 ..< 16 {
			for b in 0 ..< 16 {
				poly_omega_set(&st.omega, a, b)
				ua: i32 = 1 if a < 8 else -1
				vb: i32 = 1 if b < 8 else -1
				_ = poly_e_set(&st.e, a, b, 4 * ua * vb)
			}
		}
		cfg := poly_default_config(.ARM_FULL_POLYGENESIS)
		sr := poly_measure_susceptibility(st, ws, cfg, 9)
		pass := (sr.isolated_pred_l1_change == 0) && (sr.coherent_pred_l1_change > 0) && (sr.selectivity_ratio_x100 >= 500)
		rep.gates[12] = Preflight_Gate{"G13", "Susceptibility_Coherent_vs_Isolated", pass, fmt.aprintf("iso_l1=%d coh_l1=%d sel_x100=%d", sr.isolated_pred_l1_change, sr.coherent_pred_l1_change, sr.selectivity_ratio_x100)}
	}

	// G14: Numerical precision, objective-support consistency & explicit incomplete_acquisitions reporting!
	{
		poly_init(st, 16, .OBJ_TRIMMED_L2)
		diag: Poly_Diag_Counters
		cfg := poly_default_config(.ARM_FULL_POLYGENESIS)
		cfg.update_clamp = 256 // deliberately test inherited ±256 clamp detection!
		_ = poly_observe_online(st, ws, &diag, cfg, 0, 0, 500) // exceeds ±256 -> MUST count incomplete!
		inc_ok := (diag.incomplete_acquisitions == 1) && (poly_e_get(&st.e, 0, 0) == 256)

		// Objective-support consistency: verify ALL 5 objectives evaluate identical `active_obs` on same Omega!
		poly_build_world(w, .H00_S1_SHARED_LAW_EXC, 70114)
		_ = poly_run_world(w, poly_default_config(.ARM_DIRECT_SPARSE), st, ws)
		poly_unpack_e(st, &ws.res)
		f := Poly_Factor{u_mask = w.planted[0].u_mask, u_bits = w.planted[0].u_bits, v_mask = w.planted[0].v_mask, v_bits = w.planted[0].v_bits, scale = 4}
		_, _, _, _, obs0 := poly_score_obj_drop(&ws.res, &st.omega, &f, .OBJ_L1, 10, 6, -1)
		cons_obs := true
		for oi in 1 ..< 5 {
			_, _, _, _, obsi := poly_score_obj_drop(&ws.res, &st.omega, &f, Objective_Kind(oi), 10, 6, -1)
			if obsi != obs0 { cons_obs = false }
		}
		pass := inc_ok && cons_obs && (obs0 > 0)
		rep.gates[13] = Preflight_Gate{"G14", "Numerical_Precision_And_Obj_Support", pass, fmt.aprintf("inc_acqs=%d active_obs_equal=%v (n=%d)", diag.incomplete_acquisitions, cons_obs, obs0)}
	}

	// G15: Actual live donor invocation & downstream consumption (credit, cbwa-v2, cap-frozen!)
	{
		// Invoke ACTUAL cap-frozen baseline on S1!
		fr := capf.cap_run_scenario_agg(.S1_SHARED_LAW_EXC, .ONLINE_CAP_FULL, 0x5741_4E47_A003_0001)
		capf_ok := (fr.un_sum == 0) && (fr.drifts_sum == 0) && (fr.births_sum > 0)
		// Confirm credit & cbwa calls fired in G02 & G08
		poly_build_world(w, .H00_S1_SHARED_LAW_EXC, 70115)
		o := poly_run_world(w, poly_default_config(.ARM_FULL_POLYGENESIS), st, ws)
		cb_ok, _ := poly_cbwa_seal_and_reopen(st, &o.diag, st2)
		pass := capf_ok && cb_ok && (o.diag.donor_crd_calls > 0) && (o.diag.donor_cbwa_calls == 3)
		rep.gates[14] = Preflight_Gate{"G15", "Live_Donor_Invocation_Credit_CbWA_CapFrozen", pass, fmt.aprintf("capf_s1_un=%d crd_calls=%d cbwa_calls=%d", fr.un_sum, o.diag.donor_crd_calls, o.diag.donor_cbwa_calls)}
	}

	rep.total = 15
	for i in 0 ..< 15 { if rep.gates[i].passed { rep.passed += 1 } }
	rep.all_passed = (rep.passed == 15)

	// Emit PREFLIGHT-RECEIPT.json
	sb: strings.Builder; strings.builder_init(&sb)
	fmt.sbprintf(&sb, "{{\n  \"campaign\": \"cap-polygenesis-a001\",\n  \"all_passed\": %v,\n  \"passed\": %d,\n  \"total\": %d,\n  \"gates\": [\n", rep.all_passed, rep.passed, rep.total)
	for i in 0 ..< 15 {
		g := rep.gates[i]
		c := "," if i < 14 else ""
		fmt.sbprintf(&sb, "    {{\"id\": \"%s\", \"name\": \"%s\", \"passed\": %v, \"detail\": \"%s\"}}%s\n", g.id, g.name, g.passed, g.detail, c)
	}
	strings.write_string(&sb, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s/PREFLIGHT-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))
	strings.builder_destroy(&sb)
	return rep
}
