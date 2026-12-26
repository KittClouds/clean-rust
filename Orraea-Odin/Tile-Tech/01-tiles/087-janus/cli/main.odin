package main

import "core:fmt"
import "core:os"
import "core:strings"
import pal "../../palindromia/src"
import q3  "../../qst-v3/src"
import j   "../src"

exp_a_name :: proc(id: u8) -> string {
	switch id {
	case 0: return "FWD_ONLY_12800"
	case 1: return "REV_ONLY_12800"
	case 2: return "JANUS_MITM"
	}
	return "UNKNOWN"
}

exp_b_name :: proc(id: u8) -> string {
	switch id {
	case 0: return "FIXED_2"
	case 1: return "FIXED_4_RAND"
	case 2: return "JANUS_GROW"
	}
	return "UNKNOWN"
}

exp_c_name :: proc(id: u8) -> string {
	switch id {
	case 0: return "RELEARN_ALL"
	case 1: return "FWD_SWEEP"
	case 2: return "JANUS_SHADOW"
	}
	return "UNKNOWN"
}

exp_d_name :: proc(id: u8) -> string {
	switch id {
	case 0: return "LOSSY_BOTTLENECK"
	case 1: return "GAUGE_AMBIGUITY"
	case 2: return "NOISE_1PAIR"
	case 3: return "NOISE_8VOTE"
	}
	return "UNKNOWN"
}

pct :: proc(ok, tot: u64) -> f64 {
	if tot == 0 { return 0.0 }
	return 100.0 * f64(ok) / f64(tot)
}

main :: proc() {
	out_path := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) { out_path = os.args[i + 1]; i += 1 }
	}
	tb := new(j.J_Mitm_Table)
	defer free(tb)

	root: u64 = 0x4A41_4E55_5301
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	fmt.printf("SIZES: J_Organ=%d B | Alphabet=%d (L=4 space=%d) | MitmTable=%d B | pal.Planes=%d B | q3.Tracker=%d B | Janus_Receipt_64=%d B\n",
		size_of(j.J_Organ), j.JANUS_ALPHABET, j.JANUS_ALPHABET*j.JANUS_ALPHABET*j.JANUS_ALPHABET*j.JANUS_ALPHABET,
		size_of(j.J_Mitm_Table), size_of(pal.Planes), size_of(q3.Tracker), size_of(j.Janus_Receipt_64))

	fmt.sbprint(&b, "{\n  \"schema\": \"janus-a001-raw-v1\",\n")
	fmt.sbprintf(&b, "  \"organ_bytes\": %d,\n", size_of(j.J_Organ))
	fmt.sbprintf(&b, "  \"alphabet\": %d,\n", j.JANUS_ALPHABET)
	fmt.sbprintf(&b, "  \"mitm_table_bytes\": %d,\n", size_of(j.J_Mitm_Table))
	fmt.sbprintf(&b, "  \"planes_bytes\": %d,\n", size_of(pal.Planes))
	fmt.sbprintf(&b, "  \"q3_tracker_bytes\": %d,\n", size_of(q3.Tracker))
	fmt.sbprintf(&b, "  \"receipt_bytes\": %d,\n", size_of(j.Janus_Receipt_64))

	fmt.sbprint(&b, "  \"exp_a\": [\n")
	fmt.println("\n=== EXPERIMENT A: Meet-in-the-Middle on Hidden L=4 Chain (80^4 = 40.96M space, 12 paired seeds) ===")
	fmt.println("ARM            | Solved | S2Lat | Unseen   | AvgEvals | AvgMinDist")
	for ai in 0..<3 {
		r := j.j_run_exp_a(u8(ai), tb, root)
		root = r.origin_root
		if ai > 0 { fmt.sbprint(&b, ",\n") }
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"arm\":\"%s\",\"trials\":%d,\"solved\":%d,\"latent_s2\":%d,\"unseen_ok\":%d,\"unseen_tot\":%d,\"evals_sum\":%d,\"avg_dist_sum\":%d,\"origin_root\":\"0x%016x\"}",
			exp_a_name(r.arm_id), r.trials, r.solved_exact, r.latent_s2_ok, r.unseen_ok, r.unseen_tot, r.evals_sum, r.avg_dist_sum, r.origin_root)
		fmt.printf("%-14s | %2d/%-3d | %2d/%-2d | %7.2f%% | %8.1f | %10.2f\n",
			exp_a_name(r.arm_id), r.solved_exact, r.trials, r.latent_s2_ok, r.trials,
			pct(u64(r.unseen_ok), u64(r.unseen_tot)),
			f64(r.evals_sum) / f64(r.trials), f64(r.avg_dist_sum) / f64(r.trials))
	}

	fmt.sbprint(&b, "\n  ],\n  \"exp_b\": [\n")
	fmt.println("\n=== EXPERIMENT B: Disagreement-Driven Structural Growth (FIXED_2 vs FIXED_4_RAND vs JANUS_GROW, 12 seeds) ===")
	fmt.println("TARGET | ARM          | Solved | Unseen   | AvgLen | Growth | AvgEvals | AvgSeam")
	b_first := true
	for tlen in ([]int{2, 3, 4}) {
		for ai in 0..<3 {
			r := j.j_run_exp_b(u8(ai), tlen, tb, root)
			root = r.origin_root
			if !b_first { fmt.sbprint(&b, ",\n") }
			b_first = false
			fmt.sbprint(&b, "    {")
			fmt.sbprintf(&b, "\"target_len\":%d,\"arm\":\"%s\",\"trials\":%d,\"solved\":%d,\"unseen_ok\":%d,\"unseen_tot\":%d,\"final_len_sum\":%d,\"growth_events\":%d,\"evals_sum\":%d,\"seam_err_sum\":%d,\"origin_root\":\"0x%016x\"}",
				r.target_len, exp_b_name(r.arm_id), r.trials, r.solved_exact, r.unseen_ok, r.unseen_tot,
				r.final_len_sum, r.growth_events, r.evals_sum, r.seam_err_sum, r.origin_root)
			fmt.printf("L=%d    | %-12s | %2d/%-3d | %7.2f%% | %6.2f | %6d | %8.1f | %7.2f\n",
				r.target_len, exp_b_name(r.arm_id), r.solved_exact, r.trials,
				pct(u64(r.unseen_ok), u64(r.unseen_tot)),
				f64(r.final_len_sum) / f64(r.trials), r.growth_events,
				f64(r.evals_sum) / f64(r.trials), f64(r.seam_err_sum) / f64(r.trials))
		}
	}

	fmt.sbprint(&b, "\n  ],\n  \"exp_c\": [\n")
	fmt.println("\n=== EXPERIMENT C: Unannounced Mid-Flight 1-Organ & 2-Organ Fault Repair (12 paired seeds) ===")
	fmt.println("FAULTS | ARM          | Repair | LocEx  | Unseen   | KeptInt | Q3Trk | AvgEvals")
	c_first := true
	for nf in ([]int{1, 2}) {
		for ai in 0..<3 {
			r := j.j_run_exp_c(u8(ai), nf, tb, root)
			root = r.origin_root
			if !c_first { fmt.sbprint(&b, ",\n") }
			c_first = false
			fmt.sbprint(&b, "    {")
			fmt.sbprintf(&b, "\"faults\":%d,\"arm\":\"%s\",\"trials\":%d,\"repaired\":%d,\"loc_exact\":%d,\"unseen_ok\":%d,\"unseen_tot\":%d,\"kept_intact\":%d,\"kept_tot\":%d,\"q3_tracked\":%d,\"evals_sum\":%d,\"origin_root\":\"0x%016x\"}",
				r.num_faults, exp_c_name(r.arm_id), r.trials, r.repaired, r.loc_exact,
				r.unseen_ok, r.unseen_tot, r.kept_intact, r.kept_tot, r.q3_tracked, r.evals_sum, r.origin_root)
			fmt.printf("%d      | %-12s | %2d/%-3d | %2d/%-3d | %7.2f%% | %3d/%-3d | %2d/%-2d | %8.1f\n",
				r.num_faults, exp_c_name(r.arm_id), r.repaired, r.trials, r.loc_exact, r.trials,
				pct(u64(r.unseen_ok), u64(r.unseen_tot)),
				r.kept_intact, r.kept_tot, r.q3_tracked, r.trials,
				f64(r.evals_sum) / f64(r.trials))
		}
	}

	fmt.sbprint(&b, "\n  ],\n  \"exp_d\": [\n")
	fmt.println("\n=== EXPERIMENT D: Honest Traps (Lossy Bottleneck, Gauge Ambiguity, Boundary Noise, 12 seeds) ===")
	fmt.println("TRAP             | Unseen   | LatMatch | ZeroSeam | AvgMinSeam")
	for ti in 0..<4 {
		r := j.j_run_exp_d(u8(ti), root)
		root = r.origin_root
		if ti > 0 { fmt.sbprint(&b, ",\n") }
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"trap\":\"%s\",\"trials\":%d,\"exact_unseen\":%d,\"unseen_tot\":%d,\"latent_match\":%d,\"zero_seam\":%d,\"min_seam_sum\":%d,\"origin_root\":\"0x%016x\"}",
			exp_d_name(r.trap_id), r.trials, r.exact_unseen, r.unseen_tot, r.latent_match, r.zero_seam, r.min_seam_sum, r.origin_root)
		fmt.printf("%-16s | %7.2f%% | %3d/%-4d | %3d/%-4d | %10.2f\n",
			exp_d_name(r.trap_id),
			pct(u64(r.exact_unseen), u64(r.unseen_tot)),
			r.latent_match, r.trials, r.zero_seam, r.trials,
			f64(r.min_seam_sum) / f64(r.trials))
	}

	fmt.sbprint(&b, "\n  ],\n")
	fmt.sbprintf(&b, "  \"final_receipt_root\": \"0x%016x\"\n", root)
	fmt.sbprint(&b, "}\n")

	fmt.printf("\nFINAL_RECEIPT_ROOT=0x%016x\n", root)
	if len(out_path) > 0 {
		err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
		if err != nil { fmt.eprintf("write failed: %v\n", err); os.exit(1) }
		fmt.printf("Wrote %s (%d bytes)\n", out_path, len(strings.to_string(b)))
	}
}
