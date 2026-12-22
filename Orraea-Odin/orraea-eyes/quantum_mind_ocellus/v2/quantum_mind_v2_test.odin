package quantum_mind_v2

import "core:fmt"
import "core:mem"
import "core:testing"
import qm "../src"

@(test)
v2_organ1_clifford_transport_orbit :: proc(t: ^testing.T) {
	pm, pm_ops := qm.make_peres_mermin_system()
	circuits := [4][]Clifford_Gate{
		{{.H, 0, 0}, {.S, 1, 0}},
		{{.CNOT, 0, 1}},
		{{.H, 0, 0}, {.CNOT, 0, 1}, {.S, 0, 0}, {.H, 1, 0}},
		{{.CZ, 0, 1}, {.S, 1, 0}, {.H, 0, 0}, {.CNOT, 1, 0}},
	}
	transported: [9]qm.Weyl_Pauli
	for c in circuits {
		transport_pauli_lift(pm_ops[:], c, transported[:])
		chk := qm.verify_pauli_lift(transported[:], pm.rows[:6], pm.rhs[:6])
		testing.expect(t, chk.ok)
	}
	// Also verify 3-qubit Mermin GHZ Star survives 3-qubit Clifford frame transport!
	st, st_ops := qm.make_mermin_ghz_star_system()
	c3 := [5]Clifford_Gate{{.H, 0, 0}, {.CNOT, 0, 1}, {.S, 2, 0}, {.CZ, 1, 2}, {.CNOT, 2, 0}}
	tr3: [10]qm.Weyl_Pauli
	transport_pauli_lift(st_ops[:], c3[:], tr3[:])
	testing.expect(t, qm.verify_pauli_lift(tr3[:], st.rows[:5], st.rhs[:5]).ok)

	// Exhaustive 2-qubit Clifford group homomorphism check (checksum verified in Python!).
	gate_ops := [4]Clifford_Gate{{.H, 0, 0}, {.S, 0, 0}, {.CNOT, 0, 1}, {.CZ, 0, 1}}
	for g in gate_ops {
		gc := [1]Clifford_Gate{g}
		for x1 in u64(0) ..< 4 {
			for z1 in u64(0) ..< 4 {
				a := qm.Weyl_Pauli{x = x1, z = z1, phase = 0}
				ga := apply_clifford_circuit(a, gc[:])
				testing.expect_value(t, qm.weyl_is_hermitian_involution(ga), qm.weyl_is_hermitian_involution(a))
				for x2 in u64(0) ..< 4 {
					for z2 in u64(0) ..< 4 {
						b := qm.Weyl_Pauli{x = x2, z = z2, phase = 0}
						gb := apply_clifford_circuit(b, gc[:])
						testing.expect_value(t, apply_clifford_circuit(qm.weyl_mul(a, b), gc[:]), qm.weyl_mul(ga, gb))
					}
				}
			}
		}
	}
}

@(test)
v2_organ2_stabilizer_tableau_live_measurements :: proc(t: ^testing.T) {
	// 1. Live Peres-Mermin sequential context measurements on |00> and |Phi+> Bell state!
	_, pm_ops := qm.make_peres_mermin_system()
	rng: u64 = 0x2026_1221_dead_beef
	for trial in 0 ..< 50 {
		tab := tableau_init_zero(2) if (trial % 2 == 0) else tableau_prepare_bell_phi_plus()
		// Row 0: IZ, ZI, ZZ (product +I => XOR of outcomes MUST be 0!)
		m0, _ := tableau_measure_pauli(&tab, pm_ops[0], &rng)
		m1, _ := tableau_measure_pauli(&tab, pm_ops[1], &rng)
		m2, d2 := tableau_measure_pauli(&tab, pm_ops[2], &rng)
		testing.expect(t, d2)
		testing.expect_value(t, (m0 ~ m1 ~ m2) & 1, u8(0))
		// Re-measuring compatible observable m2 must be 100% repeatable & deterministic!
		m2_rep, d2_rep := tableau_measure_pauli(&tab, pm_ops[2], &rng)
		testing.expect(t, d2_rep && m2_rep == m2)

		// Column 2: ZZ, XX, YY (product -I => XOR of outcomes MUST be 1!)
		c0, _ := tableau_measure_pauli(&tab, pm_ops[2], &rng)
		c1, _ := tableau_measure_pauli(&tab, pm_ops[5], &rng)
		c2, dc2 := tableau_measure_pauli(&tab, pm_ops[8], &rng)
		testing.expect(t, dc2)
		testing.expect_value(t, (c0 ~ c1 ~ c2) & 1, u8(1))
	}

	// 2. Live 3-qubit GHZ paradox measurement!
	// On |GHZ> = (|000> + |111>)/sqrt(2): XXX=+1 (0), XYY=-1 (1), YXY=-1 (1), YYX=-1 (1).
	ghz_ops := [4]qm.Weyl_Pauli{
		qm.pauli_from_string("XXX"),
		qm.pauli_from_string("XYY"),
		qm.pauli_from_string("YXY"),
		qm.pauli_from_string("YYX"),
	}
	for _ in 0 ..< 25 {
		gt := tableau_prepare_ghz3()
		o0, d0 := tableau_measure_pauli(&gt, ghz_ops[0], &rng)
		o1, d1 := tableau_measure_pauli(&gt, ghz_ops[1], &rng)
		o2, d2 := tableau_measure_pauli(&gt, ghz_ops[2], &rng)
		o3, d3 := tableau_measure_pauli(&gt, ghz_ops[3], &rng)
		testing.expect(t, d0 && d1 && d2 && d3)
		testing.expect_value(t, o0, u8(0))
		testing.expect_value(t, o1, u8(1))
		testing.expect_value(t, o2, u8(1))
		testing.expect_value(t, o3, u8(1))
		testing.expect_value(t, (o0 ~ o1 ~ o2 ~ o3) & 1, u8(1))
	}

	// 3. Verify Bell state |Phi+> has deterministic ZZ=0 and XX=0, and non-commuting X_0 disturbs Z_0!
	bell := tableau_prepare_bell_phi_plus()
	zz_out, zz_det := tableau_measure_pauli(&bell, qm.pauli_from_string("ZZ"), &rng)
	xx_out, xx_det := tableau_measure_pauli(&bell, qm.pauli_from_string("XX"), &rng)
	testing.expect(t, zz_det && xx_det && zz_out == 0 && xx_out == 0)
	_, z0_det_before := tableau_measure_pauli(&bell, qm.pauli_from_string("ZI"), &rng)
	testing.expect(t, !z0_det_before)
	_, z1_det_after := tableau_measure_pauli(&bell, qm.pauli_from_string("IZ"), &rng)
	testing.expect(t, z1_det_after)
	_, x0_det_after_z0 := tableau_measure_pauli(&bell, qm.pauli_from_string("XI"), &rng)
	testing.expect(t, !x0_det_after_z0)
}

@(test)
v2_organ3_qutrit_weyl_and_f3_dual :: proc(t: ^testing.T) {
	// 1. Verify Z_3 * X_3 = omega * X_3 * Z_3 exact commutation failure
	x3 := Weyl_Qutrit{x = 1, z = 0, phase = 0, n_qt = 1}
	z3 := Weyl_Qutrit{x = 0, z = 1, phase = 0, n_qt = 1}
	zx := weyl3_mul(z3, x3)
	xz := weyl3_mul(x3, z3)
	testing.expect_value(t, zx.x, xz.x)
	testing.expect_value(t, zx.z, xz.z)
	testing.expect_value(t, (int(zx.phase) - int(xz.phase) + 3) % 3, 1)
	testing.expect(t, !weyl3_commutes(x3, z3))

	// 2. Verify 2-qutrit non-local commutation: X_3 x X_3 commutes with Z_3 x Z_3^2!
	//    symp = 1*2 + 1*1 = 3 == 0 (mod 3)!!
	xx := Weyl_Qutrit{x = 1 + 3, z = 0, phase = 0, n_qt = 2}
	zz2 := Weyl_Qutrit{x = 0, z = 1 + 6, phase = 0, n_qt = 2}
	testing.expect(t, weyl3_commutes(xx, zz2))

	// 3. Exact F_3 cycle contradiction: A - B = 0, B - C = 0, C - A = 1 (mod 3)
	//    (Invisible to F_2 parity check? NO wait: F_2 solves A+B=0, B+C=0, C+A=1 as UNSAT too,
	//     WHEREAS A + B = 0, B + C = 0, C + A = 1 (mod 3) IS SOLVABLE in F_3: A=2,B=1,C=2 -> 2+1=0, 1+2=0, 2+2=1!)
	A_sat: [3][MAX_F3_VARS]u8
	A_sat[0][0] = 1; A_sat[0][1] = 1
	A_sat[1][1] = 1; A_sat[1][2] = 1
	A_sat[2][0] = 1; A_sat[2][2] = 1
	b_sat := [3]u8{0, 0, 1}
	r_sat := f3_solve_or_dual(A_sat[:], b_sat[:], 3)
	testing.expect(t, r_sat.sat && r_sat.valid_cert)

	A_unsat: [3][MAX_F3_VARS]u8
	A_unsat[0][0] = 1; A_unsat[0][1] = 2 // A - B = 0
	A_unsat[1][1] = 1; A_unsat[1][2] = 2 // B - C = 0
	A_unsat[2][0] = 2; A_unsat[2][2] = 1 // C - A = 1
	b_unsat := [3]u8{0, 0, 1}
	r_unsat := f3_solve_or_dual(A_unsat[:], b_unsat[:], 3)
	testing.expect(t, !r_unsat.sat && r_unsat.valid_cert)
	testing.expect_value(t, r_unsat.dual_y[0], u8(1))
	testing.expect_value(t, r_unsat.dual_y[1], u8(1))
	testing.expect_value(t, r_unsat.dual_y[2], u8(1))
}

@(test)
v2_organ4_and_5_betti_rank_and_hybrid_partition :: proc(t: ^testing.T) {
	// Organ IV: Obstruction Betti-1 rank
	cons := [3]u64{0b011, 0b110, 0b101}
	cons_b := [3]u8{0, 0, 0}
	b_cons, _ := obstruction_betti_rank(cons[:], cons_b[:])
	testing.expect_value(t, b_cons, 0)

	sp := qm.make_specker_triangle_system()
	b_sp, _ := obstruction_betti_rank(sp.rows[:3], sp.rhs[:3])
	testing.expect_value(t, b_sp, 1)

	sh_r := [5]u64{0b0011, 0b0110, 0b0101, 0b1001, 0b1100}
	sh_b := [5]u8{0, 0, 1, 0, 0}
	b_sh, _ := obstruction_betti_rank(sh_r[:], sh_b[:])
	testing.expect_value(t, b_sh, 2)

	pm, _ := qm.make_peres_mermin_system()
	b_pm, _ := obstruction_betti_rank(pm.rows[:6], pm.rhs[:6])
	testing.expect_value(t, b_pm, 1)

	// Organ V: Coupled 12-context heterogeneous tapestry!
	rows12, rhs12 := make_coupled_12ctx_tapestry()
	b_12, _ := obstruction_betti_rank(rows12[:], rhs12[:])
	testing.expect_value(t, b_12, 2)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	rep := hybrid_surgical_partition(rows12[:], rhs12[:])
	testing.expect(t, rep.all_resolved)
	testing.expect_value(t, rep.n_components, u8(3))
	testing.expect_value(t, rep.classical_count, u8(1))
	testing.expect_value(t, rep.quantum_islands, u8(1))
	testing.expect_value(t, rep.super_quantum_scars, u8(1))
	testing.expect_value(t, rep.pure_split_cost, i32(2))
	testing.expect_value(t, rep.total_hybrid_splits, i32(1))
	testing.expect_value(t, track.total_allocation_count, 0)
	fmt.printf("V2 Hybrid 12-ctx: comps=%d (cl=%d q=%d scar=%d) splits(hybrid=%d vs pure=%d) beta1=%d allocs=0\n",
		rep.n_components, rep.classical_count, rep.quantum_islands, rep.super_quantum_scars,
		rep.total_hybrid_splits, rep.pure_split_cost, b_12)
}
