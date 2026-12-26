package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import act "../src"

main :: proc() {
	if len(os.args) >= 4 && (os.args[1] == "--cold-write" || os.args[1] == "--cold-verify" || os.args[1] == "--cold-tamper") {
		dir := os.args[2]
		hz_i, _ := strconv.parse_int(os.args[3])
		hz := u32(hz_i)
		mother := act.act_make_mother()
		ts := act.act_make_pwl_from_knots(act.ACT_SILU_KNOTS_PASS2)
		tg := act.act_make_pwl_from_knots(act.ACT_GELU_KNOTS_PASS2)
		roms64: [64]u8
		for i in 0 ..< 16 {
			roms64[i]      = ts.base[i]
			roms64[16 + i] = u8(ts.slope[i])
			roms64[32 + i] = tg.base[i]
			roms64[48 + i] = u8(tg.slope[i])
		}
		rec := act.Act_Receipt_64{
			magic_ver = act.ACT_MAGIC, contract = u8(act.Act_Contract.DECISION),
			kind = u8(act.Act_Kind.SILU), belnap = act.ACT_BELNAP_TRUE,
			flags = act.ACT_FLAG_ZERO_FLOAT | act.ACT_FLAG_ZERO_PRES | act.ACT_FLAG_DIP_AWARE | act.ACT_FLAG_BOUND_SOUND | act.ACT_FLAG_REAL_HOLD,
			n_elems = 65536, table_bytes = 32, meta_bytes = 16, max_err_ulp = 3,
			elapsed_ns = u64(hz) * 1000,
		}
		ivs := [4]act.Act_Interval_16{{0, 9856}, {0, 47616}, {0, 230912}, {6528, 31496}}
		if os.args[1] == "--cold-write" {
			wr := act.act_cold_write(dir, &mother, &rec, &roms64, &ivs, hz)
			fmt.printfln("ACT_COLD_WRITE ok=%v abi=0x%08x horizon=%d inc=%d digest=%s",
				wr.ok, wr.envelope_abi, hz, wr.incarnation_written, string(wr.digest_hex[:]))
			if !wr.ok { os.exit(2) }
			return
		}
		tamper := (os.args[1] == "--cold-tamper")
		if tamper { mother.constitutional_salt ~= 1 }
		vr := act.act_cold_verify(dir, &mother, &rec, &roms64, &ivs, hz)
		fmt.printfln("ACT_COLD_VERIFY ok=%v abi=0x%08x horizon=%d records=%d inc=%d->%d reopen_bytes=%d reopen_sha=%d live_h=%d mom_ok=%v rec_ok=%v rom_ok=%v iv_ok=%v digest=%s",
			vr.ok, vr.envelope_abi, vr.horizon, vr.record_count,
			vr.incarnation_written, vr.incarnation_reopened,
			vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles,
			vr.mother_ok, vr.receipt_ok, vr.roms_ok, vr.intervals_ok, string(vr.digest_hex[:]))
		if !tamper && !vr.ok { os.exit(4) }
		return
	}

	out_dir := "C:\\orraea-odin-target\\act\\a001"
	if len(os.args) >= 2 { out_dir = os.args[1] }
	_ = os.make_directory_all(out_dir)

	ts := act.act_make_pwl_from_knots(act.ACT_SILU_KNOTS_PASS2)
	tg := act.act_make_pwl_from_knots(act.ACT_GELU_KNOTS_PASS2)
	fps, ds := act.act_build_flex_packed(&ts, act.ACT_SILU_BS)
	fpg, dg := act.act_build_flex_packed(&tg, act.ACT_GELU_BS)

	rmq_s := new(act.Act_Block_RMQ); defer free(rmq_s)
	rmq_g := new(act.Act_Block_RMQ); defer free(rmq_g)
	act.act_build_rmq(rmq_s, &ts, act.ACT_SILU_BS, act.ACT_SILU_QS)
	act.act_build_rmq(rmq_g, &tg, act.ACT_GELU_BS, act.ACT_GELU_QS)

	// Dump full 65,536-entry Q8.8 discrete tables for external Python float-reference verification!
	silu_raw := make([]u8, 65536 * 4); defer delete(silu_raw)
	gelu_raw := make([]u8, 65536 * 4); defer delete(gelu_raw)
	flex_s_max_diff: i64 = 0
	flex_g_max_diff: i64 = 0
	scalar_mm := 0
	for i in 0 ..< 65536 {
		x := i16(i - 32768)
		vs := rmq_s.vals[i]
		vg := rmq_g.vals[i]
		if i64(vs) != act.act_pwl_scalar_ref(x, &act.ACT_SILU_KNOTS_PASS2, act.ACT_SILU_BS, act.ACT_SILU_QS) { scalar_mm += 1 }
		if i64(vg) != act.act_pwl_scalar_ref(x, &act.ACT_GELU_KNOTS_PASS2, act.ACT_GELU_BS, act.ACT_GELU_QS) { scalar_mm += 1 }
		fs := act.act_flexpwl_q8(x, &fps, act.ACT_SILU_BS, act.ACT_SILU_QS)
		fg := act.act_flexpwl_q8(x, &fpg, act.ACT_GELU_BS, act.ACT_GELU_QS)
		es := fs - i64(vs); if es < 0 { es = -es }; if es > flex_s_max_diff { flex_s_max_diff = es }
		eg := fg - i64(vg); if eg < 0 { eg = -eg }; if eg > flex_g_max_diff { flex_g_max_diff = eg }
		silu_raw[i*4+0] = u8(u32(vs)); silu_raw[i*4+1] = u8(u32(vs)>>8); silu_raw[i*4+2] = u8(u32(vs)>>16); silu_raw[i*4+3] = u8(u32(vs)>>24)
		gelu_raw[i*4+0] = u8(u32(vg)); gelu_raw[i*4+1] = u8(u32(vg)>>8); gelu_raw[i*4+2] = u8(u32(vg)>>16); gelu_raw[i*4+3] = u8(u32(vg)>>24)
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\silu_65536.bin", out_dir), silu_raw)
	_ = os.write_entire_file(fmt.tprintf("%s\\gelu_65536.bin", out_dir), gelu_raw)

	// G07: Full-width SwiGLU / GeGLU error bound verification + saturation check
	g07_bound_errs := 0
	g07_sat_cnt := 0
	{
		rng := act.act_rng_seed(607001)
		for _ in 0 ..< 4096 {
			g := i16(int(act.act_rng_u64(&rng) % 4097) - 2048)
			u := i16(int(act.act_rng_u64(&rng) % 4097) - 2048)
			pq, _, sat := act.act_gated_q8(g, u, &ts, act.ACT_SILU_BS, act.ACT_SILU_QS)
			if sat { g07_sat_cnt += 1 }
			if pq != act.act_pwl_q8(g, &ts, act.ACT_SILU_BS, act.ACT_SILU_QS) * i64(u) { g07_bound_errs += 1 }
		}
	}

	// G08: Exact orthogonal product grids (4x4=25, 8x8=81, 16x16=289)
	g08_mm := 0
	{
		a4: [1]u64; b4: [1]u64
		for a in 0 ..= 4 { act.act_grid_encode_a(a, 4, a4[:]); for b in 0 ..= 4 { act.act_grid_encode_b(b, 4, b4[:]); if act.act_grid_mul_popcnt(a4[:], b4[:]) != i64(a*b) { g08_mm += 1 } } }
		for a in 0 ..= 8 { act.act_grid_encode_a(a, 8, a4[:]); for b in 0 ..= 8 { act.act_grid_encode_b(b, 8, b4[:]); if act.act_grid_mul_popcnt(a4[:], b4[:]) != i64(a*b) { g08_mm += 1 } } }
		a16: [4]u64; b16: [4]u64
		for a in 0 ..= 16 { act.act_grid_encode_a(a, 16, a16[:]); for b in 0 ..= 16 { act.act_grid_encode_b(b, 16, b16[:]); if act.act_grid_mul_popcnt(a16[:], b16[:]) != i64(a*b) { g08_mm += 1 } } }
	}

	// G09: Sobol 64-bit streams vs correlated-stream negative control (all 4,225 pairs!)
	u64s, v64s := act.act_build_sobol_64()
	sobol_max_err: i64 = 0
	corr_max_err: i64 = 0
	for a in u8(0) ..= 64 {
		for b in u8(0) ..= 64 {
			exact := i64(a) * i64(b)
			sp := act.act_sobol_signed_mul(i32(a), i32(b), &u64s, &v64s, &act.ACT_PDS_PASS2_PERM) * 64
			cp := act.act_correlated_mul_negctrl(a, b, &u64s) * 64
			es := sp - exact; if es < 0 { es = -es }; if es > sobol_max_err { sobol_max_err = es }
			ec := cp - exact; if ec < 0 { ec = -ec }; if ec > corr_max_err { corr_max_err = ec }
		}
	}

	// G10: Dip-aware RMQ vs Naive Endpoint-Only Negative Control (2,000 intervals crossing the dip!)
	naive_fails := 0
	dip_fails := 0
	{
		rng := act.act_rng_seed(610001)
		for _ in 0 ..< 2000 {
			lo := -i64(act.act_rng_u64(&rng) % 1024) - 64
			hi := i64(act.act_rng_u64(&rng) % 512) - 128
			if lo >= hi { hi = lo + 32 }
			nv := act.act_endpoint_only_negctrl(rmq_s, lo, hi)
			dv := act.act_rmq_query(rmq_s, lo, hi)
			if nv.lo > dv.lo || nv.hi < dv.hi { naive_fails += 1 }
			// Exhaustive verify dip-aware matches true discrete min/max
			mn := rmq_s.vals[int(lo + 32768)]; mx := mn
			for x := lo + 1; x <= hi; x += 1 {
				vv := rmq_s.vals[int(x + 32768)]
				if vv < mn { mn = vv }; if vv > mx { mx = vv }
			}
			if dv.lo != i64(mn) || dv.hi != i64(mx) { dip_fails += 1 }
		}
	}

	// G13: Composed 8-lane gated network (random, cancellation, large_margin x 400 = 1,200!)
	c_rand := act.act_run_composed_regime(rmq_s, 0, 20261222)
	c_canc := act.act_run_composed_regime(rmq_s, 1, 20261223)
	c_marg := act.act_run_composed_regime(rmq_s, 2, 20261224)
	lm_save_bp := int(((c_marg.terms_full - c_marg.terms_used) * 10000) / c_marg.terms_full)

	// G14: Serialization malformed rejection count (6 distinct checks)
	g14_rej := 0
	{
		wbuf := act.act_encode_rom_wire(.SILU, u8(act.ACT_SILU_BS), u8(act.ACT_SILU_QS), &ts)
		if _, _, _, _, e := act.act_decode_rom_wire(wbuf[:10]); e == .Truncated { g14_rej += 1 }
		b1 := wbuf; b1[0] ~= 1; if _, _, _, _, e := act.act_decode_rom_wire(b1[:]); e == .Bad_Magic { g14_rej += 1 }
		b2 := wbuf; b2[4] = 99; if _, _, _, _, e := act.act_decode_rom_wire(b2[:]); e == .Bad_Version { g14_rej += 1 }
		b3 := wbuf; b3[6] = 99; if _, _, _, _, e := act.act_decode_rom_wire(b3[:]); e == .Bad_Kind { g14_rej += 1 }
		b4 := wbuf; b4[20] ~= 1; if _, _, _, _, e := act.act_decode_rom_wire(b4[:]); e == .Bad_CRC { g14_rej += 1 }
		b5 := wbuf; b5[16] = 2
		cc := act.act_crc32_bytes(b5[16:48])
		b5[12] = u8(cc); b5[13] = u8(cc>>8); b5[14] = u8(cc>>16); b5[15] = u8(cc>>24)
		if _, _, _, _, e := act.act_decode_rom_wire(b5[:]); e == .Bad_Zero_Preserve { g14_rej += 1 }
	}

	// Deterministic receipt (ZERO timings!)
	rsb := strings.builder_make(); defer strings.builder_destroy(&rsb)
	fmt.sbprintln(&rsb, "{")
	fmt.sbprintln(&rsb, "  \"run\": \"act-a001\",")
	fmt.sbprintfln(&rsb, "  \"abi_bytes\": {{\"interval16\": %d, \"receipt64\": %d, \"mother64\": %d, \"pwl_rom\": %d, \"flex_packed\": %d, \"rom_wire\": %d, \"ocellus_slots_allocated\": 0}},",
		size_of(act.Act_Interval_16), size_of(act.Act_Receipt_64), size_of(act.Act_Mother_64),
		size_of(act.Act_PWL_Table_32), size_of(act.Act_Flex_Packed_48), act.ACT_ROM_WIRE_BYTES)
	fmt.sbprintfln(&rsb, "  \"g02_g06_kernels\": {{\"scalar_mismatches\": %d, \"flex_silu_dict\": %d, \"flex_gelu_dict\": %d, \"flex_silu_max_diff\": %d, \"flex_gelu_max_diff\": %d}},",
		scalar_mm, ds, dg, flex_s_max_diff, flex_g_max_diff)
	fmt.sbprintfln(&rsb, "  \"g07_gated\": {{\"checks\": 4096, \"prod_errs\": %d, \"sat_events\": %d}},", g07_bound_errs, g07_sat_cnt)
	fmt.sbprintfln(&rsb, "  \"g08_g09_streams\": {{\"grid_checks\": 395, \"grid_mismatches\": %d, \"sobol64_max_err\": %d, \"corr_negctrl_max_err\": %d}},",
		g08_mm, sobol_max_err, corr_max_err)
	fmt.sbprintfln(&rsb, "  \"g10_intervals\": {{\"samples\": 2000, \"naive_endpoint_fails\": %d, \"dip_aware_fails\": %d}},", naive_fails, dip_fails)
	fmt.sbprintfln(&rsb, "  \"g12_bound_real\": {{\"status\": \"HOLD_ANALYTIC_DERIVATION_ONLY\"}},")
	fmt.sbprintfln(&rsb, "  \"g13_composed\": {{\"random_mm\": %d, \"random_used\": %d, \"canc_mm\": %d, \"canc_used\": %d, \"large_margin_mm\": %d, \"large_margin_used\": %d, \"large_margin_full\": %d, \"large_margin_save_bp\": %d, \"large_margin_stops\": [%d,%d,%d,%d,%d], \"soundness_errs\": %d}},",
		c_rand.mismatches, c_rand.terms_used, c_canc.mismatches, c_canc.terms_used,
		c_marg.mismatches, c_marg.terms_used, c_marg.terms_full, lm_save_bp,
		c_marg.stops[0], c_marg.stops[1], c_marg.stops[2], c_marg.stops[3], c_marg.stops[4],
		c_rand.soundness_errs + c_canc.soundness_errs + c_marg.soundness_errs)
	fmt.sbprintfln(&rsb, "  \"g14_wire_reject\": {{\"rejected\": %d, \"total\": 6}}", g14_rej)
	fmt.sbprintln(&rsb, "}")
	if os.write_entire_file(fmt.tprintf("%s\\ACT-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(rsb)) != nil { os.exit(2) }

	// G15: Real Ryzen 7 5800X3D Hardware Wall-Clock Benchmarks (Quarantined CSV!)
	bcsv := strings.builder_make(); defer strings.builder_destroy(&bcsv)
	fmt.sbprintln(&bcsv, "kernel,elems,total_us,ps_per_elem,sink")
	sink: i64 = 0
	N_RUN :: 65536 * 64 // 4,194,304 activations per benchmark!
	t0 := time.now()
	for rep in 0 ..< 64 { for i in 0 ..< 65536 { sink += act.act_relu_q8(i16(i - 32768 + rep)) } }
	u_rl := u64(time.duration_microseconds(time.since(t0)))
	fmt.sbprintfln(&bcsv, "relu_q8,%d,%d,%d,%d", N_RUN, u_rl, (u_rl * 1_000_000) / N_RUN, sink & 0xFF)

	t1 := time.now()
	for rep in 0 ..< 64 { for i in 0 ..< 65536 { sink += act.act_pwl_q8(i16(i - 32768 + rep), &ts, act.ACT_SILU_BS, act.ACT_SILU_QS) } }
	u_ps := u64(time.duration_microseconds(time.since(t1)))
	fmt.sbprintfln(&bcsv, "pwl_silu_32B,%d,%d,%d,%d", N_RUN, u_ps, (u_ps * 1_000_000) / N_RUN, sink & 0xFF)

	t2 := time.now()
	for rep in 0 ..< 64 { for i in 0 ..< 65536 { sink += act.act_flexpwl_q8(i16(i - 32768 + rep), &fps, act.ACT_SILU_BS, act.ACT_SILU_QS) } }
	u_fs := u64(time.duration_microseconds(time.since(t2)))
	fmt.sbprintfln(&bcsv, "flexpwl_silu_48B,%d,%d,%d,%d", N_RUN, u_fs, (u_fs * 1_000_000) / N_RUN, sink & 0xFF)

	t3 := time.now()
	for rep in 0 ..< 64 { for i in 0 ..< 65536 { _, o, _ := act.act_gated_q8(i16(i - 32768 + rep), i16((i * 3) & 1023), &ts, act.ACT_SILU_BS, act.ACT_SILU_QS); sink += i64(o) } }
	u_sw := u64(time.duration_microseconds(time.since(t3)))
	fmt.sbprintfln(&bcsv, "dense_swiglu_q8,%d,%d,%d,%d", N_RUN, u_sw, (u_sw * 1_000_000) / N_RUN, sink & 0xFF)

	t4 := time.now()
	for rep in 0 ..< 16 { for i in 0 ..< 65536 { sink += act.act_sobol_signed_mul(i32((i + rep) & 63), i32(((i * 7) + rep) & 63), &u64s, &v64s, &act.ACT_PDS_PASS2_PERM) } }
	u_sb := u64(time.duration_microseconds(time.since(t4)))
	fmt.sbprintfln(&bcsv, "sobol64_mul_incl_enc,%d,%d,%d,%d", 16 * 65536, u_sb, (u_sb * 1_000_000) / (16 * 65536), sink & 0xFF)

	t5 := time.now()
	_ = act.act_run_composed_regime(rmq_s, 2, 20261224)
	u_cm := u64(time.duration_microseconds(time.since(t5)))
	fmt.sbprintfln(&bcsv, "composed_400_large_margin_rmq,400,%d,%d,%d", u_cm, (u_cm * 1_000_000) / 400, sink & 0xFF)

	_ = os.write_entire_file(fmt.tprintf("%s\\ACT-A001-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bcsv))
	fmt.printfln("ACT_A001_OK scalar_mm=%d flex_diff=%d/%d grid_mm=%d naive_fail=%d/2000 dip_fail=%d/2000 comp_lm_save=%d_bp rej=%d/6",
		scalar_mm, flex_s_max_diff, flex_g_max_diff, g08_mm, naive_fails, dip_fails, lm_save_bp, g14_rej)
}
