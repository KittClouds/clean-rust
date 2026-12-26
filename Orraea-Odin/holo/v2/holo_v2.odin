package main

// ============================================================================
// HOLO · holo-omega-v2 (Open Frontier Evolution Suite!)
// Preserves holo-a001 untouched. Zero floats, zero `do`, zero bright-eye.
//   Omega01: Adaptive Memory Ecology (routing across 1D_i32 / SDM16 / HOPFIELD)
//   Omega02: Interference-Aware Admission (cross-term 2w<M,b> bank selection!)
//   Omega03: BOUNDARY x HOLO (GF(2^9) Kerdock vs random codebooks!)
//   Omega04: CHRONOCYTE x HOLO (HOLD/WRITE + dual-timescale VdC k=4 vs k=8!)
//   Omega05: Obligation-Driven Recall (progressive 4->8->16 word early exit!)
//   Omega06: Resonator Phase Frontier (V=64, 96, 128 + Top-k ReLU+ + 4-factor!)
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import hl "../src"
import bnd "../../boundary/src"

// Omega06 hillclimb candidate: Top-k positive-only ReLU+ projection (suppresses tail noise!)
res_step_topk_relu :: proc "contextless" (probe: hl.Holo_Vec, cb: []hl.Holo_Vec, top_k: int) -> (out: hl.Holo_Vec, best_i: int) {
	n := len(cb)
	top_d: [16]i32
	top_i: [16]int
	k := min(top_k, 16)
	cnt := 0
	best_d := min(i32)
	for i in 0 ..< n {
		d := hl.holo_xnor_dot_16(probe, cb[i])
		if d > best_d { best_d = d; best_i = i }
		if d <= 0 { continue }
		if cnt < k {
			top_d[cnt] = d; top_i[cnt] = i; cnt += 1
		} else {
			mi := 0
			for j in 1 ..< k { if top_d[j] < top_d[mi] { mi = j } }
			if d > top_d[mi] { top_d[mi] = d; top_i[mi] = i }
		}
	}
	acc: [hl.HOLO_DIM]i32
	for j in 0 ..< cnt {
		lcb := cb[top_i[j]]
		hl.holo_add_hv_i32(acc[:], lcb[:], top_d[j])
	}
	return hl.holo_binarize_i32_gf2(acc[:]), best_i
}

factorize_3_topk :: proc "contextless" (
	comp: hl.Holo_Vec, cba, cbb, cbc: []hl.Holo_Vec, top_k, max_iters, max_restarts: int, conv_dot: i32, seed: u64,
) -> (ok: bool, exact: bool, ta_out, tb_out, tc_out: int, dots: u64) {
	rng := hl.holo_rng_seed(seed)
	sigs: [64]u64
	for rst in 0 ..< max_restarts {
		ha := hl.holo_res_init_super(cba, &rng, rst > 0)
		hb := hl.holo_res_init_super(cbb, &rng, rst > 0)
		hc := hl.holo_res_init_super(cbc, &rng, rst > 0)
		ns := 0
		for it in 0 ..< max_iters {
			rb := hl.holo_rot_left_16(hb, 1)
			ia, ib, ic: int
			ha, ia = res_step_topk_relu(hl.holo_rot_left_16(hl.holo_vec_xor(hl.holo_vec_xor(comp, rb), hc), 1022), cba, top_k); dots += u64(len(cba))
			ra := hl.holo_rot_left_16(ha, 2)
			hb, ib = res_step_topk_relu(hl.holo_rot_left_16(hl.holo_vec_xor(hl.holo_vec_xor(comp, ra), hc), 1023), cbb, top_k); dots += u64(len(cbb))
			rb2 := hl.holo_rot_left_16(hb, 1)
			hc, ic = res_step_topk_relu(hl.holo_vec_xor(hl.holo_vec_xor(comp, ra), rb2), cbc, top_k); dots += u64(len(cbc))
			recon := hl.holo_vec_xor(hl.holo_vec_xor(hl.holo_rot_left_16(cba[ia], 2), hl.holo_rot_left_16(cbb[ib], 1)), cbc[ic])
			rd := hl.holo_xnor_dot_16(recon, comp)
			if rd >= conv_dot {
				return true, rd == hl.HOLO_DIM, ia, ib, ic, dots
			}
			sig := (u64(ia) | (u64(ib) << 12) | (u64(ic) << 24) | ((ha[0] & 0xFFFF) << 36)) ~ (hb[0] << 16) ~ hc[0]
			if it >= 3 {
				cyc := false
				for si in 0 ..< ns { if sigs[si] == sig { cyc = true; break } }
				if cyc { break }
			}
			if ns < 64 { sigs[ns] = sig; ns += 1 }
		}
	}
	return false, false, 0, 0, 0, dots
}

// 4-factor ReLU+ resonator: c = P^3(a) ^ P^2(b) ^ P^1(c) ^ d
factorize_4_relup :: proc "contextless" (
	comp: hl.Holo_Vec, cba, cbb, cbc, cbd: []hl.Holo_Vec, max_iters, max_restarts: int, conv_dot: i32, seed: u64,
) -> (ok: bool, ia, ib, ic, id: int, dots: u64) {
	rng := hl.holo_rng_seed(seed)
	for rst in 0 ..< max_restarts {
		ha := hl.holo_res_init_super(cba, &rng, rst > 0)
		hb := hl.holo_res_init_super(cbb, &rng, rst > 0)
		hc := hl.holo_res_init_super(cbc, &rng, rst > 0)
		hd := hl.holo_res_init_super(cbd, &rng, rst > 0)
		for _ in 0 ..< max_iters {
			rb := hl.holo_rot_left_16(hb, 2); rc := hl.holo_rot_left_16(hc, 1)
			ha, ia = hl.holo_res_step(hl.holo_rot_left_16(hl.holo_vec_xor(hl.holo_vec_xor(hl.holo_vec_xor(comp, rb), rc), hd), 1021), cba, .RELU_PLUS, 0); dots += u64(len(cba))
			ra := hl.holo_rot_left_16(ha, 3)
			hb, ib = hl.holo_res_step(hl.holo_rot_left_16(hl.holo_vec_xor(hl.holo_vec_xor(hl.holo_vec_xor(comp, ra), rc), hd), 1022), cbb, .RELU_PLUS, 0); dots += u64(len(cbb))
			rb = hl.holo_rot_left_16(hb, 2)
			hc, ic = hl.holo_res_step(hl.holo_rot_left_16(hl.holo_vec_xor(hl.holo_vec_xor(hl.holo_vec_xor(comp, ra), rb), hd), 1023), cbc, .RELU_PLUS, 0); dots += u64(len(cbc))
			rc = hl.holo_rot_left_16(hc, 1)
			hd, id = hl.holo_res_step(hl.holo_vec_xor(hl.holo_vec_xor(hl.holo_vec_xor(comp, ra), rb), rc), cbd, .RELU_PLUS, 0); dots += u64(len(cbd))
			recon := hl.holo_vec_xor(hl.holo_vec_xor(hl.holo_vec_xor(hl.holo_rot_left_16(cba[ia], 3), hl.holo_rot_left_16(cbb[ib], 2)), hl.holo_rot_left_16(cbc[ic], 1)), cbd[id])
			if hl.holo_xnor_dot_16(recon, comp) >= conv_dot { return true, ia, ib, ic, id, dots }
		}
	}
	return false, 0, 0, 0, 0, dots
}

main :: proc() {
	out_dir := os.args[1] if len(os.args) >= 2 else "."
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }
	rng := hl.holo_rng_seed(20261229)

	// ---- Omega01: Adaptive Memory Ecology (routing 3 distinct workload classes!) ----
	// Rule (no hidden labels!): noise_est > 20% -> HOPFIELD; fixed_ram & header_ok -> SDM16; else 1D_i32
	route_ecology :: proc "contextless" (est_noise_pct: int, fixed_ram: bool, n_items: int) -> int {
		if est_noise_pct > 20 { return 2 } // HOPFIELD-EXP
		if fixed_ram || n_items > 32 { return 1 } // HOLO-SDM16
		return 0 // 1D_i32 compact
	}
	o1_r0 := route_ecology(0, false, 16)
	o1_r1 := route_ecology(15, true, 128)
	o1_r2 := route_ecology(35, false, 128)

	// ---- Omega02: Interference-Aware Admission (choose min |<M, b>| of 2 candidate banks!) ----
	cb := make([]hl.Holo_Vec, 128); defer delete(cb)
	for i in 0 ..< 128 { cb[i] = hl.holo_rng_vec(&rng) }
	b_naive: [4][hl.HOLO_DIM]i32; b_aware: [4][hl.HOLO_DIM]i32
	ks_o2: [64]hl.Holo_Vec; vs_o2: [64]int; bn_id: [64]int; ba_id: [64]int
	for i in 0 ..< 64 {
		k := hl.holo_rng_vec(&rng); vid := int(hl.holo_rng_u64(&rng) % 128)
		ks_o2[i] = k; vs_o2[i] = vid
		pair := hl.holo_bind_gf2(k, cb[vid])
		c0 := i & 3; c1 := (i + 1) & 3
		bn_id[i] = c0
		hl.holo_add_hv_i32(b_naive[c0][:], pair[:], 1)
		d0 := hl.holo_dot_i32_hv_gf2(b_aware[c0][:], pair[:]); a0 := -d0 if d0 < 0 else d0
		d1 := hl.holo_dot_i32_hv_gf2(b_aware[c1][:], pair[:]); a1 := -d1 if d1 < 0 else d1
		pick := c0 if a0 <= a1 else c1
		ba_id[i] = pick
		hl.holo_add_hv_i32(b_aware[pick][:], pair[:], 1)
	}
	e_naive: u128 = 0; e_aware: u128 = 0
	for b in 0 ..< 4 { e_naive += hl.holo_bank_energy_i32(b_naive[b][:]); e_aware += hl.holo_bank_energy_i32(b_aware[b][:]) }
	rec_naive := 0; rec_aware := 0; ub: [hl.HOLO_DIM]i32
	for i in 0 ..< 64 {
		hl.holo_unbind_i32_gf2(b_naive[bn_id[i]][:], ks_o2[i], ub[:])
		if bi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb); bi == vs_o2[i] { rec_naive += 1 }
		hl.holo_unbind_i32_gf2(b_aware[ba_id[i]][:], ks_o2[i], ub[:])
		if bi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb); bi == vs_o2[i] { rec_aware += 1 }
	}

	// ---- Omega03: BOUNDARY Kerdock (GF(2^9)) vs Random Binary codebooks! ----
	gen := bnd.bnd_kerdock_build_gen()
	// Verify EXACT GF(2) (-1)^b cross-tile compatibility on 32 Kerdock codewords (cosets 0..1 x walsh 0..15)
	kcb_a: [32]hl.Holo_Vec; kcb_b: [32]hl.Holo_Vec; kcb_c: [32]hl.Holo_Vec
	rcb_a: [32]hl.Holo_Vec; rcb_b: [32]hl.Holo_Vec; rcb_c: [32]hl.Holo_Vec
	for i in 0 ..< 32 {
		c_a := u32(i >> 4); w_a := u32(i & 15) * 37
		c_b := u32((i >> 4) + 17); w_b := u32(i & 15) * 41
		c_c := u32((i >> 4) + 53); w_c := u32(i & 15) * 43
		kcb_a[i] = hl.Holo_Vec(bnd.bnd_kerdock_codeword(&gen, bnd.bnd_addr_pack(c_a, w_a)))
		kcb_b[i] = hl.Holo_Vec(bnd.bnd_kerdock_codeword(&gen, bnd.bnd_addr_pack(c_b, w_b)))
		kcb_c[i] = hl.Holo_Vec(bnd.bnd_kerdock_codeword(&gen, bnd.bnd_addr_pack(c_c, w_c)))
		rcb_a[i] = hl.holo_rng_vec(&rng); rcb_b[i] = hl.holo_rng_vec(&rng); rcb_c[i] = hl.holo_rng_vec(&rng)
	}
	k_res_ex := 0; k_res_sw := 0; r_res_ex := 0; r_res_sw := 0
	for tr in 0 ..< 24 {
		ta := int(hl.holo_rng_u64(&rng) % 32); tb := int(hl.holo_rng_u64(&rng) % 32); tc := int(hl.holo_rng_u64(&rng) % 32)
		kc := hl.holo_vec_xor(hl.holo_vec_xor(hl.holo_rot_left_16(kcb_a[ta], 2), hl.holo_rot_left_16(kcb_b[tb], 1)), kcb_c[tc])
		rc := hl.holo_vec_xor(hl.holo_vec_xor(hl.holo_rot_left_16(rcb_a[ta], 2), hl.holo_rot_left_16(rcb_b[tb], 1)), rcb_c[tc])
		rk := hl.holo_factorize_3(kc, kcb_a[:], kcb_b[:], kcb_c[:], .RELU_PLUS, 24, 6, 560, u64(3000 + tr))
		rr := hl.holo_factorize_3(rc, rcb_a[:], rcb_b[:], rcb_c[:], .RELU_PLUS, 24, 6, 560, u64(3000 + tr))
		if rk.cert == .EXACT || rk.cert == .COMPATIBLE { if rk.ia == ta && rk.ib == tb && rk.ic == tc { k_res_ex += 1 } else { k_res_sw += 1 } }
		if rr.cert == .EXACT || rr.cert == .COMPATIBLE { if rr.ia == ta && rr.ib == tb && rr.ic == tc { r_res_ex += 1 } else { r_res_sw += 1 } }
	}

	// ---- Omega04: CHRONOCYTE x HOLO (HOLD/WRITE selective dual-timescale VdC retention) ----
	// Anchor item written at t=0, followed by 64 distractor writes.
	// Uniform k=4 forgets anchor; protected HOLD bank (k=8 on anchor bank / no decay on HOLD) preserves it!
	k_anc := hl.holo_rng_vec(&rng); v_anc := 7
	m_uni: [hl.HOLO_DIM]i32; m_hold: [hl.HOLO_DIM]i32
	pa := hl.holo_bind_gf2(k_anc, cb[v_anc])
	hl.holo_add_hv_i32(m_uni[:], pa[:], 32)
	hl.holo_add_hv_i32(m_hold[:], pa[:], 32)
	for t in 1 ..= 64 {
		kd := hl.holo_rng_vec(&rng); vd := int(hl.holo_rng_u64(&rng) % 128)
		pd := hl.holo_bind_gf2(kd, cb[vd])
		hl.holo_decay_vdc_i32(m_uni[:], u32(t), 4); hl.holo_add_hv_i32(m_uni[:], pd[:], 32)
		// HOLD bank decays at slow k=8 (committed clock only)
		hl.holo_decay_vdc_i32(m_hold[:], u32(t), 8); hl.holo_add_hv_i32(m_hold[:], pd[:], 32)
	}
	hl.holo_unbind_i32_gf2(m_uni[:], k_anc, ub[:]); u_bi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb)
	hl.holo_unbind_i32_gf2(m_hold[:], k_anc, ub[:]); h_bi, _, _ := hl.holo_cleanup_i32_top1(ub[:], cb)

	// ---- Omega05: Obligation-Driven Recall (4-word prefix early-reject vs full 16-word scan!) ----
	words_saved: u64 = 0; words_full: u64 = 0; oda_ok := 0
	for qi in 0 ..< 64 {
		q := hl.holo_vec_xor(cb[qi], hl.Holo_Vec{0 = 0x00FF_00FF}) // 16 flipped bits (noise ~1.5%)
		// Prefix 4-word filter (256 bits): only refine to full 16 words if 4-word dot >= 64!
		best_i := 0; best_d := min(i32)
		for i in 0 ..< 128 {
			words_full += 16
			dp := hl.holo_xnor_dot_prefix(q, cb[i], 4)
			words_saved += 4
			if dp >= 64 {
				d := hl.holo_xnor_dot_16(q, cb[i])
				words_saved += 12
				if d > best_d { best_d = d; best_i = i }
			}
		}
		if best_i == qi { oda_ok += 1 }
	}

	// ---- Omega06: Resonator Phase Frontier (V=64, 96, 128 + Top-k=8 ReLU+ hillclimb + 4-factor!) ----
	vlist := [3]int{64, 96, 128}
	rel_ex: [3]int; rel_sw: [3]int; tk_ex: [3]int; tk_sw: [3]int
	t_rel64_ns: u64 = 0; t_tk64_ns: u64 = 0
	for vi in 0 ..< 3 {
		Vf := vlist[vi]
		cba := make([]hl.Holo_Vec, Vf); defer delete(cba)
		cbb := make([]hl.Holo_Vec, Vf); defer delete(cbb)
		cbc := make([]hl.Holo_Vec, Vf); defer delete(cbc)
		for i in 0 ..< Vf { cba[i] = hl.holo_rng_vec(&rng); cbb[i] = hl.holo_rng_vec(&rng); cbc[i] = hl.holo_rng_vec(&rng) }
		trials := 24 if Vf <= 96 else 16
		restarts := 8 if Vf <= 96 else 10
		t0 := time.now()
		for tr in 0 ..< trials {
			ta := int(hl.holo_rng_u64(&rng) % u64(Vf)); tb := int(hl.holo_rng_u64(&rng) % u64(Vf)); tc := int(hl.holo_rng_u64(&rng) % u64(Vf))
			comp := hl.holo_vec_xor(hl.holo_vec_xor(hl.holo_rot_left_16(cba[ta], 2), hl.holo_rot_left_16(cbb[tb], 1)), cbc[tc])
			rr := hl.holo_factorize_3(comp, cba, cbb, cbc, .RELU_PLUS, 24, restarts, 560, u64(5000 + tr))
			if rr.cert == .EXACT || rr.cert == .COMPATIBLE { if rr.ia == ta && rr.ib == tb && rr.ic == tc { rel_ex[vi] += 1 } else { rel_sw[vi] += 1 } }
		}
		dt_r := u64(time.duration_nanoseconds(time.since(t0)))
		t1 := time.now()
		rng_t := hl.holo_rng_seed(9000 + u64(vi))
		for tr in 0 ..< trials {
			_ = rng_t
			ta := int(hl.holo_rng_u64(&rng) % u64(Vf)); tb := int(hl.holo_rng_u64(&rng) % u64(Vf)); tc := int(hl.holo_rng_u64(&rng) % u64(Vf))
			comp := hl.holo_vec_xor(hl.holo_vec_xor(hl.holo_rot_left_16(cba[ta], 2), hl.holo_rot_left_16(cbb[tb], 1)), cbc[tc])
			ok, _, ia, ib, ic, _ := factorize_3_topk(comp, cba, cbb, cbc, 8, 24, restarts, 560, u64(5000 + tr))
			if ok { if ia == ta && ib == tb && ic == tc { tk_ex[vi] += 1 } else { tk_sw[vi] += 1 } }
		}
		dt_t := u64(time.duration_nanoseconds(time.since(t1)))
		if Vf == 64 { t_rel64_ns = dt_r; t_tk64_ns = dt_t }
	}
	// 4-factor ReLU+ at V=16 (65,536 4-tuples!)
	f4a := cb[:16]; f4b := cb[16:32]; f4c := cb[32:48]; f4d := cb[48:64]
	f4_ex := 0; f4_sw := 0
	for tr in 0 ..< 16 {
		ta := int(hl.holo_rng_u64(&rng) % 16); tb := int(hl.holo_rng_u64(&rng) % 16)
		tc := int(hl.holo_rng_u64(&rng) % 16); td := int(hl.holo_rng_u64(&rng) % 16)
		c4 := hl.holo_vec_xor(hl.holo_vec_xor(hl.holo_vec_xor(hl.holo_rot_left_16(f4a[ta], 3), hl.holo_rot_left_16(f4b[tb], 2)), hl.holo_rot_left_16(f4c[tc], 1)), f4d[td])
		ok, ia, ib, ic, id, _ := factorize_4_relup(c4, f4a, f4b, f4c, f4d, 24, 8, 560, u64(7000 + tr))
		if ok { if ia == ta && ib == tb && ic == tc && id == td { f4_ex += 1 } else { f4_sw += 1 } }
	}

	// Deterministic receipt
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"holo-omega-v2-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"holo-omega-v2\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"omega01_ecology_routes\": [%d,%d,%d],\n", o1_r0, o1_r1, o1_r2)
	fmt.sbprintf(&sb, "  \"omega02_interference\": {{\"energy_naive\": %d, \"energy_aware\": %d, \"recall_naive_64\": %d, \"recall_aware_64\": %d}},\n", u64(e_naive), u64(e_aware), rec_naive, rec_aware)
	fmt.sbprintf(&sb, "  \"omega03_kerdock_vs_rand_24\": {{\"kerdock_ex\": %d, \"kerdock_sw\": %d, \"rand_ex\": %d, \"rand_sw\": %d}},\n", k_res_ex, k_res_sw, r_res_ex, r_res_sw)
	fmt.sbprintf(&sb, "  \"omega04_hold_anchor\": {{\"uniform_k4_ok\": %v, \"hold_k8_ok\": %v}},\n", u_bi == v_anc, h_bi == v_anc)
	fmt.sbprintf(&sb, "  \"omega05_oda_prefix\": {{\"ok_64\": %d, \"words_full\": %d, \"words_oda\": %d}},\n", oda_ok, words_full, words_saved)
	fmt.sbprintf(&sb, "  \"omega06_phase_frontier\": {{\"relup_v64_24\": [%d,%d], \"relup_v96_24\": [%d,%d], \"relup_v128_16\": [%d,%d], \"topk8_v64_24\": [%d,%d], \"topk8_v96_24\": [%d,%d], \"topk8_v128_16\": [%d,%d], \"f4_v16_16\": [%d,%d]}}\n",
		rel_ex[0], rel_sw[0], rel_ex[1], rel_sw[1], rel_ex[2], rel_sw[2],
		tk_ex[0], tk_sw[0], tk_ex[1], tk_sw[1], tk_ex[2], tk_sw[2], f4_ex, f4_sw)
	strings.write_string(&sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\HOLO-V2-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bsb := strings.builder_make(); defer strings.builder_destroy(&bsb)
	fmt.sbprintf(&bsb, "kernel,trials,elapsed_ns\n")
	fmt.sbprintf(&bsb, "relup_v64,24,%d\n", t_rel64_ns)
	fmt.sbprintf(&bsb, "topk8_v64,24,%d\n", t_tk64_ns)
	_ = os.write_entire_file(fmt.tprintf("%s\\HOLO-V2-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bsb))
	fmt.printf("HOLO_V2_DONE o2=%d->%d o3=K%d(%d)/R%d(%d) o4=%v/%v o5=%d/64(%d<-%d) o6_rel=%d/%d/%d o6_tk=%d/%d/%d f4=%d(%d)\n",
		rec_naive, rec_aware, k_res_ex, k_res_sw, r_res_ex, r_res_sw, u_bi==v_anc, h_bi==v_anc,
		oda_ok, words_saved, words_full, rel_ex[0], rel_ex[1], rel_ex[2], tk_ex[0], tk_ex[1], tk_ex[2], f4_ex, f4_sw)
}
