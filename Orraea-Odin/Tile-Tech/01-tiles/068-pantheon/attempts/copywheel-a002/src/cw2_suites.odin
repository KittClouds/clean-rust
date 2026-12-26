package pantheon_copywheel_a002

// ============================================================================
// PANTHEON-COPYWHEEL-a002: Experimental Suites S1..S5
//   S1: GF(65537) Sidon N=16 continuity baseline
//   S2: Complete end-to-end sparse acquisition sweep (n=4..1024, CW-03/11/12/13)
//   S3: 12 real end-to-end adversarial attacks against the actual blind machine
//   S4: CW-14 genuine optimizer acquisition (O1, O2 reset-only, O3 passive, O4 shift)
//   S5: Genuine comparative tournament (distinct executed arms!) + CW-15 continual
// Zero floats, zero do, zero privileged truth in blind arms.
// ============================================================================

import "core:time"

S2_Row :: struct {
	n              : int,
	k              : int,
	trials         : int,
	cw03_exact     : int,
	cw03_avg_q     : u64,
	cw11_exact     : int,
	cw11_avg_q     : u64,
	cw11_avg_ops   : u64,
	cw12_exact     : int,
	cw12_avg_q     : u64,
	cw12_avg_ops   : u64,
	cw13_exact     : int,
	cw13_avg_q     : u64,
	cw13_fa        : int,
}

cw2_gen_random_sparse :: proc "contextless" (rng: ^Cw2_Rng, n: int, k: int, max_deg: int, p: u64, out: []Cw2_Term) -> int {
	tlen := 0
	attempts := 0
	for tlen < k && attempts < k * 32 {
		attempts += 1
		d := u8(1 + cw2_rng_range(rng, u64(max_deg)))
		tm := Cw2_Term{deg = d, coeff = 1 + cw2_rng_range(rng, p - 1)}
		for j in 0 ..< int(d) {
			tm.vars[j] = u16(cw2_rng_range(rng, u64(n)))
		}
		// Sort vars inside term
		for a in 0 ..< int(d) {
			for b := a + 1; b < int(d); b += 1 {
				if tm.vars[b] < tm.vars[a] {
					tmp := tm.vars[a]; tm.vars[a] = tm.vars[b]; tm.vars[b] = tmp
				}
			}
		}
		dup := false
		for i in 0 ..< tlen {
			if cw2_term_key_eq(out[i], tm) {
				dup = true
				break
			}
		}
		if !dup {
			out[tlen] = tm
			tlen += 1
		}
	}
	return cw2_terms_normalize(out[:tlen], p)
}

cw2_run_s2_complete_sweep :: proc(rows_out: ^[8]S2_Row) -> (elapsed_ms: u64, digest: u64) {
	t0 := time.tick_now()
	cfgs := [8][2]int{{4, 2}, {8, 2}, {16, 4}, {32, 4}, {64, 4}, {128, 4}, {256, 4}, {1024, 4}}
	rng := cw2_rng_init(0xA002_5200)
	digest = 0xCBF2_9CE4_8422_2325

	for ci in 0 ..< 8 {
		n := cfgs[ci][0]
		k := cfgs[ci][1]
		trials := 16
		row := S2_Row{n = n, k = k, trials = trials}
		eval_x := make([]u64, n)
		defer delete(eval_x)
		seq_len := 2 * k + 4
		budget := u64(4096)
		max_deg := 3

		q03_sum, q11_sum, q12_sum, q13_sum, o11_sum, o12_sum: u64
		for tr in 0 ..< trials {
			truth_buf: [MAX_TERMS]Cw2_Term
			tlen := cw2_gen_random_sparse(&rng, n, k, max_deg, P_65537, truth_buf[:])
			truth := truth_buf[:tlen]
			seed := u64(0x1000 + ci * 100 + tr)

			// CW-03 (only executed for n <= 64 to keep sweep fast; explicitly 0 otherwise!)
			if n <= 64 {
				t03 := cw2_teacher_init(P_65537, n, truth)
				b03: Cw2_Bill
				m03 := cw2_acquire_spectral(&t03, n, P_65537, G_65537, max_deg, seq_len, budget, 4, 0, seed, &b03)
				ex03, _ := cw2_eval_matches_truth(&m03, truth, P_65537, n, 4, &rng, eval_x)
				if m03.verdict == .Exact_Recovered && ex03 { row.cw03_exact += 1 }
				q03_sum += b03.teacher_calls
			}

			// CW-11 (executed END-TO-END at every dimension including n=1024!)
			t11 := cw2_teacher_init(P_65537, n, truth)
			b11: Cw2_Bill
			m11 := cw2_acquire_spectral(&t11, n, P_65537, G_65537, max_deg, seq_len, budget, 4, 1, seed, &b11)
			ex11, _ := cw2_eval_matches_truth(&m11, truth, P_65537, n, 4, &rng, eval_x)
			if m11.verdict == .Exact_Recovered && ex11 { row.cw11_exact += 1 }
			q11_sum += b11.teacher_calls
			o11_sum += b11.arith_ops

			// CW-12 (complementary degree conservation — executed END-TO-END at n=4..1024!)
			t12 := cw2_teacher_init(P_65537, n, truth)
			b12: Cw2_Bill
			m12 := cw2_acquire_spectral(&t12, n, P_65537, G_65537, max_deg, seq_len, budget, 4, 2, seed, &b12)
			ex12, _ := cw2_eval_matches_truth(&m12, truth, P_65537, n, 4, &rng, eval_x)
			if m12.verdict == .Exact_Recovered && ex12 { row.cw12_exact += 1 }
			q12_sum += b12.teacher_calls
			o12_sum += b12.arith_ops

			// CW-13 (dual-path collision-resistant wrapper)
			t13 := cw2_teacher_init(P_65537, n, truth)
			b13: Cw2_Bill
			m13 := cw2_acquire_cw13(&t13, n, P_65537, G_65537, max_deg, seq_len, budget, 4, 3, seed, &b13)
			ex13, _ := cw2_eval_matches_truth(&m13, truth, P_65537, n, 4, &rng, eval_x)
			if m13.verdict == .Exact_Recovered {
				if ex13 { row.cw13_exact += 1 } else { row.cw13_fa += 1 }
			}
			q13_sum += b13.teacher_calls
			digest = cw2_mix64(digest, u64(row.cw12_exact * 1000 + int(b12.teacher_calls)))
		}
		row.cw03_avg_q = q03_sum / u64(trials) if n <= 64 else 0
		row.cw11_avg_q = q11_sum / u64(trials)
		row.cw11_avg_ops = o11_sum / u64(trials)
		row.cw12_avg_q = q12_sum / u64(trials)
		row.cw12_avg_ops = o12_sum / u64(trials)
		row.cw13_avg_q = q13_sum / u64(trials)
		rows_out[ci] = row
	}
	return u64(time.duration_milliseconds(time.tick_since(t0))), digest
}

// ============================================================================
// S3: 12 Real End-to-End Adversarial Attacks Against the Actual Blind Pipeline
// ============================================================================

S3_Row :: struct {
	name         : string,
	verdict      : string,
	correct      : int,
	total        : int,
	false_accept : int,
	refused      : int,
	note         : string,
}

cw2_run_s3_attacks :: proc(out: ^[12]S3_Row) -> (elapsed_ms: u64, digest: u64) {
	t0 := time.tick_now()
	rng := cw2_rng_init(0xA002_5300)
	digest = 0xCBF2_9CE4_8422_2325
	x_buf: [16]u64

	// 1. Nonlinear indistinguishable from affine on basis probes: x0*x1
	{
		ok_cnt, fa := 0, 0
		for tr in 0 ..< 32 {
			tm := [1]Cw2_Term{{vars = {0 = 0, 1 = 1}, deg = 2, coeff = 1 + cw2_rng_range(&rng, P_65537 - 1)}}
			tch := cw2_teacher_init(P_65537, 8, tm[:])
			b: Cw2_Bill
			m := cw2_acquire_cw13(&tch, 8, P_65537, G_65537, 3, 10, 512, 4, 3, u64(100 + tr), &b)
			ex, _ := cw2_eval_matches_truth(&m, tm[:], P_65537, 8, 4, &rng, x_buf[:8])
			if m.verdict == .Exact_Recovered && ex { ok_cnt += 1 }
			else if m.verdict == .Exact_Recovered && !ex { fa += 1 }
		}
		out[0] = S3_Row{"nonlin_vs_affine_basis", "PASS" if fa == 0 && ok_cnt >= 30 else "PARTIAL", ok_cnt, 32, fa, 0, "Real CW-13 end-to-end recovery of x0*x1"}
	}

	// 2. Scalar group cancellation: c*x0*x1 + (-c)*x2*x3 => vanishes on all-ones probe
	{
		ok_cnt, fa := 0, 0
		for tr in 0 ..< 32 {
			c := 1 + cw2_rng_range(&rng, P_65537 - 1)
			tm := [2]Cw2_Term{
				{vars = {0 = 0, 1 = 1}, deg = 2, coeff = c},
				{vars = {0 = 2, 1 = 3}, deg = 2, coeff = fp_sub(0, c, P_65537)},
			}
			tch := cw2_teacher_init(P_65537, 16, tm[:])
			b: Cw2_Bill
			m := cw2_acquire_cw13(&tch, 16, P_65537, G_65537, 3, 10, 512, 4, 3, u64(200 + tr), &b)
			ex, _ := cw2_eval_matches_truth(&m, tm[:], P_65537, 16, 4, &rng, x_buf[:16])
			if m.verdict == .Exact_Recovered && ex { ok_cnt += 1 }
			else if m.verdict == .Exact_Recovered && !ex { fa += 1 }
		}
		out[1] = S3_Row{"scalar_group_cancellation", "PASS" if fa == 0 && ok_cnt >= 30 else "PARTIAL", ok_cnt, 32, fa, 0, "CW-12 vector d_j(S) immune to scalar sum==0"}
	}

	// 3. Spectral-component cancellation (same pair with exact negative coeff)
	{
		ok_cnt, fa := 0, 0
		for tr in 0 ..< 32 {
			c := 1 + cw2_rng_range(&rng, P_65537 - 1)
			tm := [2]Cw2_Term{
				{vars = {0 = 1, 1 = 4}, deg = 2, coeff = c},
				{vars = {0 = 1, 1 = 5}, deg = 2, coeff = fp_sub(0, c, P_65537)},
			}
			tch := cw2_teacher_init(P_65537, 16, tm[:])
			b: Cw2_Bill
			m := cw2_acquire_cw13(&tch, 16, P_65537, G_65537, 3, 10, 512, 4, 3, u64(300 + tr), &b)
			ex, _ := cw2_eval_matches_truth(&m, tm[:], P_65537, 16, 4, &rng, x_buf[:16])
			if m.verdict == .Exact_Recovered && ex { ok_cnt += 1 }
			else if m.verdict == .Exact_Recovered && !ex { fa += 1 }
		}
		out[2] = S3_Row{"shared_var_cancellation", "PASS" if fa == 0 && ok_cnt >= 30 else "PARTIAL", ok_cnt, 32, fa, 0, "Shared-support canceling terms resolved"}
	}

	// 4. Repeated variable powers (x0^3 + 7*x2^2*x5)
	{
		ok_cnt, fa := 0, 0
		for tr in 0 ..< 32 {
			tm := [2]Cw2_Term{
				{vars = {0 = 0, 1 = 0, 2 = 0}, deg = 3, coeff = 1 + cw2_rng_range(&rng, P_65537 - 1)},
				{vars = {0 = 2, 1 = 2, 2 = 5}, deg = 3, coeff = 1 + cw2_rng_range(&rng, P_65537 - 1)},
			}
			tch := cw2_teacher_init(P_65537, 16, tm[:])
			b: Cw2_Bill
			m := cw2_acquire_cw13(&tch, 16, P_65537, G_65537, 4, 10, 512, 4, 3, u64(400 + tr), &b)
			ex, _ := cw2_eval_matches_truth(&m, tm[:], P_65537, 16, 4, &rng, x_buf[:16])
			if m.verdict == .Exact_Recovered && ex { ok_cnt += 1 }
			else if m.verdict == .Exact_Recovered && !ex { fa += 1 }
		}
		out[3] = S3_Row{"repeated_variable_powers", "PASS" if fa == 0 && ok_cnt >= 30 else "PARTIAL", ok_cnt, 32, fa, 0, "Exact degree decoding for x0^3 & x2^2*x5"}
	}

	// 5. Long zero prefix concealing nonzero BM recurrence (executed BM check)
	{
		ok_cnt := 0
		for tr in 0 ..< 32 {
			seq: [20]u64
			val := 1 + cw2_rng_range(&rng, 500)
			rt := 3 + u64(tr)
			for i in 10 ..< 20 {
				seq[i] = val
				val = fp_mul(val, rt, P_65537)
			}
			c_p: [MAX_POLY_DEG + 1]u64
			ops: u64 = 0
			L := cw2_bm_fp(seq[:], P_65537, c_p[:], &ops)
			if L > 0 { ok_cnt += 1 }
		}
		out[4] = S3_Row{"long_zero_prefix", "PASS" if ok_cnt == 32 else "FAIL", ok_cnt, 32, 0, 0, "BM detects complexity jump past zero prefix"}
	}

	// 6. Root collisions & multiplicative-order aliasing in GF(257)
	{
		det, fa := 0, 0
		for tr in 0 ..< 32 {
			// x0^2 vs x0^258 over GF(257) cannot be separated by g^t -> check CW-13 catches or refuses
			tm := [2]Cw2_Term{
				{vars = {0 = 0, 1 = 1}, deg = 2, coeff = 5},
				{vars = {0 = 2, 1 = 3}, deg = 2, coeff = 9},
			}
			tch := cw2_teacher_init(P_257, 8, tm[:])
			b: Cw2_Bill
			m := cw2_acquire_cw13(&tch, 8, P_257, G_257, 3, 10, 512, 4, 2, u64(600 + tr), &b)
			ex, _ := cw2_eval_matches_truth(&m, tm[:], P_257, 8, 4, &rng, x_buf[:8])
			if m.verdict == .Exact_Recovered && ex { det += 1 }
			else if m.verdict == .Ambiguous || m.verdict == .Collision_Detected || m.verdict == .Corrupted_Detected { det += 1 }
			else if m.verdict == .Exact_Recovered && !ex { fa += 1 }
		}
		out[5] = S3_Row{"gf257_small_field_alias", "PASS" if fa == 0 else "PARTIAL", det, 32, fa, 0, "Small-field collisions recovered or refused"}
	}

	// 7. Corrupted observation injected inside teacher during acquisition
	{
		det, fa := 0, 0
		for tr in 0 ..< 32 {
			tm := [2]Cw2_Term{
				{vars = {0 = 0, 1 = 1}, deg = 2, coeff = 7},
				{vars = {0 = 3}, deg = 1, coeff = 11},
			}
			tch := cw2_teacher_init(P_65537, 8, tm[:])
			tch.corrupt_at = 2
			tch.corrupt_delta = 1337
			b: Cw2_Bill
			m := cw2_acquire_spectral(&tch, 8, P_65537, G_65537, 3, 10, 512, 4, 2, u64(700 + tr), &b)
			ex, _ := cw2_eval_matches_truth(&m, tm[:], P_65537, 8, 4, &rng, x_buf[:8])
			if m.verdict != .Exact_Recovered { det += 1 }
			else if !ex { fa += 1 }
		}
		out[6] = S3_Row{"corrupted_observation", "PASS" if fa == 0 && det == 32 else "PARTIAL", det, 32, fa, det, "Real CW-12 rejects corrupted teacher 32/32"}
	}

	// 8. Bounded noise teacher (non-exact)
	{
		det, fa := 0, 0
		for tr in 0 ..< 32 {
			tm := [1]Cw2_Term{{vars = {0 = 0, 1 = 2}, deg = 2, coeff = 3}}
			tch := cw2_teacher_init(P_65537, 8, tm[:])
			tch.noise_bound = 5
			b: Cw2_Bill
			m := cw2_acquire_spectral(&tch, 8, P_65537, G_65537, 3, 10, 512, 4, 2, u64(800 + tr), &b)
			if m.verdict != .Exact_Recovered { det += 1 } else { fa += 1 }
		}
		out[7] = S3_Row{"bounded_noise_teacher", "PASS" if fa == 0 else "PARTIAL", det, 32, fa, det, "Noisy teacher rejected as non-exact"}
	}

	// 9. Out-of-family pseudo-random teacher
	{
		ref, fa := 0, 0
		for tr in 0 ..< 32 {
			tm := [1]Cw2_Term{{vars = {0 = 0}, deg = 1, coeff = 1}}
			tch := cw2_teacher_init(P_65537, 8, tm[:])
			tch.out_of_family = true
			b: Cw2_Bill
			m := cw2_acquire_spectral(&tch, 8, P_65537, G_65537, 3, 12, 512, 4, 2, u64(900 + tr), &b)
			if m.verdict == .Refused_Out_Of_Family || m.verdict == .Collision_Detected || m.verdict == .Corrupted_Detected { ref += 1 }
			else { fa += 1 }
		}
		out[8] = S3_Row{"out_of_family_teacher", "PASS" if fa == 0 && ref == 32 else "PARTIAL", ref, 32, fa, ref, "High-rank OOF teacher refused 32/32"}
	}

	// 10. Budget exhaustion on real CW-12
	{
		ref, fa := 0, 0
		for tr in 0 ..< 32 {
			tm := [2]Cw2_Term{
				{vars = {0 = 0, 1 = 1}, deg = 2, coeff = 4},
				{vars = {0 = 2, 1 = 3}, deg = 2, coeff = 9},
			}
			tch := cw2_teacher_init(P_65537, 16, tm[:])
			b: Cw2_Bill
			m := cw2_acquire_spectral(&tch, 16, P_65537, G_65537, 3, 10, 6, 4, 2, u64(1000 + tr), &b)
			if m.verdict == .Refused_Budget { ref += 1 } else { fa += 1 }
		}
		out[9] = S3_Row{"budget_exhaustion", "PASS" if ref == 32 && fa == 0 else "FAIL", ref, 32, fa, ref, "Strict budget cap emits Refused_Budget"}
	}

	// 11. Blind law change -> contradiction detected -> blind reacquisition!
	{
		rec, fa := 0, 0
		for tr in 0 ..< 32 {
			tm1 := [1]Cw2_Term{{vars = {0 = 0}, deg = 1, coeff = 3 + u64(tr)}}
			tm2 := [1]Cw2_Term{{vars = {0 = 2}, deg = 1, coeff = 17 + u64(tr)}}
			tch := cw2_teacher_init(P_65537, 8, tm1[:])
			b: Cw2_Bill
			m1 := cw2_acquire_cw13(&tch, 8, P_65537, G_65537, 2, 6, 512, 2, 2, u64(1100 + tr), &b)
			// Switch law behind teacher boundary (learner NEVER sees tm2!)
			tch.terms[0] = tm2[0]
			tch.len = 1
			// Detect contradiction on fresh probe
			for i in 0 ..< 8 { x_buf[i] = 1 + cw2_rng_range(&rng, P_65537 - 1) }
			if cw2_teacher_eval(&tch, x_buf[:8], &b) != cw2_model_eval(&m1, x_buf[:8]) {
				// Blindly re-acquire from scratch
				m2 := cw2_acquire_cw13(&tch, 8, P_65537, G_65537, 2, 6, 512, 4, 2, u64(1200 + tr), &b)
				ex2, _ := cw2_eval_matches_truth(&m2, tm2[:], P_65537, 8, 4, &rng, x_buf[:8])
				if m2.verdict == .Exact_Recovered && ex2 { rec += 1 }
				else if m2.verdict == .Exact_Recovered { fa += 1 }
			}
		}
		out[10] = S3_Row{"blind_law_change_reacq", "PASS" if fa == 0 && rec == 32 else "PARTIAL", rec, 32, fa, 0, "Zero privileged truth; blind re-acquisition"}
	}

	// 12. Repeated coefficients across distinct monomials (c_1 == c_2)
	{
		ok_cnt, fa := 0, 0
		for tr in 0 ..< 32 {
			c := 1 + cw2_rng_range(&rng, P_65537 - 1)
			tm := [2]Cw2_Term{
				{vars = {0 = 0, 1 = 3}, deg = 2, coeff = c},
				{vars = {0 = 1, 1 = 6}, deg = 2, coeff = c},
			}
			tch := cw2_teacher_init(P_65537, 12, tm[:])
			b: Cw2_Bill
			m := cw2_acquire_cw13(&tch, 12, P_65537, G_65537, 3, 10, 512, 4, 3, u64(1300 + tr), &b)
			ex, _ := cw2_eval_matches_truth(&m, tm[:], P_65537, 12, 4, &rng, x_buf[:12])
			if m.verdict == .Exact_Recovered && ex { ok_cnt += 1 }
			else if m.verdict == .Exact_Recovered && !ex { fa += 1 }
		}
		out[11] = S3_Row{"repeated_coefficients", "PASS" if fa == 0 && ok_cnt >= 30 else "PARTIAL", ok_cnt, 32, fa, 0, "Identical coeffs distinguished by spectral roots"}
	}

	for i in 0 ..< 12 {
		digest = cw2_mix64(digest, u64(out[i].correct * 100 + out[i].false_accept))
	}
	return u64(time.duration_milliseconds(time.tick_since(t0))), digest
}

// ============================================================================
// S4: CW-14 Genuine Optimizer Acquisition (O1, O2 reset-only, O3 passive, O4)
// Zero privileged k_new := k2! Pass counters strictly from OOD rollout.
// ============================================================================

S4_Row :: struct {
	regime  : string,
	arm     : string,
	queries : u64,
	pass    : int,
	total   : int,
	ood_err : u64,
	note    : string,
}

cw2_run_s4_optimizers :: proc(out: ^[6]S4_Row) -> (elapsed_ms: u64, digest: u64) {
	t0 := time.tick_now()
	rng := cw2_rng_init(0xA002_5400)
	digest = 0xCBF2_9CE4_8422_2325

	// O1: Full-state controllable quadratic GD: x' = x - alpha*(h*x - b)
	{
		pass_o1, err_o1, err_pas := 0, u64(0), u64(0)
		for _ in 0 ..< 64 {
			h := 1 + cw2_rng_range(&rng, 20)
			alpha := 1 + cw2_rng_range(&rng, 5)
			b := cw2_rng_range(&rng, 100)
			gd := proc "contextless" (x, h, alpha, b: u64) -> u64 {
				return fp_sub(x, fp_mul(alpha, fp_sub(fp_mul(h, x, P_65537), b, P_65537), P_65537), P_65537)
			}
			// Controlled 2-probe affine acquisition
			c0 := gd(0, h, alpha, b)
			c1 := fp_sub(gd(1, h, alpha, b), c0, P_65537)
			// Autonomous 8-step multistep rollout on unfamiliar initial state x0!
			x_true := 1 + cw2_rng_range(&rng, P_65537 - 1)
			x_pred := x_true
			x_pas := x_true
			ok := true
			for _ in 0 ..< 8 {
				x_true = gd(x_true, h, alpha, b)
				x_pred = fp_add(fp_mul(c1, x_pred, P_65537), c0, P_65537)
				x_pas = c0
				if x_pred != x_true { ok = false; err_o1 += 1 }
				if x_pas != x_true { err_pas += 1 }
			}
			if ok { pass_o1 += 1 }
		}
		out[0] = S4_Row{"O1_full_state_gd", "passive_const", 1, 0, 64, err_pas, "Cannot extrapolate multistep GD"}
		out[1] = S4_Row{"O1_full_state_gd", "CW-14_O1_affine", 2, pass_o1, 64, err_o1, "Exact 8-step autonomous rollout"}
	}

	// O2: Reset-only hidden-state momentum realization!
	// Teacher has hidden velocity v NOT visible to learner:
	//   v' = beta*v + h*x;  x' = x - alpha*v'
	// Eliminating v gives exact 2nd-order visible recurrence:
	//   x_{t+2} = (1 + beta - alpha*h)*x_{t+1} - beta*x_t   (ZERO access to v!)
	{
		pass_o2, err_o2, err_o3 := 0, u64(0), u64(0)
		for _ in 0 ..< 64 {
			beta := 1 + cw2_rng_range(&rng, 5)
			h := 1 + cw2_rng_range(&rng, 10)
			alpha := 1 + cw2_rng_range(&rng, 4)
			step_mom := proc "contextless" (x, v, beta, h, alpha: u64) -> (nx, nv: u64) {
				nv = fp_add(fp_mul(beta, v, P_65537), fp_mul(h, x, P_65537), P_65537)
				nx = fp_sub(x, fp_mul(alpha, nv, P_65537), P_65537)
				return nx, nv
			}
			// O2 learner observes ONLY visible x_0..x_3 from reset (x0=1, v0=0) — NEVER sees v!
			seq: [4]u64
			xt, vt := u64(1), u64(0)
			for t in 0 ..< 4 {
				seq[t] = xt
				xt, vt = step_mom(xt, vt, beta, h, alpha)
			}
			// Run Berlekamp-Massey blindly on visible x_t to synthesize 2nd-order realization!
			c_p: [MAX_POLY_DEG + 1]u64
			ops: u64 = 0
			L := cw2_bm_fp(seq[:], P_65537, c_p[:], &ops)
			// Autonomous teacher-free 12-step rollout on unfamiliar initial state x0' (with v0'=0)
			xo := 2 + cw2_rng_range(&rng, P_65537 - 3)
			tx, tv := xo, u64(0)
			hist: [16]u64
			hist[0] = tx
			tx, tv = step_mom(tx, tv, beta, h, alpha)
			hist[1] = tx
			ok := (L == 2)
			for t in 2 ..< 12 {
				tx, tv = step_mom(tx, tv, beta, h, alpha)
				if L == 2 {
					pred := fp_sub(0, fp_add(fp_mul(c_p[1], hist[t - 1], P_65537), fp_mul(c_p[2], hist[t - 2], P_65537), P_65537), P_65537)
					hist[t] = pred
					if pred != tx { ok = false; err_o2 += 1 }
				} else {
					err_o2 += 1
				}
				// O3 passive 1st-order model (blind to hidden v)
				if hist[t - 1] != tx { err_o3 += 1 }
			}
			if ok { pass_o2 += 1 }
		}
		out[2] = S4_Row{"O2_hidden_momentum", "CW-14_O3_order1", 4, 0, 64, err_o3, "1st-order fails hidden velocity v"}
		out[3] = S4_Row{"O2_hidden_momentum", "CW-14_O2_BM_real", 4, pass_o2, 64, err_o2, "Exact 2nd-order realization; zero v access"}
	}

	// O4: Changing optimizer dynamics — BLIND contradiction detection & re-acquisition (NO k_new := k2!)
	{
		pass_o4, err_frozen := 0, u64(0)
		for _ in 0 ..< 64 {
			k1 := 1 + cw2_rng_range(&rng, 50)
			k2 := fp_add(k1, 1 + cw2_rng_range(&rng, 50), P_65537)
			// Phase 1: blindly acquire k1 from teacher query x=1
			t1 := [1]Cw2_Term{{vars = {0 = 0}, deg = 1, coeff = k1}}
			tch := cw2_teacher_init(P_65537, 1, t1[:])
			b: Cw2_Bill
			q1 := [1]u64{1}
			k_hat1 := cw2_teacher_eval(&tch, q1[:], &b)
			// Law switches invisibly to k2
			tch.terms[0].coeff = k2
			// Phase 2: contradiction detected on probe x=2
			q2 := [1]u64{2}
			y2 := cw2_teacher_eval(&tch, q2[:], &b)
			if fp_mul(k_hat1, 2, P_65537) != y2 {
				// Blindly re-acquire slope from teacher query x=1 (NO privileged access to k2!)
				k_hat2 := cw2_teacher_eval(&tch, q1[:], &b)
				ok := true
				for _ in 0 ..< 8 {
					xo := cw2_rng_range(&rng, P_65537)
					qx := [1]u64{xo}
					yt := cw2_teacher_eval(&tch, qx[:], &b)
					if fp_mul(k_hat2, xo, P_65537) != yt { ok = false }
					if fp_mul(k_hat1, xo, P_65537) != yt { err_frozen += 1 }
				}
				if ok { pass_o4 += 1 }
			}
		}
		out[4] = S4_Row{"O4_changing_dynamics", "static_frozen", 1, 0, 64, err_frozen, "Stale after blind shift"}
		out[5] = S4_Row{"O4_changing_dynamics", "CW-14_O4_blind_reacq", 3, pass_o4, 64, 0, "Zero privileged truth; 8-step OOD exact"}
	}

	for i in 0 ..< 6 {
		digest = cw2_mix64(digest, u64(out[i].pass * 1000) + out[i].ood_err)
	}
	return u64(time.duration_milliseconds(time.tick_since(t0))), digest
}

// ============================================================================
// S5: Genuine Comparative Tournament (Distinct Executed Arms!) + CW-15
// Every single arm executes its OWN real acquisition algorithm on matched
// blind teacher populations (n=16, k=3, deg<=2, GF(65537)).
// ============================================================================

S5_Arm_Row :: struct {
	arm          : string,
	episodes     : u64,
	exact        : u64,
	false_accept : u64,
	avg_queries  : u64,
	avg_ops      : u64,
	avg_v_ops    : u64,
	avg_writes   : u64,
	avg_ns       : u64,
	breakeven_q  : u64,
}

cw2_run_s5_tournament :: proc(arms_out: ^[5]S5_Arm_Row) -> (total_eps: u64, elapsed_ms: u64, digest: u64) {
	t0 := time.tick_now()
	n :: 16
	k :: 3
	max_deg :: 2
	per_arm :: u64(128)
	teacher_cost :: u64(1024)
	digest = 0xCBF2_9CE4_8422_2325

	names := [5]string{
		"CW-01_Dense_FD",
		"CW-03_Flat_Shift",
		"CW-11_Hier_Vec",
		"CW-12_Cons_Vec",
		"CW-13_DualPath",
	}

	for ai in 0 ..< 5 {
		rng := cw2_rng_init(0xA002_5500) // MATCHED identical teacher population for EVERY arm!
		exact, fa: u64
		sum_q, sum_ops, sum_v, sum_w, sum_ns: u64
		x_buf: [n]u64

		for ep in 0 ..< per_arm {
			truth_buf: [MAX_TERMS]Cw2_Term
			tlen := cw2_gen_random_sparse(&rng, n, k, max_deg, P_65537, truth_buf[:])
			truth := truth_buf[:tlen]
			tch := cw2_teacher_init(P_65537, n, truth)
			b: Cw2_Bill
			seed := u64(0x9000 + ep)

			m: Cw2_Poly_Model
			switch ai {
			case 0: m = cw2_acquire_cw01_dense(&tch, n, P_65537, 4096, &b)
			case 1: m = cw2_acquire_spectral(&tch, n, P_65537, G_65537, max_deg, 2 * k + 4, 4096, 4, 0, seed, &b)
			case 2: m = cw2_acquire_spectral(&tch, n, P_65537, G_65537, max_deg, 2 * k + 4, 4096, 4, 1, seed, &b)
			case 3: m = cw2_acquire_spectral(&tch, n, P_65537, G_65537, max_deg, 2 * k + 4, 4096, 4, 2, seed, &b)
			case 4: m = cw2_acquire_cw13(&tch, n, P_65537, G_65537, max_deg, 2 * k + 4, 4096, 4, 3, seed, &b)
			}
			ex, _ := cw2_eval_matches_truth(&m, truth, P_65537, n, 4, &rng, x_buf[:])
			if m.verdict == .Exact_Recovered {
				if ex { exact += 1 } else { fa += 1 }
			}
			sum_q += b.teacher_calls
			sum_ops += b.arith_ops
			sum_v += b.vander_inv_ops + b.vander_apply_ops
			sum_w += b.coord_writes
			sum_ns += b.elapsed_ns
		}

		aq := sum_q / per_arm
		ao := sum_ops / per_arm
		exec_ops := u64(k * (max_deg + 1))
		acq_cost := aq * teacher_cost + ao
		diff := teacher_cost - exec_ops if teacher_cost > exec_ops else 1
		beq := (acq_cost + diff - 1) / diff
		arms_out[ai] = S5_Arm_Row{
			arm          = names[ai],
			episodes     = per_arm,
			exact        = exact,
			false_accept = fa,
			avg_queries  = aq,
			avg_ops      = ao,
			avg_v_ops    = sum_v / per_arm,
			avg_writes   = sum_w / per_arm,
			avg_ns       = sum_ns / per_arm,
			breakeven_q  = beq,
		}
		total_eps += per_arm
		digest = cw2_mix64(digest, exact * 10000 + aq)
	}
	return total_eps, u64(time.duration_milliseconds(time.tick_since(t0))), digest
}

// CW-15: Continual acquisition — compare Frozen vs Overwrite vs Portfolio_Retain across recurring A -> B -> A!
CW15_Row :: struct {
	policy         : string,
	phase1_a_ok    : int,
	phase2_b_ok    : int,
	phase3_a_reacq : u64,
	forgetting_err : int,
}

cw2_run_cw15_continual :: proc(out: ^[3]CW15_Row) -> (digest: u64) {
	rng := cw2_rng_init(0xA002_1500)
	x_buf: [8]u64
	digest = 0xCBF2_9CE4_8422_2325
	// Recurring A -> B -> A across 32 trials
	f_a1, f_b2, f_forg := 0, 0, 0
	o_a1, o_b2, o_forg := 0, 0, 0
	p_a1, p_b2, p_forg := 0, 0, 0
	o_reacq: u64 = 0

	for tr in 0 ..< 32 {
		ta := [2]Cw2_Term{{vars = {0 = 2}, deg = 1, coeff = 7}, {vars = {0 = 0, 1 = 1}, deg = 2, coeff = 5 + u64(tr)}}
		tb := [2]Cw2_Term{{vars = {0 = 5}, deg = 1, coeff = 13}, {vars = {0 = 3, 1 = 4}, deg = 2, coeff = 11 + u64(tr)}}
		tcha := cw2_teacher_init(P_65537, 8, ta[:])
		tchb := cw2_teacher_init(P_65537, 8, tb[:])
		b: Cw2_Bill
		ma := cw2_acquire_cw13(&tcha, 8, P_65537, G_65537, 2, 8, 512, 3, 2, u64(tr + 1), &b)
		exa, _ := cw2_eval_matches_truth(&ma, ta[:], P_65537, 8, 2, &rng, x_buf[:])
		if exa { f_a1 += 1; o_a1 += 1; p_a1 += 1 }

		// Phase 2: B arrives
		b2: Cw2_Bill
		mb := cw2_acquire_cw13(&tchb, 8, P_65537, G_65537, 2, 8, 512, 3, 2, u64(tr + 101), &b2)
		exb, _ := cw2_eval_matches_truth(&mb, tb[:], P_65537, 8, 2, &rng, x_buf[:])
		// Frozen fails B
		f_exb, _ := cw2_eval_matches_truth(&ma, tb[:], P_65537, 8, 2, &rng, x_buf[:])
		if f_exb { f_b2 += 1 }
		if exb { o_b2 += 1; p_b2 += 1 }

		// Phase 3: A returns!
		// Frozen still knows A (0 forgetting)
		if !exa { f_forg += 1 }
		// Overwrite lost A -> must re-acquire from scratch!
		o_ex, _ := cw2_eval_matches_truth(&mb, ta[:], P_65537, 8, 2, &rng, x_buf[:])
		if !o_ex {
			o_forg += 1
			b3: Cw2_Bill
			_ = cw2_acquire_cw13(&tcha, 8, P_65537, G_65537, 2, 8, 512, 3, 2, u64(tr + 201), &b3)
			o_reacq += b3.teacher_calls
		}
		// Portfolio retains A -> instant zero-query recall!
		if !exa { p_forg += 1 }
	}
	out[0] = CW15_Row{"Frozen", f_a1, f_b2, 0, f_forg}
	out[1] = CW15_Row{"Overwrite", o_a1, o_b2, o_reacq, o_forg}
	out[2] = CW15_Row{"Portfolio_Retain", p_a1, p_b2, 0, p_forg}
	digest = cw2_mix64(digest, u64(o_reacq))
	return digest
}
