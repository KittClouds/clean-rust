package holo

// ============================================================================
// A08 & A09 · RESONATOR-RELU+ & Factorization Certificates
//   Positive-only projection: w_i = max(0, dot_i) — ZERO ROMs, ZERO temp knobs!
//   Explicit cert states: EXACT / COMPATIBLE / UNIQUE / AMBIGUOUS / UNRESOLVED / REJECTED
//   Also includes signed linear, tuned softmax, and meet-in-the-middle O(V^2) controls!
// ============================================================================

Holo_Res_Mode :: enum u8 {
	RELU_PLUS    = 0,
	SIGNED_LIN   = 1,
	SOFTMAX_TUNE = 2,
}

Holo_Res_Result :: struct {
	ia, ib, ic: int,
	dots_paid:  u64,
	recon_dot:  i32,
	cert:       Holo_Factor_Cert,
	restarts:   u32,
}

holo_res_step :: proc "contextless" (probe: Holo_Vec, cb: []Holo_Vec, mode: Holo_Res_Mode, t_sh: uint) -> (out: Holo_Vec, best_i: int) {
	acc: [HOLO_DIM]i32
	best_d := min(i32)
	if mode == .SOFTMAX_TUNE {
		mx := min(i32)
		dots: [256]i32
		n := min(len(cb), 256)
		for i in 0 ..< n {
			d := holo_xnor_dot_16(probe, cb[i])
			dots[i] = d
			if d > mx { mx = d; best_i = i }
		}
		MAX_D :: i64(17 << 12)
		for i in 0 ..< n {
			gap := i64(mx - dots[i])
			delta := MAX_D if gap >= (MAX_D >> t_sh) else (gap << t_sh)
			w := i32(holo_pow2_neg_q16(delta))
			if w > 0 { lcb := cb[i]; holo_add_hv_i32(acc[:], lcb[:], w) }
		}
		return holo_binarize_i32_gf2(acc[:]), best_i
	}
	for i in 0 ..< len(cb) {
		d := holo_xnor_dot_16(probe, cb[i])
		if d > best_d { best_d = d; best_i = i }
		if mode == .RELU_PLUS {
			if d > 0 { lcb := cb[i]; holo_add_hv_i32(acc[:], lcb[:], d) }
		} else {
			if d != 0 { lcb := cb[i]; holo_add_hv_i32(acc[:], lcb[:], d) }
		}
	}
	return holo_binarize_i32_gf2(acc[:]), best_i
}

holo_res_init_super :: proc "contextless" (cb: []Holo_Vec, rng: ^Holo_Rng, rand_signs: bool) -> Holo_Vec {
	acc: [HOLO_DIM]i32
	for i in 0 ..< len(cb) {
		w: i32 = 1
		if rand_signs { w = 1 if (holo_rng_u64(rng) & 1) == 0 else -1 }
		lcb := cb[i]
		holo_add_hv_i32(acc[:], lcb[:], w)
	}
	return holo_binarize_i32_gf2(acc[:])
}

holo_factorize_3 :: proc "contextless" (
	comp: Holo_Vec,
	cba, cbb, cbc: []Holo_Vec,
	mode: Holo_Res_Mode,
	max_iters: int,
	max_restarts: int,
	conv_dot_thr: i32,
	seed: u64,
) -> (res: Holo_Res_Result) {
	rng := holo_rng_seed(seed)
	best_dot := min(i32)
	res.cert = .UNRESOLVED
	sigs: [64]u64
	for rst in 0 ..< max_restarts {
		res.restarts = u32(rst + 1)
		ha := holo_res_init_super(cba, &rng, rst > 0)
		hb := holo_res_init_super(cbb, &rng, rst > 0)
		hc := holo_res_init_super(cbc, &rng, rst > 0)
		n_sig := 0
		for it in 0 ..< max_iters {
			t_sh: uint = 5 if it < 3 else (6 if it < 7 else 7)
			rb := holo_rot_left_16(hb, 1)
			pa := holo_rot_left_16(holo_vec_xor(holo_vec_xor(comp, rb), hc), 1022)
			ia: int
			ha, ia = holo_res_step(pa, cba, mode, t_sh)
			res.dots_paid += u64(len(cba))

			ra := holo_rot_left_16(ha, 2)
			pb := holo_rot_left_16(holo_vec_xor(holo_vec_xor(comp, ra), hc), 1023)
			ib: int
			hb, ib = holo_res_step(pb, cbb, mode, t_sh)
			res.dots_paid += u64(len(cbb))

			rb2 := holo_rot_left_16(hb, 1)
			pc := holo_vec_xor(holo_vec_xor(comp, ra), rb2)
			ic: int
			hc, ic = holo_res_step(pc, cbc, mode, t_sh)
			res.dots_paid += u64(len(cbc))

			sra := holo_rot_left_16(cba[ia], 2)
			srb := holo_rot_left_16(cbb[ib], 1)
			recon := holo_vec_xor(holo_vec_xor(sra, srb), cbc[ic])
			rdot := holo_xnor_dot_16(recon, comp)
			if rdot > best_dot {
				best_dot = rdot; res.recon_dot = rdot; res.ia = ia; res.ib = ib; res.ic = ic
			}
			if rdot >= conv_dot_thr {
				res.cert = .EXACT if rdot == HOLO_DIM else .COMPATIBLE
				return res
			}
			sig := (u64(ia) | (u64(ib) << 12) | (u64(ic) << 24) | ((ha[0] & 0xFFFF) << 36)) ~ (hb[0] << 16) ~ hc[0]
			if it >= 3 {
				cyc := false
				for si in 0 ..< n_sig { if sigs[si] == sig { cyc = true; break } }
				if cyc { break }
			}
			if n_sig < 64 { sigs[n_sig] = sig; n_sig += 1 }
		}
	}
	return res
}

// Exhaustive small-domain certificate checker: distinguishes UNIQUE vs AMBIGUOUS vs REJECTED!
holo_certify_factor_exhaustive :: proc "contextless" (
	comp: Holo_Vec,
	cba, cbb, cbc: []Holo_Vec,
	tol_dot: i32,
) -> (cert: Holo_Factor_Cert, matches: u32, exact_matches: u32) {
	for a in 0 ..< len(cba) {
		ra := holo_rot_left_16(cba[a], 2)
		for b in 0 ..< len(cbb) {
			rab := holo_vec_xor(ra, holo_rot_left_16(cbb[b], 1))
			for c in 0 ..< len(cbc) {
				d := holo_xnor_dot_16(holo_vec_xor(rab, cbc[c]), comp)
				if d >= tol_dot {
					matches += 1
					if d == HOLO_DIM { exact_matches += 1 }
				}
			}
		}
	}
	if matches == 0 { return .REJECTED, 0, 0 }
	if matches > 1  { return .AMBIGUOUS, matches, exact_matches }
	return .UNIQUE, 1, exact_matches
}

// Meet-in-the-middle O(V^2) exact clean-triple finder (hash lookup on comp ^ rot2(a) ^ rot1(b) == c!)
holo_mitm_exact_3 :: proc(comp: Holo_Vec, cba, cbb, cbc: []Holo_Vec) -> (found: bool, ia, ib, ic: int, ops: u64) {
	// Direct exact map of cbc[c][0] (64-bit fingerprint, verified full 1024-bit on hit!)
	tbl: map[u64]int
	defer delete(tbl)
	for c in 0 ..< len(cbc) { tbl[cbc[c][0]] = c }
	for a in 0 ..< len(cba) {
		ra := holo_rot_left_16(cba[a], 2)
		for b in 0 ..< len(cbb) {
			target := holo_vec_xor(holo_vec_xor(comp, ra), holo_rot_left_16(cbb[b], 1))
			ops += 1
			if ci, ok := tbl[target[0]]; ok {
				if holo_vec_eq(target, cbc[ci]) {
					return true, a, b, ci, ops
				}
			}
		}
	}
	return false, 0, 0, 0, ops
}
