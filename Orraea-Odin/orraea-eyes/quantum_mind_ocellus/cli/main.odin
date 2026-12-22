package main

import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import qm "../src"
import abi "../../ocellus_abi_v2"

// ============================================================================
// CLI for quantum_mind_ocellus (a001):
//   --functional <out.json>     Deterministic zero-timestamp receipt (byte-identical double run)
//   --bench <mode> <iters>      Isolated microbench mode for run-qm-g6.ps1
// ============================================================================

write_functional_receipt :: proc(out_path: string) -> bool {
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	// QM-G1: Random F2 sweep (deterministic seed) + exact split costs
	rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
		x := s^
		x = x ~ (x >> 12)
		x = x ~ (x << 25)
		x = x ~ (x >> 27)
		s^ = x
		return x * 0x2545_f491_4f6c_dd1d
	}
	st: u64 = 0x2026_1221_cafe_babe
	unsat_checked := 0
	mus_ok := 0
	mus_fail := 0
	raw_nonmin := 0
	for _ in 0 ..< 300 {
		rows: [10]u64
		rhs:  [10]u8
		for i in 0 ..< 10 {
			rows[i] = (rng_next(&st) % 63) + 1
			rhs[i] = u8(rng_next(&st) & 1)
		}
		res := qm.gf2_solve_or_dual(rows[:], rhs[:])
		if res.status == .UNSAT {
			unsat_checked += 1
			mus := qm.minimize_dual_core(rows[:], rhs[:], res.dual_mask)
			if mus != res.dual_mask {
				raw_nonmin += 1
			}
			if qm.is_dual_irreducible(rows[:], rhs[:], mus) {
				mus_ok += 1
			} else {
				mus_fail += 1
			}
		}
	}

	sp := qm.make_specker_triangle_system()
	pm, pm_ops := qm.make_peres_mermin_system()
	star, star_ops := qm.make_mermin_ghz_star_system()
	sh_rows := [5]u64{0b0011, 0b0110, 0b0101, 0b1001, 0b1100}
	sh_rhs  := [5]u8{0, 0, 1, 0, 0}
	dj_rows := [6]u64{0b000011, 0b000110, 0b000101, 0b011000, 0b110000, 0b101000}
	dj_rhs  := [6]u8{0, 0, 1, 0, 0, 1}
	c_sp, _ := qm.min_context_splits(sp.rows[:3], sp.rhs[:3])
	c_sh, m_sh := qm.min_context_splits(sh_rows[:], sh_rhs[:])
	c_dj, _ := qm.min_context_splits(dj_rows[:], dj_rhs[:])
	c_pm, _ := qm.min_context_splits(pm.rows[:6], pm.rhs[:6])
	c_st, _ := qm.min_context_splits(star.rows[:5], star.rhs[:5])

	// QM-G2: CF values & Hoeffding Monte Carlo
	asym_sat := [6]f64{0.98, 0.95, 0.99, 0.92, 0.97, 0.96}
	sh_1000  := [6]u32{1000, 1000, 1000, 1000, 1000, 1000}
	cf_pm_asym, _, _, _ := qm.dual_core_cf_lower(asym_sat[:], sh_1000[:], 0b111111, 6)
	hardy_sat := [4]f64{8.0 / 12.0, 9.0 / 12.0, 9.0 / 12.0, 1.0}
	cf_hardy, _, _, _ := qm.dual_core_cf_lower(hardy_sat[:], sh_1000[:4], 0b1111, 4)
	p1 := 1.0 / math.sqrt(f64(5.0))
	kcbs_sat := [5]f64{2.0 * p1, 2.0 * p1, 2.0 * p1, 2.0 * p1, 2.0 * p1}
	cf_kcbs, _, _, _ := qm.dual_core_cf_lower(kcbs_sat[:], sh_1000[:5], 0b11111, 5)
	sh_500 := [6]u32{500, 500, 500, 500, 500, 500}
	eps_pm500, _ := qm.joint_hoeffding_eps_hi(sh_500[:], 0b111111, 6)

	pm_sig := pm
	pm_sig.nd_max_drift = 0.60
	pm_causal := pm
	pm_causal.causal_order_edge = true
	pm_causal.causal_drift = 0.25
	pm_hist := pm
	pm_hist.has_history_tags = true
	for i in 0 ..< 5 {
		pm_hist.history_id[i] = 1
	}
	pm_hist.history_id[5] = 2
	pm_noisy := pm
	for i in 0 ..< 6 {
		pm_noisy.sat_lo[i] = 0.85
		pm_noisy.shots[i] = 200
	}
	cl := qm.Context_System_64{n_vars = 3, n_ctx = 3, nd_tol = 0.02}
	cl.rows[0] = 0b011; cl.rows[1] = 0b110; cl.rows[2] = 0b101
	for i in 0 ..< 3 {
		cl.sat_lo[i] = 1.0; cl.sat_hi[i] = 1.0; cl.shots[i] = 500
	}

	// QM-G3: Cech H^1
	cons_rows := [3]u64{0b011, 0b110, 0b101}
	cons_rhs  := [3]u8{0, 0, 0}
	ch3 := [3]u64{0b001, 0b010, 0b100}
	gs: u64 = 0x77_2026_1221
	fake_alarms := 0
	for _ in 0 ..< 100 {
		g := [3]u64{rng_next(&gs), rng_next(&gs), rng_next(&gs)}
		rr := qm.cech_atlas_gluing_check(cons_rows[:], cons_rhs[:], ch3[:], g[:])
		if !rr.valid || rr.gluing_status != .SAT {
			fake_alarms += 1
		}
	}
	sp_h1 := qm.cech_atlas_gluing_check(sp.rows[:3], sp.rhs[:3], ch3[:])

	// QM-G4: Exhaustive 4,096 2-qubit Weyl ops checksum (cross-checked in Python!)
	weyl_mul_xor: u64 = 0
	weyl_comm_count := 0
	weyl_herm_count := 0
	for x1 in u64(0) ..< 4 {
		for z1 in u64(0) ..< 4 {
			for p1_i in u8(0) ..< 4 {
				a := qm.Weyl_Pauli{x = x1, z = z1, phase = p1_i}
				if qm.weyl_is_hermitian_involution(a) {
					weyl_herm_count += 1
				}
				for x2 in u64(0) ..< 4 {
					for z2 in u64(0) ..< 4 {
						for p2_i in u8(0) ..< 4 {
							b_op := qm.Weyl_Pauli{x = x2, z = z2, phase = p2_i}
							c := qm.weyl_mul(a, b_op)
							idx := ((x1 << 10) | (z1 << 8) | (u64(p1_i) << 6) | (x2 << 4) | (z2 << 2) | u64(p2_i))
							weyl_mul_xor ~= ((c.x << 4) | (c.z << 2) | u64(c.phase)) * (idx + 1)
							if qm.weyl_commutes(a, b_op) {
								weyl_comm_count += 1
							}
						}
					}
				}
			}
		}
	}

	synth_ops: [9]qm.Weyl_Pauli
	synth_ok, synth_nodes := qm.synthesize_2qubit_pauli_lift(9, pm.rows[:6], pm.rhs[:6], synth_ops[:])
	_, sq_sp := qm.classify_thinking_ladder(&sp)
	_, sq_pm := qm.classify_thinking_ladder(&pm, pm_ops[:])
	_, sq_st := qm.classify_thinking_ladder(&star, star_ops[:])

	// QM-G5: Cold-H a007 ANAMNESIS
	cold_dir := "C:/orraea-odin-target/orraea-eyes/quantum-mind-ocellus/a001/cold-h-anamnesis"
	an := qm.run_cbwa_anamnesis_protocol(cold_dir)
	tr_pm := qm.triage_context_system(&pm)
	causal := abi.Causal_Stamp{source_epoch = 7, available_epoch = 7, origin_root = 0x55AA}
	action := abi.Probe_Action{probe_cost = 13, is_perturbing = false, consult_region_r = 0x3F}
	abi_r, abi_ok := qm.emit_quantum_mind_receipt(10, 20, tr_pm, causal, action)

	fmt.sbprintf(&b, "{{\n")
	fmt.sbprintf(&b, "  \"schema\": \"QUANTUM-MIND-OCELLUS-A001-FUNCTIONAL-RECEIPT-V01\",\n")
	fmt.sbprintf(&b, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	fmt.sbprintf(&b, "  \"attempt\": \"quantum-mind-ocellus-a001\",\n")
	fmt.sbprintf(&b, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&b, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&b, "  \"g1_f2\": {{\n")
	fmt.sbprintf(&b, "    \"random_systems\": 300,\n")
	fmt.sbprintf(&b, "    \"unsat_checked\": %d,\n", unsat_checked)
	fmt.sbprintf(&b, "    \"raw_nonminimal_caught\": %d,\n", raw_nonmin)
	fmt.sbprintf(&b, "    \"mus_irreducible_ok\": %d,\n", mus_ok)
	fmt.sbprintf(&b, "    \"mus_failed\": %d,\n", mus_fail)
	fmt.sbprintf(&b, "    \"min_splits_specker\": %d,\n", c_sp)
	fmt.sbprintf(&b, "    \"min_splits_shared2\": %d,\n", c_sh)
	fmt.sbprintf(&b, "    \"min_splits_shared2_mask\": %d,\n", m_sh)
	fmt.sbprintf(&b, "    \"min_splits_disjoint2\": %d,\n", c_dj)
	fmt.sbprintf(&b, "    \"min_splits_peres_mermin\": %d,\n", c_pm)
	fmt.sbprintf(&b, "    \"min_splits_mermin_star\": %d\n", c_st)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g2_triage_cf\": {{\n")
	fmt.sbprintf(&b, "    \"verdict_classical\": \"%v\",\n", qm.triage_context_system(&cl).verdict)
	fmt.sbprintf(&b, "    \"verdict_causal_drift\": \"%v\",\n", qm.triage_context_system(&pm_causal).verdict)
	fmt.sbprintf(&b, "    \"verdict_signaling\": \"%v\",\n", qm.triage_context_system(&pm_sig).verdict)
	fmt.sbprintf(&b, "    \"verdict_hidden_history\": \"%v\",\n", qm.triage_context_system(&pm_hist).verdict)
	fmt.sbprintf(&b, "    \"verdict_noisy_classical\": \"%v\",\n", qm.triage_context_system(&pm_noisy).verdict)
	fmt.sbprintf(&b, "    \"verdict_certified_pm\": \"%v\",\n", tr_pm.verdict)
	fmt.sbprintf(&b, "    \"verdict_lossy_refused\": \"%v\",\n", qm.triage_context_system(&pm, true).verdict)
	fmt.sbprintf(&b, "    \"cf_pm_asym\": %.15f,\n", cf_pm_asym)
	fmt.sbprintf(&b, "    \"cf_hardy\": %.15f,\n", cf_hardy)
	fmt.sbprintf(&b, "    \"cf_kcbs\": %.15f,\n", cf_kcbs)
	fmt.sbprintf(&b, "    \"half_ln_1e4_bits\": \"0x%016x\",\n", qm.HALF_LN_1E4_BITS)
	fmt.sbprintf(&b, "    \"eps_joint_pm_n500\": %.15f\n", eps_pm500)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g3_cech_h1\": {{\n")
	fmt.sbprintf(&b, "    \"gauge_shifts_tested\": 100,\n")
	fmt.sbprintf(&b, "    \"fake_coboundary_alarms\": %d,\n", fake_alarms)
	fmt.sbprintf(&b, "    \"specker_h1_status\": \"%v\",\n", sp_h1.gluing_status)
	fmt.sbprintf(&b, "    \"specker_dual_mask\": %d\n", sp_h1.dual_gluing_mask)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g4_weyl_ladder\": {{\n")
	fmt.sbprintf(&b, "    \"weyl_pairs_checked\": 4096,\n")
	fmt.sbprintf(&b, "    \"weyl_mul_xor_checksum\": %d,\n", weyl_mul_xor)
	fmt.sbprintf(&b, "    \"weyl_comm_count\": %d,\n", weyl_comm_count)
	fmt.sbprintf(&b, "    \"weyl_herm_count\": %d,\n", weyl_herm_count)
	fmt.sbprintf(&b, "    \"pm_lift_ok\": %v,\n", qm.verify_pauli_lift(pm_ops[:], pm.rows[:6], pm.rhs[:6]).ok)
	fmt.sbprintf(&b, "    \"star_lift_ok\": %v,\n", qm.verify_pauli_lift(star_ops[:], star.rows[:5], star.rhs[:5]).ok)
	fmt.sbprintf(&b, "    \"auto_synth_pm_ok\": %v,\n", synth_ok)
	fmt.sbprintf(&b, "    \"auto_synth_pm_nodes\": %d,\n", synth_nodes)
	fmt.sbprintf(&b, "    \"specker_super_quantum\": %v,\n", sq_sp.no_lift_proven)
	fmt.sbprintf(&b, "    \"pm_super_quantum\": %v,\n", sq_pm.no_lift_proven)
	fmt.sbprintf(&b, "    \"pm_noncomm_pair\": [%d, %d],\n", sq_pm.witness_u, sq_pm.witness_v)
	fmt.sbprintf(&b, "    \"star_super_quantum\": %v,\n", sq_st.no_lift_proven)
	fmt.sbprintf(&b, "    \"star_noncomm_pair\": [%d, %d]\n", sq_st.witness_u, sq_st.witness_v)
	fmt.sbprintf(&b, "  }},\n")
	fmt.sbprintf(&b, "  \"g5_anamnesis\": {{\n")
	fmt.sbprintf(&b, "    \"lossy_refused\": %v,\n", an.lossy_refused)
	fmt.sbprintf(&b, "    \"marginal_collapsed_to_half\": %v,\n", an.marginal_collapsed_to_half)
	fmt.sbprintf(&b, "    \"envelope_handoff_ok\": %v,\n", an.envelope_handoff_ok)
	fmt.sbprintf(&b, "    \"cold_h_opened\": %v,\n", an.cold_h_opened)
	fmt.sbprintf(&b, "    \"reopen_payload_bytes\": %d,\n", an.reopen_payload_bytes)
	fmt.sbprintf(&b, "    \"chunks_total\": %d,\n", an.chunks_total)
	fmt.sbprintf(&b, "    \"chunks_read\": %d,\n", an.chunks_read)
	fmt.sbprintf(&b, "    \"chunks_skipped\": %d,\n", an.chunks_skipped)
	fmt.sbprintf(&b, "    \"episodes_reconstituted\": %d,\n", an.episodes_reconstituted)
	fmt.sbprintf(&b, "    \"episodes_verified_lifted\": %d,\n", an.episodes_verified_lifted)
	fmt.sbprintf(&b, "    \"episodes_failed_lifted\": %d,\n", an.episodes_failed_lifted)
	fmt.sbprintf(&b, "    \"proposer_accepted\": %v,\n", an.proposer_accepted)
	fmt.sbprintf(&b, "    \"radius_allowed_committed\": %v,\n", an.radius_allowed_committed)
	fmt.sbprintf(&b, "    \"radius_blocked_secret\": %v,\n", an.radius_blocked_secret)
	fmt.sbprintf(&b, "    \"radius_blocked_exceeded\": %v,\n", an.radius_blocked_exceeded)
	fmt.sbprintf(&b, "    \"zero_copy_cbwa_ok\": %v,\n", an.zero_copy_cbwa_ok)
	fmt.sbprintf(&b, "    \"abi_v2_receipt_ok\": %v,\n", abi_ok)
	fmt.sbprintf(&b, "    \"abi_v2_ocellus_kind\": %d,\n", u8(abi_r.ocellus))
	fmt.sbprintf(&b, "    \"abi_v2_belnap\": \"%v\"\n", abi_r.belnap)
	fmt.sbprintf(&b, "  }}\n")
	fmt.sbprintf(&b, "}}\n")

	err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
	return err == nil
}

run_bench :: proc(mode: string, iters: int) -> bool {
	pm, pm_ops := qm.make_peres_mermin_system()
	sp := qm.make_specker_triangle_system()
	ch3 := [3]u64{0b001, 0b010, 0b100}
	samples := make([]f64, iters)
	defer delete(samples)
	sink: u64 = 0
	ops_per_iter := 1

	for i in 0 ..< iters {
		t0 := time.now()
		switch mode {
		case "F2_DUAL_CORE":
			ops_per_iter = 200
			for _ in 0 ..< 200 {
				r := qm.gf2_solve_or_dual(pm.rows[:6], pm.rhs[:6])
				sink ~= r.dual_mask
			}
		case "MIN_SPLITS":
			ops_per_iter = 50
			for _ in 0 ..< 50 {
				c, m := qm.min_context_splits(pm.rows[:6], pm.rhs[:6])
				sink ~= u64(c) ~ m
			}
		case "WEYL_VERIFY_PM":
			ops_per_iter = 200
			for _ in 0 ..< 200 {
				ok := qm.verify_pauli_lift(pm_ops[:], pm.rows[:6], pm.rhs[:6]).ok
				sink ~= u64(1) if ok else u64(0)
			}
		case "CECH_H1":
			ops_per_iter = 50
			for _ in 0 ..< 50 {
				rr := qm.cech_atlas_gluing_check(sp.rows[:3], sp.rhs[:3], ch3[:])
				sink ~= rr.dual_gluing_mask
			}
		case "AUTO_SYNTH_PM":
			ops_per_iter = 10
			out_o: [9]qm.Weyl_Pauli
			for _ in 0 ..< 10 {
				ok, n := qm.synthesize_2qubit_pauli_lift(9, pm.rows[:6], pm.rhs[:6], out_o[:])
				sink ~= n ~ (u64(1) if ok else u64(0))
			}
		case:
			return false
		}
		dt := time.duration_seconds(time.diff(t0, time.now())) * 1e6 / f64(ops_per_iter)
		samples[i] = dt
	}
	slice.sort(samples)
	p50 := samples[iters / 2]
	p95 := samples[(iters * 95) / 100]
	p99 := samples[(iters * 99) / 100]
	fmt.printf("{{\"mode\":\"%s\",\"iters\":%d,\"ops_per_iter\":%d,\"p50_us\":%.4f,\"p95_us\":%.4f,\"p99_us\":%.4f,\"sink\":%d}}\n",
		mode, iters, ops_per_iter, p50, p95, p99, sink)
	return true
}

main :: proc() {
	if len(os.args) < 3 {
		fmt.eprintln("usage: quantum_mind_ocellus --functional <out.json> | --bench <mode> <iters>")
		os.exit(2)
	}
	if os.args[1] == "--functional" {
		if !write_functional_receipt(os.args[2]) {
			fmt.eprintln("failed to write functional receipt")
			os.exit(1)
		}
		return
	}
	if os.args[1] == "--bench" && len(os.args) >= 4 {
		iters, ok := strconv.parse_int(os.args[3])
		if !ok || iters <= 0 {
			fmt.eprintln("invalid iters")
			os.exit(2)
		}
		if !run_bench(os.args[2], iters) {
			fmt.eprintln("unknown bench mode")
			os.exit(2)
		}
		return
	}
	fmt.eprintln("unknown flag")
	os.exit(2)
}
