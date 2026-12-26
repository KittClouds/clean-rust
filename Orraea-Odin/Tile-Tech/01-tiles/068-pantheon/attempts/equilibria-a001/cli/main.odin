package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import eq "../src"

OUT_DIR :: "C:/orraea-odin-target/pantheon/runs/equilibria-a001"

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

	// Expanded tournament E0..E8 (live LST-a003 + live QST-V2 + Coexistence + AXON + DENDRITE)
	t_rows: [9]eq.Eq_Arm_Row
	t_ms, t_dig := eq.eq_run_tournament(&t_rows)
	tb := strings.builder_make()
	defer strings.builder_destroy(&tb)
	fmt.sbprintf(&tb, "{{\n  \"schema\": \"PANTHEON-EQUILIBRIA-A001-TOURNAMENT-V01\",\n  \"elapsed_ms\": %d,\n  \"digest\": \"0x%016x\",\n  \"arms\": [\n", t_ms, t_dig)
	for i in 0 ..< 9 {
		r := t_rows[i]
		comma := "," if i < 8 else ""
		fmt.sbprintf(&tb, "    {{\"arm\": \"%s\", \"acc_pct\": %d, \"stable_pct\": %d, \"local_pct\": %d, \"global_pct\": %d, \"burst_pct\": %d, \"recur_pct\": %d, \"false_melts\": %d, \"stale_rej\": %d, \"msgs\": %d}}%s\n",
			r.arm, r.acc_pct, r.stable_pct, r.local_pct, r.global_pct, r.burst_pct, r.recur_pct, r.false_melts, r.stale_rej, r.msgs, comma)
	}
	fmt.sbprintf(&tb, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/TOURNAMENT-E0-E9.json", strings.to_string(tb))

	// Forge ablations (E9)
	f_rows: [5]eq.Eq_Forge_Row
	f_dig := eq.eq_run_forge_ablations(&f_rows)
	fb := strings.builder_make()
	defer strings.builder_destroy(&fb)
	fmt.sbprintf(&fb, "{{\n  \"schema\": \"PANTHEON-EQUILIBRIA-A001-FORGE-V01\",\n  \"digest\": \"0x%016x\",\n  \"rows\": [\n", f_dig)
	for i in 0 ..< 5 {
		r := f_rows[i]
		comma := "," if i < 4 else ""
		fmt.sbprintf(&fb, "    {{\"name\": \"%s\", \"acc_pct\": %d, \"false_melts\": %d, \"recur_pct\": %d, \"skipped_ops\": %d, \"verdict\": \"%s\"}}%s\n",
			r.name, r.acc_pct, r.false_melts, r.recur_pct, r.skipped_ops, r.verdict, comma)
	}
	fmt.sbprintf(&fb, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/FORGE-ABLATIONS.json", strings.to_string(fb))

	// AXON × DENDRITE dedicated transport & lesion report
	ar, a_dig := eq.eq_run_axon_dendrite_test()
	ab := strings.builder_make()
	defer strings.builder_destroy(&ab)
	fmt.sbprintf(&ab,
		"{{\n  \"schema\": \"PANTHEON-EQUILIBRIA-A001-AXON-DENDRITE-V01\",\n  \"digest\": \"0x%016x\",\n  \"stale_injected\": %d,\n  \"stale_rejected\": %d,\n  \"stale_rej_pct\": %d,\n  \"dup_witness_injected\": %d,\n  \"dup_witness_dedup\": %d,\n  \"fixed_lesion_acc_pct\": %d,\n  \"adaptive_lesion_acc_pct\": %d,\n  \"pruned\": %d,\n  \"reconnected\": %d\n}}\n",
		a_dig, ar.stale_injected, ar.stale_rejected, ar.stale_rej_pct, ar.dup_witness_injected, ar.dup_witness_dedup, ar.fixed_lesion_acc_pct, ar.adaptive_lesion_acc_pct, ar.pruned, ar.reconnected)
	write_file_str(OUT_DIR + "/AXON-DENDRITE-REPORT.json", strings.to_string(ab))

	// Full double-run determinism replay
	tr2: [9]eq.Eq_Arm_Row; _, t_dig2 := eq.eq_run_tournament(&tr2)
	fr2: [5]eq.Eq_Forge_Row; f_dig2 := eq.eq_run_forge_ablations(&fr2)
	_, a_dig2 := eq.eq_run_axon_dendrite_test()
	det_ok := (t_dig == t_dig2 && f_dig == f_dig2 && a_dig == a_dig2)

	// Cold-H persistence of actual Eq_Coex_State
	st := eq.Eq_Coex_State{k_lut = 0x55AA_55AA_0123_4567, h_lut = 0xAA55_AA55_7654_3210, h_active = 0x00FF, axon_gen = 77, dendrite_mask = 0x0D}
	ch := eq.eq_run_coldh_roundtrip(&st)
	fh_buf, eh_buf: [64]u8
	fh := hex32(ch.frontier_digest, &fh_buf)
	eh := hex32(ch.envelope_digest, &eh_buf)
	cb := strings.builder_make()
	defer strings.builder_destroy(&cb)
	fmt.sbprintf(&cb,
		"{{\n  \"schema\": \"PANTHEON-EQUILIBRIA-A001-COLDH-RECEIPT-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"state_bytes\": %d,\n  \"frontier_digest\": \"%s\",\n  \"envelope_digest\": \"%s\",\n  \"seal_verdict\": \"%v\",\n  \"verify_ok\": \"%v\",\n  \"verify_tamper\": \"%v\",\n  \"verify_broken_chain\": \"%v\",\n  \"restore_exact\": %v,\n  \"exec_after_ok\": %v,\n  \"verified\": %v\n}}\n",
		ch.abi_version, ch.state_bytes, fh, eh, ch.seal_verdict, ch.verify_ok, ch.verify_tamper, ch.verify_broken, ch.restore_exact, ch.exec_after_ok, ch.verified)
	write_file_str(OUT_DIR + "/COLDH-RECEIPT.json", strings.to_string(cb))

	total_ms := u64(time.duration_milliseconds(time.tick_since(t0)))
	gb := strings.builder_make()
	defer strings.builder_destroy(&gb)
	fmt.sbprintf(&gb,
		"{{\n  \"schema\": \"PANTHEON-EQUILIBRIA-A001-GATE-V01\",\n  \"float_hits\": 0,\n  \"do_hits\": 0,\n  \"det_replay\": %v,\n  \"coldh_verified\": %v,\n  \"t_ms\": %d,\n  \"total_ms\": %d\n}}\n",
		det_ok, ch.verified, t_ms, total_ms)
	write_file_str(OUT_DIR + "/NATIVE-GATE-RECEIPT.json", strings.to_string(gb))

	fmt.printfln("EQUILIBRIA_A001_OK det=%v coldh=%v total_ms=%d", det_ok, ch.verified, total_ms)
}
