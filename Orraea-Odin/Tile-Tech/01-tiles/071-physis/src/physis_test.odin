package physis

// ============================================================================
// PHYSIS a001 · Verification Test Suite (PH-G0..PH-G6)
// Zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// ============================================================================

import "core:mem"
import "core:testing"

@(test)
test_ph_g0_abi_and_zero_warm_allocs :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Physis_Receipt_64) == 64)
	testing.expect(t, align_of(Physis_Receipt_64) == 64)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	ch := ph_chain_init()
	v := [2]Octava{OCT_ONE, OCT_ZERO}
	sde: i32 = 0
	base := track.total_allocation_count
	for _ in 0..<10000 {
		sde = bs_hadamard(&v, sde)
		v[1] = oct_mul_z(v[1])
		sde = bs_hadamard(&v, sde)
		_ = ph_receipt_emit(&ch, .OCTAVA, .OK_REVERSIBLE, 0, 0, 1, 0, sde, 1)
	}
	testing.expect(t, track.total_allocation_count == base)
	testing.expect(t, len(track.bad_free_array) == 0)
}

@(test)
test_ph_g1_octava_algebra_and_overflow_guards :: proc(t: ^testing.T) {
	// 1. 1,000 exact Z[sqrt(2)] identity and comparator checks
	rng := u64(0x0C7A_7A01)
	for _ in 0..<1000 {
		a := Octava{
			i64(ph_sm64_next(&rng) & 0xFF) - 128,
			i64(ph_sm64_next(&rng) & 0xFF) - 128,
			i64(ph_sm64_next(&rng) & 0xFF) - 128,
			i64(ph_sm64_next(&rng) & 0xFF) - 128,
		}
		b := Octava{
			i64(ph_sm64_next(&rng) & 0xFF) - 128,
			i64(ph_sm64_next(&rng) & 0xFF) - 128,
			i64(ph_sm64_next(&rng) & 0xFF) - 128,
			i64(ph_sm64_next(&rng) & 0xFF) - 128,
		}
		// oct_mul_sqrt2 -> oct_is_div_sqrt2 -> oct_div_sqrt2 roundtrip
		ms := oct_mul_sqrt2(a)
		testing.expect(t, oct_is_div_sqrt2(ms) && oct_eq(oct_div_sqrt2(ms), a))
		// |a * b|^2 == |a|^2 * |b|^2 in Z[sqrt(2)]
		ua, va := oct_norm_sq(a)
		ub, vb := oct_norm_sq(b)
		up, vp := oct_norm_sq(oct_mul(a, b))
		exp_u := ua * ub + ((va * vb) << 1)
		exp_v := ua * vb + va * ub
		testing.expect(t, up == exp_u && vp == exp_v)
		// Antisymmetry of cmp_zsqrt2
		c1 := cmp_zsqrt2(ua, va, ub, vb)
		c2 := cmp_zsqrt2(ub, vb, ua, va)
		testing.expect(t, c1 == -c2)
	}

	// 2. Explicit i64 overflow witness at M = 19,484 vs i128 safe pass
	m := i64(19484)
	u_big := 4 * m * m
	// (8 * m^2)^2 exceeds i64 max (9.22337e18), whereas i128 cmp_zsqrt2 handles it exactly!
	du_i64 := u_big - (-u_big)
	// Confirm signed i64 squaring would wrap negative:
	wrapped := du_i64 * du_i64
	testing.expect(t, wrapped < 0)
	// Confirm i128 comparator returns exact +1 for (u_big, 0) vs (-u_big, 0)
	testing.expect(t, cmp_zsqrt2(u_big, 0, -u_big, 0) == 1)

	// 3. sde = 62 and coeff > SAFE_M_I128 refused fail-closed
	bad_v := [1]Octava{OCT_ONE}
	st62, _, _ := check_state_admissible(bad_v[:], 62)
	testing.expect(t, st62 == .REFUSED_OVERFLOW)
	over_v := [1]Octava{Octava{SAFE_M_I128 + 1, 0, 0, 0}}
	st_ov, _, _ := check_state_admissible(over_v[:], 0)
	testing.expect(t, st_ov == .REFUSED_OVERFLOW)

	// 4. 1,000-layer Clifford loop stays max_sde == 1, max|coeff| == 1
	cv := [2]Octava{OCT_ONE, OCT_ZERO}
	csde: i32 = 0
	max_sde: i32 = 0
	max_c: i64 = 0
	for _ in 0..<1000 {
		csde = bs_hadamard(&cv, csde)
		cv[1] = oct_mul_i(cv[1]) // S gate
		if csde > max_sde { max_sde = csde }
		mc := oct_max_abs_coeff(cv[:])
		if mc > max_c { max_c = mc }
	}
	testing.expect(t, max_sde == 1 && max_c == 1)

	// 5. 50/50 40-layer random non-Clifford (T_odd * H)^40 exact unitarity!
	for seed in 0..<50 {
		r := u64(0x7040 + seed)
		nv := [2]Octava{OCT_ONE, OCT_ZERO}
		nsde: i32 = 0
		for _ in 0..<40 {
			nsde = bs_hadamard(&nv, nsde)
			odd_r := int(((ph_sm64_next(&r) & 3) << 1) | 1)
			nv[1] = oct_mul_z_pow(nv[1], odd_r)
		}
		st, _, _ := check_state_admissible(nv[:], nsde)
		testing.expect(t, st == .OK_REVERSIBLE)
	}
}

@(test)
test_ph_g2_reservoirs_and_closed_lattice :: proc(t: ^testing.T) {
	// 1. Exhaustive 131,072 swap bijections (256 x 256 x 2)
	for r in 0..<256 {
		for e in 0..<256 {
			for g in 0..<2 {
				r1, e1 := reversible_swap_u8(u8(r), u8(e), u8(g))
				r2, e2 := reversible_swap_u8(r1, e1, u8(g))
				testing.expect(t, r2 == u8(r) && e2 == u8(e))
			}
		}
	}

	// 2. Exhaustive 512 selective-capture bijections (16 x 16 x 2, mask = 0b1000)
	for s_val in 0..<16 {
		for e_val in 0..<16 {
			for ob in 0..<2 {
				sr := [2]u8{u8(s_val), 0}
				ot := [2]u8{u8(ob), 0}
				t1, e1, o1, _ := absorptia_step_reversible(sr[:], 0, 1, u8(e_val), 1, ot[:], 0, 0b1000)
				t0, e0, o0 := absorptia_unstep_reversible(sr[:], t1, 1, e1, 1, ot[:], o1, 0b1000)
				testing.expect(t, t0 == 0 && e0 == u8(e_val) && o0 == 0 && sr[0] == u8(s_val) && ot[0] == u8(ob))
			}
		}
	}

	// 3. Closed 32-tick 8x8 BBM and HPP loops
	bbm := run_closed_lattice_loop(&BBM_LUT)
	hpp := run_closed_lattice_loop(&HPP_LUT)
	testing.expect(t, bbm.mass_violations == 0 && bbm.complete_system_rev_ok && bbm.erased_sink_lost_mass == 2)
	testing.expect(t, hpp.mass_violations == 0 && hpp.complete_system_rev_ok && hpp.erased_sink_lost_mass == 2)

	// 4. Destructive refractory & saturation
	ref_rem, cnt := 0, 0
	fires, blocks := 0, 0
	for _ in 0..<8 {
		fbit: u8
		st: Physis_Status
		_, ref_rem, cnt, fbit, st = absorptia_detect_destructive(1, ref_rem, 2, cnt, 3)
		fires += int(fbit)
		if st == .REFRACTORY_BLOCKED { blocks += 1 }
	}
	testing.expect(t, fires == 3 && blocks == 5 && cnt == 3)

	// 5. Full-sink swap-out & empty-reservoir check
	fs := [4]u8{11, 22, 33, 44}
	fo := [4]u8{}
	_, ej, _, stf := absorptia_step_reversible(fs[:], 0, 3, 99, 1, fo[:], 0, 0)
	testing.expect(t, stf == .FULL_SINK && ej == 11 && fs[0] == 99)
	er := [4]u8{}
	_, oe, ste, _ := emissaria_step_reversible(er[:], 0, 3, 0, 1)
	testing.expect(t, ste == .EMPTY_RESERVOIR && oe == 0)
}

@(test)
test_ph_g3_g4_g5_g6 :: proc(t: ^testing.T) {
	// PH-G3: 8/8 MZ octants (Hadamard and B_sym) exact sum == den
	for use_sym in ([2]bool{false, true}) {
		for r in 0..<8 {
			p0u, p0v, p1u, p1v, den := mz_run_octant(use_sym, r)
			testing.expect(t, p0u + p1u == den && p0v + p1v == 0)
			if r == 0 { testing.expect(t, p0u == den && p1u == 0) }
			if r == 4 { testing.expect(t, p0u == 0 && p1u == den) }
		}
	}

	// EV & Zeno
	d0, d1, ab, den := ev_sensor(true)
	testing.expect(t, den == 4 && d0 == 1 && d1 == 1 && ab == 2)
	z0u, z0v, z1u, z1v, _, _, zd := zeno_4cycle(false)
	testing.expect(t, zd == 1 && z0u == 0 && z0v == 0 && z1u == 1 && z1v == 0)
	b0u, b0v, _, _, bau, bav, bd := zeno_4cycle(true)
	testing.expect(t, bd == 64 && b0u == 17 && b0v == 12 && bau == 47 && bav == -12)

	// DFT-8 exact roundtrip & Parseval
	in_d: [8]Octava
	in_d[0] = OCT_ONE; in_d[3] = OCT_I
	mid_d: [8]Octava
	out_d: [8]Octava
	s1 := dft8_octava(&in_d, &mid_d, 1, -1)
	mu, mv := oct_state_total_norm(mid_d[:])
	testing.expect(t, mu == (i64(1) << uint(s1)) && mv == 0)
	s2 := dft8_octava(&mid_d, &out_d, s1, 1)
	testing.expect(t, s2 == 1 && oct_eq(out_d[0], OCT_ONE) && oct_eq(out_d[3], OCT_I))

	// HOM modes & witness dip
	b0, c0, dd0, ok0 := hom_outcome(0)
	b1, c1, dd1, ok1 := hom_outcome(1)
	b2, c2, dd2, ok2 := hom_outcome(2)
	testing.expect(t, ok0 && b0 * 2 == dd0 && c0 * 2 == dd0)
	testing.expect(t, ok1 && b1 == dd1 && c1 == 0)
	testing.expect(t, ok2 && b2 == 0 && c2 == dd2)
	w0c, w0d := hom_witness_dip(0)
	w1c, w1d := hom_witness_dip(1)
	w2c, w2d := hom_witness_dip(2)
	testing.expect(t, w0c == 0 && w0d >= 2)
	testing.expect(t, w1c * 4 == w1d)
	testing.expect(t, w2c * 2 == w2d)

	// PH-G4: Exact 3/4 synthesis, 1/3 Pareto, fault blind spot
	amp0, ss, su, sv, sd := synth_exact_3_4()
	testing.expect(t, ss == 2 && sd == 4 && su == 3 && sv == 0 && oct_eq(amp0, Octava{1, 0, 1, -1}))
	_, _, _, under := synth_one_third_pareto_ok(6)
	testing.expect(t, under)
	ao, af, od0, fd0, pd := phase_flip_blind_spot()
	testing.expect(t, ao == .OK_REVERSIBLE && af == .OK_REVERSIBLE && od0 == pd && fd0 == 0)

	// PH-G5: Decoherence, Eraser, Observer Boundary
	dec := run_decoherence_suite()
	testing.expect(t, dec.all_ok)

	// PH-G6: LHV, Auditor, Causal Cone, Exact Singlet S = 2*sqrt(2)
	mx, cp, cn := lhv_exhaustive_16()
	testing.expect(t, mx == 2 && cp == 8 && cn == 8)
	testing.expect(t, audit_chsh_contract(1000, 0, 1, 0, false) == .REFUSED_COMM_LEAK)
	testing.expect(t, audit_chsh_contract(1000, 5, 0, 0, false) == .REFUSED_SELECTION_BIAS)
	testing.expect(t, audit_chsh_contract(1000, 0, 0, 1, false) == .REFUSED_SETTING_DEP)
	testing.expect(t, !causal_cone_reached(2, 2, 10, 10, 5) && causal_cone_reached(2, 2, 10, 10, 7))
	chsh := run_singlet_chsh()
	testing.expect(t, chsh.s_u == 0 && chsh.s_v == (chsh.s_den << 1) && chsh.no_sig_ok)
}
