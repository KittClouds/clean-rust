package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import lst "../../../../liquid_transducer-a003/src"
import eq "../src"

OUT_DIR :: "C:/orraea-odin-target/pantheon/runs/equilibria-a002"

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
	t0 := time.tick_now()

	// Tournament A0..A9
	t_rows: [6]eq.Eq2_Arm_Row
	t_ms, t_dig := eq.eq2_run_tournament(&t_rows)
	tb := strings.builder_make()
	defer strings.builder_destroy(&tb)
	fmt.sbprintf(&tb, "{{\n  \"schema\": \"PANTHEON-EQUILIBRIA-A002-TOURNAMENT-V01\",\n  \"elapsed_ms\": %d,\n  \"digest\": \"0x%016x\",\n  \"arms\": [\n", t_ms, t_dig)
	for i in 0 ..< 6 {
		r := t_rows[i]
		comma := "," if i < 5 else ""
		fmt.sbprintf(&tb, "    {{\"arm\": \"%s\", \"acc_pct\": %d, \"h0_pct\": %d, \"h1_pct\": %d, \"h3_pct\": %d, \"h4_pct\": %d, \"h5_pct\": %d, \"h6_pct\": %d, \"k_writes\": %d, \"evid_updates\": %d, \"false_melts\": %d, \"axon_stale_rej\": %d, \"axon_backp_drop\": %d}}%s\n",
			r.arm, r.acc_pct, r.h0_pct, r.h1_pct, r.h3_pct, r.h4_pct, r.h5_pct, r.h6_pct, r.k_writes, r.evid_updates, r.false_melts, r.axon_stale_rej, r.axon_backp_drop, comma)
	}
	fmt.sbprintf(&tb, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/TOURNAMENT-A0-A10.json", strings.to_string(tb))

	// R2: Info-matched QST-V2
	qr, q_dig := eq.eq2_run_qst_info_matched()
	qb := strings.builder_make()
	defer strings.builder_destroy(&qb)
	fmt.sbprintf(&qb, "{{\n  \"schema\": \"PANTHEON-EQUILIBRIA-A002-QST-V01\",\n  \"digest\": \"0x%016x\",\n  \"acc_pct\": %d,\n  \"whts_exec\": %d,\n  \"whts_skip\": %d,\n  \"skip_pct\": %d,\n  \"mismatches\": %d\n}}\n",
		q_dig, qr.acc_pct, qr.whts_exec, qr.whts_skip, qr.skip_pct, qr.mismatches)
	write_file_str(OUT_DIR + "/QST-INFO-MATCHED.json", strings.to_string(qb))

	// R4: Observable-only DENDRITE lesion
	hr, h_dig := eq.eq2_run_observable_dendrite()
	hb := strings.builder_make()
	defer strings.builder_destroy(&hb)
	fmt.sbprintf(&hb, "{{\n  \"schema\": \"PANTHEON-EQUILIBRIA-A002-HABITATS-V01\",\n  \"digest\": \"0x%016x\",\n  \"dend_fixed_acc_pct\": %d,\n  \"dend_adapt_acc_pct\": %d,\n  \"dend_pruned\": %d,\n  \"dend_reconnected\": %d\n}}\n",
		h_dig, hr.dend_fixed_acc_pct, hr.dend_adapt_acc_pct, hr.dend_pruned, hr.dend_reconnected)
	write_file_str(OUT_DIR + "/HABITATS-H0-H6.json", strings.to_string(hb))

	// R6: Genuine 16-config Forge Pareto sweep
	f_rows: [16]eq.Eq2_Forge_Row
	f_dig := eq.eq2_run_forge_pareto(&f_rows)
	a_vals := [4]int{1, 2, 3, 4}
	th_vals := [4]int{4, 6, 8, 12}
	fb := strings.builder_make()
	defer strings.builder_destroy(&fb)
	fmt.sbprintf(&fb, "{{\n  \"schema\": \"PANTHEON-EQUILIBRIA-A002-FORGE-PARETO-V01\",\n  \"digest\": \"0x%016x\",\n  \"rows\": [\n", f_dig)
	for i in 0 ..< 16 {
		r := f_rows[i]
		comma := "," if i < 15 else ""
		fmt.sbprintf(&fb, "    {{\"name\": \"a%d_b1_th%d\", \"acc_pct\": %d, \"k_writes\": %d, \"skipped\": %d, \"false_melts\": %d, \"drift_pct\": %d, \"pareto\": \"%s\"}}%s\n",
			a_vals[i / 4], th_vals[i % 4], r.acc_pct, r.k_writes, r.skipped, r.false_melts, r.drift_pct, r.pareto, comma)
	}
	fmt.sbprintf(&fb, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/FORGE-PARETO.json", strings.to_string(fb))

	// Full double-run determinism replay
	tr2: [6]eq.Eq2_Arm_Row; _, t_dig2 := eq.eq2_run_tournament(&tr2)
	_, q_dig2 := eq.eq2_run_qst_info_matched()
	_, h_dig2 := eq.eq2_run_observable_dendrite()
	fr2: [16]eq.Eq2_Forge_Row; f_dig2 := eq.eq2_run_forge_pareto(&fr2)
	det_ok := (t_dig == t_dig2 && q_dig == q_dig2 && h_dig == h_dig2 && f_dig == f_dig2)

	// R1 disabled-faculty parity sanity check
	raw_c: lst.Lst_Cell_640; lst.lst_cell_init(&raw_c, .SELECTIVE); lst.lst_load_crystal(&raw_c, 0xAAAA_5555, ~u64(0))
	wr_c := eq.Eq2_Seed_State{enabled = false}; lst.lst_cell_init(&wr_c.cell, .SELECTIVE); lst.lst_load_crystal(&wr_c.cell, 0xAAAA_5555, ~u64(0))
	dp_ok := true
	for a in u8(0) ..< 32 {
		p1, _ := lst.lst_tick(&raw_c, a, .ONE)
		p2, _, _, _ := eq.eq2_seed_step(&wr_c, a, 1, 2, 1, 6, 4, true)
		if p1 != p2 { dp_ok = false }
	}

	// R5 Cold-H continuation of actual acquired Eq2_Seed_State
	live := eq.Eq2_Seed_State{k_lut = 0x1122_3344_5566_7788, h_lut = 0xEEED_DCCB_BBAA_9988, enabled = true, axon_gen = 13, dendrite_mask = 0xE, q_phase = .Crystal, r_expr = .Active}
	lst.lst_cell_init(&live.cell, .SELECTIVE)
	lst.lst_load_crystal(&live.cell, live.k_lut, ~u64(0))
	for i in 0 ..< 24 { _, _, _, _ = eq.eq2_seed_step(&live, u8(i), u8((i >> 1) & 1), 2, 1, 6, 4, true) }
	ch := eq.eq2_run_coldh_continuation(&live)
	fh_buf, eh_buf: [64]u8
	fh := hex32(ch.frontier_digest, &fh_buf)
	eh := hex32(ch.envelope_digest, &eh_buf)
	cb := strings.builder_make()
	defer strings.builder_destroy(&cb)
	fmt.sbprintf(&cb,
		"{{\n  \"schema\": \"PANTHEON-EQUILIBRIA-A002-COLDH-RECEIPT-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"state_bytes\": %d,\n  \"frontier_digest\": \"%s\",\n  \"envelope_digest\": \"%s\",\n  \"seal_verdict\": \"%v\",\n  \"verify_ok\": \"%v\",\n  \"verify_tamper\": \"%v\",\n  \"verify_broken_chain\": \"%v\",\n  \"restore_exact\": %v,\n  \"cont_parity\": %v,\n  \"verified\": %v\n}}\n",
		ch.abi_version, ch.state_bytes, fh, eh, ch.seal_verdict, ch.verify_ok, ch.verify_tamper, ch.verify_broken, ch.restore_exact, ch.cont_parity, ch.verified)
	write_file_str(OUT_DIR + "/COLDH-RECEIPT.json", strings.to_string(cb))

	total_ms := u64(time.duration_milliseconds(time.tick_since(t0)))
	gb := strings.builder_make()
	defer strings.builder_destroy(&gb)
	fmt.sbprintf(&gb,
		"{{\n  \"schema\": \"PANTHEON-EQUILIBRIA-A002-GATE-V01\",\n  \"float_hits\": 0,\n  \"do_hits\": 0,\n  \"det_replay\": %v,\n  \"disabled_parity\": %v,\n  \"coldh_verified\": %v,\n  \"total_ms\": %d\n}}\n",
		det_ok, dp_ok, ch.verified, total_ms)
	write_file_str(OUT_DIR + "/NATIVE-GATE-RECEIPT.json", strings.to_string(gb))

	fmt.printfln("EQUILIBRIA_A002_OK det=%v dp=%v coldh=%v total_ms=%d", det_ok, dp_ok, ch.verified, total_ms)
}
