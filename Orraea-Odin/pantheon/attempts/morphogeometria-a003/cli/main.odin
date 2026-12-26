package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import mg3 "../src"

OUT_DIR :: "C:/orraea-odin-target/pantheon/runs/morphogeometria-a003"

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
		fmt.eprintfln("WRITE_ERR %s", path); os.exit(1)
	}
}

main :: proc() {
	os.make_directory(OUT_DIR)
	dur_s: u64 = 4205 // Full authorized >= 4,200s (70-min!) principal native campaign!
	if len(os.args) == 2 && os.args[1] == "--smoke" { dur_s = 3 }
	else if len(os.args) == 3 && os.args[1] == "--principal" {
		if v, ok := strconv.parse_u64(os.args[2]); ok { dur_s = v }
	}
	t0 := time.tick_now()
	target_ns := i64(dur_s) * 1_000_000_000

	fano := mg3.MG3_FANO_7; ring := mg3.MG3_RING_7; star := mg3.MG3_STAR_7; pyr := mg3.MG3_PYRAMID_3
	sup_list := [6]u8{0x0F, 0x17, 0x1B, 0x1D, 0x2D, 0x3C}

	// Accumulators for streaming principal campaign (zero unbounded memory!)
	n_sweeps: u64 = 0
	tot_trials: u64 = 0
	r1_ex, r1_tt_ok, r1_reuse_ok: u64
	r2_chg_ok, r2_dir_ok: u64
	r3_p7_ok, r3_b4_ok, r3_mx_ok, r3_q_sum: u64
	r4_cap2_ok, r4_poly_ok, r4_exn_ok, r4_exn_gain: u64
	r5_both_ok, r5_w0_ok, r5_w1_ok, r5_holo_pm_sum, r5_arch_pm_sum: u64
	sym_acc: [10]u64; sym_cnt: [10]u64
	geom_ok: [4]u64; geom_cnt: [4]u64
	infra_pm_sum: [8]u64; infra_motors: [8]u64; infra_drops: [8]u64; infra_cnt: u64
	blk_axon_pm, blk_tau_pm, blk_tau_motors: u64
	last_log_s: i64 = 0

	// Principal diverse multi-phase campaign loop!
	for {
		sd := u64(0x3000_0000 + n_sweeps * 271)
		ba := u8(n_sweeps % 7)
		bb := u8((int(n_sweeps) % 6) + 1)
		if bb == ba { bb = (bb + 1) % 7 }
		bc := u8((ba + 2) % 7); bd := u8((bb + 3) % 7)
		bt := [4]u8{ba * 8 + u8(n_sweeps & 7), bb * 8 + u8((n_sweeps >> 3) & 7), bc * 8 + 1, bd * 8 + 2}
		noise := u64(0 if (n_sweeps & 3) != 3 else 5)

		// 1. Geometry comparison across rotating target byte-pair territories
		_, fp, fx, c2 := mg3.mg3_train_lattice(fano[:], 2, 0, bt, sd, noise)
		_, rp, rx, _  := mg3.mg3_train_lattice(ring[:], 2, 0, bt, sd, noise)
		_, sp, sx, _  := mg3.mg3_train_lattice(star[:], 2, 0, bt, sd, noise)
		_, pp, px, _  := mg3.mg3_train_lattice(pyr[:],  2, 0, bt, sd, noise)
		_ = fp; _ = rp; _ = sp; _ = pp
		if fx { geom_ok[0] += 1 }; geom_cnt[0] += 1
		if rx { geom_ok[1] += 1 }; geom_cnt[1] += 1
		if sx { geom_ok[2] += 1 }; geom_cnt[2] += 1
		if px { geom_ok[3] += 1 }; geom_cnt[3] += 1

		// 2. 10-Class Fano Symmetry Leaf-Mask Sweep (class cid = n_sweeps % 10)
		cid := int(n_sweeps % 10)
		mask := (~mg3.MG3_FANO_10_REPS[cid]) & 0x7F
		if mask == 0 { mask = 0x7F }
		_, smp, _, _ := mg3.mg3_train_lattice(fano[:], 2, 1, {0, 9, 17, 25}, sd, noise, mask)
		sym_acc[cid] += u64(smp); sym_cnt[cid] += 1

		// 3. All 5 Primary Reactions (R01..R05) — every repair exercised live!
		r1 := mg3.mg3_run_r01_pw_reuse({0, 9, 17, 25}, sd, 16)
		if r1.compile_exact { r1_ex += 1 }
		if r1.err_matches_tt { r1_tt_ok += 1 }
		if r1.reuse_acc_pm == 1000 { r1_reuse_ok += 1 }

		l1 := 1 + int(n_sweeps & 7)
		l2 := 1 + int((n_sweeps + 3) & 7)
		r2 := mg3.mg3_run_r02_cs_changing_lag(l1, l2, sd, noise)
		if r2.changed_lag_ok { r2_chg_ok += 1 }
		if r2.direct_lag1 == l1 { r2_dir_ok += 1 }

		r3 := mg3.mg3_run_r03_jester_suite(u8((sd & 0x3E) | 1), sup_list[int(n_sweeps) % 6])
		if r3.parity7_exact { r3_p7_ok += 1 }
		if r3.blind4_exact { r3_b4_ok += 1 }
		if r3.mixed_detected { r3_mx_ok += 1 }
		r3_q_sum += r3.parity7_queries + r3.blind4_queries + r3.mixed_queries

		r4 := mg3.mg3_run_r04_all_three_caps(&c2)
		if r4.cap2_ok { r4_cap2_ok += 1 }
		if r4.poly_ok { r4_poly_ok += 1 }
		if r4.exn_ok { r4_exn_ok += 1 }
		r4_exn_gain += u64(r4.exn_mdl_gain)

		r5 := mg3.mg3_run_r05_holo_both_wires({0, 9, 17, 25}, sd, int(n_sweeps % 7))
		if r5.wire0_exact { r5_w0_ok += 1 }
		if r5.wire1_exact { r5_w1_ok += 1 }
		if r5.both_wires_exact { r5_both_ok += 1 }
		r5_holo_pm_sum += u64(r5.holo_regen_pm)
		r5_arch_pm_sum += u64(r5.exact_archive_pm)

		// 4. Real 8-way Infrastructure Factorial on actual continual learning + controls!
		for m in 0 ..< 8 {
			ir := mg3.mg3_run_infra_real((m & 4) != 0, (m & 2) != 0, (m & 1) != 0, {0, 9, 17, 25}, sd)
			infra_pm_sum[m] += u64(ir.real_acc_pm)
			infra_motors[m] += ir.motors_delivered
			infra_drops[m] += ir.payloads_dropped
		}
		ba_r := mg3.mg3_run_infra_real(true, false, false, {0, 9, 17, 25}, sd, true, false)
		bt_r := mg3.mg3_run_infra_real(false, false, true, {0, 9, 17, 25}, sd, false, true)
		blk_axon_pm += u64(ba_r.real_acc_pm)
		blk_tau_pm += u64(bt_r.real_acc_pm)
		blk_tau_motors += bt_r.motors_delivered
		infra_cnt += 1

		n_sweeps += 1
		tot_trials += 22 // 4 geom + 1 sym + 5 reactions + 10 infra + 2 controls

		el_ns := i64(time.duration_nanoseconds(time.tick_since(t0)))
		el_s := el_ns / 1_000_000_000
		if el_s - last_log_s >= 300 {
			last_log_s = el_s
			fmt.printfln("[PROGRESS] elapsed_s=%d sweeps=%d trials=%d r1_ex=%d r2_chg=%d r3_b4=%d r5_both=%d",
				el_s, n_sweeps, tot_trials, r1_ex, r2_chg_ok, r3_b4_ok, r5_both_ok)
		}
		if el_ns >= target_ns { break }
	}

	// 5. Untouched 64-seed final confirmation on clean holdout seeds!
	CONF_SEEDS :: 64
	c_r1, c_r2, c_r3, c_r5: int
	for s in 0 ..< CONF_SEEDS {
		sd := u64(0xCAFE_A003_0000 + s * 313)
		if mg3.mg3_run_r01_pw_reuse({0, 9, 17, 25}, sd, 16).compile_exact { c_r1 += 1 }
		if mg3.mg3_run_r02_cs_changing_lag(2, 7, sd, 0).changed_lag_ok { c_r2 += 1 }
		if mg3.mg3_run_r03_jester_suite(0x2B, sup_list[s % 6]).blind4_exact { c_r3 += 1 }
		if mg3.mg3_run_r05_holo_both_wires({0, 9, 17, 25}, sd, s % 7).both_wires_exact { c_r5 += 1 }
	}

	// 6. Cold-H CBWA_ABI_V2_5 full mutable-state receipt
	lat_s, _, _, _ := mg3.mg3_train_lattice(fano[:], 2, 1, {0, 9, 17, 25}, 0x2026_A003)
	snap := mg3.Mg3_Snapshot{
		tick = 8192, lat = lat_s, bits_t = {0, 9, 17, 25}, seed = 0x2026_A003,
		ledger = mg3.Mg3_Ledger{initial = 1024, available = 512, consumed = 512},
	}
	ch := mg3.mg3_run_coldh_check(&snap)

	ms := u64(time.duration_milliseconds(time.tick_since(t0)))
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb,
		"{{\n  \"schema\": \"MORPHOGEOMETRIA-A003-PRINCIPAL-V01\",\n  \"duration_target_s\": %d,\n  \"elapsed_ms\": %d,\n  \"sweeps\": %d,\n  \"total_trials\": %d,\n  \"geom_exact\": {{\"FANO_7\": [%d,%d], \"RING_7\": [%d,%d], \"STAR_7\": [%d,%d], \"PYRAMID_3\": [%d,%d]}},\n  \"fano_10_sym_mean_pm\": [%d,%d,%d,%d,%d,%d,%d,%d,%d,%d],\n  \"R01_PW\": {{\"exact\": %d, \"err_tt_match\": %d, \"reuse_exact\": %d}},\n  \"R02_CS\": {{\"changed_lag_ok\": %d, \"direct_lag_ok\": %d}},\n  \"R03_JESTER\": {{\"parity7_ok\": %d, \"blind4_ok\": %d, \"mixed_ok\": %d, \"queries_total\": %d}},\n  \"R04_CAP\": {{\"cap2_ok\": %d, \"poly_ok\": %d, \"exn_ok\": %d, \"exn_g1_proposals\": %d}},\n  \"R05_HOLO\": {{\"wire0_ok\": %d, \"wire1_ok\": %d, \"both_ok\": %d, \"holo_mean_pm\": %d, \"archive_mean_pm\": %d, \"exact_state_restore\": false}},\n  \"infra_mean_pm\": [%d,%d,%d,%d,%d,%d,%d,%d],\n  \"infra_motors_A001\": %d,\n  \"ctrl_axon_blocked_pm\": %d,\n  \"ctrl_tau_blocked_pm\": %d,\n  \"ctrl_tau_blocked_motors\": %d,\n  \"confirm_64\": {{\"R01_exact\": %d, \"R02_changed_lag\": %d, \"R03_blind4\": %d, \"R05_both_wires\": %d}}\n}}\n",
		dur_s, ms, n_sweeps, tot_trials,
		geom_ok[0], geom_cnt[0], geom_ok[1], geom_cnt[1], geom_ok[2], geom_cnt[2], geom_ok[3], geom_cnt[3],
		sym_acc[0] / max(sym_cnt[0], 1), sym_acc[1] / max(sym_cnt[1], 1), sym_acc[2] / max(sym_cnt[2], 1), sym_acc[3] / max(sym_cnt[3], 1), sym_acc[4] / max(sym_cnt[4], 1),
		sym_acc[5] / max(sym_cnt[5], 1), sym_acc[6] / max(sym_cnt[6], 1), sym_acc[7] / max(sym_cnt[7], 1), sym_acc[8] / max(sym_cnt[8], 1), sym_acc[9] / max(sym_cnt[9], 1),
		r1_ex, r1_tt_ok, r1_reuse_ok, r2_chg_ok, r2_dir_ok, r3_p7_ok, r3_b4_ok, r3_mx_ok, r3_q_sum,
		r4_cap2_ok, r4_poly_ok, r4_exn_ok, r4_exn_gain,
		r5_w0_ok, r5_w1_ok, r5_both_ok, r5_holo_pm_sum / max(n_sweeps, 1), r5_arch_pm_sum / max(n_sweeps, 1),
		infra_pm_sum[0] / max(infra_cnt, 1), infra_pm_sum[1] / max(infra_cnt, 1), infra_pm_sum[2] / max(infra_cnt, 1), infra_pm_sum[3] / max(infra_cnt, 1),
		infra_pm_sum[4] / max(infra_cnt, 1), infra_pm_sum[5] / max(infra_cnt, 1), infra_pm_sum[6] / max(infra_cnt, 1), infra_pm_sum[7] / max(infra_cnt, 1),
		infra_motors[1], blk_axon_pm / max(infra_cnt, 1), blk_tau_pm / max(infra_cnt, 1), blk_tau_motors,
		c_r1, c_r2, c_r3, c_r5)
	write_file_str(OUT_DIR + "/PRINCIPAL-A003-RESULTS.json", strings.to_string(sb))

	fhb, ehb: [64]u8
	hb := strings.builder_make(); defer strings.builder_destroy(&hb)
	fmt.sbprintf(&hb,
		"{{\n  \"schema\": \"MORPHOGEOMETRIA-A003-COLDH-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"state_bytes\": %d,\n  \"frontier_digest\": \"%s\",\n  \"envelope_digest\": \"%s\",\n  \"seal_verdict\": \"%v\",\n  \"verify_ok\": \"%v\",\n  \"verify_tamper\": \"%v\",\n  \"verify_broken_chain\": \"%v\",\n  \"reject_malformed\": %v,\n  \"reject_ledger\": %v,\n  \"restore_exact\": %v,\n  \"pred_parity\": %v,\n  \"verified\": %v\n}}\n",
		ch.abi_version, ch.state_bytes, hex32(ch.frontier_digest, &fhb), hex32(ch.envelope_digest, &ehb),
		ch.seal_verdict, ch.verify_ok, ch.verify_tamper, ch.verify_broken,
		ch.reject_malformed, ch.reject_ledger, ch.restore_exact, ch.pred_parity, ch.verified)
	write_file_str(OUT_DIR + "/COLDH-CONTINUATION-RECEIPT.json", strings.to_string(hb))

	if !ch.verified { os.exit(1) }
	fmt.printfln("MORPHOGEOMETRIA_A003_OK elapsed_ms=%d sweeps=%d trials=%d r1_ex=%d r2_chg=%d r3_b4=%d r4_0d=%d/%d/%d r5_both=%d conf=%d/%d/%d/%d coldh=%v",
		ms, n_sweeps, tot_trials, r1_ex, r2_chg_ok, r3_b4_ok, r4_cap2_ok, r4_poly_ok, r4_exn_ok, r5_both_ok, c_r1, c_r2, c_r3, c_r5, ch.verified)
}
