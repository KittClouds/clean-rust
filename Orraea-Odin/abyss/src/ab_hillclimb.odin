package abyss

// ── AB1-G6 · Four Open Sink-or-Swim Hillclimbing Arenas ──
// Zero floats. Evaluated strictly on AB1-HOLDOUT-LOCK.json seeds/configurations.
// Every SWAM / MIXED / SANK outcome logged verbatim.

AB_Verdict :: enum u8 { SWAM = 0, MIXED = 1, SANK = 2 }
AB_VERDICT_NAMES := [3]string{"SWAM", "MIXED", "SANK"}

AB_HC_Entry :: struct {
	arena:   string,
	name:    string,
	verdict: AB_Verdict,
	metric:  i64,
	rival:   i64,
	note:    string,
}

AB_HC_Report :: struct {
	entries: [8]AB_HC_Entry,
	cnt:     int,
	// Arena A: 0%, 10%, 25% zero-bit dead weights + 1-probe collision
	a_strict_ok:     [3]bool,
	a_ztol_ok:       [3]bool,
	a_ztol_pair:     [3]int,
	a_1probe_w1:     int,
	a_1probe_w2:     int,
	a_1probe_paired: int,
	// Arena B: Non-dyadic Shear & Hadamard H=[[1,1],[1,-1]] ULP sweep tau in {0,1,2,4}
	b_tau_gl_shear_pass: [4]bool,
	b_tau_gl_hadam_pass: [4]bool,
	b_tau_relu_rejected: [4]bool,
	b_tau_tanh_rejected: [4]bool,
	b_tau_silu_rejected: [4]bool,
	b_gl_shear_rel_pm:   u64,
	b_gl_hadam_rel_pm:   u64,
	b_relu_shear_rel_pm: u64,
	// Arena C: 5-step convergent optimization (W0->W4_1->W4_2->W4_3->W1) vs Brownian walk
	c_opt_monotone_wins:  int, // out of 4 seeds
	c_walk_monotone_wins: int, // out of 4 seeds
	c_opt_d0:             i128,
	c_opt_d4:             i128,
	c_walk_d0:            i128,
	c_walk_d4:            i128,
	// Arena D: Neuron splitting & dead negative-bias ReLU neuron + I5_ActiveRay
	d_split_w6_err:       u64,
	d_split_i4_err:       i128,
	d_split_raw_i5_err:   u64,
	d_split_active_i5:    u64,
	d_dead_w6_err:        u64,
	d_dead_i4_err:        i128,
	d_dead_raw_i5_err:    u64,
	d_dead_active_i5:     u64,
	d_true_sdp_active_i5: u64,
}

@(private)
make_nondyadic_net :: proc "contextless" (seed: u64, with_bias: bool) -> (n: AB2_Net) {
	rng := ab_rng_init(seed)
	for h in 0..<AB2_HID {
		for i in 0..<AB2_IN {
			// Full arbitrary non-dyadic BF16 significands (guarantees rounding jitter under Shear & Hadamard!)
			n.w1[h][i] = bf16_encode(u8(ab_rng_range(&rng, 2)), 124 + ab_rng_range(&rng, 4), 128 + ab_rng_range(&rng, 128))
		}
		n.b1[h] = bf16_encode(u8(ab_rng_range(&rng, 2)), 124 + ab_rng_range(&rng, 4), 128 + ab_rng_range(&rng, 128)) if with_bias else 0
		for o in 0..<AB2_OUT {
			n.w2[o][h] = bf16_encode(u8(ab_rng_range(&rng, 2)), 124 + ab_rng_range(&rng, 4), 128 + ab_rng_range(&rng, 128))
		}
	}
	return n
}

@(private)
apply_hadamard_01 :: proc "contextless" (src: ^AB2_Net) -> (dst: AB2_Net) {
	// H = [[1, 1], [1, -1]], H^-1 = 0.5 * [[1, 1], [1, -1]] on hidden pair (0, 1)
	dst = src^
	for i in 0..<AB2_IN {
		dst.w1[0][i] = bf16_add(src.w1[0][i], src.w1[1][i])
		dst.w1[1][i] = bf16_add(src.w1[0][i], bf16_neg(src.w1[1][i]))
	}
	dst.b1[0] = bf16_add(src.b1[0], src.b1[1])
	dst.b1[1] = bf16_add(src.b1[0], bf16_neg(src.b1[1]))
	for o in 0..<AB2_OUT {
		dst.w2[o][0] = bf16_scale_pow2(bf16_add(src.w2[o][0], src.w2[o][1]), -1)
		dst.w2[o][1] = bf16_scale_pow2(bf16_add(src.w2[o][0], bf16_neg(src.w2[o][1])), -1)
	}
	return dst
}

@(private)
w6_rel_permille :: proc "contextless" (a, b: ^AB2_Net, kind: Act_Kind, use_bias: bool) -> u64 {
	probes := [8][AB2_IN]i64{
		{ 65536,  32768, -65536,  16384}, {-65536,  65536,  32768, -32768},
		{131072, -65536,  65536,  65536}, {-32768, -98304, -32768,  98304},
		{ 98304,  98304, -98304, -65536}, {     0, 131072, -65536, -32768},
		{-131072,     0,  98304,  65536}, { 65536, -65536,  65536, -65536},
	}
	num: u64 = 0; den: u64 = 0
	for pi in 0..<8 {
		ha, hb: [AB2_HID]i64
		for h in 0..<AB2_HID {
			sa: i64 = bf16_to_q16(a.b1[h]) if use_bias else 0
			sb: i64 = bf16_to_q16(b.b1[h]) if use_bias else 0
			for i in 0..<AB2_IN {
				sa += (bf16_to_q16(a.w1[h][i]) * probes[pi][i]) >> 16
				sb += (bf16_to_q16(b.w1[h][i]) * probes[pi][i]) >> 16
			}
			ha[h] = ab_act_q16(kind, sa); hb[h] = ab_act_q16(kind, sb)
		}
		for o in 0..<AB2_OUT {
			ya: i64 = 0; yb: i64 = 0
			for h in 0..<AB2_HID {
				ya += (bf16_to_q16(a.w2[o][h]) * ha[h]) >> 16
				yb += (bf16_to_q16(b.w2[o][h]) * hb[h]) >> 16
			}
			num += u64(ab_iabs64(ya - yb))
			den += u64(ab_iabs64(ya))
		}
	}
	if den == 0 do return 0
	return (num * 1000) / den
}

// Arena D: I5_ActiveRay — filters dead neurons (never > 0 on probe set) & merges parallel identical rays!
ab_i5_active_ray_dist :: proc "contextless" (a, b: ^AB2_Net, use_bias: bool) -> u64 {
	probes := [8][AB2_IN]i64{
		{ 65536,  32768, -65536,  16384}, {-65536,  65536,  32768, -32768},
		{131072, -65536,  65536,  65536}, {-32768, -98304, -32768,  98304},
		{ 98304,  98304, -98304, -65536}, {     0, 131072, -65536, -32768},
		{-131072,     0,  98304,  65536}, { 65536, -65536,  65536, -65536},
	}
	extract :: proc "contextless" (n: ^AB2_Net, ub: bool, pr: ^[8][AB2_IN]i64, rays: ^[AB2_HID][AB2_IN+1+AB2_OUT]i64, wts: ^[AB2_HID]i64) -> int {
		cnt := 0
		for h in 0..<AB2_HID {
			// Skip dead ReLU neurons (pre-activation <= 0 on ALL 8 probe vectors!)
			alive := false
			for pi in 0..<8 {
				s: i64 = bf16_to_q16(n.b1[h]) if ub else 0
				for i in 0..<AB2_IN { s += (bf16_to_q16(n.w1[h][i]) * pr[pi][i]) >> 16 }
				if s > 0 { alive = true; break }
			}
			if !alive do continue
			// Compute normalized ray of [W1_h | b1_h] and col_h(W2)
			r: [AB2_IN + 1 + AB2_OUT]i64
			ab_sign_ray_vec(n, h, &r)
			// Weight = ||[W1_h | b1_h]||_1 * ||col_h(W2)||_1 (scaled in Q8 so parallel split clones sum back to 100%!)
			l1: i64 = ab_iabs64(bf16_to_q16(n.b1[h])) if ub else 0
			for i in 0..<AB2_IN { l1 += ab_iabs64(bf16_to_q16(n.w1[h][i])) }
			l2: i64 = 0
			for o in 0..<AB2_OUT { l2 += ab_iabs64(bf16_to_q16(n.w2[o][h])) }
			if l2 == 0 do continue // zero-output-weight neuron is functionally dead!
			wt := (l1 >> 8) * (l2 >> 8)
			// Merge identical normalized rays!
			merged := false
			for ci in 0..<cnt {
				same := true
				for k in 0..<(AB2_IN + 1 + AB2_OUT) { if rays[ci][k] != r[k] { same = false; break } }
				if same { wts[ci] += wt; merged = true; break }
			}
			if !merged { rays[cnt] = r; wts[cnt] = wt; cnt += 1 }
		}
		// Sort merged rays lex!
		for i in 0..<cnt {
			for j := i + 1; j < cnt; j += 1 {
				less := false
				for k in 0..<(AB2_IN + 1 + AB2_OUT) {
					if rays[j][k] != rays[i][k] { less = (rays[j][k] < rays[i][k]); break }
				}
				if less { rays[i], rays[j] = rays[j], rays[i]; wts[i], wts[j] = wts[j], wts[i] }
			}
		}
		return cnt
	}
	ra, rb: [AB2_HID][AB2_IN + 1 + AB2_OUT]i64
	wa, wb: [AB2_HID]i64
	ca := extract(a, use_bias, &probes, &ra, &wa)
	cb := extract(b, use_bias, &probes, &rb, &wb)
	if ca != cb do return 100000 + u64(ca > cb ? (ca - cb) : (cb - ca)) * 1000
	tot: u64 = 0
	for i in 0..<ca {
		for k in 0..<(AB2_IN + 1 + AB2_OUT) { tot += u64(ab_iabs64(ra[i][k] - rb[i][k])) }
		tot += u64(ab_iabs64(wa[i] - wb[i]))
	}
	return tot
}

ab_run_hillclimbs :: proc "contextless" () -> (rep: AB_HC_Report) {
	push :: proc "contextless" (r: ^AB_HC_Report, e: AB_HC_Entry) {
		if r.cnt < 8 { r.entries[r.cnt] = e; r.cnt += 1 }
	}

	// ═══ ARENA A · HC-ZeroBit-ShapeBlind (0%, 10%, 25% dead weights + 1-probe collision!) ═══
	sp_pcts := [3]int{0, 10, 25}
	for si in 0..<3 {
		b1_0, b1_a, b1_b: [128]u16
		b2_0, b2_a, b2_b: [64]u16
		ab4_gen_raw_1d(890101 + u64(si), 16, 8, 4, sp_pcts[si], false, b1_0[:], b1_a[:], b1_b[:], b2_0[:], b2_a[:], b2_b[:])
		sw1, sh1, sw2, sh2, sp := ab4_recover_strict(b1_0[:], b1_a[:], b1_b[:], b2_0[:], b2_a[:], b2_b[:])
		zw1, zh1, zw2, zh2, zp := ab4_recover_zero_tolerant(b1_0[:], b1_a[:], b1_b[:], b2_0[:], b2_a[:], b2_b[:], true)
		rep.a_strict_ok[si] = (sw1 == 8 && sh1 == 16 && sw2 == 16 && sh2 == 4 && sp == 16)
		rep.a_ztol_ok[si]   = (zw1 == 8 && zh1 == 16 && zw2 == 16 && zh2 == 4 && zp == 16)
		rep.a_ztol_pair[si] = zp
	}
	// 1-probe collision check (alpha[1] == alpha[0], probe b disabled!)
	{
		b1_0, b1_a, b1_b: [128]u16; b2_0, b2_a, b2_b: [64]u16
		ab4_gen_raw_1d(890109, 16, 8, 4, 0, true, b1_0[:], b1_a[:], b1_b[:], b2_0[:], b2_a[:], b2_b[:])
		rep.a_1probe_w1, _, rep.a_1probe_w2, _, rep.a_1probe_paired =
			ab4_recover_zero_tolerant(b1_0[:], b1_a[:], b1_b[:], b2_0[:], b2_a[:], b2_b[:], false)
	}
	a_all := rep.a_ztol_ok[0] && rep.a_ztol_ok[1] && rep.a_ztol_ok[2]
	push(&rep, AB_HC_Entry{"A_HC-ZeroBit-ShapeBlind", "a1_zero_tolerant_gcd", .SWAM if a_all else .MIXED, i64(rep.a_ztol_pair[2]), 16, "0/10/25% zero-pruned BF16 checkpoints vs strict GCD"})

	// ═══ ARENA B · HC-General-Shear-ULP (Non-Dyadic BF16 Shear & Hadamard!) ═══
	taus := [4]u64{0, 1, 2, 4}
	nd_lin  := make_nondyadic_net(890201, true)
	nd_tanh := make_nondyadic_net(890202, false)
	nd_relu := make_nondyadic_net(890203, true)
	nd_silu := make_nondyadic_net(890204, true)
	sh_lin := ab_apply_shear(&nd_lin);   ha_lin := apply_hadamard_01(&nd_lin)
	sh_tan := ab_apply_shear(&nd_tanh);  sh_rel := ab_apply_shear(&nd_relu); sh_sil := ab_apply_shear(&nd_silu)
	rep.b_gl_shear_rel_pm   = w6_rel_permille(&nd_lin,  &sh_lin, .Linear, true)
	rep.b_gl_hadam_rel_pm   = w6_rel_permille(&nd_lin,  &ha_lin, .Linear, true)
	rep.b_relu_shear_rel_pm = w6_rel_permille(&nd_relu, &sh_rel, .Relu,   true)
	tan_pm := w6_rel_permille(&nd_tanh, &sh_tan, .Tanh, false)
	sil_pm := w6_rel_permille(&nd_silu, &sh_sil, .Silu, true)
	for ti in 0..<4 {
		band := (taus[ti] * 1000) / 64 // tau_ulp in 1/64 converted to permille!
		rep.b_tau_gl_shear_pass[ti] = (rep.b_gl_shear_rel_pm <= band)
		rep.b_tau_gl_hadam_pass[ti] = (rep.b_gl_hadam_rel_pm <= band)
		rep.b_tau_relu_rejected[ti] = (rep.b_relu_shear_rel_pm > band)
		rep.b_tau_tanh_rejected[ti] = (tan_pm > band)
		rep.b_tau_silu_rejected[ti] = (sil_pm > band)
	}
	b_ok := rep.b_tau_gl_shear_pass[2] && rep.b_tau_gl_hadam_pass[2] && rep.b_tau_relu_rejected[2] && rep.b_tau_tanh_rejected[2] && rep.b_tau_silu_rejected[2]
	push(&rep, AB_HC_Entry{"B_HC-General-Shear-ULP", "b1_nondyadic_shear_hadamard", .SWAM if b_ok else .MIXED, i64(rep.b_gl_shear_rel_pm), i64(rep.b_relu_shear_rel_pm), "non-dyadic Shear & Hadamard under tau_ulp=2/64"})

	// ═══ ARENA C · HC-W4-Trajectory-Anatomy (Convergent W0->W1 vs Brownian Random Walk!) ═══
	cseeds := [4]u64{890301, 890302, 890303, 890304}
	for si in 0..<4 {
		w0 := ab_make_dyadic_net(cseeds[si], true)
		wt := ab_make_dyadic_net(cseeds[si] + 100, true)
		// 5-step convergent interpolation W0 -> W4_1 -> W4_2 -> W4_3 -> W1
		w4_1, w4_2, w4_3: AB2_Net
		for h in 0..<AB2_HID {
			for i in 0..<AB2_IN {
				w4_2.w1[h][i] = bf16_scale_pow2(bf16_add(w0.w1[h][i], wt.w1[h][i]), -1)
				w4_1.w1[h][i] = bf16_scale_pow2(bf16_add(w0.w1[h][i], w4_2.w1[h][i]), -1)
				w4_3.w1[h][i] = bf16_scale_pow2(bf16_add(w4_2.w1[h][i], wt.w1[h][i]), -1)
			}
			w4_2.b1[h] = bf16_scale_pow2(bf16_add(w0.b1[h], wt.b1[h]), -1)
			w4_1.b1[h] = bf16_scale_pow2(bf16_add(w0.b1[h], w4_2.b1[h]), -1)
			w4_3.b1[h] = bf16_scale_pow2(bf16_add(w4_2.b1[h], wt.b1[h]), -1)
			for o in 0..<AB2_OUT {
				w4_2.w2[o][h] = bf16_scale_pow2(bf16_add(w0.w2[o][h], wt.w2[o][h]), -1)
				w4_1.w2[o][h] = bf16_scale_pow2(bf16_add(w0.w2[o][h], w4_2.w2[o][h]), -1)
				w4_3.w2[o][h] = bf16_scale_pow2(bf16_add(w4_2.w2[o][h], wt.w2[o][h]), -1)
			}
		}
		d0, _ := ab_homog_dist(&w0, &wt);   d1, _ := ab_homog_dist(&w4_1, &wt)
		d2, _ := ab_homog_dist(&w4_2, &wt); d3, _ := ab_homog_dist(&w4_3, &wt)
		if d0 > d1 && d1 > d2 && d2 > d3 && d3 > 0 { rep.c_opt_monotone_wins += 1 }
		// Brownian random walk of same step count from W0 (blind to wt!)
		rr := ab_rng_init(cseeds[si] + 500)
		rw := w0
		rw_d := [4]i128{}
		rw_d[0] = d0
		for st in 1..<4 {
			for h in 0..<AB2_HID {
				for i in 0..<AB2_IN {
					jit := bf16_from_int_pow2(1 if ab_rng_range(&rr, 2) == 0 else -1, -2)
					rw.w1[h][i] = bf16_add(rw.w1[h][i], jit)
				}
			}
			rw_d[st], _ = ab_homog_dist(&rw, &wt)
		}
		if rw_d[0] > rw_d[1] && rw_d[1] > rw_d[2] && rw_d[2] > rw_d[3] { rep.c_walk_monotone_wins += 1 }
		if si == 0 { rep.c_opt_d0 = d0; rep.c_opt_d4 = d3; rep.c_walk_d0 = rw_d[0]; rep.c_walk_d4 = rw_d[3] }
	}
	c_ok := (rep.c_opt_monotone_wins == 4 && rep.c_walk_monotone_wins == 0)
	push(&rep, AB_HC_Entry{"C_HC-W4-Trajectory-Anatomy", "c1_opt_vs_brownian", .SWAM if c_ok else .MIXED, i64(rep.c_opt_monotone_wins), i64(rep.c_walk_monotone_wins), "4/4 monotone convergent W4 vs 0/4 Brownian walk"})

	// ═══ ARENA D · HC-DeadNeuron-Split (Neuron Splitting + Dead Negative-Bias ReLU + I5_ActiveRay!) ═══
	// Base ReLU net where neuron 7 is DEAD (b1[7] = -16.0, tiny weights -> strictly < 0 on all 8 probes!)
	base_d := ab_make_dyadic_net(890401, true)
	base_d.b1[7] = bf16_from_int_pow2(-16, 0)
	for i in 0..<AB2_IN { base_d.w1[7][i] = bf16_from_int_pow2(1, -3) }
	// 1) Parallel Neuron Split: replace neuron 0 & 1 with half-W2 identical copies of neuron 0!
	pre_split := base_d
	pre_split.w1[1] = pre_split.w1[0]; pre_split.b1[1] = pre_split.b1[0]
	for o in 0..<AB2_OUT { pre_split.w2[o][1] = 0 } // neuron 1 contributes 0 (inactive clone!)
	split_net := pre_split
	for o in 0..<AB2_OUT {
		half := bf16_scale_pow2(pre_split.w2[o][0], -1)
		split_net.w2[o][0] = half; split_net.w2[o][1] = half
	}
	rep.d_split_w6_err = ab_w6_dist(&pre_split, &split_net, .Relu, true)
	rep.d_split_i4_err, _ = ab_homog_dist(&pre_split, &split_net)
	rep.d_split_raw_i5_err = ab_i5_signray_dist(&pre_split, &split_net)
	rep.d_split_active_i5  = ab_i5_active_ray_dist(&pre_split, &split_net, true)

	// 2) Dead negative-bias ReLU neuron mutated arbitrarily (stays < 0 on all 8 probes!)
	dead_mut := base_d
	for i in 0..<AB2_IN { dead_mut.w1[7][i] = bf16_from_int_pow2(-1, -2) }
	for o in 0..<AB2_OUT { dead_mut.w2[o][7] = bf16_from_int_pow2(4, 0) }
	rep.d_dead_w6_err = ab_w6_dist(&base_d, &dead_mut, .Relu, true)
	rep.d_dead_i4_err, _ = ab_homog_dist(&base_d, &dead_mut)
	rep.d_dead_raw_i5_err = ab_i5_signray_dist(&base_d, &dead_mut)
	rep.d_dead_active_i5  = ab_i5_active_ray_dist(&base_d, &dead_mut, true)

	// 3) True W2_S*D*P mutation MUST still trigger I5_ActiveRay > 0!
	sdp_net := ab_apply_sign(&base_d)
	rep.d_true_sdp_active_i5 = ab_i5_active_ray_dist(&base_d, &sdp_net, true)

	d_ok := (rep.d_split_w6_err == 0 && rep.d_dead_w6_err == 0 &&
		rep.d_split_active_i5 == 0 && rep.d_dead_active_i5 == 0 &&
		rep.d_dead_raw_i5_err > 0 && rep.d_true_sdp_active_i5 > 0)
	push(&rep, AB_HC_Entry{"D_HC-DeadNeuron-Split", "d1_i5_active_ray_dedup", .SWAM if d_ok else .MIXED, i64(rep.d_split_active_i5 + rep.d_dead_active_i5), i64(rep.d_true_sdp_active_i5), "merges parallel clones & ignores dead neurons; still catches S*D*P"})
	return rep
}
