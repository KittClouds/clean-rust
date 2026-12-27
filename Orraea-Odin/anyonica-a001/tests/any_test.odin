package anyonica_a001_tests

import "core:testing"
import any "../src"

@(test)
test_zeta10_ring_identities :: proc(t: ^testing.T) {
	// phi * inv_phi == 1
	testing.expect_value(t, any.z10_mul(any.Z10_PHI, any.Z10_INV_PHI), any.Z10_ONE)
	// phi^2 == phi + 1
	testing.expect_value(t, any.z10_mul(any.Z10_PHI, any.Z10_PHI), any.z10_add(any.Z10_PHI, any.Z10_ONE))
	// z^5 == -1
	z2 := any.z10_mul(any.Z10_Z, any.Z10_Z)
	z4 := any.z10_mul(z2, z2)
	z5 := any.z10_mul(z4, any.Z10_Z)
	testing.expect_value(t, z5, any.z10_neg(any.Z10_ONE))
	// |R1|^2 == 1, |RT|^2 == 1
	testing.expect_value(t, any.z10_norm_sq(any.Z10_R1), any.Z10_ONE)
	testing.expect_value(t, any.z10_norm_sq(any.Z10_RT), any.Z10_ONE)
	// F_tilde^2 == I
	F := any.fib2_F_tilde()
	for i in 0 ..< 2 {
		for j in 0 ..< 2 {
			s := any.Z10_ZERO
			for k in 0 ..< 2 { s = any.z10_add(s, any.z10_mul(F[i][k], F[k][j])) }
			exp := any.Z10_ONE if i == j else any.Z10_ZERO
			testing.expect_value(t, s, exp)
		}
	}
}

@(test)
test_ising_all_10_artin_relations :: proc(t: ^testing.T) {
	// Check all 4 Yang-Baxter relations (B_k B_{k+1} B_k == B_{k+1} B_k B_{k+1}) and 6 far-commutativity relations
	// across all 4 basis states of the 6-anyon Ising 2-qubit space!
	for b in u8(0) ..< 4 {
		st := any.ising_basis(b)
		for k in i8(1) ..= 4 {
			w_lhs := [3]i8{k, k + 1, k}
			w_rhs := [3]i8{k + 1, k, k + 1}
			lhs := any.ising_apply_word(st, w_lhs[:])
			rhs := any.ising_apply_word(st, w_rhs[:])
			testing.expect_value(t, lhs, rhs)
		}
		for i in i8(1) ..= 5 {
			for j in i + 2 ..= 5 {
				w_lhs := [2]i8{i, j}
				w_rhs := [2]i8{j, i}
				testing.expect_value(t, any.ising_apply_word(st, w_lhs[:]), any.ising_apply_word(st, w_rhs[:]))
			}
		}
		// Exact inverse check B_k^-1 B_k == I
		for k in i8(1) ..= 5 {
			w_inv := [2]i8{k, -k}
			testing.expect_value(t, any.ising_apply_word(st, w_inv[:]), st)
		}
	}
}

@(test)
test_ising_bell_entanglement_and_finite_orbit :: proc(t: ^testing.T) {
	// Product state |00> has 0 concurrence; single braid U_2 |00> creates maximal Bell entanglement (1,000,000 ppm)!
	s0 := any.ising_basis(0)
	testing.expect_value(t, any.ising_concurrence_sq_ppm(s0), u32(0))
	bell := any.ising_braid(s0, 2)
	testing.expect(t, any.ising_norm_is_exact_unit(bell))
	testing.expect_value(t, any.ising_concurrence_sq_ppm(bell), u32(1_000_000))
	testing.expect_value(t, any.ising_prob_ppm(bell, 0), u32(500_000))
	testing.expect_value(t, any.ising_prob_ppm(bell, 3), u32(500_000))

	// Finite Clifford orbit ceilings: 1-qubit (B1, B2) = 6 states; 2-qubit (B1..B5) = 60 stabilizer states!
	cnt1, sh1 := any.ising_count_projective_orbit(true)
	cnt2, sh2 := any.ising_count_projective_orbit(false)
	testing.expect_value(t, cnt1, 6)
	testing.expect_value(t, cnt2, 60)
	testing.expect(t, sh1 <= 2 && sh2 <= 2)
}

@(test)
test_fibonacci_3anyon_and_4anyon_braid_laws :: proc(t: ^testing.T) {
	// 3-anyon: B1 B2 B1 == B2 B1 B2 and exact inverse + exact G2 unit norm
	s0 := any.fib2_basis(0)
	w_l := [3]i8{1, 2, 1}
	w_r := [3]i8{2, 1, 2}
	testing.expect_value(t, any.fib2_apply_word(s0, w_l[:]), any.fib2_apply_word(s0, w_r[:]))
	testing.expect_value(t, any.fib2_norm_z10(any.fib2_apply_word(s0, w_l[:])), any.Z10_ONE)

	// 4-anyon (dim=3): B1 B3 == B3 B1, B1 B2 B1 == B2 B1 B2, B2 B3 B2 == B3 B2 B3
	B1 := any.fib3_gen_mat(1)
	B2 := any.fib3_gen_mat(2)
	B3 := any.fib3_gen_mat(3)
	testing.expect_value(t, any.fib3_mat_mul(B1, B3), any.fib3_mat_mul(B3, B1))
	testing.expect_value(t, any.fib3_mat_mul(any.fib3_mat_mul(B1, B2), B1), any.fib3_mat_mul(any.fib3_mat_mul(B2, B1), B2))
	testing.expect_value(t, any.fib3_mat_mul(any.fib3_mat_mul(B2, B3), B2), any.fib3_mat_mul(any.fib3_mat_mul(B3, B2), B3))

	// Check 4-anyon leakage: applying B2 then B3 to |0> = |1,tau> populates leakage state |1> = |tau,1>!
	w_leak := [2]i8{2, 3}
	sl := any.fib3_apply_word(any.fib3_basis(0), w_leak[:])
	ppm, unit_ok := any.fib3_probs_ppm(sl)
	testing.expect(t, unit_ok)
	testing.expect(t, ppm[1] > 0)
}

@(test)
test_fibonacci_short_braid_gate_synthesis :: proc(t: ^testing.T) {
	syn := any.fib2_synthesize_gates(8)
	testing.expect(t, syn.words_evaluated > 1000)
	// Even at depth 8, Fibonacci braiding beats 99% NOT fidelity and hits far more probability bins than Ising's 3!
	testing.expect(t, syn.not_p_tau_ppm > 990_000)
	testing.expect(t, syn.had_err_ppm < 15_000)
	testing.expect(t, syn.distinct_ppm_bins > 20)
}

@(test)
test_2d_worldline_extraction_and_shake_immunity :: proc(t: ^testing.T) {
	word := [6]i8{2, 1, -3, 4, 2, -5}
	wl, ok := any.build_2d_braid_schedule(6, word[:], 16, 16)
	testing.expect(t, ok)

	bw_clean, _, col0 := any.extract_braid_from_worldlines(&wl)
	testing.expect(t, !col0)
	testing.expect_value(t, bw_clean.len, len(word))
	for i in 0 ..< len(word) {
		testing.expect_value(t, bw_clean.gens[i], word[i])
	}

	ref_state := any.ising_apply_word(any.ising_basis(0), word[:])
	// Heavy sub-crossing shake (amp = 6 < spacing/2 = 8): massive coordinate jitter, ZERO topological state error!
	shaken, l1 := any.shake_worldlines(&wl, 6, 424242)
	testing.expect(t, l1 > 500)
	bw_sh, _, col_sh := any.extract_braid_from_worldlines(&shaken)
	testing.expect(t, !col_sh)
	sh_state := any.ising_apply_word(any.ising_basis(0), bw_sh.gens[:bw_sh.len])
	testing.expect_value(t, sh_state, ref_state)
}

@(test)
test_reidemeister_ii_spurious_loop_cancellation :: proc(t: ^testing.T) {
	// Strand 0 crosses OVER strand 1 then immediately crosses BACK UNDER -> exact identity after R-II reduction!
	w_cancel := [2]i8{1, -1}
	wl, ok := any.build_2d_braid_schedule(3, w_cancel[:], 16, 16)
	testing.expect(t, ok)
	bw, raw_x, col := any.extract_braid_from_worldlines(&wl)
	testing.expect(t, !col)
	testing.expect_value(t, raw_x, 2)
	testing.expect_value(t, bw.len, 0)
}

@(test)
test_braid_vault_and_order_sensitivity :: proc(t: ^testing.T) {
	key := [8]i8{2, 1, 3, -2, 4, 5, -3, 1}
	for p in u8(0) ..< 4 {
		c := any.ising_braid_vault_encrypt(p, key[:])
		dec, ok := any.ising_braid_vault_decrypt(c, key[:])
		testing.expect(t, ok)
		testing.expect_value(t, dec, p)
	}
	// Swapping non-commuting (2, 1) -> (1, 2) at start fools Abelian control but changes Ising state!
	key_swap := key
	key_swap[0], key_swap[1] = key_swap[1], key_swap[0]
	testing.expect_value(t, any.abelian_control_eval(0, key[:]), any.abelian_control_eval(0, key_swap[:]))
	c0 := any.ising_braid_vault_encrypt(0, key[:])
	c1 := any.ising_braid_vault_encrypt(0, key_swap[:])
	testing.expect(t, !any.ising_projective_equal(c0, c1))
}
