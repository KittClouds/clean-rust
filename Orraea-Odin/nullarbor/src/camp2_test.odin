package nullarbor

import "core:fmt"
import "core:mem"
import "core:testing"
import cbwa "../../cbwa-v2/src"

Camp2_Run_Summary :: struct {
	cell_count:                 int,
	thread_count:               int,
	split_count:                int,
	contested_threads:          int,
	pitons_dropped:             int,
	pitons_recovered:           int,
	pitons_fused:               int,
	scars_accumulated:          u64,
	retreat_interruptions:      u64,
	physical_trips:             u64,
	affine_storm_canceled:      bool,
	gauss_leak_caught:          bool,
	gauss_closed_conserved:     bool,
	three_chain_cycle_refused:  bool,
	catalogue_ball_exact:       bool,
	sector_11_injective:        bool,
	charge_3_injective:         bool,
}

// Explores Camp 2 using Physical Retreat ONLY (zero simulator undo stack!),
// zero-alloc Silk_Gland quotient graph, piton drop+recover, and Belnap 4-val threads.
run_camp2_cartography :: proc(seed: u64, gen_id: u64, epoch_offset: u8, sg: ^Silk_Gland) -> (s: Camp2_Run_Summary) {
	silk_gland_reset(sg)
	ar := camp2_arena_init(seed, gen_id, epoch_offset)
	defer camp2_arena_destroy(ar)

	// 1. Observe & drop pitons in aliased rooms (2 & 3) via physical walk + physical retreat T_a^{-1}
	r0 := camp2_sense(ar)
	c0, _, _ := silk_observe_cell(sg, r0.tactile_sig, r0.sector_ptr4, false, 0, r0.history_digest, {}, 0)

	// Step 0 -> 1 using opaque permuted wire handle r0.wire_handles[0]
	w_01 := r0.wire_handles[0]
	w_10_ret := r0.wire_retreat[0]
	st01, _ := camp2_step_wire(ar, w_01)
	if st01 != .Ok do return s
	r1 := camp2_sense(ar)
	c1, _, _ := silk_observe_cell(sg, r1.tactile_sig, r1.sector_ptr4, false, 0, r1.history_digest, {}, 0)
	_ = silk_record_thread(sg, c0, w_01, c1, .Supported, gen_id, u64(r1.piton_ttl_rem), 0)

	// Explore aliased twin A (node 2): drop piton -> observe split -> recover piton -> physical retreat!
	w_12 := r1.wire_handles[1]
	w_21_ret := r1.wire_retreat[1]
	st12, _ := camp2_step_wire(ar, w_12)
	if st12 == .Ok {
		pid_a, pok_a := camp2_drop_piton(ar)
		if pok_a do s.pitons_dropped += 1
		r2 := camp2_sense(ar)
		c2, _, _ := silk_observe_cell(sg, r2.tactile_sig, r2.sector_ptr4, true, pid_a, r2.history_digest, {w_12, 0, 0, 0}, 1)
		_ = silk_record_thread(sg, c1, w_12, c2, .Supported, gen_id, r2.retreat_cost, 0)
		// Recover piton before TTL expires!
		if camp2_recover_piton(ar, pid_a) == .Ok {
			s.pitons_recovered += 1
		} else {
			s.pitons_fused += 1
		}
		// Real physical retreat (leaves scar on node 2!)
		_ = camp2_physical_retreat(ar, w_21_ret)
	}

	// Explore aliased twin B (node 3): IDENTICAL tactile_sig & sector_ptr4 -> splits via piton + history_digest!
	r1_again := camp2_sense(ar)
	w_13 := r1_again.wire_handles[2]
	w_31_ret := r1_again.wire_retreat[2]
	st13, _ := camp2_step_wire(ar, w_13)
	if st13 == .Ok {
		pid_b, pok_b := camp2_drop_piton(ar)
		if pok_b do s.pitons_dropped += 1
		r3 := camp2_sense(ar)
		c3, split, _ := silk_observe_cell(sg, r3.tactile_sig, r3.sector_ptr4, true, pid_b, r3.history_digest, {w_13, 0, 0, 0}, 1)
		if split do s.split_count += 1
		_ = silk_record_thread(sg, c1, w_13, c3, .Supported, gen_id, r3.retreat_cost, 0)
		// Demonstrate Belnap 4-val join: Supported + Opposed -> Contested
		_ = silk_record_thread(sg, c1, w_13, c3, .Opposed, gen_id, r3.retreat_cost, u64(1) << 2)
		if camp2_recover_piton(ar, pid_b) == .Ok {
			s.pitons_recovered += 1
		} else {
			s.pitons_fused += 1
		}
		_ = camp2_physical_retreat(ar, w_31_ret)
	}

	// Physical retreat from 1 -> 0
	_ = camp2_physical_retreat(ar, w_10_ret)

	// Step into node 5 (retreat_interrupt == true) to verify physical retreat interruption is genuinely surfaced!
	r0_b := camp2_sense(ar)
	w_04 := r0_b.wire_handles[1]
	if st04, _ := camp2_step_wire(ar, w_04); st04 == .Ok {
		r4 := camp2_sense(ar)
		c4, _, _ := silk_observe_cell(sg, r4.tactile_sig, r4.sector_ptr4, false, 0, r4.history_digest, {}, 0)
		_ = silk_record_thread(sg, c0, w_04, c4, .Supported, gen_id, r4.retreat_cost, 0)
		w_45 := r4.wire_handles[1]
		w_54_ret := r4.wire_retreat[1]
		if st45, _ := camp2_step_wire(ar, w_45); st45 == .Ok {
			ret_st := camp2_physical_retreat(ar, w_54_ret)
			if ret_st == .Retreat_Interrupted_Scarred {
				_ = silk_record_thread(sg, c4, w_45, c4, .Opposed, gen_id, 0, u64(1) << 5)
			}
		}
	}

	// Check math invariants
	// a) Affine differential probe cancels arbitrary storm J(n)!
	storm := [8]i128{999_999_999_999, -888_888_888, 123456789012345, -42, 777777777, 13, -999999, 555}
	_, _, s.affine_storm_canceled = affine_probe_delta(3, storm[:], 17, 2, 11, 5)

	// b) Gauss continuity separates closed internal flux from external tamper/leak
	s.gauss_closed_conserved = (gauss_check_continuity(-3, 0, 0, 0, -3, 3) == .Conserved_Closed_Flux)
	s.gauss_leak_caught      = (gauss_check_continuity(-3, 0, 0, 0, -2, 3) == .External_Leak_Or_Tamper)

	// c) Three-chains cycle refusal (a < b, b < c, c < a)
	cyc_edges := [3]u64{0b010, 0b100, 0b001}
	s.three_chain_cycle_refused = (check_three_chains_order(3, cyc_edges[:]) == .Cyclic_Order_Refused)

	// d) Enrolled-distance catalogue normal form: catalogue(2, 0) == {0, 1, 2, 3, 4} on 0-1-2-3-4-5 line
	adj := [6]u64{0b000010, 0b000101, 0b001010, 0b010100, 0b101000, 0b010000}
	s.catalogue_ball_exact = (catalogue_ball_bits(adj[:], 0, 2) == 0b000111) &&
		(catalogue_ball_bits(adj[:], 2, 2) == 0b011111)

	// e) 4-bit modular sector pointer injectivity over all 11 charges (-2a + 3b, a<=3, b<=2)
	seen16: [16]bool
	unique16 := 0
	seen_q: [32]bool
	unique_q := 0
	for a in u8(0)..=3 {
		for b in u8(0)..=2 {
			q := sector_charge(a, b)
			qi := int(q + 16)
			if !seen_q[qi] {
				seen_q[qi] = true
				unique_q += 1
			}
			p := sector_pointer_4bit(q)
			if !seen16[p] {
				seen16[p] = true
				unique16 += 1
			}
		}
	}
	s.sector_11_injective = (unique_q == 11 && unique16 == 11)

	// f) 3-bit charge pointer separates {0, 1, -3}
	s.charge_3_injective = (charge_pointer_3bit(0) == 0 && charge_pointer_3bit(1) == 1 && charge_pointer_3bit(-3) == 5)

	s.cell_count            = sg.cell_count
	s.thread_count          = sg.thread_count
	s.scars_accumulated     = ar.scar_count
	s.retreat_interruptions = ar.retreat_interrupted_count
	s.physical_trips        = ar.physical_trips
	for i in 0..<sg.thread_count {
		if sg.threads[i].belnap == .Contested do s.contested_threads += 1
	}
	_ = cbwa.RADIUS_EPISTEMIC
	return s
}

@(test)
test_nb2_g1_permutation_reuse_invariance_and_zero_alloc :: proc(t: ^testing.T) {
	sg1 := new(Silk_Gland); defer free(sg1)
	sg2 := new(Silk_Gland); defer free(sg2)
	sg3 := new(Silk_Gland); defer free(sg3)

	// Two independent random bijections π₁, π₂ ∈ S_256 + cross-epoch handle reuse (epoch_offset=77)
	s1 := run_camp2_cartography(20261219, 1, 0, sg1)
	s2 := run_camp2_cartography(99887766, 1, 0, sg2)
	s3 := run_camp2_cartography(20261219, 2, 77, sg3)

	// Verify exact invariance across π₁, π₂, and cross-epoch reuse!
	testing.expect(t, s1 == s2 && s2 == s3,
		fmt.tprintf("NB2-G1 invariance failed: s1=%v s2=%v s3=%v", s1, s2, s3))

	// Verify all Camp 2 exits!
	testing.expect_value(t, s1.split_count, 1)
	testing.expect_value(t, s1.contested_threads, 1)
	testing.expect_value(t, s1.pitons_dropped, 2)
	testing.expect_value(t, s1.pitons_recovered, 2)
	testing.expect_value(t, s1.pitons_fused, 0)
	testing.expect(t, s1.scars_accumulated >= 2, "physical retreat over plastic rooms must leave scars (no cheat undo)")
	testing.expect(t, s1.retreat_interruptions == 1, "retreat interruption hazard must surface authentically")
	testing.expect_value(t, s1.physical_trips, u64(0))
	testing.expect(t, s1.affine_storm_canceled, "affine_probe must cancel arbitrary J(n)")
	testing.expect(t, s1.gauss_closed_conserved && s1.gauss_leak_caught, "Gauss continuity seam")
	testing.expect(t, s1.three_chain_cycle_refused, "three_chains_cycle must refuse cycle")
	testing.expect(t, s1.catalogue_ball_exact, "catalogue_eq_ball exact")
	testing.expect(t, s1.sector_11_injective && s1.charge_3_injective, "4-bit sector & 3-bit charge pointers injective")

	// Verify 0 warm allocations on Silk_Gland operations!
	ta: mem.Tracking_Allocator
	mem.tracking_allocator_init(&ta, context.allocator)
	defer mem.tracking_allocator_destroy(&ta)
	old_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&ta)
	defer context.allocator = old_alloc

	before := ta.total_allocation_count
	for i in 0..<256 {
		silk_gland_reset(sg1)
		c0, _, _ := silk_observe_cell(sg1, 0xAAAA, 1, false, 0, 0x1, {}, 0)
		c1, _, _ := silk_observe_cell(sg1, 0xAAAA, 1, true, 1, 0x2, {u8(i), 0, 0, 0}, 1)
		_ = silk_record_thread(sg1, c0, u8(i), c1, .Supported, 1, 5, 0)
	}
	testing.expect_value(t, ta.total_allocation_count - before, i64(0))
}
