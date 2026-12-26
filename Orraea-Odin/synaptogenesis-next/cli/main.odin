package main

import "core:fmt"
import "core:os"
import "core:strings"
import sgn "../src"

OUT_DIR :: "C:/orraea-odin-target/synaptogenesis-next"

hex32 :: proc(b: [32]u8, buf: ^[64]u8) -> string {
	digits := "0123456789abcdef"
	for i in 0 ..< 32 {
		buf[i * 2] = digits[(b[i] >> 4) & 0xF]
		buf[i * 2 + 1] = digits[b[i] & 0xF]
	}
	return string(buf[:])
}

write_file_str :: proc(path: string, content: string) {
	if os.write_entire_file(path, transmute([]u8)content) != nil {
		fmt.eprintfln("WRITE_ERR %s", path)
		os.exit(1)
	}
}

build_sample_state :: proc() -> (st: sgn.Sgn_State, g: sgn.Sgn_Genome) {
	g = sgn.Sgn_Genome{arm = .PALINGENESIS_CAP, switch_margin = 2, act_miss_trig = 4, cooldown_ticks = 3, cryo_lock_hits = 3, step_gain = 1, cyto_budget = 256, cyto_reclaim = 1, cap_interval = 16}
	sgn.sgn_init_state(&st, g)
	met: sgn.Sgn_Metrics
	for k in 0 ..< 48 {
		p := sgn.sgn_predict_pre(&st, g, k & 15)
		sgn.sgn_update(&st, g, k & 15, p, (k * 3) & 7, &met)
	}
	return
}

main :: proc() {
	if len(os.args) == 3 && os.args[1] == "--dump-state" {
		st, g := build_sample_state()
		buf := make([]u8, 4 + sgn.SGN_SNAP_BYTES); defer delete(buf)
		nb, ok := sgn.sgn_state_pack(&st, buf)
		if !ok { os.exit(2) }
		if os.write_entire_file(os.args[2], buf[:nb]) != nil { os.exit(3) }
		m: sgn.Sgn_Metrics
		for t in 0 ..< 128 {
			k := (t * 5 + 3) & 15; w := (t * 3 + 1) & 7
			p := sgn.sgn_predict_pre(&st, g, k)
			sgn.sgn_update(&st, g, k, p, w, &m)
		}
		dig := sgn.sgn_state_digest(&st); hb: [64]u8
		fmt.printfln("DUMP_OK bytes=%d tick=%d next128_sha256=%s", nb, 48, hex32(dig, &hb))
		return
	}
	if len(os.args) == 3 && os.args[1] == "--restore-state" {
		data, err := os.read_entire_file(os.args[2], context.allocator)
		if err != nil { os.exit(4) }
		defer delete(data)
		st, verr := sgn.sgn_state_unpack_validated(data)
		if verr != .OK { fmt.eprintfln("UNPACK_ERR %v", verr); os.exit(5) }
		_, g := build_sample_state()
		m: sgn.Sgn_Metrics
		for t in 0 ..< 128 {
			k := (t * 5 + 3) & 15; w := (t * 3 + 1) & 7
			p := sgn.sgn_predict_pre(&st, g, k)
			sgn.sgn_update(&st, g, k, p, w, &m)
		}
		dig := sgn.sgn_state_digest(&st); hb: [64]u8
		fmt.printfln("RESTORE_OK tick=%d next128_sha256=%s", st.tick, hex32(dig, &hb))
		return
	}

	dur_s: u64 = 605 // Full 10+ minute PALINGENESIS discovery search!
	if len(os.args) == 2 && os.args[1] == "--smoke" { dur_s = 2 }

	stats: sgn.Sgn_Search_Stats
	sgn.sgn_run_discovery(dur_s, &stats)

	decay_drift, pinned_drift := sgn.sgn_verify_per_component_cryostasis()

	CONFIRM_SEED :: u64(0xCAFE_564E_2026)
	CONFIRM_SEEDS :: 64
	names := [sgn.SGN_NUM_ARMS]string{"SP_ONLY", "VERNALIS_TRI", "PALINGENESIS_CAP", "WALSH_GF2", "CYTOPLASMA", "POLYMORPH_SELECT"}

	cb := strings.builder_make(); defer strings.builder_destroy(&cb)
	fmt.sbprintf(&cb,
		"{{\n  \"schema\": \"SYNAPTOGENESIS-NEXT-PALINGENESIS-V01\",\n  \"duration_target_s\": %d,\n  \"elapsed_ms\": %d,\n  \"genomes_eval\": %d,\n  \"total_ticks\": %d,\n  \"ticks_per_sec\": %d,\n  \"cryo_decay_drift_100\": %d,\n  \"cryo_pinned_drift_1000\": %d,\n  \"arms_confirm_64seed\": [\n",
		dur_s, stats.elapsed_ms, stats.genomes_eval, stats.total_ticks, stats.ticks_per_sec, decay_drift, pinned_drift)

	for ai in 0 ..< sgn.SGN_NUM_ARMS {
		g := stats.best_per_arm[ai]
		g.arm = sgn.Sgn_Arm(ai)
		m := sgn.sgn_eval_genome(g, CONFIRM_SEED, CONFIRM_SEEDS)
		comma := "," if ai < (sgn.SGN_NUM_ARMS - 1) else ""
		fmt.sbprintf(&cb,
			"    {{\"arm\": \"%s\", \"conf_overall_pm\": %d, \"worst_hab_pm\": %d, \"regret\": %d, \"restore_before_upd\": %d, \"relearn_after_err\": %d, \"switches\": %d, \"births\": %d, \"cap_births\": %d, \"cap_reversals\": %d, \"cap_drifts\": %d, \"qst_switches\": %d, \"lst_melts\": %d, \"cryo_locked_hits\": %d, \"resident_bytes\": %d, \"work_ops\": %d, \"cyto_balanced\": %v, \"cyto_starvations\": %d, \"hab_h00\": %d, \"hab_h01\": %d, \"hab_h02\": %d, \"hab_h06\": %d, \"hab_h08\": %d, \"hab_h09\": %d, \"hab_h10\": %d, \"hab_h12\": %d, \"hab_h17\": %d, \"hab_h18\": %d}}%s\n",
			names[ai], m.overall_pm, m.worst_hab_pm, m.regret_total, m.restore_before_upd, m.relearn_after_err,
			m.switches, m.births, m.cap_births, m.cap_reversals, m.cap_drifts, m.qst_switches, m.lst_melts,
			m.cryo_locked_hits, m.resident_bytes, m.work_ops, m.cyto_ledger_balanced, m.cyto_starvations,
			m.hab_pm[0], m.hab_pm[1], m.hab_pm[2], m.hab_pm[6], m.hab_pm[8], m.hab_pm[9], m.hab_pm[10], m.hab_pm[12], m.hab_pm[17], m.hab_pm[18], comma)
	}
	fmt.sbprintf(&cb, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/PALINGENESIS-RESULTS.json", strings.to_string(cb))

	st_s, g_s := build_sample_state()
	ch_res := sgn.sgn_run_coldh_check(&st_s, g_s)
	fhb, ehb: [64]u8
	hb := strings.builder_make(); defer strings.builder_destroy(&hb)
	fmt.sbprintf(&hb,
		"{{\n  \"schema\": \"SYNAPTOGENESIS-NEXT-COLDH-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"state_bytes\": %d,\n  \"frontier_digest\": \"%s\",\n  \"envelope_digest\": \"%s\",\n  \"seal_verdict\": \"%v\",\n  \"verify_ok\": \"%v\",\n  \"verify_tamper\": \"%v\",\n  \"verify_broken_chain\": \"%v\",\n  \"restore_exact\": %v,\n  \"resume_parity\": %v,\n  \"reject_malformed\": %v,\n  \"reject_bad_idx\": %v,\n  \"reject_bad_cyto\": %v,\n  \"verified\": %v\n}}\n",
		ch_res.abi_version, ch_res.state_bytes, hex32(ch_res.frontier_digest, &fhb), hex32(ch_res.envelope_digest, &ehb),
		ch_res.seal_verdict, ch_res.verify_ok, ch_res.verify_tamper, ch_res.verify_broken,
		ch_res.restore_exact, ch_res.resume_parity, ch_res.reject_malformed, ch_res.reject_bad_idx, ch_res.reject_bad_cyto, ch_res.verified)
	write_file_str(OUT_DIR + "/COLDH-CONTINUATION-RECEIPT.json", strings.to_string(hb))

	if !ch_res.verified || pinned_drift != 0 { os.exit(1) }
	fmt.printfln("PALINGENESIS_OK elapsed_ms=%d genomes=%d ticks=%d tps=%d cryo_pin=%d coldh=%v",
		stats.elapsed_ms, stats.genomes_eval, stats.total_ticks, stats.ticks_per_sec, pinned_drift, ch_res.verified)
}
