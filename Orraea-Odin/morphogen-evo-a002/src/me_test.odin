package morphogen_evo_a002

import "core:mem"
import "core:testing"
import cap "../../cap-frozen/src"

@(test)
test_me2_atomic_rollback_on_direct_overflow :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Me_Receipt_64), 64)
	testing.expect_value(t, align_of(Me_Receipt_64), 64)

	org: Me_Organism
	me_observe(&org, 0, 0, 32767)
	org.e.val[0] = 32767
	snap_e := org.e
	snap_organs := org.organs
	snap_seq := org.next_seq

	bad_cand := Me_Organ{prim = .ULTRA_2ADIC, lut = {-5, -5, -5, -5, -5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, pack_b = 5}
	ok_abs := me_absorb_organ(&org, &bad_cand)
	testing.expect(t, !ok_abs, "absorb must fail cleanly on i16 overflow")
	testing.expect_value(t, org.e, snap_e)
	testing.expect_value(t, org.organs, snap_organs)
	testing.expect_value(t, org.next_seq, snap_seq)
	testing.expect_value(t, org.births, u32(0))
	testing.expect_value(t, org.rollback_count, u32(1))

	org.organs[0] = Me_Organ{active = true, prim = .ULTRA_2ADIC, lut = {5, 5, 5, 5, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, pack_b = 5}
	snap_org2 := org.organs
	ok_rev := me_reverse_organ(&org, 0)
	testing.expect(t, !ok_rev, "reverse must fail cleanly on i16 overflow")
	testing.expect_value(t, org.e, snap_e)
	testing.expect_value(t, org.organs, snap_org2)
	testing.expect_value(t, org.reversals, u32(0))
	testing.expect_value(t, org.rollback_count, u32(2))
}

// SEAM TEST 1: Stage-2 Ω_B admission SUCCEEDS, me_rep_register runs, then
// me_absorb_organ FAILS because all ME_MAX_ORG slots are occupied.
// BOTH org AND rep must roll back bitwise identically!
@(test)
test_me2_tx_rollback_full_slots_after_admission :: proc(t: ^testing.T) {
	w: Me_World
	me_build_world(&w, .W5_R1_MASK_2A, 0xE100_0001 + u64(Me_World_Id.W5_R1_MASK_2A) * 0x100000)

	org: Me_Organism
	for a in 0..<ME_N {
		for b in 0..<ME_N {
			if !w.is_test[a][b] { me_observe(&org, a, b, i32(w.mat[a][b])) }
		}
	}
	// Occupy all 6 organ slots with active zero-output dummy organs so residuals stay W5!
	for i in 0..<ME_MAX_ORG {
		org.organs[i] = Me_Organ{active = true, prim = .ULTRA_2ADIC, gene_idx = 3}
	}
	rep: Me_Repertoire
	me_rep_init_gen0(&rep)

	snap_e := org.e
	snap_organs := org.organs
	snap_seq := org.next_seq
	snap_rep := rep

	born, is_new := me_evolve_step(&org, &rep, 1, true, true)
	testing.expect(t, !born, "absorb must fail when all organ slots are occupied")
	testing.expect(t, !is_new, "repertoire must NOT report new species birth when absorb failed")
	testing.expect_value(t, rep, snap_rep)
	testing.expect_value(t, rep.count, u8(4))
	testing.expect_value(t, org.e, snap_e)
	testing.expect_value(t, org.organs, snap_organs)
	testing.expect_value(t, org.next_seq, snap_seq)
	testing.expect_value(t, org.births, u32(0))
	testing.expect_value(t, org.gen1_births, u32(0))
	testing.expect_value(t, org.rep_rollbacks, u32(1))
	testing.expect(t, org.prim_cell_ops > 0, "failed tx must still account search prim_cell_ops")
}

// SEAM TEST 2: Stage-2 Ω_B admission SUCCEEDS, me_rep_register runs, then
// me_absorb_organ FAILS on a real i16 overflow in org.e!
// Inject ±32767/32768 on one Ω_A cell whose true W5 value is nonzero (so Ω_B
// never sees the poison cell and the fitted Gen-1 organ cleanly clears Ω_B!).
@(test)
test_me2_tx_rollback_overflow_after_admission :: proc(t: ^testing.T) {
	w: Me_World
	me_build_world(&w, .W5_R1_MASK_2A, 0xE100_0001 + u64(Me_World_Id.W5_R1_MASK_2A) * 0x100000)

	org: Me_Organism
	for a in 0..<ME_N {
		for b in 0..<ME_N {
			if !w.is_test[a][b] { me_observe(&org, a, b, i32(w.mat[a][b])) }
		}
	}

	// Find an observed Ω_A cell with nonzero W5 value (depth >= 1, |w.mat| == 4).
	pa, pb := -1, -1
	ptarget: i32 = 0
	for a in 0..<ME_N {
		for b in 0..<ME_N {
			if pa >= 0 { break }
			if !cap.cap_omega_has(&org.omega, a, b) { continue }
			if me_split_half(a, b) != 0 { continue }
			if w.is_exc[a][b] || w.mat[a][b] == 0 { continue }
			pa, pb = a, b
			ptarget = i32(w.mat[a][b])
		}
	}
	testing.expect(t, pa >= 0, "expected a suitable Ω_A cell in W5")

	// Set org.e at (pa, pb) to the overflow boundary opposing (-ptarget) so subtracting
	// the fitted Gen-1 prediction (+ptarget => add -ptarget) overflows i16!
	poison: i16 = -32768 if ptarget > 0 else 32767
	idx := u8((pa << 4) | pb)
	found_e := false
	for i in 0..<int(org.e.count) {
		if org.e.idx[i] == idx {
			org.e.val[i] = poison
			found_e = true
			break
		}
	}
	testing.expect(t, found_e, "poison cell must exist in org.e")

	rep: Me_Repertoire
	me_rep_init_gen0(&rep)
	snap_e := org.e
	snap_organs := org.organs
	snap_seq := org.next_seq
	snap_rep := rep

	born, is_new := me_evolve_step(&org, &rep, 1, true, true)
	testing.expect(t, !born, "absorb must fail on i16 overflow after Ω_B admission")
	testing.expect(t, !is_new, "new_species_born must be false when absorb rolled back")
	testing.expect_value(t, rep, snap_rep)
	testing.expect_value(t, rep.count, u8(4))
	testing.expect_value(t, org.e, snap_e)
	testing.expect_value(t, org.organs, snap_organs)
	testing.expect_value(t, org.next_seq, snap_seq)
	testing.expect_value(t, org.births, u32(0))
	testing.expect_value(t, org.rollback_count, u32(1))
	testing.expect_value(t, org.rep_rollbacks, u32(1))
}

// SEAM TEST 3: Full repertoire (ME_MAX_GENES == 12) must refuse commit cleanly
// instead of assigning invalid gene_idx == 0xFF!
@(test)
test_me2_tx_refuses_when_repertoire_full :: proc(t: ^testing.T) {
	org: Me_Organism
	me_observe(&org, 0, 0, 4)
	rep: Me_Repertoire
	me_rep_init_gen0(&rep)
	for i in u8(4)..<ME_MAX_GENES {
		rep.genes[i] = Me_Gene{op = .GATE_SGN, gen = 1, p1 = 0, p2 = 1 + (i & 1), pack_b = 14 + i, active = true}
	}
	rep.count = ME_MAX_GENES
	snap_e := org.e
	snap_organs := org.organs
	snap_rep := rep

	cand := Me_Organ{gen = 1, op = .PROMOTE, prim = .RANK1, pack_b = 14}
	gene := Me_Gene{op = .PROMOTE, gen = 1, p1 = 0, p2 = 3, pack_b = 13, active = true}
	born, is_new := me_commit_gene_and_absorb(&org, &rep, &cand, gene, true, true)
	testing.expect(t, !born, "commit must refuse when repertoire is full")
	testing.expect(t, !is_new, "must not report new species when refused")
	testing.expect_value(t, rep, snap_rep)
	testing.expect_value(t, org.e, snap_e)
	testing.expect_value(t, org.organs, snap_organs)
	testing.expect_value(t, org.births, u32(0))
	testing.expect_value(t, org.tx_refusals_rep_full, u32(1))
}

@(test)
test_me2_noise_refusal_and_zero_warm_allocs :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	base := track.total_allocation_count
	r0, rep0 := me_run_row(.W0_PURE_NOISE, 1, 1, true, 0x1111, nil, 0xAAAA)
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, r0.drifts_sum, u64(0))
	testing.expect_value(t, r0.births_sum, u64(0))
	testing.expect_value(t, r0.new_sp_sum, u64(0))
	testing.expect_value(t, r0.rep_rollbacks, u64(0))
	testing.expect_value(t, rep0.count, u8(4))
	testing.expect(t, r0.prim_cell_ops_sum > r0.cand_evals_sum, "prim_cell_ops must exceed cand_evals")
}

@(test)
test_me2_gen1_speciation_beats_static4 :: proc(t: ^testing.T) {
	rs, _ := me_run_row(.W5_R1_MASK_2A, 0, 0, false, 0x2222, nil, 0xBBBB)
	re, rep_e := me_run_row(.W5_R1_MASK_2A, 1, 1, true, 0x2222, nil, 0xCCCC)
	testing.expect_value(t, re.drifts_sum, u64(0))
	testing.expect_value(t, re.rep_rollbacks, u64(0))
	testing.expect(t, re.gen1_sum > 0, "expected Gen-1 offspring births on W5_R1_MASK_2A")
	testing.expect(t, rep_e.count > 4, "expected new species promoted into heritable repertoire")
	testing.expect(t, re.un_ne_ok > rs.un_ne_ok, "Gen-1 offspring must beat STATIC_4")
}
