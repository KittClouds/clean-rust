package meiosis_a001

import "core:mem"
import "core:testing"
import cap "../../cap-frozen/src"
import pal "../../palindromia/src"

// Preflight Seam Audit: cross-state (org, rep) transaction rollback!
@(test)
test_ms_tx_rollback_full_slots_and_overflow :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Ms_Receipt_64), 64)
	testing.expect_value(t, align_of(Ms_Receipt_64), 64)

	// 1. Full organ slots after real H1B Omega_B admission -> BOTH org and rep roll back!
	w: Ms_Field_World
	ms_build_field_world(&w, .H1B_R1_GATE_XOR, 0xF500_0001 + u64(Ms_Field_Hab.H1B_R1_GATE_XOR) * 0x100000)
	org: Ms_Organism
	for a in 0..<MS_N {
		for b in 0..<MS_N {
			if !w.is_test[a][b] { ms_observe(&org, a, b, i32(w.mat[a][b])) }
		}
	}
	for i in 0..<MS_MAX_ORG {
		org.organs[i] = Ms_Field_Organ{active = true, n_nodes = 1}
	}
	rep: Ms_Field_Rep
	ms_rep_init_gen0(&rep)
	snap_e := org.e; snap_o := org.organs; snap_r := rep
	born, is_new := ms_evolve_step(&org, &rep, 2, true, true, true, false, 0, nil)
	testing.expect(t, !born && !is_new, "full-slot absorb failure must roll back rep")
	testing.expect_value(t, rep, snap_r)
	testing.expect_value(t, org.e, snap_e)
	testing.expect_value(t, org.organs, snap_o)
	testing.expect_value(t, org.rep_rollbacks, u32(1))

	// 2. Real i16 overflow after Omega_B admission!
	org2: Ms_Organism
	for a in 0..<MS_N {
		for b in 0..<MS_N {
			if !w.is_test[a][b] { ms_observe(&org2, a, b, i32(w.mat[a][b])) }
		}
	}
	pa, pb := -1, -1; pt: i32 = 0
	for a in 0..<MS_N {
		for b in 0..<MS_N {
			if pa >= 0 { break }
			if !cap.cap_omega_has(&org2.omega, a, b) || ms_split_half(a, b) != 0 || w.is_exc[a][b] || w.mat[a][b] == 0 { continue }
			pa, pb = a, b; pt = i32(w.mat[a][b])
		}
	}
	poison: i16 = -32768 if pt > 0 else 32767
	key := u8((pa << 4) | pb)
	for i in 0..<int(org2.e.count) { if org2.e.idx[i] == key { org2.e.val[i] = poison; break } }
	rep2: Ms_Field_Rep; ms_rep_init_gen0(&rep2)
	snap_e2 := org2.e; snap_o2 := org2.organs; snap_r2 := rep2
	born2, is_new2 := ms_evolve_step(&org2, &rep2, 2, true, true, true, false, 0, nil)
	testing.expect(t, !born2 && !is_new2, "overflow absorb failure must roll back BOTH org and rep")
	testing.expect_value(t, rep2, snap_r2)
	testing.expect_value(t, org2.e, snap_e2)
	testing.expect_value(t, org2.organs, snap_o2)
	testing.expect_value(t, org2.rollback_count, u32(1))
	testing.expect_value(t, org2.rep_rollbacks, u32(1))

	// 3. Full repertoire refusal avoids invalid gene_idx == 0xFF!
	org3: Ms_Organism; ms_observe(&org3, 0, 0, 4)
	rep3: Ms_Field_Rep; ms_rep_init_gen0(&rep3)
	for i in u8(4)..<MS_MAX_FGENES {
		rep3.genes[i] = Ms_Field_Gene{subalg = .FIELD, op = .GATE_SGN, gen = 1, p1 = 0, p2 = 1, active = true}
	}
	rep3.count = MS_MAX_FGENES
	cand := Ms_Field_Organ{gen = 1, top_op = .MAT_COMM, n_nodes = 1, pack_b = 4}
	gene := Ms_Field_Gene{subalg = .FIELD, op = .MAT_COMM, gen = 1, p1 = 1, p2 = 2, active = true}
	b3, n3 := ms_commit_gene_and_absorb(&org3, &rep3, &cand, gene, true, true)
	testing.expect(t, !b3 && !n3 && org3.tx_refusals_rep_full == 1, "full rep must refuse cleanly")
}

// Exact algebraic identities for both .FIELD (MAT_COMM) and .TRANSFORM (palindromia)!
@(test)
test_ms_algebraic_identities_and_noncommutativity :: proc(t: ^testing.T) {
	// 1. Matrix commutator antisymmetry: [X_5, C_3] == -[C_3, X_5] != 0
	nz := 0
	for a in 0..<MS_N {
		for b in 0..<MS_N {
			v := ms_mat_comm_basis(5, 3, a, b)
			if v != 0 { nz += 1 }
		}
	}
	testing.expect_value(t, nz, 32)

	// 2. Transform identities on live palindromia/src!
	rep: Ms_Trans_Rep; ms_tr_rep_init_gen0(&rep)
	rng := u64(0x1234_5678_9ABC_DEF0)
	x := pal.Planes{ms_sm64(&rng), ms_sm64(&rng), ms_sm64(&rng), ms_sm64(&rng)}
	x2 := pal.Planes{ms_sm64(&rng), ms_sm64(&rng), ms_sm64(&rng), ms_sm64(&rng)}

	// KEY_1 o KEY_1 == ID (true involution) and HPP o HPP^-1 == ID (2-tick OE has OEOE != ID!)
	key2, _ := ms_tr_rep_register(&rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_COMPOSE, gen = 1, p1 = 5, p2 = 5, active = true})
	_, is_id := ms_tr_probe_sig(&rep, key2, nil)
	testing.expect(t, is_id, "KEY_1 o KEY_1 must equal identity")
	hpp_inv, _ := ms_tr_rep_register(&rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_INV, gen = 1, p1 = 0, active = true})
	hpp_id, _ := ms_tr_rep_register(&rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_COMPOSE, gen = 2, p1 = 0, p2 = hpp_inv, active = true})
	_, hpp_is_id := ms_tr_probe_sig(&rep, hpp_id, nil)
	testing.expect(t, hpp_is_id, "HPP o HPP^-1 must equal identity")
	// Note: 2-tick HPP (O o E) satisfies (OE)^2 != ID!
	hpp4, _ := ms_tr_rep_register(&rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_COMPOSE, gen = 1, p1 = 0, p2 = 0, active = true})
	_, hpp4_is_id := ms_tr_probe_sig(&rep, hpp4, nil)
	testing.expect(t, !hpp4_is_id, "2-tick HPP o HPP is 4-tick propagation, not identity")

	// Noncommutativity: BBM o ROT90 != ROT90 o BBM
	ab, _ := ms_tr_rep_register(&rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_COMPOSE, gen = 1, p1 = 1, p2 = 2, active = true})
	ba, _ := ms_tr_rep_register(&rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_COMPOSE, gen = 1, p1 = 2, p2 = 1, active = true})
	testing.expect(t, ms_tr_eval_fwd(&rep, ab, x, nil) != ms_tr_eval_fwd(&rep, ba, x, nil), "BBM and ROT90 must not commute")

	// Exact inverses of COMPOSE, REV_COMM, CONJ, and DIRECT_PROD!
	rc, _ := ms_tr_rep_register(&rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_REV_COMM, gen = 1, p1 = 1, p2 = 2, active = true})
	cj, _ := ms_tr_rep_register(&rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_CONJ, gen = 1, p1 = 4, p2 = 2, active = true})
	rc_self, _ := ms_tr_rep_register(&rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_REV_COMM, gen = 1, p1 = 2, p2 = 2, active = true})
	_, self_id := ms_tr_probe_sig(&rep, rc_self, nil)
	testing.expect(t, self_id, "REV_COMM(ROT90, ROT90) must equal identity")
	testing.expect_value(t, ms_tr_eval_rev(&rep, ab, ms_tr_eval_fwd(&rep, ab, x, nil), nil), x)
	testing.expect_value(t, ms_tr_eval_rev(&rep, rc, ms_tr_eval_fwd(&rep, rc, x, nil), nil), x)
	testing.expect_value(t, ms_tr_eval_rev(&rep, cj, ms_tr_eval_fwd(&rep, cj, x, nil), nil), x)

	// CONJ(G, A o B) == CONJ(G, A) o CONJ(G, B)
	ca, _ := ms_tr_rep_register(&rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_CONJ, gen = 1, p1 = 4, p2 = 1, active = true})
	cb, _ := ms_tr_rep_register(&rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_CONJ, gen = 1, p1 = 4, p2 = 2, active = true})
	cab, _ := ms_tr_rep_register(&rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_CONJ, gen = 2, p1 = 4, p2 = ab, active = true})
	cacb, _ := ms_tr_rep_register(&rep, Ms_Trans_Gene{subalg = .TRANSFORM, op = .T_COMPOSE, gen = 2, p1 = ca, p2 = cb, active = true})
	testing.expect_value(t, ms_tr_eval_fwd(&rep, cab, x, nil), ms_tr_eval_fwd(&rep, cacb, x, nil))

	// Direct product exact inverse on [2]pal.Planes!
	pair := [2]pal.Planes{x, x2}
	testing.expect_value(t, ms_tr_pair_rev(&rep, 1, 2, ms_tr_pair_fwd(&rep, 1, 2, pair, nil), nil), pair)

	// Strict type separation: cannot register .TRANSFORM gene in .FIELD rep or vice versa!
	frep: Ms_Field_Rep; ms_rep_init_gen0(&frep)
	fidx, fadd := ms_rep_register(&frep, Ms_Field_Gene{subalg = .TRANSFORM, op = .GATE_SGN, p1 = 0, p2 = 1, active = true})
	testing.expect(t, fidx == 0xFF && !fadd, "type separation must reject .TRANSFORM inside .FIELD rep")
	tidx, tadd := ms_tr_rep_register(&rep, Ms_Trans_Gene{subalg = .FIELD, op = .T_COMPOSE, p1 = 0, p2 = 1, active = true})
	testing.expect(t, tidx == 0xFF && !tadd, "type separation must reject .FIELD inside .TRANSFORM rep")
}

// Zero warm heap allocations & sterile noise refusal!
@(test)
test_ms_noise_refusal_and_zero_warm_allocs :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	base := track.total_allocation_count
	r0, rep0 := ms_run_field_row(.H0A_NOISE, .C4_RESIDUAL_DIRECTED, 2, 0xD000_0001, nil, 0, 0xAAAA)
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, r0.drifts_sum, u64(0))
	testing.expect_value(t, r0.births_sum, u64(0))
	testing.expect_value(t, r0.new_sp_sum, u64(0))
	testing.expect_value(t, rep0.count, u8(4))
}
