package pantheon_metabolia_a004_test

import "core:testing"
import mb "../src"

// Preflight 1 & 2: Single native learning instance acquires an unknown mapping
// AND predicts the CURRENT address accurately before label exposure (even on
// deliberately alternating addresses with opposite labels!).
@(test)
test_pf1_pf2_single_learner_current_address :: proc(t: ^testing.T) {
	g := mb.mb4_make_single_donor(.LST)
	rt: mb.Mb4_Runtime
	sc: mb.Mb4_Query_Scratch
	mb.mb4_runtime_init(&rt, &g, 11)

	// Train two alternating addresses with opposite labels: addr 5 -> 1, addr 12 -> 0
	for k in 0 ..< 40 {
		a := u8(5) if (k & 1) == 0 else u8(12)
		y := u8(1) if (k & 1) == 0 else u8(0)
		p := mb.mb4_query_pre(&rt, a, 0, &sc, -1)
		mb.mb4_adapt_step(&rt, a, 0, y, p, nil, -1)
	}
	// Pure read-only query MUST NOT mutate runtime digest!
	d_before := mb.mb4_runtime_digest(&rt)
	p5  := mb.mb4_query_pre(&rt, 5, 0, &sc, -1)
	p12 := mb.mb4_query_pre(&rt, 12, 0, &sc, -1)
	d_after := mb.mb4_runtime_digest(&rt)
	testing.expect_value(t, d_after, d_before)
	testing.expect_value(t, p5, u8(1))
	testing.expect_value(t, p12, u8(0))
}

// Preflight 3 & 7: Two differently configured instances of the same tile +
// independent state vs intentionally shared state contract!
@(test)
test_pf3_pf7_multi_instance_and_sharing :: proc(t: ^testing.T) {
	// Isolated state
	g_iso: mb.Mb4_Graph
	g_iso.n_nodes = 2
	g_iso.nodes[0] = mb.Mb4_Node{instance_id = 1, tile_kind = .LST, act_mode = .ALWAYS, period = 1, state_slot = 0, share_group = 0, cfg_a = 0, is_output = 1}
	g_iso.nodes[1] = mb.Mb4_Node{instance_id = 2, tile_kind = .LST, act_mode = .PERIODIC, period = 16, state_slot = 1, share_group = 0, cfg_a = 2, is_output = 0}
	rt_iso: mb.Mb4_Runtime; sc: mb.Mb4_Query_Scratch
	mb.mb4_runtime_init(&rt_iso, &g_iso, 7)
	for k in 0 ..< 7 {
		p := mb.mb4_query_pre(&rt_iso, u8(k), 0, &sc, -1)
		mb.mb4_adapt_step(&rt_iso, u8(k), 0, 1, p, nil, -1)
	}
	testing.expect_value(t, rt_iso.slots[0].lst_cell.clock.external_t, u64(7))
	testing.expect_value(t, rt_iso.slots[1].lst_cell.clock.external_t, u64(1)) // only tick 0

	// Intentionally shared state
	g_sh: mb.Mb4_Graph
	g_sh.n_nodes = 2
	g_sh.nodes[0] = mb.Mb4_Node{instance_id = 3, tile_kind = .LST, act_mode = .ALWAYS, period = 1, state_slot = 0, share_group = 1, cfg_a = 2, is_output = 1}
	g_sh.nodes[1] = mb.Mb4_Node{instance_id = 4, tile_kind = .LST, act_mode = .ALWAYS, period = 1, state_slot = 0, share_group = 1, cfg_a = 2, is_output = 0}
	testing.expect_value(t, mb.mb4_validate_graph(&g_sh), mb.Mb4_Val_Err.OK)
	rt_sh: mb.Mb4_Runtime
	mb.mb4_runtime_init(&rt_sh, &g_sh, 7)
	p := mb.mb4_query_pre(&rt_sh, 3, 0, &sc, -1)
	mb.mb4_adapt_step(&rt_sh, 3, 0, 1, p, nil, -1)
	testing.expect_value(t, rt_sh.slots[0].lst_cell.clock.external_t, u64(2))

	// Incompatible sharing across different tile kinds MUST fail validation!
	g_bad := g_sh
	g_bad.nodes[1].tile_kind = .WV
	testing.expect_value(t, mb.mb4_validate_graph(&g_bad), mb.Mb4_Val_Err.BAD_SHARE_CONTRACT)
}

// Preflight 4, 5 & 6: Heterogeneous reaction, delayed feedback loop,
// downstream regulation (GAIN/GATE), and Tarjan SCC cycle detection!
@(test)
test_pf4_pf5_pf6_feedback_regulation_and_scc :: proc(t: ^testing.T) {
	g: mb.Mb4_Graph
	g.n_nodes = 3; g.n_edges = 3
	g.nodes[0] = mb.Mb4_Node{instance_id = 10, tile_kind = .LST, role = .SYNTHESIZER, act_mode = .ALWAYS, period = 1, state_slot = 0, cfg_a = 2, is_output = 1}
	g.nodes[1] = mb.Mb4_Node{instance_id = 11, tile_kind = .HM,  role = .REGULATOR,   act_mode = .ALWAYS, period = 1, state_slot = 1, cfg_a = 2, cfg_b = 2, cfg_c = 4, is_output = 0}
	g.nodes[2] = mb.Mb4_Node{instance_id = 12, tile_kind = .ACT, role = .VERIFIER,    act_mode = .ALWAYS, period = 1, state_slot = 2, cfg_a = 0, cfg_c = 4, is_output = 0}
	g.edges[0] = mb.Mb4_Edge{edge_id = 1, src = 0, dst = 1, port_kind = .MAG,  delay = 0, weight = 1}
	g.edges[1] = mb.Mb4_Edge{edge_id = 2, src = 1, dst = 2, port_kind = .MAG,  delay = 0, weight = 1}
	g.edges[2] = mb.Mb4_Edge{edge_id = 3, src = 2, dst = 0, port_kind = .GAIN, delay = 2, weight = 1, is_feedback = 1}

	tp := mb.mb4_analyze_topology(&g)
	testing.expect(t, tp.valid, "heterogeneous cycle graph must validate")
	testing.expect_value(t, tp.n_nontrivial_sccs, 1)
	testing.expect_value(t, tp.max_scc_size, 3)

	scores: mb.Mb4_Scores
	rt: mb.Mb4_Runtime; sc: mb.Mb4_Query_Scratch
	mb.mb4_runtime_init(&rt, &g, 99)
	for k in 0 ..< 16 {
		p := mb.mb4_query_pre(&rt, u8(k & 7), 0, &sc, -1)
		mb.mb4_adapt_step(&rt, u8(k & 7), 0, u8(k & 1), p, &scores, -1)
	}
	testing.expect(t, scores.delayed_delivered > 0, "delayed feedback GAIN must be delivered")
	testing.expect(t, scores.edges_consumed > 0, "downstream nodes must consume delivered signals")
	testing.expect(t, scores.donor_calls[0] > 0 && scores.donor_calls[4] > 0 && scores.donor_calls[7] > 0, "LST, ACT, HM must all execute")
}

// Preflight 8 & 9: Subgraph duplication preserves internal edges +
// Validated Cold-H negative checks + 128-tick resumed execution parity!
@(test)
test_pf8_pf9_subgraph_dup_and_coldh :: proc(t: ^testing.T) {
	g: mb.Mb4_Graph
	g.n_nodes = 2; g.n_edges = 1
	g.next_inst_id = 2; g.next_edge_id = 1
	g.nodes[0] = mb.Mb4_Node{instance_id = 0, tile_kind = .SG2, role = .FAST_ADAPT, act_mode = .ALWAYS, period = 1, subgraph_id = 1, state_slot = 0, is_output = 1}
	g.nodes[1] = mb.Mb4_Node{instance_id = 1, tile_kind = .QST3, role = .VERIFIER, act_mode = .ALWAYS, period = 1, subgraph_id = 1, state_slot = 1, is_output = 0}
	g.edges[0] = mb.Mb4_Edge{edge_id = 0, src = 0, dst = 1, port_kind = .MAG, delay = 1, weight = 1, is_feedback = 1}
	ok := mb.mb4_duplicate_subgraph(&g, 1, 2)
	testing.expect(t, ok, "subgraph duplication must succeed")
	testing.expect_value(t, int(g.n_nodes), 4)
	testing.expect_value(t, int(g.n_edges), 2)
	testing.expect_value(t, mb.mb4_validate_graph(&g), mb.Mb4_Val_Err.OK)

	rt: mb.Mb4_Runtime; sc: mb.Mb4_Query_Scratch
	mb.mb4_runtime_init(&rt, &g, 1234)
	for k in 0 ..< 32 {
		p := mb.mb4_query_pre(&rt, u8(k & 15), u8(k & 1), &sc, -1)
		mb.mb4_adapt_step(&rt, u8(k & 15), u8(k & 1), u8((k * 3) & 1), p, nil, -1)
	}
	res := mb.mb4_run_coldh_check(&rt)
	testing.expect(t, res.reject_malformed, "must reject bad magic")
	testing.expect(t, res.reject_bad_share, "must reject incompatible sharing")
	testing.expect(t, res.reject_bad_pend, "must reject corrupted pending signals")
	testing.expect(t, res.restore_exact, "must restore byte-exact state")
	testing.expect(t, res.resume_parity, "must match 128-tick resumed execution")
	testing.expect(t, res.verified, "Cold-H full verification must pass")
}
