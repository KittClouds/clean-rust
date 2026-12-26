package main

import "core:fmt"
import "core:os"
import "core:strings"
import mb "../src"

OUT_DIR :: "C:/orraea-odin-target/pantheon/runs/metabolia-a002"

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
	if len(os.args) == 3 && os.args[1] == "--dump-state" {
		st := mb.Mb2_State{k_lut = 0x1122_3344_5566_7788, h_lut = 0xEEED_DCCB_BBAA_9988, h_active = 0x0F0F, donor_mask = 0xFF, tick = 1024, rng_state = 42}
		st.ev_k[5] = 7; st.ev_h[9] = 3
		buf: [mb.MB2_SNAP_BYTES]u8
		nb, ok := mb.mb2_state_pack(&st, buf[:])
		if !ok { os.exit(2) }
		if os.write_entire_file(os.args[2], buf[:nb]) != nil { os.exit(3) }
		fmt.printfln("DUMP_OK bytes=%d tick=%d mask=0x%02x", nb, st.tick, st.donor_mask)
		return
	}
	if len(os.args) == 3 && os.args[1] == "--restore-state" {
		data, err := os.read_entire_file(os.args[2], context.allocator)
		if err != nil { os.exit(4) }
		defer delete(data)
		st, ok := mb.mb2_state_unpack(data)
		if !ok { os.exit(5) }
		fmt.printfln("RESTORE_OK tick=%d mask=0x%02x ev_k5=%d ev_h9=%d", st.tick, st.donor_mask, st.ev_k[5], st.ev_h[9])
		return
	}

	dur_s: u64 = 605 // Full 10+ minute principal POLYGENESIS crucible!
	if len(os.args) == 2 && os.args[1] == "--smoke" { dur_s = 2 }

	stats: mb.Mb2_Stats
	mb.mb2_run_crucible(dur_s, &stats)

	// Untouched 128-seed confirmation!
	CONFIRM_SEED :: u64(0xCAFE_BABE_2026)
	CONFIRM_SEEDS :: 128

	cb := strings.builder_make()
	defer strings.builder_destroy(&cb)
	fmt.sbprintf(&cb, "{{\n  \"schema\": \"PANTHEON-METABOLIA-A002-RESULTS-V01\",\n  \"duration_target_s\": %d,\n  \"elapsed_ms\": %d,\n  \"genomes_eval\": %d,\n  \"total_ticks\": %d,\n  \"ticks_per_sec\": %d,\n  \"unique_masks\": %d,\n  \"pair_evals\": %d,\n  \"triple_evals\": %d,\n  \"quad_plus_eval\": %d,\n  \"donor_calls\": [%d, %d, %d, %d, %d, %d, %d, %d],\n  \"champions\": [\n",
		dur_s, stats.elapsed_ms, stats.genomes_eval, stats.total_ticks, stats.ticks_per_sec,
		stats.unique_masks, stats.pair_evals, stats.triple_evals, stats.quad_plus_eval,
		stats.donor_calls[0], stats.donor_calls[1], stats.donor_calls[2], stats.donor_calls[3],
		stats.donor_calls[4], stats.donor_calls[5], stats.donor_calls[6], stats.donor_calls[7])

	for i in 0 ..< 6 {
		ch := stats.champions[i]
		csc := mb.mb2_eval_genome(ch.genome, CONFIRM_SEED, CONFIRM_SEEDS)
		comma := "," if i < 5 else ""
		fmt.sbprintf(&cb,
			"    {{\"role\": \"%s\", \"mask\": \"0x%02x\", \"arity\": %d, \"a\": %d, \"b\": %d, \"th_e\": %d, \"th_r\": %d, \"skip\": %d, \"shlt\": %d, \"conf_overall_pm\": %d, \"h0_virg\": %d, \"h1_stab\": %d, \"h2_abrupt\": %d, \"h3_drift\": %d, \"h4_recur\": %d, \"h5_indep\": %d, \"h6_burst\": %d, \"h8_ctx\": %d, \"h9_hid\": %d, \"k_writes\": %d, \"skipped\": %d}}%s\n",
			ch.role, ch.genome.donor_mask, mb.mb2_popcount8(ch.genome.donor_mask),
			int(ch.genome.a_gain), int(ch.genome.b_decay), int(ch.genome.theta_expr), int(ch.genome.theta_rest),
			int(ch.genome.skip_mode), int(ch.genome.use_shelter),
			csc.overall_pm, csc.h0_virgin_pm, csc.h1_stable_pm, csc.h2_abrupt_pm, csc.h3_drift_pm,
			csc.h4_recur_pm, csc.h5_indep_pm, csc.h6_burst_pm, csc.h8_ctx_pm, csc.h9_hid_pm,
			csc.k_writes, csc.skipped_ops, comma)
	}
	fmt.sbprintf(&cb, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/POLYGENESIS-RESULTS.json", strings.to_string(cb))

	// Cold-H complete state receipt
	st_snap := mb.Mb2_State{k_lut = 0x1122_3344_5566_7788, h_lut = 0xEEED_DCCB_BBAA_9988, h_active = 0x0F0F, donor_mask = stats.champions[0].genome.donor_mask, tick = 1024, rng_state = 42}
	st_snap.ev_k[5] = 7; st_snap.ev_h[9] = 3
	ch_res := mb.mb2_run_coldh_check(&st_snap)
	fh_buf, eh_buf: [64]u8
	fh := hex32(ch_res.frontier_digest, &fh_buf)
	eh := hex32(ch_res.envelope_digest, &eh_buf)
	hb := strings.builder_make()
	defer strings.builder_destroy(&hb)
	fmt.sbprintf(&hb,
		"{{\n  \"schema\": \"PANTHEON-METABOLIA-A002-COLDH-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"state_bytes\": %d,\n  \"frontier_digest\": \"%s\",\n  \"envelope_digest\": \"%s\",\n  \"seal_verdict\": \"%v\",\n  \"verify_ok\": \"%v\",\n  \"verify_tamper\": \"%v\",\n  \"verify_broken_chain\": \"%v\",\n  \"restore_exact\": %v,\n  \"verified\": %v\n}}\n",
		ch_res.abi_version, ch_res.state_bytes, fh, eh, ch_res.seal_verdict, ch_res.verify_ok, ch_res.verify_tamper, ch_res.verify_broken, ch_res.restore_exact, ch_res.verified)
	write_file_str(OUT_DIR + "/COLDH-CONTINUATION-RECEIPT.json", strings.to_string(hb))

	if !ch_res.verified { os.exit(1) }
	fmt.printfln("POLYGENESIS_OK elapsed_ms=%d genomes=%d ticks=%d tps=%d masks=%d coldh=%v",
		stats.elapsed_ms, stats.genomes_eval, stats.total_ticks, stats.ticks_per_sec, stats.unique_masks, ch_res.verified)
}
