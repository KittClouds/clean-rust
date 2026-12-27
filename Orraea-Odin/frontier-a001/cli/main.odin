package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import fr "../src"

write_arr_u32 :: proc(b: ^strings.Builder, a: []u32) {
	strings.write_byte(b, '[')
	for v, i in a {
		if i > 0 { strings.write_byte(b, ',') }
		fmt.sbprintf(b, "%d", v)
	}
	strings.write_byte(b, ']')
}

write_arr_i32 :: proc(b: ^strings.Builder, a: []i32) {
	strings.write_byte(b, '[')
	for v, i in a {
		if i > 0 { strings.write_byte(b, ',') }
		fmt.sbprintf(b, "%d", v)
	}
	strings.write_byte(b, ']')
}

build_json :: proc(f1: ^fr.F1_Report, f2: ^fr.F2_Report, f3: ^fr.F3_Report, det_ok: bool, origin_root: u64, total_ops: u64) -> string {
	b: strings.Builder
	strings.builder_init(&b)

	fmt.sbprintf(&b, "{{\"campaign\":\"frontier-v01\",\"attempt\":\"a001\",\"standing\":\"proposed\",\"qualification\":\"HOLD\",\"det_ok\":%v,\"origin_root\":\"0x%016x\",\"total_ops\":%d,",
		det_ok, origin_root, total_ops)

	// F1
	fmt.sbprintf(&b, "\"f1\":{{\"status\":%d,\"cfl_ok\":%v,\"silent_rest_ok\":%v,\"invented_cycle_ok\":%v,\"beats_all_controls\":%v,\"sym_locked_flat\":%v,\"arms\":[",
		f1.receipt.status, f1.cfl_ok, f1.silent_rest_ok, f1.invented_cycle_ok, f1.beats_all_controls, f1.sym_locked_flat)
	for a, i in f1.arms {
		if i > 0 { strings.write_byte(&b, ',') }
		fmt.sbprintf(&b, "{{\"name\":\"%s\",\"mass\":%d,\"top7\":%d,\"hot\":%d,\"max_cyc\":%d,\"cyc\":%v,\"rest\":%d,\"nc\":%d,\"g4\":%d,\"g8\":%d,\"g12\":%d,\"g16\":%d,\"g24\":%d,\"sep12\":%d,\"sep24\":%d,\"evals\":%d}}",
			a.name, a.total_k_mass, a.top7_k_mass, a.hot_edges, a.max_cycle_len, a.cycle_closed,
			a.wave_sum_postrest, a.neg_clamps, a.recall_gap4_pm, a.recall_gap8_pm, a.recall_gap12_pm,
			a.recall_gap16_pm, a.recall_gap24_pm, a.sep_gap12, a.sep_gap24, a.train_evals)
	}
	strings.write_string(&b, "],\"invented_k\":[")
	for r in 0 ..< fr.F1_N {
		if r > 0 { strings.write_byte(&b, ',') }
		write_arr_u32(&b, f1.invented_k[r][:])
	}
	strings.write_string(&b, "]},")

	// F2
	fmt.sbprintf(&b, "\"f2\":{{\"status\":%d,\"neg_clamps\":%d,\"mux_solved_cnt\":%d,",
		f2.receipt.status, f2.neg_clamps, f2.mux_solved_cnt)
	fmt.sbprintf(&b, "\"rand\":{{\"learned_2in\":%d,\"xor_ok\":%v,\"xnor_ok\":%v,\"xor_evals\":%d,\"xor_nat_ok\":%v,\"xor_nat_evals\":%d,\"maj3_hits\":%d,\"parity3_hits\":%d,\"total_evals\":%d}},",
		f2.rand_bench.learned_2in, f2.rand_bench.xor_ok, f2.rand_bench.xnor_ok, f2.rand_bench.xor_evals,
		f2.rand_bench.xor_nat_ok, f2.rand_bench.xor_nat_evals,
		f2.rand_bench.maj3_hits, f2.rand_bench.parity3_hits, f2.rand_bench.total_evals)
	fmt.sbprintf(&b, "\"opzo\":{{\"learned_2in\":%d,\"xor_ok\":%v,\"xnor_ok\":%v,\"xor_evals\":%d,\"xor_nat_ok\":%v,\"xor_nat_evals\":%d,\"maj3_hits\":%d,\"parity3_hits\":%d,\"total_evals\":%d,\"parity3_tau\":%d,\"parity3_k\":",
		f2.opzo_bench.learned_2in, f2.opzo_bench.xor_ok, f2.opzo_bench.xnor_ok, f2.opzo_bench.xor_evals,
		f2.opzo_bench.xor_nat_ok, f2.opzo_bench.xor_nat_evals,
		f2.opzo_bench.maj3_hits, f2.opzo_bench.parity3_hits, f2.opzo_bench.total_evals, f2.opzo_bench.parity3_tau)
	write_arr_u32(&b, f2.opzo_bench.parity3_k[:])
	strings.write_string(&b, ",\"parity3_z\":")
	write_arr_i32(&b, f2.opzo_bench.parity3_z[:])
	strings.write_string(&b, "},\"mux\":[")
	for &m, i in f2.mux {
		if i > 0 { strings.write_byte(&b, ',') }
		fmt.sbprintf(&b, "{{\"name\":\"%s\",\"tt_a\":%d,\"amp_a\":%d,\"tau_a\":%d,\"tt_b\":%d,\"amp_b\":%d,\"tau_b\":%d,\"tt_c\":%d,\"amp_c\":%d,\"tau_c\":%d,\"solved\":%v,\"rank_inverted\":%v,\"evals\":%d,\"k\":",
			m.name, m.tt_a, m.amp_a, m.tau_a, m.tt_b, m.amp_b, m.tau_b, m.tt_c, m.amp_c, m.tau_c,
			m.solved, m.rank_inverted, m.evals)
		write_arr_u32(&b, m.k[:])
		strings.write_string(&b, ",\"z_a\":")
		write_arr_i32(&b, m.z_a[:])
		strings.write_string(&b, ",\"z_b\":")
		write_arr_i32(&b, m.z_b[:])
		strings.write_string(&b, ",\"z_c\":")
		write_arr_i32(&b, m.z_c[:])
		strings.write_byte(&b, '}')
	}
	strings.write_string(&b, "]},")

	// F3
	fmt.sbprintf(&b, "\"f3\":{{\"status\":%d,\"cfl_ok\":%v,\"prob_cons_ok\":%v,\"zeno_beats_classic\":%v,\"stealth_noisy_fails\":%v,\"semitrans_surge_ok\":%v,\"jitter_degrades_ok\":%v,\"carved_hot\":",
		f3.receipt.status, f3.cfl_ok, f3.prob_cons_ok, f3.zeno_beats_classic, f3.stealth_noisy_fails, f3.semitrans_surge_ok, f3.jitter_degrades_ok)
	write_arr_u32(&b, f3.carved_hot_seams[:])
	strings.write_string(&b, ",\"rows\":[")
	for r, i in f3.rows {
		if i > 0 { strings.write_byte(&b, ',') }
		fmt.sbprintf(&b, "{{\"regime\":\"%s\",\"proto\":\"%s\",\"f1\":%d,\"rec\":%d,\"fp\":%d,\"scar_dk\":%d,\"scar_seams\":%d,\"drift_ppm\":%d,\"rx_before\":%d,\"rx_after\":%d,\"prob_err\":%d,\"nc\":%d}}",
			r.regime, r.proto_name, r.f1_pm, r.hot_recall_pm, r.cold_fp_pm, r.total_scar_dk,
			r.seams_scarred, r.func_drift_ppm, r.func_rx_before, r.func_rx_after, r.max_prob_err_ppm, r.neg_clamps)
	}
	strings.write_string(&b, "]}}")
	return strings.to_string(b)
}

main :: proc() {
	t0 := time.now()
	f1_a := fr.run_f1_cycle_invention()
	f2_a := fr.run_f2_opzo_granularia()
	f3_a := fr.run_f3_elitzur_physis()
	dt := time.since(t0)

	// Dual-run determinism verification
	f1_b := fr.run_f1_cycle_invention()
	f2_b := fr.run_f2_opzo_granularia()
	f3_b := fr.run_f3_elitzur_physis()

	det_ok := (f1_a.receipt == f1_b.receipt) && (f2_a.receipt == f2_b.receipt) && (f3_a.receipt == f3_b.receipt)
	root := u64(0xF001_2026_0000_0001)
	root = fr.fr_fnv_mix(root, f1_a.receipt.origin_root)
	root = fr.fr_fnv_mix(root, f2_a.receipt.origin_root)
	root = fr.fr_fnv_mix(root, f3_a.receipt.origin_root)
	tot_ops := u64(f1_a.receipt.ops_u32) + u64(f2_a.receipt.ops_u32) + u64(f3_a.receipt.ops_u32)

	fmt.printf("=== FRONTIER-A001 (det_ok=%v, elapsed=%.2f ms, ops=%d, root=0x%016x) ===\n",
		det_ok, time.duration_milliseconds(dt), tot_ops, root)

	fmt.printf("\n[F1] Autonomous Cycle Invention (Zero Traveling Teacher!) status=%d cfl=%v inv=%v beats=%v sym=%v\n",
		f1_a.receipt.status, f1_a.cfl_ok, f1_a.invented_cycle_ok, f1_a.beats_all_controls, f1_a.sym_locked_flat)
	for a in f1_a.arms {
		fmt.printf("  %-24s mass=%4d top7=%4d hot=%d maxCyc=%d cyc=%-5v g4=%4d g8=%4d g12=%4d g16=%4d g24=%4d sep24=%4d\n",
			a.name, a.total_k_mass, a.top7_k_mass, a.hot_edges, a.max_cycle_len, a.cycle_closed,
			a.recall_gap4_pm, a.recall_gap8_pm, a.recall_gap12_pm, a.recall_gap16_pm, a.recall_gap24_pm, a.sep_gap24)
	}

	fmt.printf("\n[F2] Glasswing-OPZO x Granularia & Zero-Weight Resolution Multiplexing status=%d nc=%d mux=%d/4\n",
		f2_a.receipt.status, f2_a.neg_clamps, f2_a.mux_solved_cnt)
	fmt.printf("  RAND: 2in=%2d/16 xor_nat=%v(%d) maj3=%d/8 parity3=%d/8 evals=%d\n",
		f2_a.rand_bench.learned_2in, f2_a.rand_bench.xor_nat_ok, f2_a.rand_bench.xor_nat_evals,
		f2_a.rand_bench.maj3_hits, f2_a.rand_bench.parity3_hits, f2_a.rand_bench.total_evals)
	fmt.printf("  OPZO: 2in=%2d/16 xor_nat=%v(%d) maj3=%d/8 parity3=%d/8 evals=%d\n",
		f2_a.opzo_bench.learned_2in, f2_a.opzo_bench.xor_nat_ok, f2_a.opzo_bench.xor_nat_evals,
		f2_a.opzo_bench.maj3_hits, f2_a.opzo_bench.parity3_hits, f2_a.opzo_bench.total_evals)
	for m in f2_a.mux {
		fmt.printf("  %-34s solved=%-5v rankInv=%-5v evals=%4d tau=(%d,%d",
			m.name, m.solved, m.rank_inverted, m.evals, m.tau_a, m.tau_b)
		if m.tt_c != 0xFFFF { fmt.printf(",%d", m.tau_c) }
		fmt.printf(") zA=%v zB=%v", m.z_a, m.z_b)
		if m.tt_c != 0xFFFF { fmt.printf(" zC=%v", m.z_c) }
		fmt.println()
	}

	fmt.printf("\n[F3] Elitzur x Living Physis Ghost Tomography status=%d cfl=%v pcons=%v zeno=%v surge=%v jit=%v hot=%v\n",
		f3_a.receipt.status, f3_a.cfl_ok, f3_a.prob_cons_ok, f3_a.zeno_beats_classic,
		f3_a.semitrans_surge_ok, f3_a.jitter_degrades_ok, f3_a.carved_hot_seams)
	for r in f3_a.rows {
		fmt.printf("  %-20s %-20s F1=%4d rec=%4d fp=%4d scar_dK=%5d seams=%3d drift=%6d ppm rx=%d->%d perr=%d\n",
			r.regime, r.proto_name, r.f1_pm, r.hot_recall_pm, r.cold_fp_pm, r.total_scar_dk,
			r.seams_scarred, r.func_drift_ppm, r.func_rx_before, r.func_rx_after, r.max_prob_err_ppm)
	}

	if len(os.args) >= 2 {
		js := build_json(&f1_a, &f2_a, &f3_a, det_ok, root, tot_ops)
		defer delete(js)
		err_w := os.write_entire_file(os.args[1], transmute([]u8)js)
		if err_w != nil {
			fmt.eprintln("ERROR: failed writing report json:", err_w)
			os.exit(1)
		}
	}
}
