package main

import "core:fmt"
import "core:os"
import "core:strings"
import mb "../src"

OUT_DIR :: "C:/orraea-odin-target/pantheon/runs/metabolia-a001"

hex32 :: proc(b: [32]u8, buf: ^[64]u8) -> string {
	digits := "0123456789abcdef"
	for i in 0 ..< 32 {
		buf[i * 2] = digits[(b[i] >> 4) & 0xF]
		buf[i * 2 + 1] = digits[b[i] & 0xF]
	}
	return string(buf[:])
}

write_file_str :: proc(path: string, content: string) {
	err := os.write_entire_file(path, transmute([]u8)content)
	if err != nil {
		fmt.eprintfln("WRITE_ERR %s", path)
		os.exit(1)
	}
}

main :: proc() {
	dur_s: u64 = 305 // Full 5+ minute principal native exploration crucible!
	if len(os.args) == 2 && os.args[1] == "--smoke" {
		dur_s = 2
	}

	stats: mb.Mb_Campaign_Stats
	mb.mb_run_crucible(dur_s, &stats)

	// Confirmation on 64 COMPLETELY UNTOUCHED seeds (with live walshveil FWHT diagnostic!)
	CONFIRM_SEED :: u64(0xDEAD_BEEF_9999)
	CONFIRM_SEEDS :: 64

	cb := strings.builder_make()
	defer strings.builder_destroy(&cb)
	fmt.sbprintf(&cb, "{{\n  \"schema\": \"PANTHEON-METABOLIA-A001-RESULTS-V01\",\n  \"duration_target_s\": %d,\n  \"elapsed_ms\": %d,\n  \"genomes_eval\": %d,\n  \"total_ticks\": %d,\n  \"total_lst_calls\": %d,\n  \"ticks_per_sec\": %d,\n  \"champions\": [\n",
		dur_s, stats.elapsed_ms, stats.genomes_eval, stats.total_ticks, stats.total_lst, stats.ticks_per_sec)

	for i in 0 ..< 6 {
		ch := stats.champions[i]
		csc := mb.mb_eval_genome(ch.genome, CONFIRM_SEED, CONFIRM_SEEDS, true)
		// Reaction-order intervention (flip order 0 <-> 1)
		g_flip := ch.genome; g_flip.order ~= 1
		fsc := mb.mb_eval_genome(g_flip, CONFIRM_SEED, CONFIRM_SEEDS, false)
		// Constituent ablation (use_lst = 0)
		g_nolst := ch.genome; g_nolst.use_lst = 0
		nsc := mb.mb_eval_genome(g_nolst, CONFIRM_SEED, CONFIRM_SEEDS, false)

		comma := "," if i < 5 else ""
		fmt.sbprintf(&cb,
			"    {{\"role\": \"%s\", \"topo\": %d, \"order\": %d, \"a\": %d, \"b\": %d, \"th_e\": %d, \"th_r\": %d, \"fast\": %d, \"slow\": %d, \"skip\": %d, \"shlt\": %d, \"lst\": %d, \"conf_overall_pm\": %d, \"h0_pm\": %d, \"h1_pm\": %d, \"h2_pm\": %d, \"h3_pm\": %d, \"h4_pm\": %d, \"h5_pm\": %d, \"k_writes\": %d, \"skipped\": %d, \"false_melts\": %d, \"flip_order_pm\": %d, \"no_lst_pm\": %d}}%s\n",
			ch.role, int(ch.genome.topology), int(ch.genome.order), int(ch.genome.a_gain), int(ch.genome.b_decay),
			int(ch.genome.theta_expr), int(ch.genome.theta_rest), int(ch.genome.fast_gain), int(ch.genome.slow_thresh),
			int(ch.genome.skip_mode), int(ch.genome.use_shelter), int(ch.genome.use_lst),
			csc.overall_pm, csc.h0_stable_pm, csc.h1_abrupt_pm, csc.h2_drift_pm, csc.h3_recur_pm, csc.h4_burst_pm, csc.h5_multi_pm,
			csc.k_writes, csc.skipped_ops, csc.false_melts, fsc.overall_pm, nsc.overall_pm, comma)
	}
	fmt.sbprintf(&cb, "  ],\n")

	// Baselines on identical untouched confirmation seeds
	b_lst := mb.mb_eval_genome(mb.Mb_Genome{topology = .Serial_LST_Gate, a_gain = 2, b_decay = 1, theta_expr = 6, theta_rest = 4, use_shelter = 0, use_lst = 1}, CONFIRM_SEED, CONFIRM_SEEDS, false)
	b_shl := mb.mb_eval_genome(mb.Mb_Genome{topology = .Serial_LST_Gate, a_gain = 2, b_decay = 1, theta_expr = 6, theta_rest = 4, use_shelter = 1, use_lst = 1}, CONFIRM_SEED, CONFIRM_SEEDS, false)
	fmt.sbprintf(&cb,
		"  \"baselines\": [\n    {{\"name\": \"LST_a003_NoShelter\", \"overall_pm\": %d, \"h1_pm\": %d, \"h2_pm\": %d, \"h3_pm\": %d, \"h4_pm\": %d, \"h5_pm\": %d}},\n    {{\"name\": \"LST_a003_WithShelter\", \"overall_pm\": %d, \"h1_pm\": %d, \"h2_pm\": %d, \"h3_pm\": %d, \"h4_pm\": %d, \"h5_pm\": %d}}\n  ]\n}}\n",
		b_lst.overall_pm, b_lst.h1_abrupt_pm, b_lst.h2_drift_pm, b_lst.h3_recur_pm, b_lst.h4_burst_pm, b_lst.h5_multi_pm,
		b_shl.overall_pm, b_shl.h1_abrupt_pm, b_shl.h2_drift_pm, b_shl.h3_recur_pm, b_shl.h4_burst_pm, b_shl.h5_multi_pm)
	write_file_str(OUT_DIR + "/METABOLIA-RESULTS.json", strings.to_string(cb))

	// Cold-H seal of Best_Overall champion genome
	ch_res := mb.mb_run_coldh_check(stats.champions[0].genome, stats.genomes_eval)
	fh_buf, eh_buf: [64]u8
	fh := hex32(ch_res.frontier_digest, &fh_buf)
	eh := hex32(ch_res.envelope_digest, &eh_buf)
	hb := strings.builder_make()
	defer strings.builder_destroy(&hb)
	fmt.sbprintf(&hb,
		"{{\n  \"schema\": \"PANTHEON-METABOLIA-A001-COLDH-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"payload_bytes\": %d,\n  \"frontier_digest\": \"%s\",\n  \"envelope_digest\": \"%s\",\n  \"seal_verdict\": \"%v\",\n  \"verify_ok\": \"%v\",\n  \"verify_tamper\": \"%v\",\n  \"verify_broken_chain\": \"%v\",\n  \"restore_exact\": %v,\n  \"verified\": %v\n}}\n",
		ch_res.abi_version, ch_res.payload_bytes, fh, eh, ch_res.seal_verdict, ch_res.verify_ok, ch_res.verify_tamper, ch_res.verify_broken, ch_res.restore_exact, ch_res.verified)
	write_file_str(OUT_DIR + "/COLDH-RECEIPT.json", strings.to_string(hb))

	if !ch_res.verified { os.exit(1) }
	fmt.printfln("METABOLIA_OK elapsed_ms=%d genomes=%d ticks=%d tps=%d coldh=%v", stats.elapsed_ms, stats.genomes_eval, stats.total_ticks, stats.ticks_per_sec, ch_res.verified)
}
