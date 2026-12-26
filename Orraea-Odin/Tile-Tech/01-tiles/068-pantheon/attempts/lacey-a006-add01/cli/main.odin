package lacey_a006_add01_cli

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import a1 "../src"
import z2 "../../zeta-a002/zeta_tile_a002/src"

write_m02_hier_json :: proc(out_path: string) {
	ct: z2.Char_Tables; vt: z2.Val_Tables; ot: z2.Obs_Tables
	z2.char_tables_init(&ct); z2.val_tables_init(&vt); z2.obs_tables_init(&ot)

	sizes := [4]int{64, 256, 1024, 4096}
	sample_caps := [4]int{64, 128, 64, 48}
	modes := [6]a1.Rx_Mode{.Flat_Hyp_Minimax, .Flat_Rx_Minimax, .Hier_Hyp_Minimax, .Hier_Rx_Minimax, .Hier_Cost_Rx, .Bounded_Mem_Rx}
	mnames := [6]string{"flat_hyp_minimax", "flat_rx_minimax", "hier_hyp_minimax", "hier_rx_minimax", "hier_cost_rx", "bounded_mem_rx"}

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "schema": "LACEY-A006-ADD01-M02-HIER-V01",`)
	fmt.sbprintln(&b, `  "hard_rx_definition": "8 classes from (chi_11, chi_13, v_7>=1||v_11>=1); zero labels exposed to selector",`)
	fmt.sbprintln(&b, `  "populations": {`)

	for si := 0; si < len(sizes); si += 1 {
		n := sizes[si]; cap := sample_caps[si]
		origins := make([]u64, n); codes := make([]u8, z2.OBS_FEAT_COUNT * n); b_idx := make([]u32, n); rxs := make([]u8, n)
		for i := 0; i < n; i += 1 {
			origins[i] = u64(i + 1)
			rxs[i] = a1.m02_rx_class_of(origins[i], &ct, &vt, true)
		}
		ws := z2.Obs_Workspace{n = n, origins = origins, feat_codes = codes, b_idx = b_idx}
		t0 := time.now()
		z2.obs_workspace_populate(&ws, &ct, &vt)
		pre_ms := time.duration_microseconds(time.since(t0)) / 1000.0
		fmt.sbprintf(&b, "    \"N_%d\": {{\"sampled\": %d, \"preprocess_ms\": %.3f, \"preprocess_bytes\": %d, \"modes\": {{\n", n, cap, pre_ms, ws.preprocess_bytes + u32(n))
		for mi := 0; mi < len(modes); mi += 1 {
			tot_q: u64 = 0; tot_c: u64 = 0; tot_d: u64 = 0; tot_fe: u64 = 0; tot_rh: u64 = 0
			max_q: u32 = 0; res_ok := 0; refused := 0; fbytes: u32 = 0
			t1 := time.now()
			for qi := 0; qi < cap; qi += 1 {
				tidx := (qi * n) >> 6 if cap == 64 else ((qi * 2654435761) & (n - 1))
				if tidx >= n { tidx = qi }
				r := a1.m02_run_query(&ws, rxs, &ct, &vt, tidx, modes[mi], true)
				tot_q += u64(r.queries); tot_c += r.query_cost; tot_d += r.dec_ops; tot_fe += r.feature_evals; tot_rh += u64(r.residual_hyps)
				if r.queries > max_q { max_q = r.queries }
				if r.resolved_ok { res_ok += 1 }
				if r.refused { refused += 1 }
				fbytes = r.fiber_bytes
			}
			ms := time.duration_microseconds(time.since(t1)) / 1000.0
			mc := "," if mi + 1 < len(modes) else ""
			fmt.sbprintf(&b, "      \"%s\": {{\"resolved_ok\": %d, \"refused\": %d, \"mean_queries\": %.3f, \"max_queries\": %d, \"mean_query_cost\": %.3f, \"mean_dec_ops\": %.1f, \"mean_residual_hyps\": %.2f, \"fiber_bytes\": %d, \"wall_ms\": %.3f}}%s\n",
				mnames[mi], res_ok, refused, f64(tot_q) / f64(cap), max_q, f64(tot_c) / f64(cap), f64(tot_d) / f64(cap), f64(tot_rh) / f64(cap), fbytes, ms, mc)
		}
		sc := "," if si + 1 < len(sizes) else ""
		fmt.sbprintf(&b, "    }} }}%s\n", sc)
		delete(origins); delete(codes); delete(b_idx); delete(rxs)
	}
	fmt.sbprintln(&b, "  }")
	fmt.sbprintln(&b, "}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

write_transitions_json :: proc(out_path: string) {
	pols := [6]a1.Adm_Policy{.Utility_Only, .Recurrence_Only, .Util_Plus_Recur, .Structural_Only, .Combined_Fixed_R2, .Reliability_Conditioned}
	pnames := [6]string{"utility_only", "recurrence_only", "util_plus_recur", "structural_only", "combined_fixed_r2", "reliability_conditioned"}
	N_SEEDS :: 64

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "schema": "LACEY-A006-ADD01-TRANSITIONS-ODIN-V01",`)
	fmt.sbprintln(&b, `  "note": "600-tick unannounced clean<->unreliable stream; ZERO regime labels exposed; live zeta-a002 wedge2_d4.",`)
	fmt.sbprintln(&b, `  "splits": {`)

	splits := [2]struct{name: string, base_seed: u64}{{"dev_64", 0xAD01_0001}, {"fresh_confirm_64", 0xAD02_0001}}
	for sp_i := 0; sp_i < 2; sp_i += 1 {
		fmt.sbprintf(&b, "    \"%s\": {{\n", splits[sp_i].name)
		for pi := 0; pi < 6; pi += 1 {
			hits: i64 = 0; tot: i64 = 0; nuis: i64 = 0; corr: i64 = 0; red: i64 = 0; tw: i64 = 0; ret: i64 = 0; wc: i64 = 0; re: i64 = 0
			ph: [4]i64; pt: [4]i64
			for si := 0; si < N_SEEDS; si += 1 {
				tm := a1.sim_transition_600(pols[pi], splits[sp_i].base_seed + u64(si) * 7919)
				hits += tm.hits_tot; tot += tm.tot_ticks; nuis += tm.nuis_admitted; corr += tm.corrupt_admit
				red += tm.redun_writes; tw += tm.total_writes; ret += tm.retained_of_4; wc += tm.wedge_calls; re += tm.rel_err_sum_bp
				for k := 0; k < 4; k += 1 { ph[k] += tm.phase_hits[k]; pt[k] += tm.phase_tot[k] }
			}
			pc := "," if pi + 1 < 6 else ""
			fmt.sbprintf(&b, "      \"%s\": {{\"acc_pct\": %.2f, \"p0_clean_pct\": %.2f, \"p1_unrel_pct\": %.2f, \"p2_clean_shift_pct\": %.2f, \"p3_unrel_late_pct\": %.2f, \"mean_nuis\": %.2f, \"mean_corrupt\": %.2f, \"mean_redun_writes\": %.2f, \"mean_total_writes\": %.2f, \"mean_retained_of_4\": %.2f, \"mean_rel_mae_bp\": %.1f, \"wedge_calls\": %d}}%s\n",
				pnames[pi],
				100.0 * f64(hits) / f64(tot),
				100.0 * f64(ph[0]) / f64(pt[0]), 100.0 * f64(ph[1]) / f64(pt[1]),
				100.0 * f64(ph[2]) / f64(pt[2]), 100.0 * f64(ph[3]) / f64(pt[3]),
				f64(nuis) / f64(N_SEEDS), f64(corr) / f64(N_SEEDS), f64(red) / f64(N_SEEDS),
				f64(tw) / f64(N_SEEDS), f64(ret) / f64(N_SEEDS), f64(re) / f64(tot), wc, pc)
		}
		sc := "," if sp_i == 0 else ""
		fmt.sbprintf(&b, "    }}%s\n", sc)
	}
	fmt.sbprintln(&b, "  }")
	fmt.sbprintln(&b, "}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

main :: proc() {
	args := os.args
	if len(args) >= 3 && args[1] == "--m02" { write_m02_hier_json(args[2]); return }
	if len(args) >= 3 && args[1] == "--trans" { write_transitions_json(args[2]); return }
	fmt.println("usage: add01 --m02 <out> | --trans <out>")
	os.exit(2)
}
