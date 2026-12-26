package main

import "core:fmt"
import "core:os"
import "core:strings"
import pal "../../palindromia/src"
import kf  "../../kintsugi-fano/src"
import q3  "../../qst-v3/src"
import p3b "../src"

rule_name :: proc(r: pal.Rule_Mode) -> string {
	switch r {
	case .HPP:        return "HPP"
	case .BBM:        return "BBM"
	case .ROT90:      return "ROT90"
	case .CRITTERS:   return "CRITTERS"
	case .FEISTEL2X2: return "FEISTEL2X2"
	}
	return "UNKNOWN"
}

mode_name :: proc(m: u8) -> string {
	switch m {
	case 0: return "ERASE_SCAT"
	case 1: return "SCRIB_SCAT"
	case 2: return "HOLE_SQ"
	case 3: return "FOREIGN"
	}
	return "UNKNOWN"
}

arm_name :: proc(a: u8) -> string {
	switch a {
	case 0: return "NO_HEAL"
	case 1: return "FANO_ONLY"
	case 2: return "FANO_PLUS_Q3"
	case 3: return "FANO_PAL_HYB_Q3"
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
	root: u64 = 0x594D_B3B2_0001
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	fmt.printf("SIZES: pal.Cell=%d B | pal.Planes=%d B | kf.Sheet=%d B | q3.Tracker=%d B | P3B_Receipt_64=%d B\n",
		size_of(pal.Palindromia_Cell_128), size_of(pal.Planes), size_of(kf.Sheet), size_of(q3.Tracker), size_of(p3b.P3B_Receipt_64))

	fmt.sbprint(&b, "{\n  \"schema\": \"symbiogenesis-p3b-raw-v1\",\n")
	fmt.sbprintf(&b, "  \"pal_cell_bytes\": %d,\n", size_of(pal.Palindromia_Cell_128))
	fmt.sbprintf(&b, "  \"pal_planes_bytes\": %d,\n", size_of(pal.Planes))
	fmt.sbprintf(&b, "  \"sheet_bytes\": %d,\n", size_of(kf.Sheet))
	fmt.sbprintf(&b, "  \"q3_tracker_bytes\": %d,\n", size_of(q3.Tracker))
	fmt.sbprintf(&b, "  \"p3b_receipt_bytes\": %d,\n", size_of(p3b.P3B_Receipt_64))
	fmt.sbprint(&b, "  \"avalanche_rows\": [\n")

	fmt.println("\n=== EXPERIMENT A: Exact Zero-History Rewind & 1-Bit Flip Avalanche (16 seeds) ===")
	fmt.println("RULE       |  T  | Exact | Jrnl  | Flip1Cght | MassBad | VaultBad | AvgFlip1Dist(bits)")
	av_first := true
	for rule in pal.Rule_Mode {
		for h in ([]u32{4, 16, 64}) {
			r := p3b.p3b_run_avalanche(rule, h, root)
			root = r.origin_root
			if !av_first { fmt.sbprint(&b, ",\n") }
			av_first = false
			fmt.sbprint(&b, "    {")
			fmt.sbprintf(&b, "\"rule\":\"%s\",\"horizon\":%d,\"trials\":%d,\"exact_rewind\":%d,\"journal_ok\":%d,",
				rule_name(r.rule), r.horizon, r.trials, r.exact_rewind, r.journal_ok)
			fmt.sbprintf(&b, "\"flip1_caught\":%d,\"flip1_mass_bad\":%d,\"flip1_vault_bad\":%d,\"flip1_dist_sum\":%d,\"origin_root\":\"0x%016x\"",
				r.flip1_caught, r.flip1_mass_bad, r.flip1_vault_bad, r.flip1_dist_sum, r.origin_root)
			fmt.sbprint(&b, "}")
			fmt.printf("%-10s | %3d | %2d/%-2d | %2d/%-2d | %5d/%-3d | %7d | %8d | %6.2f\n",
				rule_name(r.rule), r.horizon, r.exact_rewind, r.trials, r.journal_ok, r.trials,
				r.flip1_caught, r.trials, r.flip1_mass_bad, r.flip1_vault_bad,
				f64(r.flip1_dist_sum) / f64(r.trials))
		}
	}

	fmt.sbprint(&b, "\n  ],\n  \"hybrid_rows\": [\n")
	fmt.println("\n=== EXPERIMENT B: Pal-Only vs Fano-Only vs HYBRID (Fano->pal_retrodict) + Detectors (16 seeds, T=16) ===")
	fmt.println("RULE       | MODE       | Par | FWhole | FPlane | PalOnly | Hybrid | Amb | Ref | NE | PalC | Q3C  | AvgWB | AvgOB | AvgBlErr | AvgCost")
	hy_first := true
	for rule in ([]pal.Rule_Mode{.HPP, .CRITTERS, .FEISTEL2X2}) {
		specs := [][2]int{
			{0, 1}, {0, 2}, {0, 4}, {0, 6}, // ERASE_SCAT: 6.2%, 12.5%, 25%, 37.5%
			{1, 2},                         // SCRIB_SCAT: 12.5%
			{2, 12}, {2, 20}, {2, 22}, {2, 24}, // HOLE_SQ
			{3, 24}, {3, 32},               // FOREIGN
		}
		for sp in specs {
			r := p3b.p3b_run_hybrid(rule, 16, u8(sp[0]), sp[1], root)
			root = r.origin_root
			if !hy_first { fmt.sbprint(&b, ",\n") }
			hy_first = false
			fmt.sbprint(&b, "    {")
			fmt.sbprintf(&b, "\"rule\":\"%s\",\"horizon\":%d,\"mode\":\"%s\",\"param\":%d,\"trials\":%d,",
				rule_name(r.rule), r.horizon, mode_name(r.mode_id), r.param, r.trials)
			fmt.sbprintf(&b, "\"fano_whole\":%d,\"fano_planes_ok\":%d,\"fano_open_cells\":%d,\"fano_wrong_bits\":%d,\"fano_open_bits\":%d,",
				r.fano_whole, r.fano_planes_ok, r.fano_open_cells, r.fano_wrong_bits, r.fano_open_bits)
			fmt.sbprintf(&b, "\"blind_origin_ok\":%d,\"blind_err_bits\":%d,\"blind_pal_caught\":%d,",
				r.blind_origin_ok, r.blind_err_bits, r.blind_pal_caught)
			fmt.sbprintf(&b, "\"pal_only_ok\":%d,\"pal_only_refused\":%d,\"hybrid_ok\":%d,\"hybrid_unique\":%d,\"hybrid_ambig\":%d,\"hybrid_refused\":%d,\"hybrid_cost_sum\":%d,",
				r.pal_only_ok, r.pal_only_refused, r.hybrid_ok, r.hybrid_unique, r.hybrid_ambig, r.hybrid_refused, r.hybrid_cost_sum)
			fmt.sbprintf(&b, "\"non_exact\":%d,\"pal_caught_ne\":%d,\"q3_caught_ne\":%d,\"pal_false_alm\":%d,\"q3_false_alm\":%d,\"origin_root\":\"0x%016x\"",
				r.non_exact_trials, r.pal_caught_ne, r.q3_caught_ne, r.pal_false_alm, r.q3_false_alm, r.origin_root)
			fmt.sbprint(&b, "}")
			fmt.printf("%-10s | %-10s | %3d | %2d/%-3d | %2d/%-3d | %3d/%-3d | %2d/%-3d | %3d | %3d | %2d | %4d | %4d | %5.1f | %5.1f | %8.2f | %7.1f\n",
				rule_name(r.rule), mode_name(r.mode_id), r.param,
				r.fano_whole, r.trials, r.fano_planes_ok, r.trials,
				r.pal_only_ok, r.trials, r.hybrid_ok, r.trials,
				r.hybrid_ambig, r.hybrid_refused,
				r.non_exact_trials, r.pal_caught_ne, r.q3_caught_ne,
				f64(r.fano_wrong_bits) / f64(r.trials),
				f64(r.fano_open_bits) / f64(r.trials),
				f64(r.blind_err_bits) / f64(r.trials),
				f64(r.hybrid_cost_sum) / f64(r.trials))
		}
	}

	fmt.sbprint(&b, "\n  ],\n  \"stream_rows\": [\n")
	fmt.println("\n=== EXPERIMENT C: 64-Tick Evolving Cell + Repeated 12.5% Shocks @ {16,32,48} (16 seeds) ===")
	fmt.println("RULE       | ARM             | OrigOkTcks | ShocksT0 | FalseH | PalCFH | Q3CFH | TotalB")
	st_first := true
	for rule in ([]pal.Rule_Mode{.HPP, .FEISTEL2X2}) {
		for ai in 0..<4 {
			r := p3b.p3b_run_stream(rule, u8(ai), root)
			root = r.origin_root
			if !st_first { fmt.sbprint(&b, ",\n") }
			st_first = false
			fmt.sbprint(&b, "    {")
			fmt.sbprintf(&b, "\"rule\":\"%s\",\"arm\":\"%s\",\"trials\":%d,\"origin_ok_ticks\":%d,\"ticks_tot\":%d,",
				rule_name(rule), arm_name(r.arm_id), r.trials, r.origin_ok_ticks, r.ticks_tot)
			fmt.sbprintf(&b, "\"shocks_exact_t0\":%d,\"shocks_tot\":%d,\"false_heals\":%d,\"pal_caught_fh\":%d,\"q3_caught_fh\":%d,\"total_bytes\":%d,\"origin_root\":\"0x%016x\"",
				r.shocks_exact_t0, r.shocks_tot, r.false_heals, r.pal_caught_fh, r.q3_caught_fh, r.total_bytes, r.origin_root)
			fmt.sbprint(&b, "}")
			fmt.printf("%-10s | %-15s | %9.2f%% | %4d/%-3d | %6d | %6d | %5d | %6d\n",
				rule_name(rule), arm_name(r.arm_id),
				pct(r.origin_ok_ticks, r.ticks_tot),
				r.shocks_exact_t0, r.shocks_tot, r.false_heals, r.pal_caught_fh, r.q3_caught_fh, r.total_bytes)
		}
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
