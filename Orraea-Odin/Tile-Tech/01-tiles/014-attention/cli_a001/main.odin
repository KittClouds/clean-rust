package main

// ============================================================================
// ATTENTION · attention-a001 CLI Runner (Zero-Float Native Odin!)
// Runs:
//   - A02: 16,385 Q8.8 points + 4,000 wide intervals + R2 negative-control dump
//   - A01/A03/A04: Standard dense vs streaming, ALL_MASKED, 1,000-trial
//     divfree==ratio_rational (strict & non-strict), simplex control
//   - A05: Consumer-directed d_v=32 projection vs full-vector materialization
//   - A06: Progressive ODA sweep B in {4,8,16,32,64} (N=128 D=32 & N=256 D=64)
//   - A07: Published BCA plain, SW-BCA, right-context gate eta, GLA vector-gated
//     & two-level 16-token tiling, plus rebasing T=64..8,192 (random/coherent/cancel)
//   - A08: Published GDA-2 tokenwise vs chunkwise WY, KDA/GDN tied reductions,
//     asymmetric spectral non-contraction witness, canonical delta candidate
//   - A10: Child-process Cold-H H0/H1/H32 + tamper refusal + dual-pass determinism
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import attn "../src"

put_i64_le :: proc(buf: []u8, off: int, v: i64) {
	u := u64(v)
	for i in 0 ..< 8 { buf[off + i] = u8(u >> uint(i * 8)) }
}

build_cold_fixture :: proc() -> (m: attn.Attn_Mother_64, rec: attn.Attn_Receipt_64, rats: [2]attn.Attn_Rat_32, st: [8]i64) {
	m = attn.attn_make_mother()
	rec = attn.Attn_Receipt_64{
		magic_ver    = attn.ATTN_MAGIC,
		contract     = u8(attn.Attn_Contract.OBLIGATION),
		family       = u8(attn.Attn_Family.STANDARD),
		belnap       = attn.ATTN_BELNAP_TRUE,
		flags        = attn.ATTN_FLAG_ZERO_FLOAT | attn.ATTN_FLAG_BOUND_SOUND | attn.ATTN_FLAG_DIVFREE | attn.ATTN_FLAG_SPEC_BOUND,
		status       = u8(attn.Attn_Status.OK),
		exp_mode     = u8(attn.Attn_Exp_Mode.LUT16),
		batch_b      = 32,
		n_tokens     = 256,
		planes_used  = 682,
		planes_total = 2048,
		rom_bytes    = 128,
		state_bytes  = 64,
		meta_bytes   = 32,
	}
	raw_r := ([^]u8)(&rec)[:44]
	rec.checksum_crc32 = attn.attn_crc32_bytes(raw_r)
	rats[0] = attn.Attn_Rat_32{num = 123456789012345, den = 1048576}
	rats[1] = attn.Attn_Rat_32{num = 123456789012999, den = 1048576}
	for i in 0 ..< 8 { st[i] = i64((i + 1) * 100003) - 350000 }
	return m, rec, rats, st
}

// Generate deterministic workload instance (diffuse=0, peaked=1, adversarial=2, near_boundary=3, constant=4)
gen_attn_workload :: proc(rng: ^attn.ATTN_Rng, n, d, dist: int, q_out, k_mat: []i8, v_out: []i64) -> (theta: i64) {
	for j in 0 ..< d { q_out[j] = i8(attn.attn_rng_range_i64(rng, -64, 64)) }
	for i in 0 ..< n {
		for j in 0 ..< d {
			k_mat[i*d + j] = i8(attn.attn_rng_range_i64(rng, -64, 64))
		}
	}
	if dist == 1 {
		// Peaked: token 0 strongly aligned with q
		for j in 0 ..< d { k_mat[j] = q_out[j] }
	}
	for i in 0 ..< n {
		switch dist {
		case 0: v_out[i] = attn.attn_rng_range_i64(rng, -2048, 2048)
		case 1: v_out[i] = 3500 if i == 0 else attn.attn_rng_range_i64(rng, -500, 500)
		case 2:
			dot: i64 = 0
			for j in 0 ..< d { dot += i64(q_out[j]) * i64(k_mat[i*d + j]) }
			v_out[i] = 3000 if dot > 0 else -3000
		case 3: v_out[i] = attn.attn_rng_range_i64(rng, -1500, 1500)
		case 4: v_out[i] = 1500 // constant
		}
	}
	if dist == 3 {
		// Compute exact score median threshold for tough near-boundary test
		lo_s, _ := attn.attn_inv_sqrt_q20_bounds(u64(d))
		raw := make([]i64, n); defer delete(raw)
		for i in 0 ..< n { raw[i] = attn.attn_dot_i8_i64(q_out, k_mat[i*d : (i+1)*d]) }
		std := attn.attn_standard_dense_ref(raw, v_out, nil, lo_s, 20, .LUT16, false)
		return std.out_q12 + 3 // slightly above exact value (tough!)
	}
	if dist == 1 { return 2000 }
	if dist == 4 { return 1000 }
	return 0
}

main :: proc() {
	args := os.args
	if len(args) >= 4 && (args[1] == "--cold-write" || args[1] == "--cold-verify" || args[1] == "--cold-tamper") {
		hz, ok := strconv.parse_u64(args[3])
		if !ok { os.exit(2) }
		m, rec, rats, st := build_cold_fixture()
		if args[1] == "--cold-write" {
			res := attn.attn_cold_write(args[2], &m, &rec, &rats, &st, u32(hz))
			if !res.ok { fmt.eprintln("COLD_WRITE_FAIL"); os.exit(3) }
			fmt.printf("COLD_WRITE_OK H=%d abi=0x%08x records=%d inc_w=%d digest=%s\n", res.horizon, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:16]))
			os.exit(0)
		} else if args[1] == "--cold-verify" {
			res := attn.attn_cold_verify(args[2], &m, &rec, &rats, &st, u32(hz))
			if !res.ok { fmt.eprintln("COLD_VERIFY_FAIL"); os.exit(4) }
			fmt.printf("COLD_VERIFY_OK H=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d digest=%s\n", res.horizon, res.incarnation_reopened, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:16]))
			os.exit(0)
		} else {
			bad_st := st; bad_st[3] ~= 1
			res := attn.attn_cold_verify(args[2], &m, &rec, &rats, &bad_st, u32(hz))
			if res.ok { fmt.eprintln("TAMPER_NOT_CAUGHT"); os.exit(5) }
			fmt.printf("COLD_TAMPER_CAUGHT H=%d state_ok=%v\n", hz, res.state_ok)
			os.exit(0)
		}
	}

	out_dir := args[1] if len(args) >= 2 else "."
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }

	// =========================================================================
	// 1. A02 · Exponential Dump (16,385 Q8.8 points [-16, 0] + 4,000 intervals)
	// =========================================================================
	n_pts :: 16385
	exp_buf := make([]u8, n_pts * 8 * 8); defer delete(exp_buf) // 4 modes * (lo,hi) * i64
	modes := [4]attn.Attn_Exp_Mode{.TAYLOR3, .TAYLOR4, .LUT8, .LUT16}
	off := 0
	for i in 0 ..< n_pts {
		// [-16, 0] in Q20, step = 1/1024 = 1024 Q20 (4x finer than Q8.8!)
		x := -i64(i) * 1024
		for md in modes {
			lo, hi := attn.attn_exp_bounds(x, x, md)
			put_i64_le(exp_buf, off, lo); off += 8
			put_i64_le(exp_buf, off, hi); off += 8
		}
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\ATTN-A001-EXP-PTS.bin", out_dir), exp_buf)

	// 4,000 wide intervals dump (x_lo, x_hi, t3_l, t3_h, t4_l, t4_h, l8_l, l8_h, l16_l, l16_h)
	n_ivs :: 4000
	iv_buf := make([]u8, n_ivs * 10 * 8); defer delete(iv_buf)
	rng_iv := attn.attn_rng_seed(0xE8F_2026)
	ioff := 0
	for _ in 0 ..< n_ivs {
		a := -attn.attn_rng_range_i64(&rng_iv, 0, 16 * attn.ATTN_Q20_ONE)
		b := -attn.attn_rng_range_i64(&rng_iv, 0, 16 * attn.ATTN_Q20_ONE)
		if a > b { tmp := a; a = b; b = tmp }
		put_i64_le(iv_buf, ioff, a); ioff += 8
		put_i64_le(iv_buf, ioff, b); ioff += 8
		for md in modes {
			lo, hi := attn.attn_exp_bounds(a, b, md)
			put_i64_le(iv_buf, ioff, lo); ioff += 8
			put_i64_le(iv_buf, ioff, hi); ioff += 8
		}
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\ATTN-A001-EXP-IVS.bin", out_dir), iv_buf)

	// Native throughput benchmark for 4 exp modes (1,000,000 calls each!)
	exp_ns: [4]u64
	exp_sink: i64 = 0
	for mi in 0 ..< 4 {
		md := modes[mi]
		t0 := time.now()
		for k in 0 ..< 250000 {
			x := -i64((k * 131) & 16383) * 1024
			l, h := attn.attn_exp_bounds(x, x, md)
			exp_sink += l ~ h
		}
		exp_ns[mi] = u64(time.duration_nanoseconds(time.since(t0)))
	}

	// =========================================================================
	// 2. A01/A03/A04 · 1,000-trial divfree == ratio_rational + streaming + mask
	// =========================================================================
	rng_r := attn.attn_rng_seed(0xAA04_2026)
	av := make([]i64, 32); defer delete(av)
	bv := make([]i64, 32); defer delete(bv)
	vv := make([]i64, 32); defer delete(vv)
	ov := make([]int, 32); defer delete(ov)
	s8 := make([]i128, 8 * 33); defer delete(s8)
	plb := make([]i64, 32); defer delete(plb)
	pub := make([]i64, 32); defer delete(pub)
	eq_divfree := 0
	eq_simplex_tighter := 0
	eq_simplex_same := 0
	for trial in 0 ..< 1000 {
		for i in 0 ..< 32 {
			lo := attn.attn_rng_range_i64(&rng_r, 0, 50000)
			hi := lo + attn.attn_rng_range_i64(&rng_r, 0, 50000)
			if i == 0 && hi == 0 { hi = 1 }
			av[i] = lo; bv[i] = hi
			vv[i] = attn.attn_rng_range_i64(&rng_r, -2048, 2048)
			ov[i] = i
		}
		for i in 1 ..< 32 {
			key := ov[i]; j := i - 1
			for j >= 0 && vv[ov[j]] > vv[key] { ov[j + 1] = ov[j]; j -= 1 }
			ov[j + 1] = key
		}
		tn := i128(attn.attn_rng_range_i64(&rng_r, -2200, 2200))
		strict := (trial & 1) == 0
		rr := attn.attn_ratio_rational_extrema(av, bv, vv, ov, s8)
		dr := attn.attn_ratio_predicate_check(rr, tn, 1, strict)
		dd, _, _, ok := attn.attn_obligation_divfree_rat(av, bv, vv, tn, 1, strict)
		ds := attn.attn_simplex_check(av, bv, vv, ov, tn, 1, strict, plb, pub)
		if ok && dr == dd { eq_divfree += 1 }
		if dr != 0 && ds == 0 { eq_simplex_tighter += 1 }
		if dr == ds { eq_simplex_same += 1 }
	}

	// =========================================================================
	// 3. A05 · Consumer-Directed Projection (d_v = 32, N = 64, 100 trials)
	// =========================================================================
	rng_c := attn.attn_rng_seed(0xAA05_2026)
	NC :: 64; DV :: 32
	vmat := make([]i64, NC * DV); defer delete(vmat)
	rvec := make([]i64, DV); defer delete(rvec)
	vstar := make([]i64, NC); defer delete(vstar)
	ca := make([]i64, NC); defer delete(ca)
	cb := make([]i64, NC); defer delete(cb)
	vc_col := make([]i64, NC); defer delete(vc_col)
	cord := make([]int, NC); defer delete(cord)
	cs8 := make([]i128, 8 * (NC + 1)); defer delete(cs8)
	cd_sound_tight := 0
	t_proj_start := time.now()
	for _ in 0 ..< 100 {
		for i in 0 ..< NC * DV { vmat[i] = attn.attn_rng_range_i64(&rng_c, -64, 64) }
		for j in 0 ..< DV { rvec[j] = attn.attn_rng_range_i64(&rng_c, -8, 8) }
		for i in 0 ..< NC {
			lo := attn.attn_rng_range_i64(&rng_c, 10, 50000)
			ca[i] = lo; cb[i] = lo + attn.attn_rng_range_i64(&rng_c, 0, 20000)
		}
		_ = attn.attn_project_values_exact(vmat, NC, DV, rvec, vstar)
		for i in 0 ..< NC { cord[i] = i }
		for i in 1 ..< NC {
			key := cord[i]; j := i - 1
			for j >= 0 && vstar[cord[j]] > vstar[key] { cord[j + 1] = cord[j]; j -= 1 }
			cord[j + 1] = key
		}
		rp := attn.attn_ratio_rational_extrema(ca, cb, vstar, cord, cs8)
		dp, _, _, _ := attn.attn_obligation_divfree_rat(ca, cb, vstar, 0, 1, true)
		if attn.attn_ratio_predicate_check(rp, 0, 1, true) == dp { cd_sound_tight += 1 }
	}
	t_proj_ns := u64(time.duration_nanoseconds(time.since(t_proj_start)))

	// Materialized per-coordinate baseline timing (100 trials)
	t_mat_start := time.now()
	rng_cm := attn.attn_rng_seed(0xAA05_2026)
	mat_tight_ok := 0
	for _ in 0 ..< 100 {
		for i in 0 ..< NC * DV { vmat[i] = attn.attn_rng_range_i64(&rng_cm, -64, 64) }
		for j in 0 ..< DV { rvec[j] = attn.attn_rng_range_i64(&rng_cm, -8, 8) }
		for i in 0 ..< NC {
			lo := attn.attn_rng_range_i64(&rng_cm, 10, 50000)
			ca[i] = lo; cb[i] = lo + attn.attn_rng_range_i64(&rng_cm, 0, 20000)
		}
		coord_lo: i128 = 0
		coord_hi: i128 = 0
		for c in 0 ..< DV {
			for i in 0 ..< NC { vc_col[i] = vmat[i*DV + c]; cord[i] = i }
			for i in 1 ..< NC {
				key := cord[i]; j := i - 1
				for j >= 0 && vc_col[cord[j]] > vc_col[key] { cord[j + 1] = cord[j]; j -= 1 }
				cord[j + 1] = key
			}
			rc := attn.attn_ratio_rational_extrema(ca, cb, vc_col, cord, cs8)
			if rvec[c] >= 0 {
				coord_lo += i128(rvec[c]) * attn.attn_floor_div_i128(rc.lo.num * 1024, rc.lo.den)
				coord_hi += i128(rvec[c]) * attn.attn_ceil_div_i128(rc.hi.num * 1024, rc.hi.den)
			} else {
				coord_lo += i128(rvec[c]) * attn.attn_ceil_div_i128(rc.hi.num * 1024, rc.hi.den)
				coord_hi += i128(rvec[c]) * attn.attn_floor_div_i128(rc.lo.num * 1024, rc.lo.den)
			}
		}
		if coord_lo <= coord_hi { mat_tight_ok += 1 }
	}
	t_mat_ns := u64(time.duration_nanoseconds(time.since(t_mat_start)))

	// =========================================================================
	// 4. A06 · Progressive ODA Native Sweep (N=128 D=32 & N=256 D=64)
	// =========================================================================
	oda_sb := strings.builder_make(); defer strings.builder_destroy(&oda_sb)
	strings.write_string(&oda_sb, "scale,label,avg_saved_bp,diffuse_bp,peaked_bp,adv_bp,near_bp,const_bp,errs,exp_evals,wall_ns\n")

	Oda_Cfg :: struct { label: string, sel: attn.Attn_Select_Mode, em: attn.Attn_Exp_Mode, b: int, z: bool }
	cfgs := [?]Oda_Cfg{
		{"uniform_lut16",      .UNIFORM,          .LUT16,   128, false},
		{"ratio_sens_B4_l16",  .RATIO_SENS_ZSKIP, .LUT16,   4,   true},
		{"ratio_sens_B8_t4",   .RATIO_SENS_ZSKIP, .TAYLOR4, 8,   true},
		{"ratio_sens_B8_l16",  .RATIO_SENS_ZSKIP, .LUT16,   8,   true},
		{"ratio_sens_B16_l16", .RATIO_SENS_ZSKIP, .LUT16,   16,  true},
		{"ratio_sens_B32_l16", .RATIO_SENS_ZSKIP, .LUT16,   32,  true},
		{"ratio_sens_B64_t4",  .RATIO_SENS_ZSKIP, .TAYLOR4, 64,  true},
		{"ratio_sens_B64_l16", .RATIO_SENS_ZSKIP, .LUT16,   64,  true},
		{"obl_imp_B32_l16",    .OBLIGATION_IMPACT,.LUT16,   32,  true},
	}

	Scale_Spec :: struct { name: string, n: int, d: int, trials_per_dist: int, seed: u64 }
	scales := [?]Scale_Spec{
		{"N128_D32", 128, 32, 40, 0xAA06_1280},
		{"N256_D64", 256, 64, 30, 0xAA06_2560},
	}
	tot_oda_errs: u32 = 0
	const_saved_bp: u64 = 0
	for sc_sp in scales {
		n := sc_sp.n; d := sc_sp.d; tpd := sc_sp.trials_per_dist
		scale_lo, _ := attn.attn_inv_sqrt_q20_bounds(u64(d))
		// Pre-generate fixed population per scale so all configs face IDENTICAL workloads!
		n_tot := tpd * 5
		all_dots := make([]i64, n_tot * n * 8); defer delete(all_dots)
		all_qpos := make([]i64, n_tot); defer delete(all_qpos)
		all_qneg := make([]i64, n_tot); defer delete(all_qneg)
		all_v    := make([]i64, n_tot * n); defer delete(all_v)
		all_th   := make([]i64, n_tot); defer delete(all_th)
		all_gt   := make([]i8, n_tot); defer delete(all_gt)
		qv := make([]i8, d); defer delete(qv)
		km := make([]i8, n * d); defer delete(km)
		raw := make([]i64, n); defer delete(raw)
		rng_p := attn.attn_rng_seed(sc_sp.seed)
		idx_g := 0
		for dist in 0 ..< 5 {
			for _ in 0 ..< tpd {
				vv_s := all_v[idx_g*n : (idx_g+1)*n]
				th := gen_attn_workload(&rng_p, n, d, dist, qv, km, vv_s)
				qp, qn := attn.attn_precompute_plane_dots(qv, km, n, d, all_dots[idx_g*n*8 : (idx_g+1)*n*8])
				all_qpos[idx_g] = qp; all_qneg[idx_g] = qn; all_th[idx_g] = th
				for i in 0 ..< n { raw[i] = attn.attn_dot_i8_i64(qv, km[i*d : (i+1)*d]) }
				gt_std := attn.attn_standard_dense_ref(raw, vv_s, nil, scale_lo, 20, .LUT16, false)
				// Strict ground truth via exact unnormalized rational comparison at exact dots
				// Note: check exact interval over LUT16 point bounds to label unambiguous gt
				max_s := gt_std.max_score_q20
				a_gt := make([]i64, n); b_gt := make([]i64, n)
				for i in 0 ..< n {
					sq := attn.attn_floor_div_i64(raw[i] * scale_lo, 1 << 20)
					l, h := attn.attn_exp_bounds(sq - max_s, sq - max_s, .LUT16)
					a_gt[i] = l; b_gt[i] = h
				}
				gd, _, _, _ := attn.attn_obligation_divfree_rat(a_gt, b_gt, vv_s, i128(th), 1, true)
				all_gt[idx_g] = gd
				delete(a_gt); delete(b_gt)
				idx_g += 1
			}
		}

		pscr := attn.attn_alloc_prog_scratch(n)
		for cfg in cfgs {
			saved_sum: [5]u64
			errs: u32 = 0
			evals: u64 = 0
			t0 := time.now()
			for dist in 0 ..< 5 {
				for ti in 0 ..< tpd {
					gi := dist * tpd + ti
					res := attn.attn_run_progressive_obligation(
						all_dots[gi*n*8 : (gi+1)*n*8],
						all_qpos[gi], all_qneg[gi], n,
						all_v[gi*n : (gi+1)*n],
						i128(all_th[gi]), 1, true,
						scale_lo, 20, cfg.em, cfg.sel, cfg.b, cfg.z, &pscr,
					)
					saved := u64(res.planes_total - res.planes_used)
					saved_sum[dist] += (saved * 10000) / u64(res.planes_total)
					evals += u64(res.exp_evals)
					if all_gt[gi] != 0 && res.decision != 0 && res.decision != all_gt[gi] {
						errs += 1
					}
				}
			}
			dt_ns := u64(time.duration_nanoseconds(time.since(t0)))
			tot_oda_errs += errs
			bp0 := saved_sum[0] / u64(tpd)
			bp1 := saved_sum[1] / u64(tpd)
			bp2 := saved_sum[2] / u64(tpd)
			bp3 := saved_sum[3] / u64(tpd)
			bp4 := saved_sum[4] / u64(tpd)
			avg4 := (bp0 + bp1 + bp2 + bp3) / 4
			if sc_sp.name == "N256_D64" && cfg.label == "ratio_sens_B64_l16" { const_saved_bp = bp4 }
			fmt.sbprintf(&oda_sb, "%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d\n", sc_sp.name, cfg.label, avg4, bp0, bp1, bp2, bp3, bp4, errs, evals, dt_ns)
		}
		attn.attn_free_prog_scratch(&pscr)
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\ATTN-A001-ODA.csv", out_dir), transmute([]u8)strings.to_string(oda_sb))

	// =========================================================================
	// 5. A07 · Published BCA (Plain, SW-BCA, GLA Vector-Gated, 16-tok Tiling & Rebasing)
	// =========================================================================
	bca_sb := strings.builder_make(); defer strings.builder_destroy(&bca_sb)
	strings.write_string(&bca_sb, "test,seq_len,epoch_or_tile,workload,checks,mismatches,naive_max,naive_bits,same_max,same_bits,cross_max,cross_bits,anchor_bytes,delta_bytes\n")
	rng_b := attn.attn_rng_seed(0xBCA_2612)
	BT :: 48; BDK :: 8; BR :: 4; BM :: 6
	bq := make([]i64, BT * BDK); defer delete(bq)
	bk := make([]i64, BT * BDK); defer delete(bk)
	ba := make([]i64, BT * BR);  defer delete(ba)
	bb := make([]i64, BT * BR);  defer delete(bb)
	bc := make([]i64, BT * BM);  defer delete(bc)
	bB := make([]i64, BM * BDK); defer delete(bB)
	blam := make([]i64, BT * BM); defer delete(blam)
	bzlam := make([]i64, BT * BM); defer delete(bzlam)
	for i in 0 ..< len(bq) { bq[i] = attn.attn_rng_range_i64(&rng_b, -3, 3) }
	for i in 0 ..< len(bk) { bk[i] = attn.attn_rng_range_i64(&rng_b, -3, 3) }
	for i in 0 ..< len(ba) { ba[i] = attn.attn_rng_range_i64(&rng_b, -2, 2) }
	for i in 0 ..< len(bb) { bb[i] = attn.attn_rng_range_i64(&rng_b, -2, 2) }
	for i in 0 ..< len(bc) { bc[i] = attn.attn_rng_range_i64(&rng_b, -2, 2) }
	for i in 0 ..< len(bB) { bB[i] = attn.attn_rng_range_i64(&rng_b, -2, 2) }
	for i in 0 ..< len(blam) { blam[i] = attn.attn_rng_range_i64(&rng_b, 0, 80000) }
	bca_mm_plain, bca_ck_plain := attn.attn_bca_plain_parity(BT, BDK, BR, BM, bq, bk, ba, bb, bc, bB, 2, 0)
	bca_mm_sw, bca_ck_sw := attn.attn_bca_plain_parity(BT, BDK, BR, BM, bq, bk, ba, bb, bc, bB, 2, 12)
	gla_zero := attn.attn_bca_gla_verify(BT, BDK, BR, BM, 16, bq, bk, ba, bb, bc, bB, bzlam, 200000)
	gla_pos  := attn.attn_bca_gla_verify(BT, BDK, BR, BM, 16, bq, bk, ba, bb, bc, bB, blam, 200000)
	fmt.sbprintf(&bca_sb, "bca_plain_eta2,%d,0,random,%d,%d,0,0,0,0,0,0,0,0\n", BT, bca_ck_plain, bca_mm_plain)
	fmt.sbprintf(&bca_sb, "bca_sw_w12,%d,12,random,%d,%d,0,0,0,0,0,0,0,0\n", BT, bca_ck_sw, bca_mm_sw)
	fmt.sbprintf(&bca_sb, "bca_gla_zero_decay,%d,16,zero_decay,%d,0,%d,0,%d,0,0,0,%d,%d\n", BT, gla_zero.checks, gla_zero.max_abs_err_fold, gla_zero.max_abs_err_tiled, gla_zero.state_bytes_rm, gla_zero.cache_extra_bytes)
	fmt.sbprintf(&bca_sb, "bca_gla_tiled16,%d,16,gated_q20,%d,0,%d,0,%d,0,%d,0,%d,%d\n", BT, gla_pos.checks, gla_pos.max_abs_err_fold, gla_pos.max_abs_err_tiled, gla_pos.exact_eq_fold_tiled, gla_pos.state_bytes_rm, gla_pos.cache_extra_bytes)

	// Rebase matrix across T in {64, 256, 1024, 4096, 8192}, E in {16, 32, 64}, random/coherent/alternating
	rebase_mm: u32 = 0
	t4096_naive_bits: u32 = 0
	t4096_same_bits: u32 = 0
	for sl in ([?]int{64, 256, 1024, 4096, 8192}) {
		for ep in ([?]int{16, 32, 64}) {
			if sl == 8192 && ep != 16 { continue }
			for wk in 0 ..< 3 {
				if sl > 1024 && wk != 0 && ep != 16 { continue }
				rb := attn.attn_bca_rebase_benchmark(sl, 4, 4, ep, 0xBCA0 + u64(sl*17 + ep*3 + wk), wk, 256)
				rebase_mm += rb.mismatches
				if sl == 4096 && ep == 16 && wk == 0 {
					t4096_naive_bits = rb.naive_signed_bits
					t4096_same_bits = rb.same_signed_bits
				}
				wn := "random" if wk == 0 else ("coherent" if wk == 1 else "alternating")
				fmt.sbprintf(&bca_sb, "rebase,%d,%d,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
					rb.seq_len, rb.epoch_len, wn, rb.checks, rb.mismatches,
					rb.naive_max_abs, rb.naive_signed_bits, rb.same_max_abs, rb.same_signed_bits,
					rb.cross_max_abs, rb.cross_signed_bits, rb.anchor_bytes, rb.delta_bytes)
			}
		}
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\ATTN-A001-BCA.csv", out_dir), transmute([]u8)strings.to_string(bca_sb))

	// =========================================================================
	// 6. A08 · Published GDA-2 (Tokenwise vs Chunkwise WY + Tied KDA/GDN + Spectral Bound!)
	// =========================================================================
	rng_g := attn.attn_rng_seed(0x6DA2_2605)
	GC :: 16; GDK :: 8; GDV :: 8
	g_s0 := make([]i64, GDK * GDV); defer delete(g_s0)
	g_st := make([]i64, GDK * GDV); defer delete(g_st)
	g_sw := make([]i64, GDK * GDV); defer delete(g_sw)
	gq := make([]i64, GC * GDK); defer delete(gq)
	gk := make([]i64, GC * GDK); defer delete(gk)
	gv := make([]i64, GC * GDV); defer delete(gv)
	gg := make([]i64, GC * GDK); defer delete(gg)
	ga := make([]i64, GC * GDK); defer delete(ga)
	gb := make([]i64, GC * GDK); defer delete(gb)
	gw := make([]i64, GC * GDV); defer delete(gw)
	g_ot := make([]i64, GC * GDV); defer delete(g_ot)
	g_ow := make([]i64, GC * GDV); defer delete(g_ow)
	for i in 0 ..< len(g_s0) { g_s0[i] = attn.attn_rng_range_i64(&rng_g, -150000, 150000) }
	copy(g_st, g_s0)
	max_linf_std: i64 = 0
	for r in 0 ..< GC {
		for i in 0 ..< GDK {
			gq[r*GDK + i] = attn.attn_rng_range_i64(&rng_g, -250000, 250000)
			gk[r*GDK + i] = attn.attn_rng_range_i64(&rng_g, -250000, 250000)
			gg[r*GDK + i] = -attn.attn_rng_range_i64(&rng_g, 0, 100000)
			lo, hi := attn.attn_exp_bounds(gg[r*GDK + i], gg[r*GDK + i], .LUT16)
			ga[r*GDK + i] = (lo + hi) >> 1
			gb[r*GDK + i] = attn.attn_rng_range_i64(&rng_g, 0, attn.ATTN_Q20_ONE)
		}
		for j in 0 ..< GDV {
			gv[r*GDV + j] = attn.attn_rng_range_i64(&rng_g, -300000, 300000)
			gw[r*GDV + j] = attn.attn_rng_range_i64(&rng_g, 0, attn.ATTN_Q20_ONE)
		}
		ln := attn.attn_gda2_step_linf_norm_q20(GDK, gk[r*GDK:(r+1)*GDK], gb[r*GDK:(r+1)*GDK], ga[r*GDK:(r+1)*GDK])
		if ln > max_linf_std { max_linf_std = ln }
	}
	eb_g: [GDK]i64; rb_g: [GDV]i64; zb_g: [GDV]i64
	g_ov: u32 = 0
	for r in 0 ..< GC {
		inp := attn.GDA2_Step_Inputs{
			q = gq[r*GDK:(r+1)*GDK], k = gk[r*GDK:(r+1)*GDK], v = gv[r*GDV:(r+1)*GDV],
			alpha = ga[r*GDK:(r+1)*GDK], b = gb[r*GDK:(r+1)*GDK], w = gw[r*GDV:(r+1)*GDV],
		}
		if attn.attn_gda2_step_q20(g_st, GDK, GDV, inp, eb_g[:], rb_g[:], zb_g[:], g_ot[r*GDV:(r+1)*GDV]) { g_ov += 1 }
	}
	attn.attn_gda2_chunk_wy_reldecay_q20(GC, GDK, GDV, g_s0, gq, gk, gv, gg, gb, gw, g_sw, g_ow)
	wy_max_s: u64 = 0; wy_max_o: u64 = 0
	for i in 0 ..< len(g_st) { d := g_st[i] - g_sw[i]; if d < 0 { d = -d }; if u64(d) > wy_max_s { wy_max_s = u64(d) } }
	for i in 0 ..< len(g_ot) { d := g_ot[i] - g_ow[i]; if d < 0 { d = -d }; if u64(d) > wy_max_o { wy_max_o = u64(d) } }

	// Separate canonical delta candidate (preserved distinctly, NOT GDA-2!)
	cd_m_224, cd_e_224, cd_r_224 := attn.attn_canonical_delta_candidate(128, 224, 4, 42)
	cd_m_256, cd_e_256, cd_r_256 := attn.attn_canonical_delta_candidate(128, 256, 4, 42)

	// Witness: asymmetric b != w can have ||(I - k e^T) D||_inf > 1 even with ||k||_2 == 1 and b in [0,1]!
	w_k := [4]i64{524288, 524288, 524288, 524288} // ||k||_2 = 1.0 exact (each 0.5 in Q20!)
	w_b := [4]i64{1048576, 0, 0, 0}                // erase only channel 0!
	w_a := [4]i64{1048576, 1048576, 1048576, 1048576}
	asym_linf := attn.attn_gda2_step_linf_norm_q20(4, w_k[:], w_b[:], w_a[:])
	// Negative-eigenvalue variant b in [0, 2]
	w_b2 := [4]i64{2097152, 0, 0, 2097152}
	neg_eig_linf := attn.attn_gda2_step_linf_norm_q20(4, w_k[:], w_b2[:], w_a[:])

	// Write deterministic ATTN-A001-GDA2.csv
	gda_sb := strings.builder_make(); defer strings.builder_destroy(&gda_sb)
	strings.write_string(&gda_sb, "metric,value\n")
	fmt.sbprintf(&gda_sb, "wy_vs_token_max_state_err_q20,%d\n", wy_max_s)
	fmt.sbprintf(&gda_sb, "wy_vs_token_max_out_err_q20,%d\n", wy_max_o)
	fmt.sbprintf(&gda_sb, "std_max_linf_q20,%d\n", max_linf_std)
	fmt.sbprintf(&gda_sb, "asym_unit_k_b01_linf_q20,%d\n", asym_linf)
	fmt.sbprintf(&gda_sb, "neg_eig_b02_linf_q20,%d\n", neg_eig_linf)
	fmt.sbprintf(&gda_sb, "overflow_events,%d\n", g_ov)
	fmt.sbprintf(&gda_sb, "canon_delta_a224_max_end_ro,%d:%d:%d\n", cd_m_224, cd_e_224, cd_r_224)
	fmt.sbprintf(&gda_sb, "canon_delta_a256_max_end_ro,%d:%d:%d\n", cd_m_256, cd_e_256, cd_r_256)
	_ = os.write_entire_file(fmt.tprintf("%s\\ATTN-A001-GDA2.csv", out_dir), transmute([]u8)strings.to_string(gda_sb))

	// Write deterministic ATTN-A001-RECEIPT.json (zero timestamps inside for RUN1==RUN2 SHA-256!)
	rec_sb := strings.builder_make(); defer strings.builder_destroy(&rec_sb)
	strings.write_string(&rec_sb, "{\n")
	fmt.sbprintf(&rec_sb, "  \"schema\": \"attention-a001-receipt-v1\",\n")
	fmt.sbprintf(&rec_sb, "  \"campaign\": \"attention-a001\",\n")
	fmt.sbprintf(&rec_sb, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&rec_sb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprintf(&rec_sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&rec_sb, "  \"zero_float_native_core\": true,\n")
	fmt.sbprintf(&rec_sb, "  \"ocellus_slots_used\": 0,\n")
	fmt.sbprintf(&rec_sb, "  \"bca_spec_source\": \"arXiv:2612.22625v1\",\n")
	fmt.sbprintf(&rec_sb, "  \"gda2_spec_source\": \"arXiv:2605.22791v2\",\n")
	fmt.sbprintf(&rec_sb, "  \"exp_points_dumped\": %d,\n", n_pts)
	fmt.sbprintf(&rec_sb, "  \"exp_intervals_dumped\": %d,\n", n_ivs)
	strings.write_string(&rec_sb, "  \"exp_rom_bytes\": {\"taylor3\": 0, \"taylor4\": 0, \"lut8\": 64, \"lut16\": 128},\n")
	fmt.sbprintf(&rec_sb, "  \"divfree_eq_ratio_1000\": %d,\n", eq_divfree)
	fmt.sbprintf(&rec_sb, "  \"ratio_tighter_than_simplex_1000\": %d,\n", eq_simplex_tighter)
	fmt.sbprintf(&rec_sb, "  \"consumer_directed_dv32_100\": %d,\n", cd_sound_tight)
	fmt.sbprintf(&rec_sb, "  \"consumer_mat_ok_100\": %d,\n", mat_tight_ok)
	fmt.sbprintf(&rec_sb, "  \"oda_total_errors\": %d,\n", tot_oda_errs)
	fmt.sbprintf(&rec_sb, "  \"constant_rescue_saved_bp\": %d,\n", const_saved_bp)
	fmt.sbprintf(&rec_sb, "  \"bca_plain_mismatches\": %d,\n", bca_mm_plain)
	fmt.sbprintf(&rec_sb, "  \"bca_sw_mismatches\": %d,\n", bca_mm_sw)
	fmt.sbprintf(&rec_sb, "  \"bca_gla_zero_decay_err\": %d,\n", gla_zero.max_abs_err_fold)
	fmt.sbprintf(&rec_sb, "  \"bca_gla_tiled16_err_q20\": %d,\n", gla_pos.max_abs_err_tiled)
	fmt.sbprintf(&rec_sb, "  \"bca_gla_fold_err_q20\": %d,\n", gla_pos.max_abs_err_fold)
	fmt.sbprintf(&rec_sb, "  \"bca_rebase_total_mismatches\": %d,\n", rebase_mm)
	fmt.sbprintf(&rec_sb, "  \"bca_t4096_e16_bits\": {{\"naive\": %d, \"same_epoch\": %d}},\n", t4096_naive_bits, t4096_same_bits)
	fmt.sbprintf(&rec_sb, "  \"gda2_wy_max_state_err_q20\": %d,\n", wy_max_s)
	fmt.sbprintf(&rec_sb, "  \"gda2_wy_max_out_err_q20\": %d,\n", wy_max_o)
	fmt.sbprintf(&rec_sb, "  \"gda2_asym_unit_k_linf_q20\": %d,\n", asym_linf)
	fmt.sbprintf(&rec_sb, "  \"gda2_neg_eig_linf_q20\": %d,\n", neg_eig_linf)
	fmt.sbprintf(&rec_sb, "  \"gda2_overflow_events\": %d\n", g_ov)
	fmt.sbprintf(&rec_sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\ATTN-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(rec_sb))

	// Write non-deterministic wall-clock bench file separately!
	bench_sb := strings.builder_make(); defer strings.builder_destroy(&bench_sb)
	strings.write_string(&bench_sb, "benchmark,calls,elapsed_ns,ns_per_call,extra\n")
	mode_names := [4]string{"exp_taylor3", "exp_taylor4", "exp_lut8", "exp_lut16"}
	for mi in 0 ..< 4 {
		fmt.sbprintf(&bench_sb, "%s,250000,%d,%d,sink=%d\n", mode_names[mi], exp_ns[mi], exp_ns[mi]/250000, exp_sink & 0xFFFF)
	}
	fmt.sbprintf(&bench_sb, "consumer_dir_dv32_proj,100,%d,%d,vs_mat_ns=%d\n", t_proj_ns, t_proj_ns/100, t_mat_ns)
	fmt.sbprintf(&bench_sb, "consumer_dir_dv32_mat,100,%d,%d,speedup_x100=%d\n", t_mat_ns, t_mat_ns/100, (t_mat_ns*100)/max(u64(1), t_proj_ns))
	_ = os.write_entire_file(fmt.tprintf("%s\\ATTN-A001-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bench_sb))
	fmt.printf("ATTN_A001_DONE divfree=%d/1000 bca_plain_mm=%d bca_sw_mm=%d bca_reb_mm=%d gda2_wy_s=%d oda_errs=%d\n",
		eq_divfree, bca_mm_plain, bca_mm_sw, rebase_mm, wy_max_s, tot_oda_errs)
}
