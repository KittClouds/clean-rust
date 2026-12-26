package zeta_tile_a002_cli

import "base:intrinsics"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import z2 "../src"

// Anti-DCE volatile sink helper
sink_u64 :: #force_inline proc "contextless" (dst: ^u64, v: u64) {
	intrinsics.volatile_store(dst, intrinsics.volatile_load(dst) ~ v)
}

write_parity_json :: proc(out_path: string) {
	ct: z2.Char_Tables
	vt: z2.Val_Tables
	crt: z2.CRT_Tables
	z2.char_tables_init(&ct)
	z2.val_tables_init(&vt)
	z2.crt_tables_init(&crt)

	chi_ns := [20]u64{0, 1, 2, 3, 5, 6, 7, 12, 15, 21, 30, 35, 97, 210, 313, 317, 1009, 100489, 18480, 9239}
	val_ns := [8]u64{1, 2, 12, 18480, 9239, 13188096, 9797, 5000015}

	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "schema": "ZETA-A002-ODIN-PARITY-V01",`)
	fmt.sbprintln(&b, `  "z07_chi_parity_20": [`)
	for i := 0; i < len(chi_ns); i += 1 {
		n := chi_ns[i]
		f0 := z2.char_fp_v0_a001(n)
		f1 := z2.char_fp_v1_barrett_euler(n, &ct)
		f2 := z2.char_fp_v2_mont_euler(n, &ct)
		f3 := z2.char_fp_v3_barrett_lut(n, &ct)
		f4 := z2.char_fp_v4_batch4_lut(n, &ct)
		all_eq := (f1 == f0 && f2 == f0 && f3 == f0 && f4 == f0)
		comma := "," if i + 1 < len(chi_ns) else ""
		fmt.sbprintf(&b, "    {{\"n\": %d, \"neg_hex\": \"0x%016x\", \"zero_hex\": \"0x%016x\", \"all_variants_eq\": %s}}%s\n", n, f4.neg_mask, f4.zero_mask, "true" if all_eq else "false", comma)
	}
	fmt.sbprintln(&b, "  ],")

	fmt.sbprintln(&b, `  "z07_val_parity_8": [`)
	for i := 0; i < len(val_ns); i += 1 {
		n := val_ns[i]
		v0 := z2.val_vec_v0_a001(n)
		v2 := z2.val_vec_v2_exact_inv(n, &vt)
		eq := z2.val_vec_equal(v0, v2)
		fmt.sbprintf(&b, "    {{\"n\": %d, \"exps\": [", n)
		for j := 0; j < 16; j += 1 {
			if j > 0 { strings.write_string(&b, ", ") }
			fmt.sbprintf(&b, "%d", v2.exps[j])
		}
		comma := "," if i + 1 < len(val_ns) else ""
		fmt.sbprintf(&b, "], \"cofactor\": %d, \"sat_mask\": %d, \"eq_v0\": %s}}%s\n", v2.cofactor, v2.sat_mask, "true" if eq else "false", comma)
	}
	fmt.sbprintln(&b, "  ],")

	// Z10 parity: CRT3 catches mod 1e9+7 false zero; diag(10^11x4) overflow guard; wedge2_d4 & d6
	mb: [6][6]i128
	mb[0][0] = 1_000_000_007; mb[1][1] = 1
	crt_res, crt_nz := z2.det_crt3_witness(mb, 2, &crt)

	m3: [6][6]i128
	m3[0][0] = 3; m3[0][1] = -2; m3[0][2] = 1; m3[0][3] = 4
	m3[1][0] = 1; m3[1][1] = 0; m3[1][2] = 2; m3[1][3] = -1
	m3[2][0] = -2; m3[2][1] = 5; m3[2][2] = 1; m3[2][3] = 3
	m3[3][0] = 4; m3[3][1] = 1; m3[3][2] = -3; m3[3][3] = 2
	b3 := z2.bareiss_det_i128(m3, 4)
	r3, _ := z2.det_crt3_witness(m3, 4, &crt)

	mov: [6][6]i128
	v11: i128 = 100_000_000_000
	mov[0][0] = v11; mov[1][1] = v11; mov[2][2] = v11; mov[3][3] = v11
	bov := z2.bareiss_det_i128(mov, 4)

	u := [4]i128{1, 2, 3, 5}
	vn := [4]i128{1, 3, 7, 11}
	wn, _ := z2.wedge2_d4(u, vn)
	wm, _ := z2.wedge2_d4(u, [4]i128{1, 2, 3, 102})

	fmt.sbprintf(&b, "  \"z10_mb_crt3\": [%d, %d, %d],\n", crt_res[0], crt_res[1], crt_res[2])
	fmt.sbprintf(&b, "  \"z10_mb_crt3_nonzero\": %s,\n", "true" if crt_nz else "false")
	fmt.sbprintf(&b, "  \"z10_m3_bareiss_det\": %d,\n", i64(b3.det))
	fmt.sbprintf(&b, "  \"z10_m3_crt3\": [%d, %d, %d],\n", r3[0], r3[1], r3[2])
	fmt.sbprintf(&b, "  \"z10_diag_1e11x4_overflow\": %s,\n", "true" if (!bov.ok && bov.overflow) else "false")
	fmt.sbprintf(&b, "  \"z10_novel_wedge2\": [%d, %d, %d, %d, %d, %d],\n", i64(wn[0]), i64(wn[1]), i64(wn[2]), i64(wn[3]), i64(wn[4]), i64(wn[5]))
	fmt.sbprintf(&b, "  \"z10_near_collinear_vp97\": %d\n", z2.wedge2_vp_max_minor(wm, 97))
	fmt.sbprintln(&b, "}")

	_ = os.write_entire_file(out_path, b.buf[:])
}

write_z07_bench_json :: proc(out_path: string) {
	ct: z2.Char_Tables
	vt: z2.Val_Tables
	cache: [z2.CHAR_CACHE_LEN]z2.Char_FP_16

	t_init0 := time.now()
	z2.char_tables_init(&ct)
	z2.val_tables_init(&vt)
	char_val_init_us := time.duration_microseconds(time.since(t_init0))

	t_cinit := time.now()
	z2.char_cache_init(&ct, &cache)
	cache_init_us := time.duration_microseconds(time.since(t_cinit))

	N :: 16384
	VAL_N :: 50000
	sink: u64 = 0

	// 1. Independent-operation throughput (fresh inputs)
	t := time.now()
	for i: u64 = 1; i <= N; i += 1 {
		fp := z2.char_fp_v0_a001(i)
		sink_u64(&sink, fp.neg_mask ~ fp.zero_mask)
	}
	v0_ms := time.duration_microseconds(time.since(t)) / 1000.0

	t = time.now()
	for i: u64 = 1; i <= N; i += 1 {
		fp := z2.char_fp_v1_barrett_euler(i, &ct)
		sink_u64(&sink, fp.neg_mask ~ fp.zero_mask)
	}
	v1_ms := time.duration_microseconds(time.since(t)) / 1000.0

	t = time.now()
	for i: u64 = 1; i <= N; i += 1 {
		fp := z2.char_fp_v2_mont_euler(i, &ct)
		sink_u64(&sink, fp.neg_mask ~ fp.zero_mask)
	}
	v2_ms := time.duration_microseconds(time.since(t)) / 1000.0

	t = time.now()
	for i: u64 = 1; i <= N; i += 1 {
		fp := z2.char_fp_v3_barrett_lut(i, &ct)
		sink_u64(&sink, fp.neg_mask ~ fp.zero_mask)
	}
	v3_ms := time.duration_microseconds(time.since(t)) / 1000.0

	t = time.now()
	for i: u64 = 1; i <= N; i += 1 {
		fp := z2.char_fp_v4_batch4_lut(i, &ct)
		sink_u64(&sink, fp.neg_mask ~ fp.zero_mask)
	}
	v4_ms := time.duration_microseconds(time.since(t)) / 1000.0

	// 2. Dependent-chain latency (next input depends on previous fingerprint!)
	x_dep: u64 = 0x123456789ABCDEF1
	t = time.now()
	for i := 0; i < N; i += 1 {
		fp := z2.char_fp_v4_batch4_lut(x_dep, &ct)
		x_dep = (x_dep ~ fp.neg_mask ~ (fp.zero_mask << 1)) + 0x9E3779B97F4A7C15
	}
	v4_dep_ms := time.duration_microseconds(time.since(t)) / 1000.0
	sink_u64(&sink, x_dep)

	// 3. Cached small-factor SWAR composition (a, b in [1..4095]) vs direct v4 on a*b
	t = time.now()
	for i: u64 = 0; i < N; i += 1 {
		a := (i & 2047) + 1
		b := ((i * 37) & 2047) + 1
		fp := z2.char_fp_v5_cached_mul(a, b, &ct, &cache)
		sink_u64(&sink, fp.neg_mask ~ fp.zero_mask)
	}
	v5_ms := time.duration_microseconds(time.since(t)) / 1000.0

	t = time.now()
	for i: u64 = 0; i < N; i += 1 {
		a := (i & 2047) + 1
		b := ((i * 37) & 2047) + 1
		fp := z2.char_fp_v4_batch4_lut(a * b, &ct)
		sink_u64(&sink, fp.neg_mask ~ fp.zero_mask)
	}
	v4_prod_ms := time.duration_microseconds(time.since(t)) / 1000.0

	// 4. Conventional reference: SplitMix64 (non-homomorphic!)
	t = time.now()
	for i: u64 = 1; i <= N; i += 1 {
		sink_u64(&sink, z2.splitmix64(i))
	}
	sm_ms := time.duration_microseconds(time.since(t)) / 1000.0

	// 5. Valuation acquisition variants (50,000 x 16)
	t = time.now()
	for i: u64 = 1; i <= VAL_N; i += 1 {
		v := z2.val_vec_v0_a001(i)
		sink_u64(&sink, v.cofactor)
	}
	val_v0_ms := time.duration_microseconds(time.since(t)) / 1000.0

	t = time.now()
	for i: u64 = 1; i <= VAL_N; i += 1 {
		v := z2.val_vec_v1_barrett(i, &vt)
		sink_u64(&sink, v.cofactor)
	}
	val_v1_ms := time.duration_microseconds(time.since(t)) / 1000.0

	t = time.now()
	for i: u64 = 1; i <= VAL_N; i += 1 {
		v := z2.val_vec_v2_exact_inv(i, &vt)
		sink_u64(&sink, v.cofactor)
	}
	val_v2_ms := time.duration_microseconds(time.since(t)) / 1000.0

	// 6. SWAR 3-op compose throughput (256 x 16,384)
	acc := z2.Char_FP_16{0, 0}
	fp_step := z2.char_fp_v4_batch4_lut(18481, &ct)
	t = time.now()
	for r := 0; r < 256; r += 1 {
		for i := 0; i < N; i += 1 {
			acc = z2.char_fp_mul(acc, fp_step)
			fp_step.neg_mask ~= u64(i)
		}
	}
	swar_ms := time.duration_microseconds(time.since(t)) / 1000.0
	sink_u64(&sink, acc.neg_mask ~ acc.zero_mask)

	// 7. Z10 wedge2_d4 fast-path vs a001 slow checked multiply (100,000 iters)
	u := [4]i128{1, 2, 3, 5}
	vn := [4]i128{1, 3, 7, 11}
	t = time.now()
	for i := 0; i < 100000; i += 1 {
		uv := u; uv[0] += i128(i & 15)
		w, _ := z2.wedge2_d4_a001(uv, vn)
		sink_u64(&sink, u64(w[0] + w[5]))
	}
	w_a001_ms := time.duration_microseconds(time.since(t)) / 1000.0

	t = time.now()
	for i := 0; i < 100000; i += 1 {
		uv := u; uv[0] += i128(i & 15)
		w, _ := z2.wedge2_d4(uv, vn)
		sink_u64(&sink, u64(w[0] + w[5]))
	}
	w_fast_ms := time.duration_microseconds(time.since(t)) / 1000.0

	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "schema": "ZETA-A002-Z07-BENCH-V01",`)
	fmt.sbprintln(&b, `  "note": "Anti-DCE volatile sinks used; warm single-thread measurements (external telemetry, non-quiet-host).",`)
	fmt.sbprintf(&b, "  \"init_char_val_tables_us\": %.2f,\n", char_val_init_us)
	fmt.sbprintf(&b, "  \"init_char_cache_4096_us\": %.2f,\n", cache_init_us)
	fmt.sbprintf(&b, "  \"tables_bytes\": {{\"Char_Tables\": %d, \"Val_Tables\": %d, \"Char_Cache_4096\": %d}},\n", size_of(z2.Char_Tables), size_of(z2.Val_Tables), size_of(cache))
	fmt.sbprintln(&b, `  "char_16384x64_ms": {`)
	fmt.sbprintf(&b, "    \"v0_a001_divmod_euler\": %.3f,\n", v0_ms)
	fmt.sbprintf(&b, "    \"v1_barrett_euler\": %.3f,\n", v1_ms)
	fmt.sbprintf(&b, "    \"v2_mont_euler\": %.3f,\n", v2_ms)
	fmt.sbprintf(&b, "    \"v3_barrett_lut\": %.3f,\n", v3_ms)
	fmt.sbprintf(&b, "    \"v4_batch4_lut\": %.3f,\n", v4_ms)
	fmt.sbprintf(&b, "    \"v4_dependent_chain_latency\": %.3f,\n", v4_dep_ms)
	fmt.sbprintf(&b, "    \"v4_direct_products\": %.3f,\n", v4_prod_ms)
	fmt.sbprintf(&b, "    \"v5_cached_swar_products\": %.3f,\n", v5_ms)
	fmt.sbprintf(&b, "    \"ctrl_splitmix64_nonhomomorphic\": %.3f\n", sm_ms)
	fmt.sbprintln(&b, "  },")
	fmt.sbprintln(&b, `  "val_50000x16_ms": {`)
	fmt.sbprintf(&b, "    \"v0_a001_divmod\": %.3f,\n", val_v0_ms)
	fmt.sbprintf(&b, "    \"v1_barrett_ctz\": %.3f,\n", val_v1_ms)
	fmt.sbprintf(&b, "    \"v2_exact_inv_ctz\": %.3f\n", val_v2_ms)
	fmt.sbprintln(&b, "  },")
	fmt.sbprintf(&b, "  \"swar_256x16384_ms\": %.3f,\n", swar_ms)
	fmt.sbprintf(&b, "  \"wedge2_d4_100000_a001_ms\": %.3f,\n", w_a001_ms)
	fmt.sbprintf(&b, "  \"wedge2_d4_100000_fast_ms\": %.3f,\n", w_fast_ms)
	fmt.sbprintf(&b, "  \"volatile_sink\": \"0x%016x\"\n", intrinsics.volatile_load(&sink))
	fmt.sbprintln(&b, "}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

write_z09_scale_json :: proc(out_path: string) {
	ct: z2.Char_Tables
	vt: z2.Val_Tables
	ot: z2.Obs_Tables
	z2.char_tables_init(&ct)
	z2.val_tables_init(&vt)
	z2.obs_tables_init(&ot)

	sizes := [5]int{64, 256, 1024, 4096, 16384}
	sample_caps := [5]int{64, 128, 64, 48, 24}
	pols := [8]z2.Obs_Policy{.Fixed, .Random, .Greedy_Minimax, .Info_Gain, .Cost_Aware, .Hierarchical, .Adaptive_Bank, .Bounded_Mem}
	pnames := [8]string{"fixed", "random", "greedy_minimax", "info_gain", "cost_aware", "hierarchical", "adaptive_bank", "bounded_mem"}

	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "schema": "ZETA-A002-Z09-SCALE-V01",`)
	fmt.sbprintln(&b, `  "het_cost_model": "chi_0..7=1, chi_8..15=2, chi_16..23=3, val_2=1, val_3..13=2, val_17..37=3",`)
	fmt.sbprintln(&b, `  "populations": {`)

	for si := 0; si < len(sizes); si += 1 {
		n := sizes[si]
		cap := sample_caps[si]
		origins := make([]u64, n)
		codes := make([]u8, z2.OBS_FEAT_COUNT * n)
		b_idx := make([]u32, n)
		for i := 0; i < n; i += 1 {
			origins[i] = u64(i + 1)
		}
		ws := z2.Obs_Workspace{n = n, origins = origins, feat_codes = codes, b_idx = b_idx}
		t_pre := time.now()
		z2.obs_workspace_populate(&ws, &ct, &vt)
		pre_ms := time.duration_microseconds(time.since(t_pre)) / 1000.0

		fmt.sbprintf(&b, "    \"N_%d\": {{\n", n)
		fmt.sbprintf(&b, "      \"sampled_queries\": %d,\n", cap)
		fmt.sbprintf(&b, "      \"preprocess_ms\": %.3f,\n", pre_ms)
		fmt.sbprintf(&b, "      \"preprocess_bytes\": %d,\n", ws.preprocess_bytes)
		fmt.sbprintln(&b, `      "policies": {`)
		for pi := 0; pi < len(pols); pi += 1 {
			// Skip slow O(N * 36) exact active scan only at N=16384 for non-hierarchical Greedy/IG/CA? No, test all cleanly with cap=24!
			tot_q: u64 = 0
			tot_cost: u64 = 0
			tot_dec: u64 = 0
			tot_eval: u64 = 0
			max_q: u32 = 0
			uniq: int = 0
			refused: int = 0
			fbytes: u32 = 0
			t_run := time.now()
			for qi := 0; qi < cap; qi += 1 {
				// Deterministic stratified sample index (zero division!)
				tidx := (qi * n) >> 6 if cap == 64 else ((qi * 2654435761) & (n - 1))
				if tidx >= n { tidx = qi }
				out := z2.obs_run_query(&ws, &ot, &ct, &vt, tidx, pols[pi], true, 0x9000 + u64(si * 1000 + qi))
				tot_q += u64(out.queries)
				tot_cost += out.query_cost
				tot_dec += out.decision_ops
				tot_eval += out.feature_evals
				if out.queries > max_q { max_q = out.queries }
				if out.remaining == 1 { uniq += 1 }
				if out.refused { refused += 1 }
				fbytes = out.fiber_bytes
			}
			run_ms := time.duration_microseconds(time.since(t_run)) / 1000.0
			pcomma := "," if pi + 1 < len(pols) else ""
			fmt.sbprintf(&b, "        \"%s\": {{\"unique_cnt\": %d, \"refused_cnt\": %d, \"mean_queries\": %.3f, \"max_queries\": %d, \"mean_query_cost\": %.3f, \"mean_dec_ops\": %.1f, \"mean_feat_evals\": %.2f, \"fiber_bytes\": %d, \"wall_ms\": %.3f}}%s\n",
				pnames[pi], uniq, refused, f64(tot_q) / f64(cap), max_q, f64(tot_cost) / f64(cap), f64(tot_dec) / f64(cap), f64(tot_eval) / f64(cap), fbytes, run_ms, pcomma)
		}
		fmt.sbprintln(&b, "      }")
		scomma := "," if si + 1 < len(sizes) else ""
		fmt.sbprintf(&b, "    }}%s\n", scomma)
		delete(origins)
		delete(codes)
		delete(b_idx)
	}
	fmt.sbprintln(&b, "  }")
	fmt.sbprintln(&b, "}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

write_coldh_json :: proc(out_path: string, cold_hist_hex: string) {
	// Parse 64-hex cold history digest from arg
	hd: [32]u8
	hex_nibble :: proc(c: u8) -> u8 {
		if c >= '0' && c <= '9' { return c - '0' }
		if c >= 'a' && c <= 'f' { return c - 'a' + 10 }
		if c >= 'A' && c <= 'F' { return c - 'A' + 10 }
		return 0
	}
	if len(cold_hist_hex) == 64 {
		for i := 0; i < 32; i += 1 {
			hd[i] = (hex_nibble(cold_hist_hex[2 * i]) << 4) | hex_nibble(cold_hist_hex[2 * i + 1])
		}
	}
	// Genesis-linked chain representing a002 inheriting a001 digest seed
	md: [32]u8; pf: [32]u8; gs: [32]u8; dm: [32]u8; pd: [32]u8
	for i := 0; i < 32; i += 1 {
		md[i] = hd[i] ~ u8(0x11)
		pf[i] = hd[i] ~ u8(0x22)
		gs[i] = hd[i] ~ u8(0x33)
		dm[i] = hd[i] ~ u8(0x44)
		pd[i] = hd[i] ~ u8(0x55)
	}
	c := z2.ColdH_Contract{
		gen_id                  = 2,
		contract_tier           = z2.COLDH_TIER_CRYSTAL,
		capability_loss_mask    = 0,
		continuation_err_bound_micro = 0,
		event_count             = 16384,
		max_causal_height       = 2,
		live_root_count         = 1,
		active_law_count        = 6,
		model_summary_digest    = md,
		proof_frontier_digest   = pf,
		generation_state_digest = gs,
		declared_menu_digest    = dm,
		cold_history_digest     = hd,
	}
	env, sv := z2.coldh_seal_crystal(c, 1, pd)
	vv := z2.coldh_verify_crystal(&env, 1, pd)
	tampered := env
	tampered.cold_archive_digest[0] ~= 1
	tv := z2.coldh_verify_crystal(&tampered, 1, pd)

	to_hex :: proc(d: [32]u8, buf: ^[64]u8) -> string {
		h := "0123456789abcdef"
		for i := 0; i < 32; i += 1 {
			buf[2 * i] = h[d[i] >> 4]
			buf[2 * i + 1] = h[d[i] & 0xF]
		}
		return string(buf[:])
	}
	fb: [64]u8; eb: [64]u8; pb: [64]u8
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)
	fmt.sbprintln(&b, "{")
	fmt.sbprintln(&b, `  "schema": "ZETA-A002-COLDH-RECEIPT-V01",`)
	fmt.sbprintf(&b, "  \"abi_version_hex\": \"0x%08x\",\n", env.abi_version)
	fmt.sbprintf(&b, "  \"gen_id\": %d,\n", env.gen_id)
	fmt.sbprintf(&b, "  \"parent_gen_id\": %d,\n", env.parent_gen_id)
	fmt.sbprintf(&b, "  \"contract_tier\": %d,\n", env.contract_tier)
	fmt.sbprintf(&b, "  \"capability_loss_mask\": %d,\n", env.capability_loss_mask)
	fmt.sbprintf(&b, "  \"cold_history_digest\": \"%s\",\n", cold_hist_hex)
	fmt.sbprintf(&b, "  \"parent_envelope_digest\": \"%s\",\n", to_hex(pd, &pb))
	fmt.sbprintf(&b, "  \"frontier_summary_digest\": \"%s\",\n", to_hex(env.frontier_summary_digest, &fb))
	fmt.sbprintf(&b, "  \"envelope_digest\": \"%s\",\n", to_hex(env.envelope_digest, &eb))
	fmt.sbprintf(&b, "  \"seal_verdict\": \"%v\",\n", sv)
	fmt.sbprintf(&b, "  \"verify_verdict\": \"%v\",\n", vv)
	fmt.sbprintf(&b, "  \"tamper_verify_verdict\": \"%v\"\n", tv)
	fmt.sbprintln(&b, "}")
	_ = os.write_entire_file(out_path, b.buf[:])
}

main :: proc() {
	args := os.args
	if len(args) >= 3 && args[1] == "--parity" {
		write_parity_json(args[2])
		return
	}
	if len(args) >= 3 && args[1] == "--bench" {
		write_z07_bench_json(args[2])
		return
	}
	if len(args) >= 3 && args[1] == "--z09-scale" {
		write_z09_scale_json(args[2])
		return
	}
	if len(args) >= 4 && args[1] == "--coldh" {
		write_coldh_json(args[2], args[3])
		return
	}
	fmt.println("usage: zeta_tile_a002 --parity <out> | --bench <out> | --z09-scale <out> | --coldh <out> <hex64>")
	os.exit(2)
}
