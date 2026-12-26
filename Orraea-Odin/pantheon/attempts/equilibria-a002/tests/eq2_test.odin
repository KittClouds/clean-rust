package eq2_tests

import "core:testing"
import lst "../../../../liquid_transducer-a003/src"
import eq "../src"

@(test)
test_r1_disabled_faculty_parity_with_live_lst :: proc(t: ^testing.T) {
	raw_cell: lst.Lst_Cell_640
	lst.lst_cell_init(&raw_cell, .SELECTIVE)
	lst.lst_load_crystal(&raw_cell, 0xAAAA_5555_1234_5678, ~u64(0))

	wrapped := eq.Eq2_Seed_State{enabled = false}
	lst.lst_cell_init(&wrapped.cell, .SELECTIVE)
	lst.lst_load_crystal(&wrapped.cell, 0xAAAA_5555_1234_5678, ~u64(0))

	rng := eq.eq2_rng_init(777)
	for _ in 0 ..< 256 {
		a := u8(eq.eq2_rng_range(&rng, 64))
		y := u8(eq.eq2_rng_range(&rng, 2))
		lbl: lst.Lst_Label = .ONE if y == 1 else .ZERO
		p1, _ := lst.lst_tick(&raw_cell, a, lbl)
		p2, _, _, _ := eq.eq2_seed_step(&wrapped, a, y, 2, 1, 6, 4, true)
		testing.expect_value(t, p2, p1)
	}
}

@(test)
test_r2_qst_info_matched_zero_mismatches :: proc(t: ^testing.T) {
	q, _ := eq.eq2_run_qst_info_matched()
	testing.expect_value(t, q.mismatches, 0)
	testing.expect(t, q.acc_pct >= 80, "Info-matched QST-V2 must track Walsh law")
}

@(test)
test_r3_axon_queue_fencing_dedup_backpressure :: proc(t: ^testing.T) {
	q := eq.Eq2_Axon_Queue{cur_gen = 5}
	// Stale drop
	testing.expect(t, !eq.eq2_axon_push(&q, eq.Eq2_Axon_Msg{gen = 4, provenance = 1}))
	// Accept fresh
	testing.expect(t, eq.eq2_axon_push(&q, eq.Eq2_Axon_Msg{gen = 5, provenance = 2}))
	// Dup provenance drop
	testing.expect(t, !eq.eq2_axon_push(&q, eq.Eq2_Axon_Msg{gen = 5, provenance = 2}))
	// Fill queue to test real backpressure
	for i in 0 ..< eq.AXON_Q_CAP {
		_ = eq.eq2_axon_push(&q, eq.Eq2_Axon_Msg{gen = 5, provenance = u64(10 + i)})
	}
	testing.expect(t, q.stale_rej == 1 && q.dup_rej == 1 && q.backp_drop == 1)
}

@(test)
test_r5_coldh_uninterrupted_continuation :: proc(t: ^testing.T) {
	st := eq.Eq2_Seed_State{k_lut = 0x0F0F_F0F0_1234_5678, h_lut = 0xF0F0_0F0F_8765_4321, enabled = true, axon_gen = 11, dendrite_mask = 0xB, q_phase = .Crystal, r_expr = .Shadow}
	lst.lst_cell_init(&st.cell, .SELECTIVE)
	lst.lst_load_crystal(&st.cell, st.k_lut, ~u64(0))
	for i in 0 ..< 20 { _, _, _, _ = eq.eq2_seed_step(&st, u8(i), u8(i & 1), 2, 1, 6, 4, true) }
	ch := eq.eq2_run_coldh_continuation(&st)
	testing.expect(t, ch.verified, "Cold-H full state continuation must verify")
}
