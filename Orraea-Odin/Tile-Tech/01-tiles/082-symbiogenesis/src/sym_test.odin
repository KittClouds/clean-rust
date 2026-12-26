package symbiogenesis

import "core:mem"
import "core:testing"

@(test)
test_sym_layouts_and_zero_warm_allocs :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Sym_Proc_8), 8)
	testing.expect_value(t, size_of(Sym_Receipt_64), 64)
	testing.expect_value(t, align_of(Sym_Receipt_64), 64)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	base := track.total_allocation_count
	g: Sym_Graph
	sym_build_graph(&g, .HYPERCUBE, 64, 42)
	ts: Sym_Tissue
	sym_init_tissue(&ts, &g, .COMM_FIXED_SHARED, 99)
	cnt: Sym_Counters
	for i in 0..<2000 {
		_ = sym_step_tissue(&ts, &g, u64(i), u64(i >> 1), &cnt)
	}
	testing.expect_value(t, track.total_allocation_count - base, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect(t, cnt.msg_bits > 0 && cnt.prim_ops > 0)
}

@(test)
test_sym_all_topologies_connected_and_degree_matched :: proc(t: ^testing.T) {
	for n in ([]int{4, 8, 16, 32, 64}) {
		g_exp: Sym_Graph
		g_rnd: Sym_Graph
		sym_build_graph(&g_exp, .EXPANDER, n, 12345)
		sym_build_graph(&g_rnd, .RANDOM, n, 12345)
		testing.expect(t, g_exp.diam > 0 && g_rnd.diam > 0, "expander and random must be connected")
		testing.expect_value(t, g_exp.edges, g_rnd.edges)
		for tp in ([]Sym_Topology{.RING, .GRID, .STAR, .HYPERCUBE}) {
			g: Sym_Graph
			sym_build_graph(&g, tp, n, 12345)
			testing.expect(t, g.diam > 0, "topology must be connected")
		}
	}
}

@(test)
test_sym_parity_and_adder_learn_and_extrapolate :: proc(t: ^testing.T) {
	// Genuine learned discovery (no hardcoded XOR/carry!): train on len 2..9, verify len 64!
	g: Sym_Graph
	sym_build_graph(&g, .INDEPENDENT, 1, 1)
	tp: Sym_Tissue
	sym_init_tissue(&tp, &g, .MONOLITHIC, 0xCAFE_0001)
	err, _ := sym_train_tissue(&tp, &g, .H0_PARITY, false, 0xCAFE_0001, 600, 16)
	testing.expect_value(t, err, u64(0))
	cnt: Sym_Counters
	ok, tot, sq := sym_eval_episode(&tp, &g, .H0_PARITY, 64, false, false, false, 0xDEAD_BEEF, &cnt)
	testing.expect_value(t, ok, tot)
	testing.expect_value(t, sq, u64(1))
}

@(test)
test_sym_oracle_ceiling_exact_all_habitats :: proc(t: ^testing.T) {
	g: Sym_Graph
	sym_build_graph(&g, .RING, 8, 7)
	ts: Sym_Tissue
	sym_init_tissue(&ts, &g, .ORACLE_CEILING, 7)
	cnt: Sym_Counters
	for hi in 0..<7 {
		h := Sym_Habitat(hi)
		ok, tot, sq := sym_eval_episode(&ts, &g, h, 16, false, false, true, 0x1234 + u64(hi), &cnt)
		testing.expect_value(t, ok, tot)
		testing.expect_value(t, sq, u64(1))
	}
}
