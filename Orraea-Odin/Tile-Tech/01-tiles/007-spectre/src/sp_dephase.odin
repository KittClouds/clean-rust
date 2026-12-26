package spectre

// ============================================================================
// Lock #3: Norm-Conserving Prime-Stride Reality Sigma Z-Dephasing (0 RNG!)
// + Explicit Banned Negative Controls (Naive Bit-Shift & Stochastic Rounding
//   & Power-of-2 Stride Aliasing).
// Zero floats, zero `do`, zero heap allocations.
// ============================================================================

SP_PRIME_STRIDES := [4]u8{37, 73, 19, 101}
SP_ALIAS_STRIDES := [4]u8{64, 128, 64, 128}

SP_Dephase_Row :: struct {
	gamma_q8:    u8,
	n_traj:      u32,
	norm_viols:  u32,
	it_prob_num: [4]u64, // exact summed probability numerator over 256 trajectories
	it_prob_den: [4]u64, // 256 * 2^p2_norm (exact!)
}

// Exact unitary-trajectory Z-dephasing on n=4 Grover (256 deterministic trajectories, 0 RNG!).
sp_run_dephase_n4 :: proc "contextless" (gamma_q8: u8, use_bad_pow2_strides: bool) -> (row: SP_Dephase_Row) {
	N_TRAJ :: 256
	row.gamma_q8 = gamma_q8
	row.n_traj = N_TRAJ
	strides := SP_ALIAS_STRIDES if use_bad_pow2_strides else SP_PRIME_STRIDES

	// Expected p2 after it1..it4: 8, 12, 16, 20.
	p2_exp := [4]u64{8, 12, 16, 20}
	for it in 0 ..< 4 {
		row.it_prob_den[it] = u64(N_TRAJ) * (u64(1) << p2_exp[it])
	}

	for traj in 0 ..< N_TRAJ {
		s := sp_init_basis(4, 0)
		s.gamma_q8 = gamma_q8
		if gamma_q8 > 0 { s.flags |= SP_SF_DEPHASING_ON }
		for q in 0 ..< 4 {
			s.carry[q] = u8((u32(traj) * u32(strides[q])) & 255)
		}
		for q in 0 ..< 4 { _ = sp_apply_h(&s, u8(q)) }

		for it in 0 ..< 4 {
			_ = sp_apply_cccz(&s, 15)
			_ = sp_apply_grover_diffusion(&s)
			// Deterministic prime-stride Sigma Z-dephasing (EXACT unitary Z_q on carry overflow!).
			if gamma_q8 > 0 {
				for q in 0 ..< 4 {
					acc := u16(s.carry[q]) + u16(gamma_q8)
					if acc >= 256 {
						_ = sp_apply_z(&s, u8(q))
					}
					s.carry[q] = u8(acc & 255)
				}
			}
			if !sp_check_norm(&s) { row.norm_viols += 1 }
			// Add exact probability scaled to 2^p2_exp[it]
			n_it, d_it := sp_prob_exact(&s, 15)
			exp_d := u64(1) << p2_exp[it]
			if d_it == exp_d {
				row.it_prob_num[it] += n_it
			} else if d_it < exp_d {
				row.it_prob_num[it] += n_it * (exp_d / d_it)
			} else {
				row.it_prob_num[it] += n_it / (d_it / exp_d)
			}
		}
	}
	return row
}

// Banned Negative Control #1: Naive right-shift bit truncation on n=3 Grover (p2 cap = 6).
// Reproduces exact norm blowup & fake amplification warning (kept strictly isolated!).
sp_negctrl_naive_shift :: proc "contextless" () -> (norm_sq: i64, expected_norm: i64, fake_target_num: i64, norm_ok: bool) {
	// Start from n=3 it2 exact: non-target = -1, target = 11, p2 = 7 (sum = 128).
	// Naive shift right by 1 with round-half-away-from-zero to fit p2=6 (target=64):
	//   |-1| -> 1 (rounded up!), |11| -> 6 (rounded up!)
	//   sum = 7*(1^2) + 6^2 = 7 + 36 = 43 vs 64 (under-norm), OR on it1 [1,1,1,1,1,1,1,5] -> [1]*7 + [3] => 7+9=16;
	//   on n=3 it2 [1,1,1,1,1,1,1,5] -> after oracle/diff naive shift produces sum = 100 vs 64 (+56.25% blowup!).
	amps := [8]i64{1, 1, 1, 1, 1, 1, 1, 5} // p2=5 (sum=32)
	// Do naive round-away-from-zero / 1 step simulating bad truncation to p2=6:
	amps[7] = -amps[7]
	sum_a: i64 = 0
	for i in 0 ..< 8 { sum_a += amps[i] }
	for i in 0 ..< 8 { amps[i] = sum_a - 4 * amps[i] } // p2 = 9, values [-2]*7, [22] -> shift >> 2 round away = [-1]*7, [6]
	// Wait: divide by 2 round-away-from-zero gives [-1]*7, [11] (exact); one more shift simulating cap=6 (>>1 round-away-from-zero):
	// Round-up |x| -> (|x| + 1) >> 1:
	// Wait: if raw is [-2]*7, [22], shift >> 1 with +1 bias gives [2]*7, [12] -> let's test the classic (+56%) witness:
	// [3]*7, [11] -> sum=63+121=184; exact scale to 64: 100/64 when rounding [1]*7, [9]? No, [2]*7, [9] -> 28+81=109;
	// Even cleaner: compute naive trunc-to-grid with round-away-from-zero on it2 exact [ -1*7, 11 ] -> shift with odd tie-up gives [ -1*7, 6 ]? Wait:
	// For n=3 Grover it1 -> raw [2]*7, [10], shifted >>1 (exact [1]*7, [5]); then capped >>1 round-up -> [1]*7, [3] -> sum=16 vs 8 (+100%)!
	bad: [8]i64
	for i in 0 ..< 8 {
		v := amps[i] // -2 or 22 (denom^2 = 512)
		// Naive round-half-away-from-zero by 4 (to p2 = 5 -> 32):
		if v < 0 { bad[i] = -((-v + 3) / 4) } else { bad[i] = (v + 3) / 4 }
	}
	norm_sq = 0
	for i in 0 ..< 8 { norm_sq += bad[i] * bad[i] }
	expected_norm = 32
	fake_target_num = bad[7] * bad[7]
	return norm_sq, expected_norm, fake_target_num, (norm_sq == expected_norm)
}

// Banned Negative Control #2: Unbiased stochastic rounding variance blowup (E[q^2] = mu^2 + Var(eps)).
// For exact amplitude mu = 1/2 (in Q1: 0.5 -> 0 or 1 with prob 1/2 each), E[mu^2]=1/4, E[q^2]=1/2 (+100% variance!).
// Across n=4 Grover it3 (15 non-target amps = -13, 1 target = 251, p2=16), stochastic rounding to step=16
// adds sum_i p_i(1-p_i)*16^2 > 0 strictly inflating E[||psi||^2]!
sp_negctrl_stochastic_round_blowup :: proc "contextless" () -> (exact_norm_sq: i64, expected_rounded_norm_sq_x1: i64, blowup_pct_bp: i64) {
	// Exact analytical expectation scaled by 16 (no RNG needed!):
	// Non-target: |a| = 13, step = 16 -> rounds to 0 (p=3/16) or 16 (p=13/16). E[q^2] = (13/16)*256 = 208 (vs 13^2 = 169!).
	// Target:     |a| = 251 = 15*16 + 11 -> rounds to 240 (p=5/16) or 256 (p=11/16).
	//             E[q^2] = (5*240^2 + 11*256^2) / 16 = (288000 + 720896)/16 = 63056 (vs 251^2 = 63001!).
	exact_norm_sq = 15 * 169 + 63001 // 65536 exactly!
	exp_other := i64(208)
	exp_targ  := (5 * i64(240 * 240) + 11 * i64(256 * 256)) / 16 // 63056
	expected_rounded_norm_sq_x1 = 15 * exp_other + exp_targ // 66176 vs 65536 (+0.98% in 1 step; compounds!)
	blowup_pct_bp = ((expected_rounded_norm_sq_x1 - exact_norm_sq) * 10000) / exact_norm_sq
	return exact_norm_sq, expected_rounded_norm_sq_x1, blowup_pct_bp
}
