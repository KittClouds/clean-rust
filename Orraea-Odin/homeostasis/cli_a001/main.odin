package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import hm "../src"

build_cold_fixture :: proc() -> (m: hm.Hm_Mother_64, r: hm.Hm_Receipt_64, cor: [4]hm.Hm_Corridor_16, th: [16]i32) {
	m = hm.hm_make_mother()
	r = hm.Hm_Receipt_64{
		magic_ver = hm.HM_MAGIC, mode = u8(hm.Hm_Mode.ADAPTIVE), belnap = hm.HM_BELNAP_TRUE,
		flags = hm.HM_FLAG_ZERO_FLOAT | hm.HM_FLAG_DEFERRED | hm.HM_FLAG_MODE_LOCK | hm.HM_FLAG_STATE_KEPT,
		lanes = 64, quota_k = 24, tiny_orig_ulp = 41, tiny_rescued_ulp = 1, global_healthy = 0, dual_healthy = 64,
		quota_distinct = 384, eq_tie_dead = 40, rom_bytes = 0,
	}
	r.checksum_crc32 = hm.hm_crc32_bytes(([^]u8)(&r)[:44])
	cor[0] = hm.Hm_Corridor_16{rho_lo_bp = 3000, rho_hi_bp = 4500, role_id = 0, locked = 1}
	cor[1] = hm.Hm_Corridor_16{rho_lo_bp = 50, rho_hi_bp = 300, role_id = 1, locked = 1}
	cor[2] = hm.Hm_Corridor_16{rho_lo_bp = 10, rho_hi_bp = 150, role_id = 2, locked = 1}
	cor[3] = hm.Hm_Corridor_16{rho_lo_bp = 7000, rho_hi_bp = 9500, role_id = 3, locked = 1}
	for i in 0 ..< 16 { th[i] = i32((i + 1) * 19 - 150) }
	return
}

main :: proc() {
	args := os.args
	if len(args) >= 4 && (args[1] == "--cold-write" || args[1] == "--cold-verify" || args[1] == "--cold-tamper") {
		hz, ok := strconv.parse_u64(args[3]); if !ok { os.exit(2) }
		m, r, cor, th := build_cold_fixture()
		if args[1] == "--cold-write" {
			res := hm.hm_cold_write(args[2], &m, &r, &cor, &th, u32(hz))
			if !res.ok { os.exit(3) }
			fmt.printf("COLD_WRITE_OK H=%d abi=0x%08x inc_w=%d digest=%s\n", res.horizon, res.envelope_abi, res.incarnation_written, string(res.digest_hex[:16]))
			os.exit(0)
		} else if args[1] == "--cold-verify" {
			res := hm.hm_cold_verify(args[2], &m, &r, &cor, &th, u32(hz))
			if !res.ok { os.exit(4) }
			fmt.printf("COLD_VERIFY_OK H=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d digest=%s\n", res.horizon, res.incarnation_reopened, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:16]))
			os.exit(0)
		} else {
			bad_t := th; bad_t[7] ~= 1
			res := hm.hm_cold_verify(args[2], &m, &r, &cor, &bad_t, u32(hz))
			if res.ok { os.exit(5) }
			fmt.printf("COLD_TAMPER_CAUGHT H=%d state_ok=%v\n", hz, res.state_ok)
			os.exit(0)
		}
	}

	out_dir := args[1] if len(args) >= 2 else "."
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }

	// H02 · Tiny, Normal, Large, Arbitrary-D RMSNorm (dump raw for independent 60-digit Decimal oracle!)
	x_tiny: [256]i32; ot_orig: [256]i32; ot_resc: [256]i32
	for i in 0 ..< 256 { x_tiny[i] = 2 if (i & 1) == 0 else -1 }
	hm.hm_rmsnorm_truncated_orig(x_tiny[:], ot_orig[:], 1)
	hm.hm_rmsnorm_deferred(x_tiny[:], ot_resc[:], 1)

	x_norm: [256]i32; on_orig: [256]i32; on_resc: [256]i32
	rng := hm.hm_rng_seed(0x4802_2026)
	for i in 0 ..< 256 { x_norm[i] = i32(hm.hm_rng_range_i64(&rng, -256, 256)) }
	hm.hm_rmsnorm_truncated_orig(x_norm[:], on_orig[:], 1)
	hm.hm_rmsnorm_deferred(x_norm[:], on_resc[:], 1)

	x_large: [256]i32; ol_orig: [256]i32; ol_resc: [256]i32
	for i in 0 ..< 256 { x_large[i] = i32(hm.hm_rng_range_i64(&rng, -16384, 16384)) }
	hm.hm_rmsnorm_truncated_orig(x_large[:], ol_orig[:], 1)
	hm.hm_rmsnorm_deferred(x_large[:], ol_resc[:], 1)

	// Arbitrary D=192 + Odd power-of-2 D=128
	x128: [128]i32; o128: [128]i32
	x192: [192]i32; o192: [192]i32
	for i in 0 ..< 128 { x128[i] = i32(hm.hm_rng_range_i64(&rng, -10, 10)) }
	for i in 0 ..< 192 { x192[i] = i32(hm.hm_rng_range_i64(&rng, -10, 10)) }
	hm.hm_rmsnorm_deferred(x128[:], o128[:], 1)
	hm.hm_rmsnorm_deferred(x192[:], o192[:], 1)

	// Write RMSNorm verification CSV for Python exact Decimal check
	nsb := strings.builder_make(); defer strings.builder_destroy(&nsb)
	strings.write_string(&nsb, "regime,d,idx,x,orig,rescued\n")
	for i in 0 ..< 256 { fmt.sbprintf(&nsb, "tiny,256,%d,%d,%d,%d\n", i, x_tiny[i], ot_orig[i], ot_resc[i]) }
	for i in 0 ..< 256 { fmt.sbprintf(&nsb, "normal,256,%d,%d,%d,%d\n", i, x_norm[i], on_orig[i], on_resc[i]) }
	for i in 0 ..< 256 { fmt.sbprintf(&nsb, "large,256,%d,%d,%d,%d\n", i, x_large[i], ol_orig[i], ol_resc[i]) }
	for i in 0 ..< 128 { fmt.sbprintf(&nsb, "tiny_d128,128,%d,%d,0,%d\n", i, x128[i], o128[i]) }
	for i in 0 ..< 192 { fmt.sbprintf(&nsb, "tiny_d192,192,%d,%d,0,%d\n", i, x192[i], o192[i]) }
	_ = os.write_entire_file(fmt.tprintf("%s\\HM-A001-NORM.csv", out_dir), transmute([]u8)strings.to_string(nsb))

	// H03 · Spatial homeostasis
	gh, dh := hm.hm_spatial_homeostasis_test()

	// H04/H05 · Quota vs Fixed vs Lagged across seeds 21, 22, 23 + equal-potential obstruction
	qsb := strings.builder_make(); defer strings.builder_destroy(&qsb)
	strings.write_string(&qsb, "seed,mode,mse_x100,min_cnt,max_cnt,distinct\n")
	q_mse_max: u64 = 0; q_dist_min: u32 = 999; lag_min_r: u32 = 999
	for seed in ([?]u64{21, 22, 23}) {
		for m in ([?]hm.Hm_Mode{.THRESHOLD, .ADAPTIVE, .QUOTA}) {
			st := hm.hm_run_quota_bench(seed, m)
			mname := "fixed" if m == .THRESHOLD else ("lagged" if m == .ADAPTIVE else "quota")
			fmt.sbprintf(&qsb, "%d,%s,%d,%d,%d,%d\n", seed, mname, st.mse_x100, st.min_cnt, st.max_cnt, st.n_distinct)
			if m == .QUOTA { if st.mse_x100 > q_mse_max { q_mse_max = st.mse_x100 }; if st.n_distinct < q_dist_min { q_dist_min = st.n_distinct } }
			if m == .ADAPTIVE { if st.min_cnt < lag_min_r { lag_min_r = st.min_cnt } }
		}
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\HM-A001-QUOTA.csv", out_dir), transmute([]u8)strings.to_string(qsb))
	eq_dist, eq_dead, eq_stuck := hm.hm_quota_equal_tie_counterexample()

	// H06 · Temporal controller rescue
	bb := hm.hm_run_temporal_ctrl(0)
	pi := hm.hm_run_temporal_ctrl(1)
	rs := hm.hm_run_temporal_ctrl(2)

	// H01 · Zero-ROM rsqrt self-check
	rsq_v, rsq_ok := hm.hm_rsqrt_exact_q(65536, 24)

	// Deterministic receipt
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"homeostasis-a001-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"homeostasis-a001\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	strings.write_string(&sb, "  \"zero_float_native_core\": true,\n")
	strings.write_string(&sb, "  \"ocellus_slots_used\": 0,\n")
	strings.write_string(&sb, "  \"rsqrt_rom_bytes\": 0,\n")
	fmt.sbprintf(&sb, "  \"rsqrt_65536_q24\": {{\"ok\": %v, \"val\": %d}},\n", rsq_ok, rsq_v)
	fmt.sbprintf(&sb, "  \"spatial\": {{\"global_healthy\": %d, \"dual_healthy\": %d}},\n", gh, dh)
	fmt.sbprintf(&sb, "  \"quota\": {{\"mse_x100_max\": %d, \"distinct_min\": %d, \"lagged_min_cnt\": %d}},\n", q_mse_max, q_dist_min, lag_min_r)
	fmt.sbprintf(&sb, "  \"quota_equal_tie\": {{\"distinct\": %d, \"dead\": %d, \"stuck\": %d}},\n", eq_dist, eq_dead, eq_stuck)
	fmt.sbprintf(&sb, "  \"temporal\": {{\"bang_bang_err\": %d, \"bang_bang_swing\": %d, \"orig_pi_err\": %d, \"orig_pi_swing\": %d, \"rescued_err\": %d, \"rescued_swing\": %d}}\n",
		bb.final_err_bp, bb.max_swing_bp, pi.final_err_bp, pi.max_swing_bp, rs.final_err_bp, rs.max_swing_bp)
	strings.write_string(&sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\HM-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))
	fmt.printf("HM_A001_DONE spatial=%d->%d quota_mse_x100=%d eq_tie=%d/%d/%d temporal_swing=%d/%d->%d\n",
		gh, dh, q_mse_max, eq_dist, eq_dead, eq_stuck, bb.max_swing_bp, pi.max_swing_bp, rs.max_swing_bp)
}
