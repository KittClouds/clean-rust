package symbiogenesis_a002

import "core:mem"
import "core:testing"

@(test)
test_s2_layouts_and_zero_warm_allocs :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(S2_Proc_8), 8)
	testing.expect_value(t, size_of(S2_Receipt_64), 64)
	testing.expect_value(t, align_of(S2_Receipt_64), 64)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	base := track.total_allocation_count
	g: S2_Graph
	s2_build_graph(&g, .EXPANDER, 64, 42)
	ts: S2_Tissue
	s2_init_tissue(&ts, &g, .COMM_FIXED_SHARED, 7)
	cnt: S2_Counters
	for i in 0..<2000 { _ = s2_step_tissue(&ts, &g, u64(i), u64(i >> 1), &cnt) }
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

@(test)
test_s2_cayley_ring_h5_exact_100pct_extrapolation :: proc(t: ^testing.T) {
	// Genius math check: train on N=8 Cayley RING, evaluate EXACT 100.00% on N=64 unseen!
	g8: S2_Graph
	s2_build_graph(&g8, .RING, 8, 123)
	ts: S2_Tissue
	s2_init_tissue(&ts, &g8, .COMM_FIXED_SHARED, 123)
	err, _ := s2_train_tissue(&ts, &g8, .H5_COMP_BOOLEAN, false, false, 123, 200, 24)
	testing.expect_value(t, err, u64(0))

	// Zero-shot transfer the SAME 8 B learned law to N=64 RING!
	g64: S2_Graph
	s2_build_graph(&g64, .RING, 64, 456)
	ts64: S2_Tissue
	ts64.n = 64
	ts64.shared = true
	ts64.procs[0] = ts.procs[0]
	for i in 0..<64 { ts64.edge_mask[i] = g64.adj[i] }
	cnt: S2_Counters
	for ei in 0..<16 {
		ok, tot, sq := s2_eval_episode(&ts64, &g64, .H5_COMP_BOOLEAN, 64, 0, false, false, 0x9999 + u64(ei), &cnt)
		testing.expect_value(t, ok, tot)
		testing.expect_value(t, sq, u64(1))
	}
}

@(test)
test_s2_adder_exact_length_20 :: proc(t: ^testing.T) {
	// Train MONOLITHIC on len 2..5 binary addition, verify exact 21/21 bits on len 20!
	g: S2_Graph
	s2_build_graph(&g, .INDEPENDENT, 1, 7)
	ts: S2_Tissue
	s2_init_tissue(&ts, &g, .MONOLITHIC, 7)
	err, _ := s2_train_tissue(&ts, &g, .H2_BINARY_ADD, false, false, 7, 800, 24)
	testing.expect_value(t, err, u64(0))
	cnt: S2_Counters
	for ei in 0..<16 {
		ok, tot, sq := s2_eval_episode(&ts, &g, .H2_BINARY_ADD, 20, 0, false, false, 0xBEEF + u64(ei), &cnt)
		testing.expect_value(t, ok, tot)
		testing.expect_value(t, sq, u64(1))
	}
}

@(test)
test_s2_oracle_ceiling_all_8_habitats :: proc(t: ^testing.T) {
	g: S2_Graph
	s2_build_graph(&g, .RING, 8, 7)
	ts: S2_Tissue
	s2_init_tissue(&ts, &g, .ORACLE_CEILING, 7)
	cnt: S2_Counters
	for hi in 0..<8 {
		ok, tot, sq := s2_eval_episode(&ts, &g, S2_Habitat(hi), 16, 0, false, true, 0x123 + u64(hi), &cnt)
		testing.expect_value(t, ok, tot)
		testing.expect_value(t, sq, u64(1))
	}
}
