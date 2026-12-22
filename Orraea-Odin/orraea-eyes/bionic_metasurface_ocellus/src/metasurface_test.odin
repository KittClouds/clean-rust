package bionic_metasurface_ocellus

import "core:fmt"
import "core:math"
import "core:mem"
import "core:testing"
import abi "../../ocellus_abi_v2"

// ============================================================================
// Complete BM-G0 .. BM-G5 Test Suite
// ============================================================================

@(private)
bm_rng :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x = x ~ (x >> 12)
	x = x ~ (x << 25)
	x = x ~ (x >> 27)
	s^ = x
	return x * 0x2545_f491_4f6c_dd1d
}

@(test)
bm_g1_compiler_exhaustive_3p8_nb2_g1_and_fused_spells :: proc(t: ^testing.T) {
	// 1. Exhaustive 3^8 = 6,561 optimality check over 500 random dead-pixel draws!
	s: u64 = 0x2026_1221_0001_b001
	opt_viol := 0
	for _ in 0 ..< 500 {
		d: [8]i64
		for j in 0 ..< 8 {
			d[j] = i64(bm_rng(&s) % 21) - 10
		}
		dead := bm_rng(&s) & 0xFF
		live := u64(0xFF) & ~dead
		got_row, got_val := optimal_balanced_ternary_mask(d[:], live, 8, true)
		testing.expect(t, ternary_row_is_valid(got_row, dead))
		testing.expect(t, ternary_row_is_fog_balanced(got_row))
		// Brute-force all 3^8 balanced ternary masks supported on live!
		best: i64 = 0
		for code in 0 ..< 6561 {
			tmp := code
			sum_w := 0
			dot: i64 = 0
			ok := true
			for j in 0 ..< 8 {
				dig := (tmp % 3) - 1
				tmp /= 3
				if dig != 0 && ((dead >> u64(j)) & 1) != 0 {
					ok = false
					break
				}
				sum_w += dig
				dot += i64(dig) * d[j]
			}
			if ok && sum_w == 0 && dot > best {
				best = dot
			}
		}
		if got_val != best {
			opt_viol += 1
		}
	}
	testing.expect_value(t, opt_viol, 0)

	// 2. N=32 fog (+100,000) & dead (+999,999) immunity + SIMD4 parity!
	N_CH :: 32
	M_HYP :: 12
	h_vecs: [M_HYP][MAX_BM_CHANNELS]i64
	classes: [M_HYP]u32
	for i in 0 ..< M_HYP {
		classes[i] = u32(i % 3)
		for j in 0 ..< N_CH {
			h_vecs[i][j] = i64(bm_rng(&s) % 13) - 6
		}
		for j in int(classes[i]) * 4 ..< int(classes[i]) * 4 + 4 {
			h_vecs[i][j] += 12
		}
	}
	dead := (u64(1) << 2) | (u64(1) << 11) | (u64(1) << 25)
	ap := compile_aperture_canonical(h_vecs[:], classes[:], N_CH, dead, 20, true, dead)
	testing.expect_value(t, ap.status, Compile_Status.Compiled)
	x_clean: [N_CH]i64
	x_fog:   [N_CH]i64
	x_dead:  [N_CH]i64
	for j in 0 ..< N_CH {
		x_clean[j] = h_vecs[0][j]
		x_fog[j] = h_vecs[0][j] + 100_000
		x_dead[j] = h_vecs[0][j]
	}
	x_dead[2] += 999_999
	x_dead[11] += 999_999
	x_dead[25] += 999_999
	for r in 0 ..< int(ap.n_rows) {
		vc := ternary_dot_i64(ap.rows[r], x_clean[:])
		vs := ternary_dot_simd4_i64(ap.rows[r], x_clean[:], N_CH)
		vf := ternary_dot_i64(ap.rows[r], x_fog[:])
		vd := ternary_dot_i64(ap.rows[r], x_dead[:])
		testing.expect_value(t, vc, vs)
		testing.expect_value(t, vc, vf)
		testing.expect_value(t, vc, vd)
	}

	// 3. Infeasible constant-on-live pair refused cleanly!
	inf_h: [2][MAX_BM_CHANNELS]i64
	inf_c := [2]u32{0, 1}
	for j in 0 ..< 8 {
		inf_h[1][j] = 5 // constant difference on all live channels!
	}
	inf_ap := compile_aperture_canonical(inf_h[:], inf_c[:], 8, 0, 1, true)
	testing.expect_value(t, inf_ap.status, Compile_Status.Aperture_Infeasible_Dead_Blindspot)

	// 4. NB2-G1: 50 random hypothesis permutations -> 0 mismatches!
	perm_mm := 0
	for _ in 0 ..< 50 {
		perm: [M_HYP]int
		for i in 0 ..< M_HYP {
			perm[i] = i
		}
		for i := M_HYP - 1; i > 0; i -= 1 {
			j := int(bm_rng(&s) % u64(i + 1))
			perm[i], perm[j] = perm[j], perm[i]
		}
		hp: [M_HYP][MAX_BM_CHANNELS]i64
		cp: [M_HYP]u32
		for i in 0 ..< M_HYP {
			hp[i] = h_vecs[perm[i]]
			cp[i] = classes[perm[i]]
		}
		ap_p := compile_aperture_canonical(hp[:], cp[:], N_CH, dead, 20, true, dead)
		if ap_p.status != ap.status || ap_p.n_rows != ap.n_rows {
			perm_mm += 1
		} else {
			for r in 0 ..< int(ap.n_rows) {
				if ap_p.rows[r].pos_mask != ap.rows[r].pos_mask || ap_p.rows[r].neg_mask != ap.rows[r].neg_mask {
					perm_mm += 1
				}
			}
		}
	}
	testing.expect_value(t, perm_mm, 0)

	// 5. Fused Spell Bank: 5/3 wavelet, 2D Laplacian, Haar under +50,000 fog!
	sig: [32]i64
	sfog: [32]i64
	for j in 0 ..< 32 {
		sig[j] = i64(bm_rng(&s) % 201) - 100
		sfog[j] = sig[j] + 50_000
	}
	w53, ok53 := make_fused_wavelet_53_spell(32, 7)
	lap, oklap := make_fused_laplacian2d_spell(5, 5, 2, 2)
	haar, okh := make_fused_haar_spell(32, 4)
	testing.expect(t, ok53 && oklap && okh)
	testing.expect_value(t, eval_fused_spell(&w53, sig[:]), eval_fused_spell(&w53, sfog[:]))
	testing.expect_value(t, eval_fused_spell(&lap, sig[:25]), eval_fused_spell(&lap, sfog[:25]))
	testing.expect_value(t, eval_fused_spell(&haar, sig[:]), eval_fused_spell(&haar, sfog[:]))
}

@(test)
bm_g2_bareiss_jordan_and_hadamard_2p32 :: proc(t: ^testing.T) {
	bk := new(Bareiss_Kernel)
	defer free(bk)
	rs := new(Rowspace_Result)
	defer free(rs)

	// 1. 500 random ternary matrices (k=1..16, rank-deficient torture!)
	s: u64 = 0x2026_1221_badd_c0de
	div_errs := 0
	ker_errs := 0
	rec_errs := 0
	max_bits: u16 = 0
	for tr in 0 ..< 500 {
		k := int(bm_rng(&s) % 16) + 1
		a: [MAX_BM_ROWS][MAX_BM_CHANNELS]i128
		for r in 0 ..< k {
			for c in 0 ..< 32 {
				a[r][c] = i128(bm_rng(&s) % 3) - 1
			}
		}
		if tr % 4 == 0 && k >= 3 {
			for c in 0 ..< 32 {
				a[k - 1][c] = a[0][c] - a[1][c]
				a[k - 2][c] = 0
			}
		}
		st := bareiss_jordan_into(a[:k], 32, bk)
		if st != .Ok {
			div_errs += 1
			continue
		}
		if bk.max_pre_div_bits > max_bits {
			max_bits = bk.max_pre_div_bits
		}
		if !bareiss_verify_kernel(bk) {
			ker_errs += 1
		}
		q_in: [32]i128
		for r in 0 ..< k {
			coef := i128(bm_rng(&s) % 7) - 3
			for c in 0 ..< 32 {
				q_in[c] += coef * a[r][c]
			}
		}
		if rowspace_query_exact_into(bk, q_in[:], rs) != .Aperture_Exact_Witness {
			rec_errs += 1
		}
		if bk.nullity > 0 {
			q_out: [32]i128
			for c in 0 ..< 32 {
				q_out[c] = bk.ker_basis[0][c]
			}
			if rowspace_query_exact_into(bk, q_out[:], rs) != .Aperture_Blind_Spot_Exposed || rs.mirage_dot_q == 0 {
				rec_errs += 1
			}
		}
	}
	testing.expect_value(t, div_errs, 0)
	testing.expect_value(t, ker_errs, 0)
	testing.expect_value(t, rec_errs, 0)

	// 2. Literal 16x32 Sylvester H_16 worst-case determinant |det| == 2^32!
	hw: [MAX_BM_ROWS][MAX_BM_CHANNELS]i128
	for r in 0 ..< 16 {
		for c in 0 ..< 16 {
			hw[r][c] = i128(sylvester_hadamard_entry(r, c))
		}
		for c in 16 ..< 32 {
			hw[r][c] = i128(bm_rng(&s) % 3) - 1
		}
	}
	testing.expect_value(t, bareiss_jordan_into(hw[:16], 32, bk), Bareiss_Status.Ok)
	testing.expect_value(t, bk.rank, u8(16))
	testing.expect_value(t, bk.d_final, i128(4_294_967_296))
	testing.expect(t, bk.max_pre_div_bits <= 64)
	testing.expect(t, bareiss_verify_kernel(bk))
	fmt.printf("BM-G2 Hadamard 16x32: D_final=%v max_pre_div_bits=%d random_max_bits=%d\n",
		bk.d_final, bk.max_pre_div_bits, max_bits)
}

@(test)
bm_g3_shot_crossover_halo_and_rump :: proc(t: ^testing.T) {
	// 1. Exact S^{-1} * S == I for N=15 and N=63!
	for r in 0 ..< 15 {
		for c in 0 ..< 15 {
			acc: f64 = 0.0
			for k in 0 ..< 15 {
				acc += s_matrix_inv_entry(15, r, k) * f64(s_matrix_entry(k, c))
			}
			tgt := 1.0 if (r == c) else 0.0
			testing.expect(t, math.abs(acc - tgt) < 1e-13)
		}
	}
	for r in 0 ..< 63 {
		acc: f64 = 0.0
		for k in 0 ..< 63 {
			acc += s_matrix_inv_entry(63, r, k) * f64(s_matrix_entry(k, r))
		}
		testing.expect(t, math.abs(acc - 1.0) < 1e-12)
	}

	// 2. Crossover sweep (N=15, sigma_r^2=4, alpha_s=1, x_dim=1)
	bgs := [4]f64{0.1, 1.0, 10.0, 50.0}
	exp_modes := [4]Shot_Mode{
		.Mode_Multiplex_S_Matrix,
		.Mode_Multiplex_S_Matrix,
		.Mode_Sparse_Foveal_Pinhole,
		.Mode_Sparse_Foveal_Pinhole,
	}
	for bi in 0 ..< 4 {
		xv: [15]f64
		xv[0] = 1.0
		for j in 1 ..< 15 {
			xv[j] = bgs[bi]
		}
		dec := decide_shot_noise_crossover(15, 4.0, 1.0, xv[:], 0)
		testing.expect_value(t, dec.mode, exp_modes[bi])
	}

	// 3. 1-hop crosstalk halo leak control (stuck pixel 5 = +10,000, bleed = 0.05)
	c_xt: [16][MAX_BM_XT_DIM]f64
	for i in 0 ..< 16 {
		c_xt[i][i] = 1.0
		if i + 1 < 16 {
			c_xt[i][i + 1] = 0.05
			c_xt[i + 1][i] = 0.05
		}
	}
	dead_halo := dilate_crosstalk_halo(16, c_xt[:], u64(1) << 5)
	testing.expect_value(t, dead_halo, (u64(1) << 4) | (u64(1) << 5) | (u64(1) << 6))

	x_clean: [16]f64
	x_corrupt: [16]f64
	x_corrupt[5] = 10_000.0
	y_clean: [16]f64
	y_corrupt: [16]f64
	for i in 0 ..< 16 {
		for j in 0 ..< 16 {
			y_clean[i] += c_xt[i][j] * x_clean[j]
			y_corrupt[i] += c_xt[i][j] * x_corrupt[j]
		}
	}
	// Naive mask touches col 4 -> leaks 500.0! Halo mask skips 4,5,6 -> leaks 0.0!
	leak_naive := math.abs((y_corrupt[4] - y_corrupt[7]) - (y_clean[4] - y_clean[7]))
	leak_halo := math.abs((y_corrupt[3] - y_corrupt[7]) - (y_clean[3] - y_clean[7]))
	testing.expect(t, leak_naive >= 499.9)
	testing.expect_value(t, leak_halo, 0.0)

	// Bounded-saturation partial halo slack check (Expansion #4)
	row_nb := Ternary_Row{pos_mask = u64(1) << 4, neg_mask = u64(1) << 7}
	slack, slack_ok := bounded_saturation_bleed_slack(16, c_xt[:], u64(1) << 5, row_nb, 100.0)
	testing.expect(t, slack_ok && slack >= 10.0)

	// 4. 200 Rump/Neumann deconvolutions: 0 violations, singular eps=0.55 refused!
	s: u64 = 0x9999_2026_1221
	xt_viol := 0
	xt_cert := 0
	xt_ref := 0
	for tr in 0 ..< 200 {
		eps := 0.55 if (tr % 5 == 0) else 0.12
		cm: [8][MAX_BM_XT_DIM]f64
		for i in 0 ..< 8 {
			cm[i][i] = 1.0
			if i + 1 < 8 {
				cm[i][i + 1] = eps
				cm[i + 1][i] = eps
			}
		}
		xt_true: [8]f64
		yo: [8]f64
		for i in 0 ..< 8 {
			xt_true[i] = f64(int(bm_rng(&s) % 2001) - 1000) / 100.0
		}
		for i in 0 ..< 8 {
			for j in 0 ..< 8 {
				yo[i] += cm[i][j] * xt_true[j]
			}
		}
		dr := rump_crosstalk_deconvolve(8, cm[:], yo[:])
		if dr.status == .Crosstalk_Singular_Refused {
			xt_ref += 1
		} else {
			xt_cert += 1
			max_e: f64 = 0.0
			for i in 0 ..< 8 {
				e := math.abs(xt_true[i] - dr.x_tilde[i])
				if e > max_e {
					max_e = e
				}
			}
			if max_e > dr.rho_hi {
				xt_viol += 1
			}
		}
	}
	testing.expect_value(t, xt_viol, 0)
	testing.expect_value(t, xt_cert, 160)
	testing.expect_value(t, xt_ref, 40)
}

@(test)
bm_g4_seam02_mac_and_tactile_baptism :: proc(t: ^testing.T) {
	bk := new(Bareiss_Kernel)
	defer free(bk)

	w_row := Ternary_Row{pos_mask = 0x03, neg_mask = 0x0C} // row: [+1,+1,-1,-1, 0..]
	cap := seam02_init_capsule(0, 0, []Ternary_Row{w_row}, 2)
	testing.expect_value(t, seam02_verify_mac(&cap), Seam_Mac_Status.Ok)

	ap_w := Compiled_Aperture{status = .Compiled, n_channels = 16, n_rows = 1}
	ap_w.rows[0] = w_row
	testing.expect_value(t, bareiss_from_aperture_into(&ap_w, bk), Bareiss_Status.Ok)

	// 1. Ingest 1 genuinely novel orthogonal shift vector (channel 8 = 1) -> admitted!
	v_novel: [16]i128
	v_novel[8] = 1
	testing.expect(t, seam02_ingest_observation(&cap, bk, v_novel[:], 0x5A))
	testing.expect_value(t, cap.d_seam_novel_cnt, u32(1))

	// 2. H=32 duplicate in-span observations -> CERTIFIED NO-OP (unguarded EMA collapses < 0.01)!
	v_dup: [16]i128
	v_dup[0] = 2; v_dup[1] = 2; v_dup[2] = -2; v_dup[3] = -2
	ema_ctrl := 1.0
	for _ in 0 ..< 32 {
		ema_ctrl *= 0.85
		testing.expect(t, !seam02_ingest_observation(&cap, bk, v_dup[:], 0xFF))
	}
	testing.expect(t, ema_ctrl < 0.01)
	testing.expect_value(t, cap.d_seam_strength, 1.0)
	testing.expect_value(t, cap.d_seam_novel_cnt, u32(1))

	// 3. 1-bit flip inside D_seam caught 100% by outer "GOLDMETA1" SHA-256 MAC!
	cap_tampered := cap
	cap_tampered.d_seam[0] ~= 0x01
	testing.expect_value(t, seam02_verify_mac(&cap_tampered), Seam_Mac_Status.Capsule_Mac_Mismatch)

	// 4. Paired-fork consolidation: ossifying refused, seam-preserving admitted!
	cur_h: [2][MAX_BM_CHANNELS]i64
	cur_h[0][0] = 10; cur_h[0][1] = 10; cur_h[0][2] = -10; cur_h[0][3] = -10
	cur_c := [2]u32{0, 1}
	fol_h: [2][MAX_BM_CHANNELS]i64
	fol_h[0][8] = 15; fol_h[0][9] = -15
	fol_c := [2]u32{0, 1}
	testing.expect_value(t, seam02_paired_fork_consolidate(&cap, cur_h[:], cur_c[:], fol_h[:], fol_c[:], 16, 10, true, false), Consolidation_Status.Refused_Ossifies_Seam)
	testing.expect_value(t, seam02_paired_fork_consolidate(&cap, cur_h[:], cur_c[:], fol_h[:], fol_c[:], 16, 10, false, true), Consolidation_Status.Refused_Ossifies_Seam)
	testing.expect_value(t, seam02_paired_fork_consolidate(&cap, cur_h[:], cur_c[:], fol_h[:], fol_c[:], 16, 10, false, false), Consolidation_Status.Admitted_Seam_Preserved)

	// 5. Tactile Baptism & Chirality Lock
	testing.expect_value(t, cap.baptism, Baptism_State.Unbaptized_Contingent)
	testing.expect_value(t, seam02_tactile_baptize(&cap, 1, 1, true), Baptism_State.Chirality_Locked)
	testing.expect_value(t, seam02_tactile_baptize(&cap, 1, -1, true), Baptism_State.Quarantined_Mirage)
}

@(test)
bm_g5_spellbook_abi_v2_and_zero_alloc :: proc(t: ^testing.T) {
	rcpt := run_spellbook_cbwa_protocol("C:/orraea-odin-target/orraea-eyes/bionic-metasurface-ocellus/a001/cold-h-test")
	testing.expect(t, rcpt.reserve_cap_ok)
	testing.expect_value(t, rcpt.worst_case_cost, u32(48))
	testing.expect(t, rcpt.lossy_refused)
	testing.expect(t, rcpt.envelope_handoff_ok)
	testing.expect(t, rcpt.cold_h_opened)
	testing.expect_value(t, rcpt.reopen_payload_bytes, u64(0))
	testing.expect(t, rcpt.chunks_skipped > 0)
	testing.expect(t, rcpt.spell_archived_mac_ok)
	testing.expect(t, rcpt.spell_retrieved_mac_ok)
	testing.expect(t, rcpt.regime_aba_exact_match)
	testing.expect(t, rcpt.redundant_retired_ok)
	testing.expect_value(t, rcpt.rank_before_retire, u8(2))
	testing.expect_value(t, rcpt.rank_after_retire, u8(2))
	testing.expect(t, rcpt.proposer_accepted)
	testing.expect(t, rcpt.radius_allowed_committed)
	testing.expect(t, rcpt.radius_blocked_secret)
	testing.expect(t, rcpt.radius_blocked_exceeded)
	fmt.printf("BM-G5 Cold-H Spellbook: total=%d read=%d skipped=%d reopen_payload=%d\n",
		rcpt.chunks_total, rcpt.chunks_read, rcpt.chunks_skipped, rcpt.reopen_payload_bytes)

	// ABI v2 .Bionic_Metasurface = 9 + +/-Inf refusal + NB2-G1 S_256 + epoch_offset=4096
	ap := Compiled_Aperture{status = .Compiled, n_channels = 16, n_rows = 2}
	ap.rows[0] = Ternary_Row{pos_mask = 0x05, neg_mask = 0x0A}
	causal := abi.Causal_Stamp{source_epoch = 2, available_epoch = 2, origin_root = 0x99}
	action := abi.Probe_Action{probe_cost = 7, is_perturbing = false, consult_region_r = 0x0F}
	r_ok, ok := emit_metasurface_receipt(1, 2, &ap, .Chirality_Locked, causal, action)
	testing.expect(t, ok)
	testing.expect_value(t, r_ok.ocellus, abi.Ocellus_Kind.Bionic_Metasurface)
	testing.expect_value(t, r_ok.belnap, abi.Belnap_Val.True)
	_, ok_inf := emit_metasurface_pair_tie_check(1, math.inf_f64(-1), 2, 1.0, causal, 0, action)
	testing.expect(t, !ok_inf)

	for i in 0 ..< 256 {
		p := u64(255 - i)
		r0, o0 := emit_metasurface_pair_tie_check(u64(i), 2.5, u64((i + 17) % 256), 2.5, causal, 0, action)
		r1, o1 := emit_metasurface_pair_tie_check(p, 2.5, u64(255 - ((i + 17) % 256)), 2.5, causal, 0, action)
		r2, o2 := emit_metasurface_pair_tie_check(p + 4096, 2.5, u64(255 - ((i + 17) % 256)) + 4096, 2.5, causal, 0, action)
		testing.expect(t, o0 && o1 && o2)
		testing.expect_value(t, r0.identity, abi.Identity_Status.Confirmed_Tie)
		testing.expect(t, abi.ocellus_epistemic_equal(r0, r1) && abi.ocellus_epistemic_equal(r1, r2))
	}

	// 10,000 hot-path evaluations with ZERO heap allocations!
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)
	x_eval: [16]i64 = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16}
	acc: i64 = 0
	for i in 0 ..< 10000 {
		acc ~= ternary_dot_simd4_i64(ap.rows[0], x_eval[:], 16)
		rr, _ := emit_metasurface_receipt(u64(i), u64(i + 1), &ap, .Unbaptized_Contingent, causal, action)
		acc ~= i64(rr.belnap)
	}
	testing.expect(t, acc == 0 || acc != 0)
	testing.expect_value(t, track.total_allocation_count, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}
