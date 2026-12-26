package pantheon_metabolia_a003_test

import "core:testing"
import mb "../src"

@(test)
test_isolated_vs_shared_state :: proc(t: ^testing.T) {
	// 1. Two independent LST instances with different configs & isolated state_slot
	g_iso: mb.Mb3_Graph
	g_iso.n_nodes = 2
	g_iso.nodes[0] = mb.Mb3_Node{instance_id = 10, tile_kind = .LST, act_mode = .ALWAYS, period = 1, state_slot = 0, share_group = 0, cfg_a = 0, cfg_b = 0, is_output = 1}
	g_iso.nodes[1] = mb.Mb3_Node{instance_id = 11, tile_kind = .LST, act_mode = .ALWAYS, period = 1, state_slot = 1, share_group = 0, cfg_a = 2, cfg_b = 0, is_output = 0}
	rt_iso: mb.Mb3_Runtime
	mb.mb3_runtime_init(&rt_iso, &g_iso, 42)
	// Step only node 0 by putting node 1 on a period of 16
	rt_iso.graph.nodes[1].act_mode = .PERIODIC
	rt_iso.graph.nodes[1].period = 16
	for k in 1 ..< 8 {
		mb.mb3_step_tick(&rt_iso, u8(k), 0, 1, true, nil, -1)
	}
	testing.expect_value(t, rt_iso.slots[0].lst_cell.clock.external_t, u64(7))
	testing.expect_value(t, rt_iso.slots[1].lst_cell.clock.external_t, u64(1)) // ticked only at tick == 0 (0 % 16 == 0)

	// 2. Two LST instances with EXPLICIT shared state_slot & share_group
	g_sh: mb.Mb3_Graph
	g_sh.n_nodes = 2
	g_sh.nodes[0] = mb.Mb3_Node{instance_id = 20, tile_kind = .LST, act_mode = .ALWAYS, period = 1, state_slot = 0, share_group = 1, cfg_a = 2, is_output = 1}
	g_sh.nodes[1] = mb.Mb3_Node{instance_id = 21, tile_kind = .LST, act_mode = .ALWAYS, period = 1, state_slot = 0, share_group = 1, cfg_a = 2, is_output = 0}
	rt_sh: mb.Mb3_Runtime
	mb.mb3_runtime_init(&rt_sh, &g_sh, 42)
	mb.mb3_step_tick(&rt_sh, 3, 0, 1, true, nil, -1)
	testing.expect_value(t, rt_sh.slots[0].lst_cell.clock.external_t, u64(2))
	tp := mb.mb3_analyze_topology(&g_sh)
	testing.expect_value(t, tp.n_shared_instances, 2)
	testing.expect(t, tp.has_multi_inst, "should detect multi-instance same tile")
	testing.expect_value(t, tp.unique_tile_kinds, 1)
}

@(test)
test_multigraph_feedback_and_causal_lesion :: proc(t: ^testing.T) {
	// Build a 3-node heterogeneous recurrent network:
	//   node 0 (LST) --WORD(d=0)--> node 1 (HOLO) --BIT(d=0)--> node 2 (CHR, output)
	//   node 2 --GATE(d=2, feedback)--> node 0 (delayed feedback!)
	//   node 0 --MAG(d=1, self-loop)--> node 0
	//   node 0 --GAIN(d=1, parallel edge)--> node 1
	g: mb.Mb3_Graph
	g.n_nodes = 3
	g.n_edges = 5
	g.nodes[0] = mb.Mb3_Node{instance_id = 1, tile_kind = .LST,  role = .FAST_ADAPT, act_mode = .ALWAYS, period = 1, state_slot = 0, cfg_a = 2, is_output = 0}
	g.nodes[1] = mb.Mb3_Node{instance_id = 2, tile_kind = .HOLO, role = .ROUTER,     act_mode = .ALWAYS, period = 1, state_slot = 1, cfg_a = 3, is_output = 0}
	g.nodes[2] = mb.Mb3_Node{instance_id = 3, tile_kind = .CHR,  role = .SYNTHESIZER,act_mode = .ALWAYS, period = 1, state_slot = 2, cfg_a = 1, is_output = 1}
	g.edges[0] = mb.Mb3_Edge{edge_id = 1, src = 0, dst = 1, port_kind = .WORD, delay = 0, weight = 1}
	g.edges[1] = mb.Mb3_Edge{edge_id = 2, src = 0, dst = 1, port_kind = .GAIN, delay = 1, weight = 1, is_feedback = 1}
	g.edges[2] = mb.Mb3_Edge{edge_id = 3, src = 1, dst = 2, port_kind = .WORD, delay = 0, weight = 1}
	g.edges[3] = mb.Mb3_Edge{edge_id = 4, src = 2, dst = 0, port_kind = .GATE, delay = 2, weight = 1, is_feedback = 1}
	g.edges[4] = mb.Mb3_Edge{edge_id = 5, src = 0, dst = 0, port_kind = .MAG,  delay = 1, weight = 1, is_feedback = 1}

	tp := mb.mb3_analyze_topology(&g)
	testing.expect_value(t, tp.n_self_loops, 1)
	testing.expect_value(t, tp.n_multi_loops, 1)
	testing.expect_value(t, tp.n_parallel_pairs, 1)

	sc := mb.mb3_eval_graph(&g, 0x1234, 4, -1)
	testing.expect(t, sc.delayed_delivered > 0, "delayed feedback buffers must deliver signals")
	testing.expect(t, sc.edges_delivered > 0, "edges must deliver signals")
	testing.expect(t, sc.donor_calls[0] > 0 && sc.donor_calls[2] > 0 && sc.donor_calls[5] > 0, "all 3 donors must execute")

	// Lesion node 2 (output) and node 0 (upstream) -> must produce measurable causal delta!
	lr := mb.mb3_causal_lesion(&g, 0x1234, 4)
	testing.expect(t, lr.causal_nodes >= 1, "at least output/upstream node must be causally active")
}

@(test)
test_coldh_full_network_continuation :: proc(t: ^testing.T) {
	rng := mb.mb3_rng_init(0x9988_7766)
	g := mb.mb3_random_graph(&rng)
	rt: mb.Mb3_Runtime
	mb.mb3_runtime_init(&rt, &g, 0x5544)
	for k in 0 ..< 48 {
		mb.mb3_step_tick(&rt, u8(k & 63), u8(k & 1), u8((k * 3) & 1), true, nil, -1)
	}
	res := mb.mb3_run_coldh_check(&rt)
	testing.expect(t, res.restore_exact, "Cold-H full runtime restore must be byte-exact")
	testing.expect(t, res.resume_parity, "Cold-H resumed 64-tick execution must match uninterrupted run")
	testing.expect(t, res.verified, "Cold-H CBWA_ABI_V2_5 verification must pass")
}
