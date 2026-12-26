package main

import "core:fmt"
import "core:os"
import "core:strings"
import kf "../../kintsugi-fano/src"
import q3 "../../qst-v3/src"
import p3 "../src"

harm_name :: proc(h: kf.Harm) -> string {
	switch h {
	case .HOLE:         return "HOLE"
	case .SCRIBBLE:     return "SCRIBBLE"
	case .BLANK:        return "BLANK"
	case .STAMP:        return "STAMP"
	case .FOREIGN:      return "FOREIGN"
	case .SHIFTED:      return "SHIFTED"
	case .COLOURS_ONLY: return "COLOURS_ONLY"
	}
	return "UNKNOWN"
}

stream_name :: proc(id: u8) -> string {
	switch id {
	case 0: return "NO_HEAL"
	case 1: return "HEAL_ONLY"
	case 2: return "HEAL_PLUS_QST3"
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
	root: u64 = 0x594D_B3F3_0001
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	fmt.printf("SIZES: kf.Sheet=%d B | q3.Tracker=%d B | q3.Receipt_64=%d B | P3_Receipt_64=%d B\n",
		size_of(kf.Sheet), size_of(q3.Tracker), size_of(q3.Receipt_64), size_of(p3.P3_Receipt_64))

	fmt.sbprint(&b, "{\n  \"schema\": \"symbiogenesis-p3-raw-v1\",\n")
	fmt.sbprintf(&b, "  \"sheet_bytes\": %d,\n", size_of(kf.Sheet))
	fmt.sbprintf(&b, "  \"q3_tracker_bytes\": %d,\n", size_of(q3.Tracker))
	fmt.sbprintf(&b, "  \"q3_receipt_bytes\": %d,\n", size_of(q3.Receipt_64))
	fmt.sbprintf(&b, "  \"p3_receipt_bytes\": %d,\n", size_of(p3.P3_Receipt_64))
	fmt.sbprint(&b, "  \"harm_rows\": [\n")

	fmt.println("\n=== EXPERIMENTS A & B: KINTSUGI-FANO Regeneration + QST-V3 False-Heal Detection (8 seeds) ===")
	fmt.println("HARM         | Side | PredBad | Whole | Exact | NoHeal | FalseH | Q3Cght | Q3Ans | Q3FAlm | MeanR | AvgBadB | NoHealB")
	first := true
	emit_harm :: proc(b: ^strings.Builder, r: ^p3.P3_Harm_Row, first: ^bool) {
		if !first^ { fmt.sbprint(b, ",\n") }
		first^ = false
		fmt.sbprint(b, "    {")
		fmt.sbprintf(b, "\"harm\":\"%s\",\"side\":%d,\"trials\":%d,\"lost_fams_pred\":%d,",
			harm_name(r.harm_kind), r.patch_side, r.trials, r.lost_fams_pred)
		fmt.sbprintf(b, "\"whole\":%d,\"exact\":%d,\"no_heal_exact\":%d,\"false_heal\":%d,",
			r.whole_cnt, r.exact_cnt, r.no_heal_exact, r.false_heal)
		fmt.sbprintf(b, "\"q3_caught\":%d,\"q3_ans_caught\":%d,\"q3_false_alm\":%d,\"rounds_sum\":%d,",
			r.q3_caught, r.q3_ans_caught, r.q3_false_alm, r.rounds_sum)
		fmt.sbprintf(b, "\"bytes_bad_sum\":%d,\"bytes_no_heal\":%d,\"origin_root\":\"0x%016x\"",
			r.bytes_bad_sum, r.bytes_no_heal, r.origin_root)
		fmt.sbprint(b, "}")
		fmt.printf("%-12s | %2dx%-2d | %7d | %2d/%-2d | %2d/%-2d | %2d/%-2d  | %6d | %6d | %5d | %6d | %5.2f | %7.1f | %7.1f\n",
			harm_name(r.harm_kind), r.patch_side, r.patch_side, r.lost_fams_pred,
			r.whole_cnt, r.trials, r.exact_cnt, r.trials, r.no_heal_exact, r.trials,
			r.false_heal, r.q3_caught, r.q3_ans_caught, r.q3_false_alm,
			f64(r.rounds_sum) / f64(r.trials),
			f64(r.bytes_bad_sum) / f64(r.trials),
			f64(r.bytes_no_heal) / f64(r.trials))
	}

	// Experiment A: HOLE horizon sweep
	for side in ([]int{8, 12, 16, 20, 22, 24}) {
		row := p3.p3_run_harm_row(.HOLE, side, root)
		root = row.origin_root
		emit_harm(&b, &row, &first)
	}
	// Experiment B: All adversarial corruption classes (pushing FOREIGN up to 32x32 full swap!)
	for hk in ([]kf.Harm{.COLOURS_ONLY, .SCRIBBLE, .BLANK, .STAMP, .SHIFTED}) {
		for side in ([]int{12, 20, 24}) {
			row := p3.p3_run_harm_row(hk, side, root)
			root = row.origin_root
			emit_harm(&b, &row, &first)
		}
	}
	for side in ([]int{12, 20, 24, 26, 28, 32}) {
		row := p3.p3_run_harm_row(.FOREIGN, side, root)
		root = row.origin_root
		emit_harm(&b, &row, &first)
	}

	fmt.sbprint(&b, "\n  ],\n  \"scatter_rows\": [\n")
	fmt.println("\n=== EXPERIMENT B2: Scattered Random Erasure / Corruption Horizon (8 seeds) ===")
	fmt.println("MODE     | Rate/16 | Pct   | Whole | Exact | FalseH | Q3Cght | Q3FAlm | AvgBadB | NoHealB")
	sc_first := true
	for scr in ([]bool{false, true}) {
		for rt in ([]int{1, 2, 4, 6, 8, 9}) {
			r := p3.p3_run_scatter_row(rt, scr, root)
			root = r.origin_root
			if !sc_first { fmt.sbprint(&b, ",\n") }
			sc_first = false
			mode := "SCRIBBLE" if scr else "ERASE"
			fmt.sbprint(&b, "    {")
			fmt.sbprintf(&b, "\"mode\":\"%s\",\"rate_of_16\":%d,\"trials\":%d,\"whole\":%d,\"exact\":%d,\"false_heal\":%d,\"q3_caught\":%d,\"q3_false_alm\":%d,\"bytes_bad_sum\":%d,\"bytes_no_heal\":%d,\"origin_root\":\"0x%016x\"",
				mode, r.rate_of_16, r.trials, r.whole_cnt, r.exact_cnt, r.false_heal, r.q3_caught, r.q3_false_alm, r.bytes_bad_sum, r.bytes_no_heal, r.origin_root)
			fmt.sbprint(&b, "}")
			fmt.printf("%-8s | %2d/16   | %4.1f%% | %2d/%-2d | %2d/%-2d | %6d | %6d | %6d | %7.1f | %7.1f\n",
				mode, r.rate_of_16, 100.0 * f64(r.rate_of_16) / 16.0,
				r.whole_cnt, r.trials, r.exact_cnt, r.trials, r.false_heal, r.q3_caught, r.q3_false_alm,
				f64(r.bytes_bad_sum) / f64(r.trials), f64(r.bytes_no_heal) / f64(r.trials))
		}
	}

	fmt.sbprint(&b, "\n  ],\n  \"stream_rows\": [\n")
	fmt.println("\n=== EXPERIMENT C: Repeated Shocks (12.5% erase + 6.25% corrupt) + Genuine Identity Shift @ tick 60 ===")
	fmt.println("ARM            | PreExact | PostExct | ShocksHld | FalseH | Q3_Pre  | Q3_Post | Q3FAlm | TotalB")
	s_first := true
	for ai in 0..<3 {
		r := p3.p3_run_stream_arm(u8(ai), root)
		root = r.origin_root
		if !s_first { fmt.sbprint(&b, ",\n") }
		s_first = false
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"arm\":\"%s\",\"seeds\":%d,\"pre_exact\":[%d,%d],\"post_exact\":[%d,%d],",
			stream_name(r.arm_name_id), r.seeds, r.pre_exact_ok, r.pre_tot, r.post_exact_ok, r.post_tot)
		fmt.sbprintf(&b, "\"shocks_healed\":[%d,%d],\"false_heals\":%d,\"false_alarms\":%d,",
			r.shocks_healed, r.shocks_total, r.false_heals, r.false_alarms)
		fmt.sbprintf(&b, "\"q3_pre\":[%d,%d],\"q3_post\":[%d,%d],\"sheet_bytes\":%d,\"q3_bytes\":%d,\"total_bytes\":%d,\"origin_root\":\"0x%016x\"",
			r.q3_pre_match, r.pre_tot, r.q3_post_track, r.post_tot, r.sheet_bytes, r.q3_bytes, r.total_bytes, r.origin_root)
		fmt.sbprint(&b, "}")

		fmt.printf("%-14s | %7.2f%% | %7.2f%% | %4d/%-4d | %6d | %6.2f%% | %6.2f%% | %6d | %6d\n",
			stream_name(r.arm_name_id),
			pct(r.pre_exact_ok, r.pre_tot), pct(r.post_exact_ok, r.post_tot),
			r.shocks_healed, r.shocks_total, r.false_heals,
			pct(r.q3_pre_match, r.pre_tot), pct(r.q3_post_track, r.post_tot),
			r.false_alarms, r.total_bytes)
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
