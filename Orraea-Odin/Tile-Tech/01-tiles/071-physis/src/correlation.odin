package physis

// ============================================================================
// PHYSIS a001 · Distributed Correlations, Causal Cone & Bell/CHSH Auditing
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// Classical exact algebraic computation; NO claims of FTL nonlocality.
// ============================================================================

// Exhaustive verification of all 16 deterministic LHV strategies (max |S| == 2).
lhv_exhaustive_16 :: proc "contextless" () -> (max_abs: int, count_pos2: int, count_neg2: int) {
	for mask in 0..<16 {
		a0 := 1 if (mask & 1) != 0 else -1
		a1 := 1 if (mask & 2) != 0 else -1
		b0 := 1 if (mask & 4) != 0 else -1
		b1 := 1 if (mask & 8) != 0 else -1
		s := a0 * b0 + a0 * b1 + a1 * b0 - a1 * b1
		sa := -s if s < 0 else s
		if sa > max_abs { max_abs = sa }
		if s == 2 { count_pos2 += 1 }
		if s == -2 { count_neg2 += 1 }
	}
	return max_abs, count_pos2, count_neg2
}

// Bell contract auditor: separates communication leak, selection bias, and setting dependence.
audit_chsh_contract :: proc "contextless" (
	n_total_prepared: int,
	n_dropped: int,
	comm_events: int,
	setting_leak_events: int,
	is_joint_sim: bool,
) -> Physis_Status {
	_ = n_total_prepared
	if comm_events > 0 { return .REFUSED_COMM_LEAK }
	if n_dropped > 0 { return .REFUSED_SELECTION_BIAS }
	if setting_leak_events > 0 { return .REFUSED_SETTING_DEP }
	if is_joint_sim { return .OK_JOINT_SIM }
	return .OK_REVERSIBLE
}

// 16x16 periodic Margolus L_inf causal cone check: d_inf <= ticks + 1.
causal_cone_reached :: proc "contextless" (x_src, y_src, x_dst, y_dst, ticks: int) -> bool {
	dx := x_dst - x_src if x_dst >= x_src else x_src - x_dst
	dy := y_dst - y_src if y_dst >= y_src else y_src - y_dst
	if dx > 8 { dx = 16 - dx }
	if dy > 8 { dy = 16 - dy }
	d_inf := dx if dx >= dy else dy
	return d_inf <= ticks + 1
}

// Rotate qubit q into equatorial basis |+_r>, |-_r> using Rz(-r) then H_q.
epr_measure_in_xy_angle :: proc "contextless" (vec: ^[4]Octava, sde: i32, q: int, octant_r: int) -> i32 {
	s1 := apply_Rz_octant(vec[:], sde, q, (-octant_r) & 7)
	return apply_H_qubit(vec[:], s1, q)
}

// Exact correlator E(a, b) = P(00) + P(11) - P(01) - P(10) = (u + v*sqrt(2)) / den.
epr_exact_correlator :: proc "contextless" (orig: ^[4]Octava, orig_sde: i32, r_alice, r_bob: int) -> (eu, ev, den: i64, mA0, mA1, mB0, mB1: i64) {
	v := orig^
	s := epr_measure_in_xy_angle(&v, orig_sde, 0, r_alice)
	s = epr_measure_in_xy_angle(&v, s, 1, r_bob)
	u00, _ := oct_norm_sq(v[0])
	u01, _ := oct_norm_sq(v[1])
	u10, _ := oct_norm_sq(v[2])
	u11, _ := oct_norm_sq(v[3])
	_, v00 := oct_norm_sq(v[0])
	_, v01 := oct_norm_sq(v[1])
	_, v10 := oct_norm_sq(v[2])
	_, v11 := oct_norm_sq(v[3])
	eu = u00 + u11 - u01 - u10
	ev = v00 + v11 - v01 - v10
	den = i64(1) << uint(s)
	mA0 = u00 + u10
	mA1 = u01 + u11
	mB0 = u00 + u01
	mB1 = u10 + u11
	return eu, ev, den, mA0, mA1, mB0, mB1
}

// Full CHSH evaluation on exact OCTAVA singlet |Psi-> at equatorial angles (4,1), (4,7), (6,1), (6,7).
// Also performs 65,536-shot exact zero-float Born sampling (16,384 per setting).
CHSH_Report :: struct {
	s_u:               i64,
	s_v:               i64,
	s_den:             i64,
	no_sig_ok:         bool,
	same_minus_diff:   [4]i64, // exact counts (same - diff) out of 16,384
	alice_a0_counts:   [4]i64, // out of 16,384
	s_emp_num:         i64,    // sum of same_minus_diff with CHSH signs (divide by 16384 in oracle)
}

run_singlet_chsh :: proc "contextless" (seed: u64 = 0x2026_1224) -> (rep: CHSH_Report) {
	singlet: [4]Octava
	s0 := emit_octava_bell_pair(3, &singlet) // |Psi-> = (|01> - |10>)/sqrt(2)
	ra_list := [4]int{4, 4, 6, 6}
	rb_list := [4]int{1, 7, 1, 7}

	eus: [4]i64
	evs: [4]i64
	dens: [4]i64
	max_den: i64 = 1
	rep.no_sig_ok = true
	rot_vecs: [4][4]Octava
	rot_sdes: [4]i32

	for i in 0..<4 {
		eu, ev, d, ma0, ma1, mb0, mb1 := epr_exact_correlator(&singlet, s0, ra_list[i], rb_list[i])
		eus[i] = eu; evs[i] = ev; dens[i] = d
		if d > max_den { max_den = d }
		half := d >> 1
		if ma0 != half || ma1 != half || mb0 != half || mb1 != half {
			rep.no_sig_ok = false
		}
		rv := singlet
		rs := epr_measure_in_xy_angle(&rv, s0, 0, ra_list[i])
		rs = epr_measure_in_xy_angle(&rv, rs, 1, rb_list[i])
		rot_vecs[i] = rv
		rot_sdes[i] = rs
	}

	// Align all 4 correlators to max_den using bit shifts only (zero division!)
	scale_pow2 :: proc "contextless" (x, cur_d, tgt_d: i64) -> i64 {
		v := x
		cd := cur_d
		for cd < tgt_d {
			v <<= 1
			cd <<= 1
		}
		return v
	}
	su0 := scale_pow2(eus[0], dens[0], max_den)
	su1 := scale_pow2(eus[1], dens[1], max_den)
	su2 := scale_pow2(eus[2], dens[2], max_den)
	su3 := scale_pow2(eus[3], dens[3], max_den)
	sv0 := scale_pow2(evs[0], dens[0], max_den)
	sv1 := scale_pow2(evs[1], dens[1], max_den)
	sv2 := scale_pow2(evs[2], dens[2], max_den)
	sv3 := scale_pow2(evs[3], dens[3], max_den)

	rep.s_u = su0 + su1 + su2 - su3
	rep.s_v = sv0 + sv1 + sv2 - sv3
	rep.s_den = max_den

	// 65,536-shot exact zero-float Born sampling (16,384 shots per setting)
	rng := seed
	for i in 0..<4 {
		same: i64 = 0
		diff: i64 = 0
		a0_cnt: i64 = 0
		for _ in 0..<16384 {
			rv := ph_sm64_next(&rng)
			idx := born_sample_exact(rot_vecs[i][:], rot_sdes[i], rv)
			a_bit := idx & 1
			b_bit := (idx >> 1) & 1
			if a_bit == 0 { a0_cnt += 1 }
			if a_bit == b_bit { same += 1 } else { diff += 1 }
		}
		rep.same_minus_diff[i] = same - diff
		rep.alice_a0_counts[i] = a0_cnt
	}
	rep.s_emp_num = rep.same_minus_diff[0] + rep.same_minus_diff[1] + rep.same_minus_diff[2] - rep.same_minus_diff[3]
	return rep
}
