package abyss

// ── AB-02 · The Natural Philosopher (`W0`–`W6`, 4-Tier Symmetry & Dynamic i128 Engine) ──
// Zero floats. Exact fixed-point Q16 W6 forward passes for linear, tanh, ReLU, SiLU.
// Dynamic ref_shift = max(e1+e2) - 40 eliminates silent underflow at e1 = e2 = 115!
// Homogeneous [W1 | b1] catches bias-only scrambling missed by old W2 @ W1!

AB2_IN  :: 4
AB2_HID :: 8
AB2_OUT :: 4

AB2_Net :: struct {
	w1: [AB2_HID][AB2_IN]u16,
	b1: [AB2_HID]u16,
	w2: [AB2_OUT][AB2_HID]u16,
}

Act_Kind :: enum u8 {
	Linear = 0, // Attention / LoRA -> GL
	Tanh   = 1, // tanh_nobias      -> PS
	Relu   = 2, // relu + bias      -> PD+
	Silu   = 3, // silu + bias      -> P-Only
}

ACT_NAMES  := [4]string{"linear", "tanh_nobias", "relu+bias", "silu+bias"}
TIER_NAMES := [4]string{"GL", "PS", "PD+", "P-Only"}

AB2_Physics_Row :: struct {
	act_name:       string,
	expected_tier:  string,
	detected_tier:  string,
	w6_err_p:       u64,
	w6_err_dp:      u64,
	w6_err_s:       u64,
	w6_err_shear:   u64,
	i4_err_shear:   u64,
	i3_err_shear:   u64,
	i4_err_s:       u64,
	i5_err_s:       u64,
	over_inv_caught: bool, // true on ReLU where I4(S)==0 yet I5(S)>0 & W6(S)>0!
	exact_match:    bool,
}

AB2_Report :: struct {
	m_tiny_e115:         i128, // > 0 (zero silent underflow!)
	b1_old_w2w1_dist:    i128, // 0 (BLIND!)
	b1_homog_i4_dist:    i128, // > 0 (CAUGHT!)
	physics:             [4]AB2_Physics_Row,
	all_4_tiers_exact:   bool,
	// 7-Abyss ladder distances (relative to W1)
	i1_marg_w3:          u64, // 0 (blind to scrambling!)
	i1_marg_w2:          u64, // > 0 (broken by D+)
	i2_rowl1_w2:         u64, // > 0 (broken by D+)
	i4_dist_w0_w1:       i128,
	i4_dist_w4_w1:       i128, // strictly between 0 and d(W0, W1)!
	i4_dist_w3_w1:       i128,
	w4_monotone_ok:      bool,
	q_ledger:            [16]Conjecture_Q_32,
	q_cnt:               int,
}

// ── Dynamic i128 Homogeneous M = W2 @ [W1 | b1] ──
ab_homog_ref_shift :: proc "contextless" (a, b: ^AB2_Net) -> int {
	emax := 0
	scan :: proc "contextless" (n: ^AB2_Net, em: ^int) {
		for o in 0..<AB2_OUT {
			for h in 0..<AB2_HID {
				d2 := bf16_decode(n.w2[o][h])
				if d2.exp == 0 do continue
				for i in 0..<AB2_IN {
					d1 := bf16_decode(n.w1[h][i])
					if d1.exp != 0 && int(d2.exp) + int(d1.exp) > em^ do em^ = int(d2.exp) + int(d1.exp)
				}
				db := bf16_decode(n.b1[h])
				if db.exp != 0 && int(d2.exp) + int(db.exp) > em^ do em^ = int(d2.exp) + int(db.exp)
			}
		}
	}
	scan(a, &emax); scan(b, &emax)
	return (emax - 40) if emax > 40 else 0
}

ab_compute_homog_m :: proc "contextless" (n: ^AB2_Net, ref_shift: int, out: ^[AB2_OUT][AB2_IN + 1]i128) {
	for o in 0..<AB2_OUT {
		for c in 0..<(AB2_IN + 1) {
			acc: i128 = 0
			for h in 0..<AB2_HID {
				w1v := n.w1[h][c] if c < AB2_IN else n.b1[h]
				acc += bf16_prod_i128(n.w2[o][h], w1v, ref_shift)
			}
			out[o][c] = acc
		}
	}
}

ab_homog_dist :: proc "contextless" (a, b: ^AB2_Net) -> (full_dist: i128, w2w1_only_dist: i128) {
	rs := ab_homog_ref_shift(a, b)
	ma, mb: [AB2_OUT][AB2_IN + 1]i128
	ab_compute_homog_m(a, rs, &ma)
	ab_compute_homog_m(b, rs, &mb)
	for o in 0..<AB2_OUT {
		for c in 0..<(AB2_IN + 1) {
			d := ab_iabs128(ma[o][c] - mb[o][c])
			full_dist += d
			if c < AB2_IN do w2w1_only_dist += d
		}
	}
	return full_dist, w2w1_only_dist
}

// Per-neuron path energy E_k = ||col_k(W2)||_1 * ||row_k([W1|b1])||_1 (sorted descending for P invariance!)
ab_path_energies :: proc "contextless" (n: ^AB2_Net, ref_shift: int, out: ^[AB2_HID]i128) {
	// ref_shift = emax - 40 => emax/2 ~ (ref_shift + 40)/2; multiply by 1.0 (e=127) leaving ~20 bits per factor (product ~2^70 << 2^126)
	rs1 := (ref_shift + 40) / 2 + 127 - 20
	one_bf := bf16_from_int_pow2(1, 0)
	for h in 0..<AB2_HID {
		s2: i128 = 0
		for o in 0..<AB2_OUT { s2 += ab_iabs128(bf16_prod_i128(n.w2[o][h], one_bf, rs1)) }
		s1: i128 = 0
		for i in 0..<AB2_IN { s1 += ab_iabs128(bf16_prod_i128(n.w1[h][i], one_bf, rs1)) }
		s1 += ab_iabs128(bf16_prod_i128(n.b1[h], one_bf, rs1))
		out[h] = s1 * s2
	}
}

ab_i3_dist_sorted :: proc "contextless" (a, b: ^AB2_Net) -> u64 {
	rs := ab_homog_ref_shift(a, b)
	ea, eb: [AB2_HID]i128
	ab_path_energies(a, rs, &ea)
	ab_path_energies(b, rs, &eb)
	for i in 0..<AB2_HID {
		for j := i + 1; j < AB2_HID; j += 1 {
			if ea[j] > ea[i] do ea[i], ea[j] = ea[j], ea[i]
			if eb[j] > eb[i] do eb[i], eb[j] = eb[j], eb[i]
		}
	}
	tot: i128 = 0
	for h in 0..<AB2_HID { tot += ab_iabs128(ea[h] - eb[h]) }
	// Shift down to fit cleanly in u64 without losing nonzero signal!
	for tot > i128(max(u64)) { tot >>= 4 }
	return u64(tot)
}

// I5_ReLU_SignRay: permutation- and positive-scale-invariant, catches sign flip S & Shear!
// Encodes each neuron's unit sign-ray signature (normalized in Q16) + sorts lex!
ab_sign_ray_vec :: proc "contextless" (n: ^AB2_Net, h: int, ray: ^[AB2_IN + 1 + AB2_OUT]i64) {
	// L1 norm of [W1_h | b1_h] in Q16 (scale-invariant ray!)
	l1_1: i64 = 0
	v1: [AB2_IN + 1]i64
	for i in 0..<AB2_IN { v1[i] = bf16_to_q16(n.w1[h][i]); l1_1 += ab_iabs64(v1[i]) }
	v1[AB2_IN] = bf16_to_q16(n.b1[h]); l1_1 += ab_iabs64(v1[AB2_IN])
	if l1_1 == 0 { for c in 0..<(AB2_IN + 1) do ray[c] = 0 }
	else         { for c in 0..<(AB2_IN + 1) do ray[c] = (v1[c] * 1024) / l1_1 }

	l1_2: i64 = 0
	v2: [AB2_OUT]i64
	for o in 0..<AB2_OUT { v2[o] = bf16_to_q16(n.w2[o][h]); l1_2 += ab_iabs64(v2[o]) }
	if l1_2 == 0 { for o in 0..<AB2_OUT do ray[AB2_IN + 1 + o] = 0 }
	else         { for o in 0..<AB2_OUT do ray[AB2_IN + 1 + o] = (v2[o] * 1024) / l1_2 }
}

ab_i5_signray_dist :: proc "contextless" (a, b: ^AB2_Net) -> u64 {
	ra, rb: [AB2_HID][AB2_IN + 1 + AB2_OUT]i64
	for h in 0..<AB2_HID {
		ab_sign_ray_vec(a, h, &ra[h])
		ab_sign_ray_vec(b, h, &rb[h])
	}
	ray_less :: proc "contextless" (x, y: ^[AB2_IN + 1 + AB2_OUT]i64) -> bool {
		for k in 0..<(AB2_IN + 1 + AB2_OUT) {
			if x[k] != y[k] do return x[k] < y[k]
		}
		return false
	}
	for i in 0..<AB2_HID {
		for j := i + 1; j < AB2_HID; j += 1 {
			if ray_less(&ra[j], &ra[i]) do ra[i], ra[j] = ra[j], ra[i]
			if ray_less(&rb[j], &rb[i]) do rb[i], rb[j] = rb[j], rb[i]
		}
	}
	tot: u64 = 0
	for h in 0..<AB2_HID {
		for k in 0..<(AB2_IN + 1 + AB2_OUT) {
			tot += u64(ab_iabs64(ra[h][k] - rb[h][k]))
		}
	}
	return tot
}

// Marginal exponent histogram L1 (I1_MargExp) — blind to W3 scrambling!
ab_i1_marg_exp_dist :: proc "contextless" (a, b: ^AB2_Net) -> u64 {
	ha, hb: [256]i32
	fill :: proc "contextless" (n: ^AB2_Net, h: ^[256]i32) {
		for r in 0..<AB2_HID {
			for c in 0..<AB2_IN { h[bf16_decode(n.w1[r][c]).exp] += 1 }
			h[bf16_decode(n.b1[r]).exp] += 1
		}
		for o in 0..<AB2_OUT { for r in 0..<AB2_HID { h[bf16_decode(n.w2[o][r]).exp] += 1 } }
	}
	fill(a, &ha); fill(b, &hb)
	d: u64 = 0
	for i in 0..<256 { x := ha[i] - hb[i]; if x < 0 do x = -x; d += u64(x) }
	return d
}

// Row-L1 histogram dist (I2_RowL1) — broken by D+ scaling!
ab_i2_rowl1_dist :: proc "contextless" (a, b: ^AB2_Net) -> u64 {
	tot: u64 = 0
	for h in 0..<AB2_HID {
		sa: i64 = 0; sb: i64 = 0
		for i in 0..<AB2_IN { sa += ab_iabs64(bf16_to_q16(a.w1[h][i])); sb += ab_iabs64(bf16_to_q16(b.w1[h][i])) }
		tot += u64(ab_iabs64(sa - sb))
	}
	return tot
}

// Exact zero-float Q16 W6 forward-pass activations!
ab_act_q16 :: #force_inline proc "contextless" (kind: Act_Kind, x: i64) -> i64 {
	switch kind {
	case .Linear: return x
	case .Tanh:
		// Strictly odd, strictly monotone, non-linear: x / (1 + |x|) in Q16!
		ax := ab_iabs64(x)
		return (x * 65536) / (65536 + ax)
	case .Relu:
		return x if x > 0 else 0
	case .Silu:
		// x * sigmoid(x), sigmoid(x) = 0.5 + 0.5 * x/(1+|x|) — breaks D+, S, AND Shear!
		ax := ab_iabs64(x)
		sig := 32768 + (x * 32768) / (65536 + ax)
		if sig < 0 do sig = 0
		if sig > 65536 do sig = 65536
		return (x * sig) >> 16
	}
	return x
}

// W6 functional equivalence across 8 deterministic Q16 probe vectors!
ab_w6_dist :: proc "contextless" (a, b: ^AB2_Net, kind: Act_Kind, use_bias: bool) -> u64 {
	probes := [8][AB2_IN]i64{
		{ 65536,  32768, -65536,  16384},
		{-65536,  65536,  32768, -32768},
		{131072, -65536,  65536,  65536},
		{-32768, -98304, -32768,  98304},
		{ 98304,  98304, -98304, -65536},
		{     0, 131072, -65536, -32768},
		{-131072,     0,  98304,  65536},
		{ 65536, -65536,  65536, -65536},
	}
	tot: u64 = 0
	for pi in 0..<8 {
		ha, hb: [AB2_HID]i64
		for h in 0..<AB2_HID {
			sa: i64 = bf16_to_q16(a.b1[h]) if use_bias else 0
			sb: i64 = bf16_to_q16(b.b1[h]) if use_bias else 0
			for i in 0..<AB2_IN {
				sa += (bf16_to_q16(a.w1[h][i]) * probes[pi][i]) >> 16
				sb += (bf16_to_q16(b.w1[h][i]) * probes[pi][i]) >> 16
			}
			ha[h] = ab_act_q16(kind, sa)
			hb[h] = ab_act_q16(kind, sb)
		}
		for o in 0..<AB2_OUT {
			ya: i64 = 0; yb: i64 = 0
			for h in 0..<AB2_HID {
				ya += (bf16_to_q16(a.w2[o][h]) * ha[h]) >> 16
				yb += (bf16_to_q16(b.w2[o][h]) * hb[h]) >> 16
			}
			tot += u64(ab_iabs64(ya - yb))
		}
	}
	return tot
}

// Construct exact dyadic BF16 net (so P, D+, S, Shear produce bit-exact 0 error on valid symmetries!)
ab_make_dyadic_net :: proc "contextless" (seed: u64, with_bias: bool) -> (n: AB2_Net) {
	rng := ab_rng_init(seed)
	vals := [6]i64{-4, -2, -1, 1, 2, 4} // exact powers of 2 -> lossless BF16 add/scale!
	for h in 0..<AB2_HID {
		for i in 0..<AB2_IN { n.w1[h][i] = bf16_from_int_pow2(vals[ab_rng_range(&rng, 6)], -2) }
		n.b1[h] = bf16_from_int_pow2(vals[ab_rng_range(&rng, 6)], -2) if with_bias else 0
		for o in 0..<AB2_OUT { n.w2[o][h] = bf16_from_int_pow2(vals[ab_rng_range(&rng, 6)], -2) }
	}
	return n
}

// Exact symmetry transforms: P, D+, S, Shear A=[[1,1],[0,1]]
ab_apply_perm :: proc "contextless" (src: ^AB2_Net) -> (dst: AB2_Net) {
	p := [AB2_HID]int{3, 7, 1, 5, 0, 4, 2, 6}
	for h in 0..<AB2_HID {
		src_h := p[h]
		dst.w1[h] = src.w1[src_h]
		dst.b1[h] = src.b1[src_h]
		for o in 0..<AB2_OUT { dst.w2[o][h] = src.w2[o][src_h] }
	}
	return dst
}
ab_apply_dp :: proc "contextless" (src: ^AB2_Net) -> (dst: AB2_Net) {
	dst = src^
	de := [AB2_HID]int{1, -1, 2, -1, 1, 0, -2, 1}
	for h in 0..<AB2_HID {
		for i in 0..<AB2_IN { dst.w1[h][i] = bf16_scale_pow2(dst.w1[h][i], de[h]) }
		dst.b1[h] = bf16_scale_pow2(dst.b1[h], de[h])
		for o in 0..<AB2_OUT { dst.w2[o][h] = bf16_scale_pow2(dst.w2[o][h], -de[h]) }
	}
	return dst
}
ab_apply_sign :: proc "contextless" (src: ^AB2_Net) -> (dst: AB2_Net) {
	dst = src^
	flips := [AB2_HID]bool{true, false, true, true, false, true, false, false}
	for h in 0..<AB2_HID {
		if !flips[h] do continue
		for i in 0..<AB2_IN { dst.w1[h][i] = bf16_neg(dst.w1[h][i]) }
		dst.b1[h] = bf16_neg(dst.b1[h])
		for o in 0..<AB2_OUT { dst.w2[o][h] = bf16_neg(dst.w2[o][h]) }
	}
	return dst
}
ab_apply_shear :: proc "contextless" (src: ^AB2_Net) -> (dst: AB2_Net) {
	// A = [[1, 1], [0, 1]] on hidden pair (0, 1); A^-1 = [[1, -1], [0, 1]]:
	//   W1'[0] = W1[0] + W1[1], b1'[0] = b1[0] + b1[1]
	//   W2'[:,1] = W2[:,1] - W2[:,0]
	dst = src^
	for i in 0..<AB2_IN { dst.w1[0][i] = bf16_add(src.w1[0][i], src.w1[1][i]) }
	dst.b1[0] = bf16_add(src.b1[0], src.b1[1])
	for o in 0..<AB2_OUT { dst.w2[o][1] = bf16_add(src.w2[o][1], bf16_neg(src.w2[o][0])) }
	return dst
}

ab2_run_all :: proc "contextless" () -> (rep: AB2_Report) {
	// 1. Dynamic i128 underflow check at e1 = e2 = 115 (~2^-12)!
	a_tiny := bf16_encode(0, 115, 160)
	b_tiny := bf16_encode(0, 115, 192)
	rep.m_tiny_e115 = bf16_prod_i128(a_tiny, b_tiny, 230 - 40)

	// 2. Homogeneous [W1 | b1] check: scrambling b1 alone MUST give 0 on W2@W1, >0 on I4_HomogM!
	w1 := ab_make_dyadic_net(40001, true)
	w1_bscr := w1
	for h in 0..<AB2_HID { w1_bscr.b1[h] = w1.b1[(h + 3) % AB2_HID] }
	rep.b1_homog_i4_dist, rep.b1_old_w2w1_dist = ab_homog_dist(&w1, &w1_bscr)

	// 3. 4-tier activation-symmetry classifier (P, D+, S, Shear) + W6 + I3/I4/I5!
	acts := [4]Act_Kind{.Linear, .Tanh, .Relu, .Silu}
	use_b := [4]bool{true, false, true, true}
	all_ok := true
	for ai in 0..<4 {
		ak := acts[ai]
		ub := use_b[ai]
		base := ab_make_dyadic_net(50000 + u64(ai), ub)
		np := ab_apply_perm(&base)
		nd := ab_apply_dp(&base)
		ns := ab_apply_sign(&base)
		nh := ab_apply_shear(&base)

		ep := ab_w6_dist(&base, &np, ak, ub)
		ed := ab_w6_dist(&base, &nd, ak, ub)
		es := ab_w6_dist(&base, &ns, ak, ub)
		eh := ab_w6_dist(&base, &nh, ak, ub)
		i4_h, _ := ab_homog_dist(&base, &nh)
		i3_h := ab_i3_dist_sorted(&base, &nh)
		i4_s, _ := ab_homog_dist(&base, &ns)
		i5_s := ab_i5_signray_dist(&base, &ns)

		// Commit falsifiable conjecture Q BEFORE verdict!
		det: string
		if ep == 0 && ed == 0 && es == 0 && eh == 0 && i4_h == 0 && i3_h > 0 {
			det = "GL"
		} else if ep == 0 && es == 0 && ed > 0 && eh > 0 {
			det = "PS"
		} else if ep == 0 && ed == 0 && es > 0 && eh > 0 {
			det = "PD+"
		} else if ep == 0 && ed > 0 && es > 0 && eh > 0 {
			det = "P-Only"
		} else {
			det = "UNKNOWN"
		}
		over_inv := (ak == .Relu && i4_s == 0 && i5_s > 0 && es > 0)
		ok := (det == TIER_NAMES[ai]) && (ak != .Relu || over_inv)
		if !ok do all_ok = false
		rep.physics[ai] = AB2_Physics_Row{
			act_name = ACT_NAMES[ai], expected_tier = TIER_NAMES[ai], detected_tier = det,
			w6_err_p = ep, w6_err_dp = ed, w6_err_s = es, w6_err_shear = eh,
			i4_err_shear = u64(i4_h if i4_h < i128(max(u64)) else i128(max(u64))),
			i3_err_shear = i3_h,
			i4_err_s = u64(i4_s if i4_s < i128(max(u64)) else i128(max(u64))),
			i5_err_s = i5_s,
			over_inv_caught = over_inv, exact_match = ok,
		}
		// Log falsifiable Q entry for Shear (GL) or Sign (ReLU/Tanh/SiLU)
		if rep.q_cnt < 16 {
			tr_id: u8 = 3 if ak == .Linear else 2
			obs_i: u8 = 1 if ((tr_id == 3 && eh == 0) || (tr_id == 2 && es == 0)) else 0
			verd: u8 = 3 if over_inv else (1 if ok else 2)
			rep.q_ledger[rep.q_cnt] = Conjecture_Q_32{
				instrument_id = 5 if over_inv else 4,
				transform_id = tr_id,
				predicted_inv = 1, observed_inv = obs_i,
				w6_survived = obs_i, verdict = verd,
				dist_i4 = rep.physics[ai].i4_err_s if tr_id == 2 else rep.physics[ai].i4_err_shear,
				dist_i3 = i3_h, dist_i5 = i5_s,
			}
			rep.q_cnt += 1
		}
	}
	rep.all_4_tiers_exact = all_ok

	// 4. Seven-Abyss Ladder: W0 -> W4_Mid -> W1, plus W2_D+P and W3_Scramb!
	w0 := ab_make_dyadic_net(60000, true)
	w_end := ab_make_dyadic_net(60001, true)
	// Interpolate W4_Mid halfway between W0 and W1 (exact integer BF16 midpoint via add + scale -1!)
	w4_mid: AB2_Net
	for h in 0..<AB2_HID {
		for i in 0..<AB2_IN { w4_mid.w1[h][i] = bf16_scale_pow2(bf16_add(w0.w1[h][i], w_end.w1[h][i]), -1) }
		w4_mid.b1[h] = bf16_scale_pow2(bf16_add(w0.b1[h], w_end.b1[h]), -1)
		for o in 0..<AB2_OUT { w4_mid.w2[o][h] = bf16_scale_pow2(bf16_add(w0.w2[o][h], w_end.w2[o][h]), -1) }
	}
	w2_dp := ab_apply_dp(&w_end)
	// W3: exact-marginal scramble of W1 entries (preserves histogram I1 == 0!)
	w3 := w_end
	rng := ab_rng_init(60003)
	for h in 0..<AB2_HID {
		for i in 0..<AB2_IN {
			jh := ab_rng_range(&rng, AB2_HID); ji := ab_rng_range(&rng, AB2_IN)
			w3.w1[h][i], w3.w1[jh][ji] = w3.w1[jh][ji], w3.w1[h][i]
		}
	}
	rep.i1_marg_w3 = ab_i1_marg_exp_dist(&w_end, &w3)
	rep.i1_marg_w2 = ab_i1_marg_exp_dist(&w_end, &w2_dp)
	rep.i2_rowl1_w2 = ab_i2_rowl1_dist(&w_end, &w2_dp)
	rep.i4_dist_w0_w1, _ = ab_homog_dist(&w0, &w_end)
	rep.i4_dist_w4_w1, _ = ab_homog_dist(&w4_mid, &w_end)
	rep.i4_dist_w3_w1, _ = ab_homog_dist(&w3, &w_end)
	rep.w4_monotone_ok = (rep.i4_dist_w4_w1 > 0 && rep.i4_dist_w4_w1 < rep.i4_dist_w0_w1 && rep.i1_marg_w3 == 0 && rep.i1_marg_w2 > 0 && rep.i2_rowl1_w2 > 0)
	return rep
}
