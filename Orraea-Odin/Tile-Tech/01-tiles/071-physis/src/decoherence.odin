package physis

// ============================================================================
// PHYSIS a001 · Environmental Decoherence, Quantum Eraser & Observer Boundary
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// Classical exact integer algebraic simulation only.
// ============================================================================

apply_H_qubit :: proc "contextless" (vec: []Octava, sde: i32, q: int) -> i32 {
	bit := 1 << uint(q)
	for x in 0..<len(vec) {
		if (x & bit) == 0 {
			a := vec[x]
			b := vec[x | bit]
			vec[x] = oct_add(a, b)
			vec[x | bit] = oct_sub(a, b)
		}
	}
	return sde_reduce(vec, sde + 1)
}

apply_Rz_octant :: proc "contextless" (vec: []Octava, sde: i32, q: int, octant_r: int) -> i32 {
	bit := 1 << uint(q)
	for idx in 0..<len(vec) {
		if (idx & bit) != 0 {
			vec[idx] = oct_mul_z_pow(vec[idx], octant_r)
		}
	}
	return sde
}

apply_CNOT :: proc "contextless" (vec: []Octava, sde: i32, ctrl, targ: int) -> i32 {
	cb := 1 << uint(ctrl)
	tb := 1 << uint(targ)
	for x in 0..<len(vec) {
		if (x & cb) != 0 && (x & tb) == 0 {
			partner := x ~ tb
			vec[x], vec[partner] = vec[partner], vec[x]
		}
	}
	return sde
}

apply_X_qubit :: proc "contextless" (vec: []Octava, sde: i32, q: int) -> i32 {
	bit := 1 << uint(q)
	for x in 0..<len(vec) {
		if (x & bit) == 0 {
			partner := x | bit
			vec[x], vec[partner] = vec[partner], vec[x]
		}
	}
	return sde
}

// Exact partial trace marginal intensity of System qubit 0 (bit 0).
sys_marginals_qubit0 :: proc "contextless" (vec: []Octava, sde: i32) -> (u0, v0, u1, v1, den: i64) {
	for idx in 0..<len(vec) {
		u, v := oct_norm_sq(vec[idx])
		if (idx & 1) == 0 {
			u0 += u; v0 += v
		} else {
			u1 += u; v1 += v
		}
	}
	den = i64(1) << uint(sde)
	return u0, v0, u1, v1, den
}

// Exact conditional intensity of System qubit 0 given Env qubit 1 == env_bit_val (2-qubit state).
conditional_sys_given_env :: proc "contextless" (vec: ^[4]Octava, sde: i32, env_bit_val: int) -> (u0, v0, u1, v1, den: i64) {
	i0 := (env_bit_val << 1) | 0
	i1 := (env_bit_val << 1) | 1
	u0, v0 = oct_norm_sq(vec[i0])
	u1, v1 = oct_norm_sq(vec[i1])
	den = i64(1) << uint(sde)
	return u0, v0, u1, v1, den
}

Decoherence_Report :: struct {
	en1_common_ok:        bool,
	en2_decohered_ok:     bool,
	en3_subsys_only_ok:   bool,
	en3_env_only_ok:      bool,
	en3_joint_rev_ok:     bool,
	en4_eraser_plus_ok:   bool,
	en4_eraser_minus_ok:  bool,
	en4_marginal_ok:      bool,
	en5_obs_retained_ok:  bool,
	en5_full_seo_rev_ok:  bool,
	all_ok:               bool,
}

run_decoherence_suite :: proc "contextless" () -> (rep: Decoherence_Report) {
	// Prepare H_S |0_S, 0_E>
	base: [4]Octava
	base[0] = OCT_ONE
	s_base := apply_H_qubit(base[:], 0, 0)

	// EN1: Common environment unitary I_S (x) (H_E * X_E) preserves V = 1!
	st1 := base; s1 := s_base
	s1 = apply_X_qubit(st1[:], s1, 1)
	s1 = apply_H_qubit(st1[:], s1, 1)
	s1 = apply_H_qubit(st1[:], s1, 0)
	u0, v0, u1, v1, d := sys_marginals_qubit0(st1[:], s1)
	rep.en1_common_ok = (u0 == d && v0 == 0 && u1 == 0 && v1 == 0)

	// EN2: Path-conditioned CNOT(S -> E) decoheres to 1/2, 1/2!
	ent := base; s_ent := s_base
	s_ent = apply_CNOT(ent[:], s_ent, 0, 1)
	dec := ent; s_dec := s_ent
	s_dec = apply_H_qubit(dec[:], s_dec, 0)
	u0, v0, u1, v1, d = sys_marginals_qubit0(dec[:], s_dec)
	rep.en2_decohered_ok = (u0 == (d >> 1) && u1 == (d >> 1) && v0 == 0 && v1 == 0)
	rep.en3_subsys_only_ok = rep.en2_decohered_ok

	// EN3b: Environment-only X_E stays 1/2, 1/2!
	eo := ent; s_eo := s_ent
	s_eo = apply_X_qubit(eo[:], s_eo, 1)
	s_eo = apply_H_qubit(eo[:], s_eo, 0)
	u0, v0, u1, v1, d = sys_marginals_qubit0(eo[:], s_eo)
	rep.en3_env_only_ok = (u0 == (d >> 1) && u1 == (d >> 1) && v0 == 0 && v1 == 0)

	// EN3c: Complete joint reversal restores 1/1!
	jr := ent; s_jr := s_ent
	s_jr = apply_CNOT(jr[:], s_jr, 0, 1)
	s_jr = apply_H_qubit(jr[:], s_jr, 0)
	u0, v0, u1, v1, d = sys_marginals_qubit0(jr[:], s_jr)
	rep.en3_joint_rev_ok = (u0 == d && v0 == 0 && u1 == 0 && v1 == 0)

	// EN4: X-basis quantum eraser
	er := dec; s_er := s_dec
	s_er = apply_H_qubit(er[:], s_er, 1)
	cp0, cpv0, cp1, cpv1, de := conditional_sys_given_env(&er, s_er, 0)
	cm0, cmv0, cm1, cmv1, _  := conditional_sys_given_env(&er, s_er, 1)
	mu0, mv0, mu1, mv1, _    := sys_marginals_qubit0(er[:], s_er)
	rep.en4_eraser_plus_ok  = (cp0 == (de >> 1) && cp1 == 0 && cpv0 == 0 && cpv1 == 0)
	rep.en4_eraser_minus_ok = (cm0 == 0 && cm1 == (de >> 1) && cmv0 == 0 && cmv1 == 0)
	rep.en4_marginal_ok     = (mu0 == (de >> 1) && mu1 == (de >> 1) && mv0 == 0 && mv1 == 0)

	// EN5: 3-qubit S + E + O observer-memory retention vs complete S+E+O reversal
	st3: [8]Octava
	st3[0] = OCT_ONE
	s3 := apply_H_qubit(st3[:], 0, 0)
	s3 = apply_CNOT(st3[:], s3, 0, 1)
	s3 = apply_CNOT(st3[:], s3, 1, 2)

	ret := st3; s_ret := s3
	s_ret = apply_CNOT(ret[:], s_ret, 0, 1)
	s_ret = apply_H_qubit(ret[:], s_ret, 0)
	u0, v0, u1, v1, d = sys_marginals_qubit0(ret[:], s_ret)
	rep.en5_obs_retained_ok = (u0 == (d >> 1) && u1 == (d >> 1) && v0 == 0 && v1 == 0)

	all3 := st3; s_all := s3
	s_all = apply_CNOT(all3[:], s_all, 1, 2)
	s_all = apply_CNOT(all3[:], s_all, 0, 1)
	s_all = apply_H_qubit(all3[:], s_all, 0)
	u0, v0, u1, v1, d = sys_marginals_qubit0(all3[:], s_all)
	rep.en5_full_seo_rev_ok = (u0 == d && v0 == 0 && u1 == 0 && v1 == 0)

	rep.all_ok = (rep.en1_common_ok && rep.en2_decohered_ok && rep.en3_subsys_only_ok &&
		rep.en3_env_only_ok && rep.en3_joint_rev_ok && rep.en4_eraser_plus_ok &&
		rep.en4_eraser_minus_ok && rep.en4_marginal_ok && rep.en5_obs_retained_ok &&
		rep.en5_full_seo_rev_ok)
	return rep
}
