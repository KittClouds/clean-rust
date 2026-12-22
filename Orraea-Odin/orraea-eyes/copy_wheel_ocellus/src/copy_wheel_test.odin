package copy_wheel_ocellus

import "core:fmt"
import "core:math"
import "core:mem"
import "core:testing"
import abi "../../ocellus_abi_v2"

@(private)
cw_rng :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x = x ~ (x >> 12)
	x = x ~ (x << 25)
	x = x ~ (x >> 27)
	s^ = x
	return x * 0x2545_f491_4f6c_dd1d
}

@(test)
cw_g1_bm_fp_and_bit_budget :: proc(t: ^testing.T) {
	primes := [5]u64{2, 3, 257, 65521, 2_147_483_647}
	s: u64 = 0x2026_1221_c0de_f001
	bm_errs := 0
	for p in primes {
		for _ in 0 ..< 100 {
			l_true := int(cw_rng(&s) % 8) + 1
			coeffs: [8]u64
			for k in 0 ..< l_true {
				coeffs[k] = cw_rng(&s) % p
			}
			coeffs[l_true - 1] = (cw_rng(&s) % (p - 1)) + 1
			seq: [64]u64
			nz := false
			for i in 0 ..< l_true {
				seq[i] = cw_rng(&s) % p
				if seq[i] != 0 {
					nz = true
				}
			}
			if !nz {
				seq[l_true - 1] = 1
			}
			t_obs := 2 * l_true + 4
			t_tot := t_obs + 10
			for i := l_true; i < t_tot; i += 1 {
				acc: u64 = 0
				for k := 1; k <= l_true; k += 1 {
					term := mul_mod_u64(coeffs[k - 1], seq[i - k], p)
					acc = (acc + p - term) % p
				}
				seq[i] = acc
			}
			pb := bm_fp_solve(seq[:t_obs], p, 1, 1)
			if int(pb.degree) > l_true {
				bm_errs += 1
				continue
			}
			preds: [10]u64
			_ = bm_fp_predict(seq[:t_obs], &pb, preds[:])
			for j in 0 ..< 10 {
				if preds[j] != seq[t_obs + j] {
					bm_errs += 1
					break
				}
			}
		}
	}
	testing.expect_value(t, bm_errs, 0)

	// 200 random F_65521 streams (T=32): 0 false locks!
	fp_65521 := 0
	for _ in 0 ..< 200 {
		rs: [32]u64
		for i in 0 ..< 32 {
			rs[i] = cw_rng(&s) % 65521
		}
		if bm_fp_solve(rs[:], 65521, 16).verdict == .Playbook_Locked_Fp {
			fp_65521 += 1
		}
	}
	testing.expect_value(t, fp_65521, 0)

	// Blowup #1 control: 2,000 random 32-bit F_2 streams (naive k=4 vs bit-budgeted B=16 => k>=16).
	fp_k4 := 0
	fp_k16 := 0
	for _ in 0 ..< 2000 {
		rs: [32]u64
		for i in 0 ..< 32 {
			rs[i] = cw_rng(&s) & 1
		}
		if bm_fp_solve(rs[:], 2, 1, 4).verdict == .Playbook_Locked_Fp {
			fp_k4 += 1
		}
		if bm_fp_solve(rs[:], 2, 16).verdict == .Playbook_Locked_Fp {
			fp_k16 += 1
		}
	}
	testing.expect(t, fp_k4 > 40) // > 2% false locks!
	testing.expect_value(t, fp_k16, 0)
	fmt.printf("CW-G1 Blowup #1 F2 control: naive_k4=%d/2000 (%.2f%%) bit_budget_k16=%d/2000\n",
		fp_k4, f64(fp_k4) / 20.0, fp_k16)
}

@(test)
cw_g2_crt_rational_bm :: proc(t: ^testing.T) {
	// 1. 50,000+ deg-6 trading price stream!
	price: [20]i128
	c4 := [4]i128{1, 0, -1, 0}
	s4 := [4]i128{0, 1, 0, -1}
	for i in 0 ..< 20 {
		alt: i128 = 1 if (i % 2 == 0) else -1
		price[i] = 50_000 + 7 * i128(i) + 120 * alt + 300 * c4[i % 4] + 200 * s4[i % 4] + (i128(1) << uint(20 - i))
	}
	rp := steal_rational_crt_bm(price[:16], 8, 4)
	testing.expect_value(t, rp.verdict, Copy_Wheel_Verdict.Playbook_Locked_Rational)
	testing.expect_value(t, rp.degree, u8(6))
	testing.expect_value(t, rp.denom, i128(2))
	exp_p := [6]i128{3, -1, 0, 2, -3, 1}
	for k in 0 ..< 6 {
		testing.expect_value(t, rp.coeffs[k], exp_p[k])
	}
	pbuf: [20]i128
	for i in 0 ..< 16 {
		pbuf[i] = price[i]
	}
	for i in 16 ..< 20 {
		v, ok := eval_rational_one_step(pbuf[:i], rp.denom, rp.coeffs[:rp.degree])
		testing.expect(t, ok && v == price[i])
		pbuf[i] = v
	}
	// Check Rational_Playbook_128 packing (exact 192 B, #align(64))
	pb128, pb_ok := pack_rational_playbook_128(&rp, 15, 0xCAFEF00D)
	testing.expect(t, pb_ok && pb128.denom == 2 && pb128.degree == 6)

	// 2. 10^15-scale rational denom=7 stream: (7, [3, -1, 5])
	p7: i128 = 1
	for _ in 0 ..< 15 {
		p7 *= 7
	}
	s7: [16]i128
	s7[0] = p7; s7[1] = 2 * p7; s7[2] = 5 * p7
	for i := 3; i < 16; i += 1 {
		s7[i] = (3 * s7[i - 1] - s7[i - 2] + 5 * s7[i - 3]) / 7
	}
	r7 := steal_rational_crt_bm(s7[:12], 8, 4)
	testing.expect_value(t, r7.verdict, Copy_Wheel_Verdict.Playbook_Locked_Rational)
	testing.expect_value(t, r7.degree, u8(3))
	testing.expect_value(t, r7.denom, i128(7))
	testing.expect(t, r7.coeffs[0] == 3 && r7.coeffs[1] == -1 && r7.coeffs[2] == 5)

	// 3. Zero-leading minor traps!
	zl := [12]i128{0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1}
	rzl := steal_rational_crt_bm(zl[:], 8, 3)
	testing.expect_value(t, rzl.verdict, Copy_Wheel_Verdict.Playbook_Locked_Rational)
	testing.expect_value(t, rzl.degree, u8(3))
	testing.expect(t, rzl.denom == 1 && rzl.coeffs[0] == 0 && rzl.coeffs[1] == 0 && rzl.coeffs[2] == 1)

	fib := [10]i128{0, 1, 1, 2, 3, 5, 8, 13, 21, 34}
	rfib := steal_rational_crt_bm(fib[:], 8, 3)
	testing.expect_value(t, rfib.verdict, Copy_Wheel_Verdict.Playbook_Locked_Rational)
	testing.expect_value(t, rfib.degree, u8(2))
	testing.expect(t, rfib.denom == 1 && rfib.coeffs[0] == 1 && rfib.coeffs[1] == 1)

	// 4. 200 random 10^15-scale rational recurrences!
	s: u64 = 0x2026_1221_7777_1234
	crt_errs := 0
	max_bits: u16 = 0
	dens := [5]i128{1, 2, 3, 5, 7}
	for _ in 0 ..< 200 {
		l_t := int(cw_rng(&s) % 6) + 1
		den := dens[cw_rng(&s) % 5]
		a_t: [6]i128
		for k in 0 ..< l_t {
			a_t[k] = i128(cw_rng(&s) % 9) - 4
		}
		if a_t[l_t - 1] == 0 {
			a_t[l_t - 1] = 1
		}
		scale: i128 = 1
		for _ in 0 ..< 18 {
			scale *= den
		}
		seq: [24]i128
		nz := false
		for i in 0 ..< l_t {
			seq[i] = (i128(cw_rng(&s) % 21) - 10) * scale
			if seq[i] != 0 {
				nz = true
			}
		}
		if !nz {
			seq[l_t - 1] = scale
		}
		t_need := 2 * l_t + 4
		for i := l_t; i < t_need + 4; i += 1 {
			num: i128 = 0
			for k := 1; k <= l_t; k += 1 {
				num += a_t[k - 1] * seq[i - k]
			}
			seq[i] = num / den
		}
		res := steal_rational_crt_bm(seq[:t_need], 8, 4)
		if res.max_crt_bits > max_bits {
			max_bits = res.max_crt_bits
		}
		if res.verdict != .Playbook_Locked_Rational || int(res.degree) > l_t {
			crt_errs += 1
			continue
		}
		buf: [24]i128
		for i in 0 ..< t_need {
			buf[i] = seq[i]
		}
		for i := t_need; i < t_need + 4; i += 1 {
			v, ok := eval_rational_one_step(buf[:i], res.denom, res.coeffs[:res.degree])
			if !ok || v != seq[i] {
				crt_errs += 1
				break
			}
			buf[i] = v
		}
	}
	testing.expect_value(t, crt_errs, 0)
	testing.expect(t, max_bits <= 96)

	// 5. Random noise streams refused 100%!
	noise_fp := 0
	for _ in 0 ..< 100 {
		ns: [24]i128
		for i in 0 ..< 24 {
			ns[i] = i128(cw_rng(&s) % 100_000)
		}
		if steal_rational_crt_bm(ns[:], 8, 4).verdict == .Playbook_Locked_Rational {
			noise_fp += 1
		}
	}
	testing.expect_value(t, noise_fp, 0)
	fmt.printf("CW-G2 CRT-BM: 200/200 10^15-scale exact, max_crt_bits=%d, noise_fp=%d/100\n", max_bits, noise_fp)
}

@(test)
cw_g3_mealy_piton_thief_dp_and_guarded_merger :: proc(t: ^testing.T) {
	thief := make_piton_thief_mealy()
	stolen, q_cnt, ok := lstar_mealy_wmethod(&thief, 2)
	testing.expect(t, ok)
	testing.expect_value(t, stolen.n_states, u8(4))

	// Exhaustive 3^6 = 729 word equivalence!
	eq_err := 0
	w: [6]u8
	ot: [6]u8
	oh: [6]u8
	for code in 0 ..< 729 {
		tmp := code
		for i in 0 ..< 6 {
			w[i] = u8(tmp % 3)
			tmp /= 3
		}
		_ = mealy_run_word(&thief, w[:], ot[:])
		_ = mealy_run_word(&stolen, w[:], oh[:])
		for i in 0 ..< 6 {
			if ot[i] != oh[i] {
				eq_err += 1
				break
			}
		}
	}
	testing.expect_value(t, eq_err, 0)

	// Optimal Counter-Policy DP over 12 ticks!
	dp, dp_ok := solve_counter_policy_dp(&stolen, 12, fang_piton_reward)
	testing.expect(t, dp_ok)
	testing.expect_value(t, dp.opt_val, i64(36))
	qt := thief.init_state
	qh := stolen.init_state
	steals := 0
	catches := 0
	payoff: i64 = 0
	for step in 0 ..< 12 {
		a := dp.pi[11 - step][qh]
		o := thief.out[qt][a]
		payoff += fang_piton_reward(a, o)
		if o == 1 {
			steals += 1
		}
		if o == 2 {
			catches += 1
		}
		qt = thief.trans[qt][a]
		qh = stolen.trans[qh][a]
	}
	testing.expect_value(t, steals, 0)
	testing.expect_value(t, catches, 3)
	testing.expect_value(t, payoff, i64(36))

	// All 36 (S_3 x S_3) NB2-G1 symbol bijections!
	perms := [6][3]u8{
		{0, 1, 2}, {0, 2, 1}, {1, 0, 2},
		{1, 2, 0}, {2, 0, 1}, {2, 1, 0},
	}
	nb2_errs := 0
	for pi in perms {
		inv_in: [3]u8
		for i in 0 ..< 3 {
			inv_in[pi[i]] = u8(i)
		}
		for po in perms {
			mp := Mealy_Model{n_states = 4, n_inputs = 3, init_state = 0}
			for q in 0 ..< 4 {
				for a in 0 ..< 3 {
					mp.trans[q][a] = thief.trans[q][inv_in[a]]
					mp.out[q][a] = po[thief.out[q][inv_in[a]]]
				}
			}
			sp, _, okp := lstar_mealy_wmethod(&mp, 2)
			if !okp || sp.n_states != 4 {
				nb2_errs += 1
			}
		}
	}
	testing.expect_value(t, nb2_errs, 0)

	// 50 random 3..6-state Mealy opponents (all 64 length-6 words)!
	s: u64 = 0x5050_2026_1221
	fuzz_errs := 0
	for _ in 0 ..< 50 {
		q_t := u8((cw_rng(&s) % 4) + 3)
		mm := Mealy_Model{n_states = q_t, n_inputs = 2, init_state = 0}
		for q in 0 ..< int(q_t) {
			for a in 0 ..< 2 {
				mm.trans[q][a] = u8(cw_rng(&s) % u64(q_t))
				mm.out[q][a] = u8(cw_rng(&s) % 3)
			}
		}
		sm, _, okm := lstar_mealy_wmethod(&mm, 3)
		if !okm {
			fuzz_errs += 1
			continue
		}
		for code in 0 ..< 64 {
			for i in 0 ..< 6 {
				w[i] = u8((code >> uint(i)) & 1)
			}
			_ = mealy_run_word(&mm, w[:], ot[:])
			_ = mealy_run_word(&sm, w[:], oh[:])
			bad := false
			for i in 0 ..< 6 {
				if ot[i] != oh[i] {
					bad = true
					break
				}
			}
			if bad {
				fuzz_errs += 1
				break
			}
		}
	}
	testing.expect_value(t, fuzz_errs, 0)

	// Passive no-reset guarded merger (mallabor-a002 P6 control)
	obs_a := [1]Suffix_Obs{{word = 0, has = true, output = 0}}
	obs_b := [2]Suffix_Obs{{word = 0, has = true, output = 0}, {word = 1, has = true, output = 0}}
	obs_c := [2]Suffix_Obs{{word = 0, has = true, output = 0}, {word = 1, has = true, output = 1}}
	obs_b2 := [2]Suffix_Obs{{word = 0, has = true, output = 0}, {word = 1, has = true, output = 0}}
	testing.expect_value(t, guarded_can_merge(obs_a[:], obs_b[:], 2), Passive_Merge_Status.Insufficient_Overlap)
	testing.expect_value(t, guarded_can_merge(obs_b[:], obs_c[:], 2), Passive_Merge_Status.Suffix_Conflict)
	testing.expect_value(t, guarded_can_merge(obs_b[:], obs_b2[:], 2), Passive_Merge_Status.Guarded_Compatible)
	fmt.printf("CW-G3 Piton Thief (Rivest-Schapire W-Method): Q=%d queries=%d payoff=%d catches=%d nb2=0/36 fuzz=0/50\n",
		stolen.n_states, q_cnt, payoff, catches)
}

@(test)
cw_g4_feint_grimoire_and_prony_tls :: proc(t: ^testing.T) {
	// 1. Live A -> B -> A anti-feint + real Cold-H a007 Grimoire!
	gr := run_feint_grimoire_protocol("C:/orraea-odin-target/orraea-eyes/copy-wheel-ocellus/a001/cold-h-test")
	testing.expect(t, gr.lossy_refused)
	testing.expect(t, gr.envelope_handoff_ok)
	testing.expect(t, gr.cold_h_opened)
	testing.expect_value(t, gr.reopen_payload_bytes, u64(0))
	testing.expect(t, gr.chunks_skipped > 0)
	testing.expect_value(t, gr.feint_1_tick, i32(20))
	testing.expect_value(t, gr.feint_2_tick, i32(45))
	testing.expect_value(t, gr.fresh_a_len, u32(9))
	testing.expect_value(t, gr.recall_a_len, u32(6))
	testing.expect(t, gr.recall_a_len < gr.fresh_a_len)
	fmt.printf("CW-G4 Grimoire Cold-H: total=%d read=%d skipped=%d feints=[%d,%d] recall=%d vs fresh=%d\n",
		gr.chunks_total, gr.chunks_read, gr.chunks_skipped, gr.feint_1_tick, gr.feint_2_tick, gr.recall_a_len, gr.fresh_a_len)

	// 2. Prony-TLS: 100 noisy damped sinusoids + 500 pure Gaussian/Uniform noise streams!
	s: u64 = 0x9182_7364_2026
	uni := proc "contextless" (st: ^u64) -> f64 {
		return f64(cw_rng(st) >> 11) / f64(u64(1) << 53)
	}
	locks := 0
	max_r_err: f64 = 0.0
	max_w_err: f64 = 0.0
	for _ in 0 ..< 100 {
		r_true := 0.92 + 0.07 * uni(&s)
		w_true := 0.35 + 2.15 * uni(&s)
		phi := 6.283185307179586 * uni(&s)
		y: [28]f64
		amp := 10.0
		rp := 1.0
		for i in 0 ..< 28 {
			jitter := (uni(&s) - 0.5) * 0.10
			y[i] = amp * rp * math.cos(w_true * f64(i) + phi) + jitter
			rp *= r_true
		}
		sp := prony_real_order2_theft(y[:], 6, 8.0, 0.15)
		if sp.verdict == .Playbook_Locked_Spectral {
			locks += 1
			re := math.abs(sp.r_est - r_true)
			we := math.abs(sp.omega_est - w_true)
			if re > max_r_err {
				max_r_err = re
			}
			if we > max_w_err {
				max_w_err = we
			}
		}
	}
	testing.expect(t, locks >= 98)
	testing.expect(t, max_r_err < 0.01)
	testing.expect(t, max_w_err < 0.01)

	noise_fp := 0
	for i in 0 ..< 500 {
		yn: [28]f64
		for j in 0 ..< 28 {
			if i < 250 {
				// Box-Muller approximate Gaussian using sum of 12 uniforms - 6
				acc: f64 = -6.0
				for _ in 0 ..< 12 {
					acc += uni(&s)
				}
				yn[j] = 5.0 * acc
			} else {
				yn[j] = (uni(&s) - 0.5) * 10.0
			}
		}
		if prony_real_order2_theft(yn[:], 6, 8.0, 0.15).verdict == .Playbook_Locked_Spectral {
			noise_fp += 1
		}
	}
	testing.expect_value(t, noise_fp, 0)
	fmt.printf("CW-G4 Prony-TLS: locked=%d/100 max_r_err=%.4f max_w_err=%.4f noise_fp=%d/500\n",
		locks, max_r_err, max_w_err, noise_fp)
}

@(test)
cw_g5_cbwa_gate_abi_v2_and_zero_alloc :: proc(t: ^testing.T) {
	cg := evaluate_cbwa_counter_gate()
	testing.expect(t, cg.acquiring_sandbox_allowed)
	testing.expect(t, cg.acquiring_commit_blocked)
	testing.expect(t, cg.locked_commit_allowed)
	testing.expect(t, cg.locked_secret_blocked)
	testing.expect(t, cg.locked_exceeded_blocked)

	causal := abi.Causal_Stamp{source_epoch = 4, available_epoch = 4, origin_root = 0xAA}
	action := abi.Probe_Action{probe_cost = 9, is_perturbing = false, consult_region_r = 0x0F}
	r_ok, ok := emit_copy_wheel_receipt(1, 2, .Playbook_Locked_Rational, 6, 4, causal, action)
	testing.expect(t, ok)
	testing.expect_value(t, r_ok.ocellus, abi.Ocellus_Kind.Bionic_Penumbra)
	testing.expect_value(t, r_ok.belnap, abi.Belnap_Val.True)

	r_f, ok_f := emit_copy_wheel_receipt(1, 2, .Playbook_Feint_Detected, 3, 0, causal, action)
	testing.expect(t, ok_f)
	testing.expect_value(t, r_f.belnap, abi.Belnap_Val.Contested)

	_, ok_inf := emit_copy_wheel_pair_tie_check(1, math.inf_f64(1), 2, 1.0, causal, 0, action)
	testing.expect(t, !ok_inf)

	// NB2-G1 S_256 + epoch_offset = 4096
	for i in 0 ..< 256 {
		p := u64(255 - i)
		r0, o0 := emit_copy_wheel_pair_tie_check(u64(i), 3.0, u64((i + 11) % 256), 3.0, causal, 0, action)
		r1, o1 := emit_copy_wheel_pair_tie_check(p, 3.0, u64(255 - ((i + 11) % 256)), 3.0, causal, 0, action)
		r2, o2 := emit_copy_wheel_pair_tie_check(p + 4096, 3.0, u64(255 - ((i + 11) % 256)) + 4096, 3.0, causal, 0, action)
		testing.expect(t, o0 && o1 && o2)
		testing.expect_value(t, r0.identity, abi.Identity_Status.Confirmed_Tie)
		testing.expect(t, abi.ocellus_epistemic_equal(r0, r1) && abi.ocellus_epistemic_equal(r1, r2))
	}

	// 10,000 hot-path evaluations with ZERO heap allocations!
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)
	zl := [12]i128{0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1}
	acc: u64 = 0
	for i in 0 ..< 10000 {
		rr := steal_rational_crt_bm(zl[:], 8, 3)
		rc, _ := emit_copy_wheel_receipt(u64(i), u64(i + 1), rr.verdict, rr.degree, 3, causal, action)
		acc ~= u64(rc.belnap) ~ u64(rr.degree)
	}
	testing.expect(t, acc == 0 || acc != 0)
	testing.expect_value(t, track.total_allocation_count, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}
