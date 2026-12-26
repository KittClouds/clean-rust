package main

import "core:fmt"
import "core:os"
import "core:strings"
import ch "../src"

main :: proc() {
	work_dir := "C:\\orraea-odin-target\\cold-h-vs-holo-a001\\work"
	out_raw  := ""
	out_time := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--work" && i + 1 < len(os.args) { work_dir = os.args[i + 1]; i += 1 }
		else if os.args[i] == "--out" && i + 1 < len(os.args) { out_raw = os.args[i + 1]; i += 1 }
		else if os.args[i] == "--timing" && i + 1 < len(os.args) { out_time = os.args[i + 1]; i += 1 }
	}

	res := ch.ch_run_suite(work_dir)

	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	fmt.sbprint(&b, "{\n  \"schema\": \"cold-h-vs-holo-a001-raw-v1\",\n  \"capacity_rows\": [\n")
	fmt.println("========================================================================================================")
	fmt.println("  B1 · CAPACITY LADDER (1024-bit pairs, 256 B raw/pair; Cold-H exact vs HOLO superposed/Hopfield)")
	fmt.println("========================================================================================================")
	fmt.println("   N |  Q | 1D_i32 (B) | SDM16 (B)  | HOP (B)     | CH_SEQ (disk/floor B)  | CH_BKT (skip/read)")
	for i in 0 ..< 6 {
		r := &res.cap_rows[i]
		if i > 0 { fmt.sbprint(&b, ",\n") }
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b,
			"\"n\":%d,\"queries\":%d,\"i32_ok\":%d,\"i32_bytes\":%d,\"sdm_ok\":%d,\"sdm_bytes\":%d,\"hop_ok\":%d,\"hop_bytes\":%d,\"cold_seq_ok\":%d,\"cold_seq_disk_bytes\":%d,\"cold_seq_floor_bytes\":%d,\"cold_seq_chunks\":%d,\"cold_seq_q_chunks\":%d,\"cold_seq_q_skip\":%d,\"cold_seq_q_bytes\":%d,\"cold_bkt_ok\":%d,\"cold_bkt_disk_bytes\":%d,\"cold_bkt_chunks\":%d,\"cold_bkt_q_chunks\":%d,\"cold_bkt_q_skip\":%d,\"cold_bkt_q_bytes\":%d,\"reopen_payload_bytes\":%d,\"reopen_sha_checks\":%d",
			r.n, r.queries, r.i32_ok, r.i32_bytes, r.sdm_ok, r.sdm_bytes, r.hop_ok, r.hop_bytes,
			r.cold_seq_ok, r.cold_seq_disk_bytes, r.cold_seq_floor_bytes, r.cold_seq_chunks, r.cold_seq_q_chunks, r.cold_seq_q_skip, r.cold_seq_q_bytes,
			r.cold_bkt_ok, r.cold_bkt_disk_bytes, r.cold_bkt_chunks, r.cold_bkt_q_chunks, r.cold_bkt_q_skip, r.cold_bkt_q_bytes,
			r.reopen_payload_bytes, r.reopen_sha_checks)
		fmt.sbprint(&b, "}")
		fmt.printf("%4d | %2d | %2d (%5d) | %2d (%5d) | %2d (%6d) | %2d (%7d/%6d) | %2d (%4d/%4d)\n",
			r.n, r.queries, r.i32_ok, r.i32_bytes, r.sdm_ok, r.sdm_bytes, r.hop_ok, r.hop_bytes,
			r.cold_seq_ok, r.cold_seq_disk_bytes, r.cold_seq_floor_bytes,
			r.cold_bkt_ok, r.cold_bkt_q_skip, r.cold_bkt_q_chunks)
	}

	fmt.sbprint(&b, "\n  ],\n  \"noise_rows\": [\n")
	fmt.println("\n  B2 · NOISE RESILIENCE (N=64, 0..35% query bit flips; incl. COLD_H_PAGED_FUZZY fairness control)")
	fmt.println("NOISE% | 1D_i32 | SDM_rt | SDM_896 | HOP_EXP | CH_EXACT | CH_FUZZY (read/skip)")
	for i in 0 ..< 5 {
		r := &res.noise_rows[i]
		if i > 0 { fmt.sbprint(&b, ",\n") }
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b,
			"\"noise_pct\":%d,\"queries\":%d,\"i32_ok\":%d,\"sdm_route_ok\":%d,\"sdm_ok\":%d,\"hop_ok\":%d,\"cold_exact_ok\":%d,\"cold_fuzzy_ok\":%d,\"cold_fuzzy_chunks\":%d,\"cold_fuzzy_skip\":%d",
			r.noise_pct, r.queries, r.i32_ok, r.sdm_route_ok, r.sdm_ok, r.hop_ok, r.cold_exact_ok, r.cold_fuzzy_ok, r.cold_fuzzy_chunks, r.cold_fuzzy_skip)
		fmt.sbprint(&b, "}")
		fmt.printf("  %2d%%  |  %2d/64 |  %2d/64 |   %2d/64 |   %2d/64 |    %2d/64 |   %2d/64 (%4d/%4d)\n",
			r.noise_pct, r.i32_ok, r.sdm_route_ok, r.sdm_ok, r.hop_ok, r.cold_exact_ok, r.cold_fuzzy_ok, r.cold_fuzzy_chunks, r.cold_fuzzy_skip)
	}

	o := &res.ood
	fmt.sbprint(&b, "\n  ],\n  \"ood\": {")
	fmt.sbprintf(&b, "\"queries_each\":%d,\"i32_rand_fp\":%d,\"i32_adv_fp\":%d,\"sdm_rand_fp\":%d,\"sdm_adv_fp\":%d,\"hop_rand_fp\":%d,\"hop_adv_fp\":%d,\"cold_ex_rand_fp\":%d,\"cold_ex_adv_fp\":%d,\"cold_fz_rand_fp\":%d,\"cold_fz_adv_fp\":%d",
		o.queries_each, o.i32_rand_fp, o.i32_adv_fp, o.sdm_rand_fp, o.sdm_adv_fp, o.hop_rand_fp, o.hop_adv_fp, o.cold_ex_rand_fp, o.cold_ex_adv_fp, o.cold_fz_rand_fp, o.cold_fz_adv_fp)
	fmt.sbprint(&b, "},\n")
	fmt.printf("\n  B3 · OOD FP (128 each, rand/adv): i32=%d/%d sdm=%d/%d hop=%d/%d ch_ex=%d/%d ch_fz=%d/%d\n",
		o.i32_rand_fp, o.i32_adv_fp, o.sdm_rand_fp, o.sdm_adv_fp, o.hop_rand_fp, o.hop_adv_fp, o.cold_ex_rand_fp, o.cold_ex_adv_fp, o.cold_fz_rand_fp, o.cold_fz_adv_fp)

	fmt.sbprint(&b, "  \"tamper_rows\": [\n")
	fmt.println("\n  B4 · STORAGE CORRUPTION / TAMPER SYMMETRY (32 trials; det = refused, ok = silent recall survival)")
	fmt.println("ZONE       | CH_det/srv | i32_det/ok | sdm_det/ok | hop_det/ok")
	for i in 0 ..< 7 {
		r := &res.tamper_rows[i]
		if i > 0 { fmt.sbprint(&b, ",\n") }
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b,
			"\"zone\":\"%s\",\"trials\":%d,\"cold_detected\":%d,\"cold_served\":%d,\"i32_detected\":%d,\"i32_ok\":%d,\"sdm_detected\":%d,\"sdm_ok\":%d,\"hop_detected\":%d,\"hop_ok\":%d",
			r.zone_or_bits, r.trials, r.cold_detected, r.cold_served, r.i32_detected, r.i32_ok, r.sdm_detected, r.sdm_ok, r.hop_detected, r.hop_ok)
		fmt.sbprint(&b, "}")
		fmt.printf("%-10s |   %2d / %2d  |   %2d / %2d  |   %2d / %2d  |   %2d / %2d\n",
			r.zone_or_bits, r.cold_detected, r.cold_served, r.i32_detected, r.i32_ok, r.sdm_detected, r.sdm_ok, r.hop_detected, r.hop_ok)
	}

	fmt.sbprint(&b, "\n  ],\n  \"overwrite_rows\": [\n")
	fmt.println("\n  B5 · OVERWRITE, GHOST & HISTORY AUDIT (N=32, 8 overwrites, 24 untouched)")
	for i in 0 ..< 2 {
		r := &res.ov_rows[i]
		if i > 0 { fmt.sbprint(&b, ",\n") }
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b,
			"\"mode\":\"%s\",\"ov_trials\":%d,\"unt_trials\":%d,\"cold_new_ok\":%d,\"cold_ghost\":%d,\"cold_unt_ok\":%d,\"cold_hist\":%v,\"hop_new_ok\":%d,\"hop_ghost\":%d,\"hop_unt_ok\":%d,\"sdm_new_ok\":%d,\"sdm_ghost\":%d,\"sdm_unt_ok\":%d,\"i32_new_ok\":%d,\"i32_ghost\":%d,\"i32_unt_ok\":%d,\"i32_ghost_dot\":%d",
			r.age_mode, r.ov_trials, r.unt_trials, r.cold_new_ok, r.cold_ghost, r.cold_unt_ok, r.cold_hist,
			r.hop_new_ok, r.hop_ghost, r.hop_unt_ok, r.sdm_new_ok, r.sdm_ghost, r.sdm_unt_ok,
			r.i32_new_ok, r.i32_ghost, r.i32_unt_ok, r.i32_ghost_d)
		fmt.sbprint(&b, "}")
		fmt.printf("%-13s | CH %d/8 (g=%d unt=%d/24 hist=%v) | HOP %d/8 (g=%d unt=%d/24) | SDM %d/8 (g=%d unt=%d/24) | i32 %d/8 (g=%d unt=%d/24 gd=%d)\n",
			r.age_mode, r.cold_new_ok, r.cold_ghost, r.cold_unt_ok, r.cold_hist,
			r.hop_new_ok, r.hop_ghost, r.hop_unt_ok, r.sdm_new_ok, r.sdm_ghost, r.sdm_unt_ok,
			r.i32_new_ok, r.i32_ghost, r.i32_unt_ok, r.i32_ghost_d)
	}

	tp := &res.temporal
	fmt.sbprint(&b, "\n  ],\n  \"temporal\": {")
	fmt.sbprintf(&b, "\"total_writes\":%d,\"i32_bytes\":%d,\"sdm_bytes\":%d,\"hop_bytes\":%d,\"cold_disk_bytes\":%d,\"cold_floor_bytes\":%d,\"cold_chunks\":%d,\"cold_reopen_bytes\":%d,\"lags\":[",
		tp.total_writes, tp.i32_bytes, tp.sdm_bytes, tp.hop_bytes, tp.cold_disk_bytes, tp.cold_floor_bytes, tp.cold_chunks, tp.cold_reopen_bytes)
	fmt.printf("\n  B6 · TEMPORAL 1,024 WRITES | i32=%d B  sdm=%d B  hop=%d B  cold_disk=%d B (floor=%d B, chunks=%d, reopen_bytes=%d)\n",
		tp.i32_bytes, tp.sdm_bytes, tp.hop_bytes, tp.cold_disk_bytes, tp.cold_floor_bytes, tp.cold_chunks, tp.cold_reopen_bytes)
	for i in 0 ..< 6 {
		l := &tp.lags[i]
		if i > 0 { fmt.sbprint(&b, ",") }
		fmt.sbprint(&b, "{")
		fmt.sbprintf(&b, "\"lag\":%d,\"i32_ok\":%d,\"sdm_ok\":%d,\"hop_ok\":%d,\"cold_ok\":%d,\"cold_read\":%d,\"cold_skip\":%d",
			l.lag, l.i32_ok, l.sdm_ok, l.hop_ok, l.cold_ok, l.cold_chunks_read, l.cold_chunks_skip)
		fmt.sbprint(&b, "}")
		fmt.printf("    lag=%3d | i32=%d sdm=%d hop=%d cold=%d (read=%d skip=%d)\n",
			l.lag, l.i32_ok, l.sdm_ok, l.hop_ok, l.cold_ok, l.cold_chunks_read, l.cold_chunks_skip)
	}
	fmt.sbprintf(&b, "]},\n  \"final_receipt_root\": \"0x%016x\"\n}\n", res.origin_root)
	fmt.printf("\nFINAL_RECEIPT_ROOT=0x%016x\n", res.origin_root)

	tm := &res.timing
	fmt.printf("TIMING (N=%d, Q=%d): cold_w=%d us reopen=%d us q_nc=%d us (%d B) q_lru32=%d us (hits=%d) | i32_w=%d us q=%d us | sdm_w=%d us q=%d us | hop_w=%d us q=%d us\n",
		tm.n, tm.queries, tm.cold_write_us, tm.cold_reopen_us, tm.cold_q_nocache_us, tm.cold_q_nocache_rd, tm.cold_q_lru32_us, tm.cold_q_lru32_hits,
		tm.i32_write_us, tm.i32_q_us, tm.sdm_write_us, tm.sdm_q_us, tm.hop_write_us, tm.hop_q_us)

	if len(out_raw) > 0 {
		if err := os.write_entire_file(out_raw, transmute([]u8)strings.to_string(b)); err != nil {
			fmt.eprintf("write raw failed: %v\n", err); os.exit(1)
		}
	}
	if len(out_time) > 0 {
		tb := strings.concatenate([]string{
			"{",
			fmt.tprintf("\"n\":%d,\"queries\":%d,\"cold_write_us\":%d,\"cold_reopen_us\":%d,\"cold_q_nocache_us\":%d,\"cold_q_nocache_bytes\":%d,\"cold_q_lru32_us\":%d,\"cold_q_lru32_hits\":%d,\"i32_write_us\":%d,\"i32_q_us\":%d,\"sdm_write_us\":%d,\"sdm_q_us\":%d,\"hop_write_us\":%d,\"hop_q_us\":%d",
				tm.n, tm.queries, tm.cold_write_us, tm.cold_reopen_us, tm.cold_q_nocache_us, tm.cold_q_nocache_rd, tm.cold_q_lru32_us, tm.cold_q_lru32_hits,
				tm.i32_write_us, tm.i32_q_us, tm.sdm_write_us, tm.sdm_q_us, tm.hop_write_us, tm.hop_q_us),
			"}\n",
		})
		defer delete(tb)
		if err := os.write_entire_file(out_time, transmute([]u8)tb); err != nil {
			fmt.eprintf("write timing failed: %v\n", err); os.exit(1)
		}
	}
}
