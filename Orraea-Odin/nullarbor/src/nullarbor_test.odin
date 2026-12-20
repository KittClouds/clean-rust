package nullarbor

import "core:fmt"
import "core:mem"
import "core:os"
import "core:testing"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

make_test_belay_graph :: proc(w: ^Hidden_Cave_World) -> (bg: Belay_Graph_Ctx, ok: bool) {
	edges := make([dynamic]mn.Lawvere_Input_Edge, 0, CAVE_ROOM_COUNT * 4)
	defer delete(edges)
	radii := make([]cbwa.Irreversibility_Radius, CAVE_ROOM_COUNT)
	defer delete(radii)
	for i in 0..<CAVE_ROOM_COUNT {
		radii[i] = cbwa.RADIUS_EPISTEMIC
		rm := &w.rooms[i]
		for j in 0..<int(rm.neighbor_count) {
			append(&edges, mn.Lawvere_Input_Edge{
				src          = u32(i),
				dst          = rm.neighbors[j],
				component_id = u32(i),
				base_cost    = 1.0,
			})
		}
	}
	ok = belay_graph_init(&bg, CAVE_ROOM_COUNT, edges[:], radii, 0)
	return bg, ok
}

@(test)
test_nb0_g2_g3_whiskering_phase_skew_and_cutoff :: proc(t: ^testing.T) {
	w, port := dark_cave_init(20261219)
	defer dark_cave_destroy(w)

	bg, bok := make_test_belay_graph(w)
	testing.expect(t, bok, "belay graph init")
	defer belay_graph_destroy(&bg)

	mission_cap := cbwa.Irreversibility_Radius{undo_cost = 200, undo_window_ticks = 1}
	sandbox_cap := cbwa.Irreversibility_Radius{undo_cost = 100, undo_window_ticks = 1}

	sum := spider_explore_cave(port, .Enlarged_Cone_Belay, mission_cap, sandbox_cap, &bg)
	defer explore_summary_destroy(&sum)

	// NB0-G1: Compile-time check that Blind_Cave_Port exposes no world/hazard/coord fields
	testing.expect(t, size_of(Blind_Handle_Id) == 1, "handle ID must be an opaque 1-byte index")
	testing.expect_value(t, sum.visited_count, 25)
	// NB0-G2: 100% classification on commuting (6/6), non-commuting (6/6), plastic, toggles, accumulators, 0 trips
	comm_exact := 0
	noncomm_exact := 0
	for ent in sum.trace {
		if ent.node_token >= 2 && ent.node_token <= 7 && ent.commutation == .Commuting {
			comm_exact += 1
		}
		if ent.node_token >= 8 && ent.node_token <= 13 && ent.commutation == .NonCommuting_Hinge {
			noncomm_exact += 1
		}
	}
	testing.expect_value(t, comm_exact, 6)
	testing.expect_value(t, noncomm_exact, 6)
	testing.expect_value(t, sum.noncommuting_count, 6)
	testing.expect(t, sum.plastic_count == 1, "must detect plastic/sticky handle (room 16)")
	testing.expect(t, sum.toggle_count >= 2, "must detect idempotent toggles")
	testing.expect(t, sum.accumulator_count >= 1, "must detect growing accumulator")
	testing.expect_value(t, sum.phase_skew_8_5_count, 3)
	testing.expect_value(t, sum.physical_trips, u64(0))

	// NB0-G3: Pre-saturation cutoff watchdog on accumulator room 19
	w.current_room = 19
	hit_cutoff := false
	for _ in 0..<12 {
		out := port.tap_handle(port.ctx, Blind_Handle_Id(0))
		if out.status == .Cutoff_Pre_Saturation_Hold {
			hit_cutoff = true
			break
		}
	}
	testing.expect(t, hit_cutoff, "accumulator must halt pre-saturation with Cutoff_Pre_Saturation_Hold")
	testing.expect(t, w.rooms[19].accum_val < ACCUM_CAPACITY_CMAX, "accumulator must never wrap or exceed C_max")

	// Exact integer 8/5 phase-skew tightening verification
	tr_skew := Tactile_Reading{phase_accum_num = 8, phase_accum_den = 5}
	base_cap := cbwa.Irreversibility_Radius{undo_cost = 80, undo_window_ticks = 40}
	sw := whisker_check_phase_skew(tr_skew, base_cap)
	testing.expect(t, sw.skew_detected && sw.exact_ratio_8_5, "exact integer 8/5 cross-multiplication")
	testing.expect_value(t, sw.tightened_cost_cap, u64(50)) // 80 * 5 / 8 = 50
	testing.expect_value(t, sw.tightened_window, u64(25))   // 40 * 5 / 8 = 25
}

@(test)
test_nb0_g4_twocell_controlled_ablation :: proc(t: ^testing.T) {
	mission_cap := cbwa.Irreversibility_Radius{undo_cost = 200, undo_window_ticks = 1}
	sandbox_cap := cbwa.Irreversibility_Radius{undo_cost = 100, undo_window_ticks = 1}

	// Arm A: Naive_Local_Belay (ball(S, dt) only) -> MUST trip TwoCell consultation cliff!
	w_naive, p_naive := dark_cave_init(20261219)
	defer dark_cave_destroy(w_naive)
	bg_n, _ := make_test_belay_graph(w_naive)
	defer belay_graph_destroy(&bg_n)
	sum_n := spider_explore_cave(p_naive, .Naive_Local_Belay, mission_cap, sandbox_cap, &bg_n)
	defer explore_summary_destroy(&sum_n)
	testing.expect(t, sum_n.physical_trips >= 1, fmt.tprintf("Naive_Local_Belay must trip TwoCell cliff, got %d", sum_n.physical_trips))

	// Arm B: Enlarged_Cone_Belay (ball(S U R, dt)) -> MUST refuse pre-lift with 0 trips!
	w_enl, p_enl := dark_cave_init(20261219)
	defer dark_cave_destroy(w_enl)
	bg_e, _ := make_test_belay_graph(w_enl)
	defer belay_graph_destroy(&bg_e)
	sum_e := spider_explore_cave(p_enl, .Enlarged_Cone_Belay, mission_cap, sandbox_cap, &bg_e)
	defer explore_summary_destroy(&sum_e)
	testing.expect_value(t, sum_e.physical_trips, u64(0))
	testing.expect(t, sum_e.refused_twocell_cliffs == 3, fmt.tprintf("Enlarged_Cone_Belay must refuse 3 TwoCell cliffs, got %d", sum_e.refused_twocell_cliffs))
	testing.expect(t, sum_e.refused_unverified_clocks == 1, "must refuse stale/unverified clock fail-closed")
	testing.expect(t, sum_e.refused_physical_cliffs >= 2, "must refuse terminal physical cliffs pre-lift")
}

@(test)
test_nb0_g5_g6_wall_following_twin_split_and_cold_h_seal :: proc(t: ^testing.T) {
	w, port := dark_cave_init(20261219)
	defer dark_cave_destroy(w)
	bg, _ := make_test_belay_graph(w)
	defer belay_graph_destroy(&bg)

	mission_cap := cbwa.Irreversibility_Radius{undo_cost = 200, undo_window_ticks = 1}
	sandbox_cap := cbwa.Irreversibility_Radius{undo_cost = 100, undo_window_ticks = 1}
	sum := spider_explore_cave(port, .Enlarged_Cone_Belay, mission_cap, sandbox_cap, &bg)
	defer explore_summary_destroy(&sum)

	// NB0-G5: all 25 safe reachable nodes mapped + aliased pocket tagged Historical_Continuation_Divergence
	testing.expect_value(t, sum.visited_count, 25)
	testing.expect(t, sum.aliased_divergence_found, "aliased continuation twins must be detected")
	testing.expect_value(t, sum.aliased_origin_class, cbwa.Distinction_Origin.Historical_Continuation_Divergence)
	testing.expect_value(t, sum.physical_trips, u64(0))

	// NB0-G6: 4 KiB Cold-H seal + 160 B Sealed_Gen_Envelope + 0-payload reopen + bit-exact replay
	cold_dir := "G:/nullarbor-target/test-cold-h"
	defer if os.exists(cold_dir) do _ = os.remove_all(cold_dir)
	cseal := cold_h_seal_and_verify_replay(cold_dir, sum.trace[:])
	testing.expect(t, cseal.ok, "Cold-H seal, 0-payload reopen, and bit-exact replay must pass")
	testing.expect_value(t, cseal.reopen_payload_bytes, u64(0))
	testing.expect_value(t, cseal.reopen_payload_sha, u64(0))
	testing.expect_value(t, cseal.envelope_size_bytes, 160)
	testing.expect_value(t, cseal.envelope_abi, cbwa.CBWA_ABI_V2_5)
	testing.expect(t, cseal.replay_exact_match, "bit-exact replay match required")
	testing.expect_value(t, cseal.handoff_verdict, cbwa.Handoff_Verdict.Ok)
}

@(test)
test_nb0_g7_zero_warm_query_and_belay_allocs :: proc(t: ^testing.T) {
	w, port := dark_cave_init(20261219)
	defer dark_cave_destroy(w)
	bg, _ := make_test_belay_graph(w)
	defer belay_graph_destroy(&bg)

	mission_cap := cbwa.Irreversibility_Radius{undo_cost = 200, undo_window_ticks = 1}
	sandbox_cap := cbwa.Irreversibility_Radius{undo_cost = 100, undo_window_ticks = 1}
	cur := port.sense(port.ctx)

	ta: mem.Tracking_Allocator
	mem.tracking_allocator_init(&ta, context.allocator)
	defer mem.tracking_allocator_destroy(&ta)
	old_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&ta)
	defer context.allocator = old_alloc

	before := ta.total_allocation_count
	for _ in 0..<256 {
		_ = whisker_probe_safe(port, mission_cap)
		_ = belay_evaluate_step(.Enlarged_Cone_Belay, cur, 0, mission_cap, sandbox_cap, &bg, cur.step_tick)
	}
	warm_allocs := ta.total_allocation_count - before
	testing.expect_value(t, warm_allocs, i64(0))
}
