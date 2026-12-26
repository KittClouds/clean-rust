package main

import "core:fmt"
import "core:os"
import "core:strings"
import mb "../src"

OUT_DIR :: "C:/orraea-odin-target/pantheon/runs/metabolia-a003"

hex32 :: proc(b: [32]u8, buf: ^[64]u8) -> string {
	digits := "0123456789abcdef"
	for i in 0 ..< 32 {
		buf[i * 2] = digits[(b[i] >> 4) & 0xF]
		buf[i * 2 + 1] = digits[b[i] & 0xF]
	}
	return string(buf[:])
}

write_file_str :: proc(path: string, content: string) {
	err := os.write_entire_file(path, transmute([]u8)content)
	if err != nil {
		fmt.eprintfln("WRITE_ERR %s", path)
		os.exit(1)
	}
}

build_sample_runtime :: proc() -> mb.Mb3_Runtime {
	rng := mb.mb3_rng_init(0xA003_2026)
	g := mb.mb3_random_graph(&rng)
	// Force rich multi-instance + self-loop + feedback + shared state + hierarchy for fresh-process restore proof
	g.n_nodes = 4
	g.n_edges = 5
	g.nodes[0] = mb.Mb3_Node{instance_id = 101, tile_kind = .LST,  role = .FAST_ADAPT, act_mode = .ALWAYS, period = 1, subgraph_id = 1, state_slot = 0, share_group = 1, cfg_a = 2, is_output = 1}
	g.nodes[1] = mb.Mb3_Node{instance_id = 102, tile_kind = .LST,  role = .PERSISTENT, act_mode = .PERIODIC, period = 4, subgraph_id = 1, state_slot = 0, share_group = 1, cfg_a = 2, is_output = 0}
	g.nodes[2] = mb.Mb3_Node{instance_id = 103, tile_kind = .HOLO, role = .ROUTER, act_mode = .ALWAYS, period = 2, subgraph_id = 2, state_slot = 2, share_group = 0, cfg_a = 3, is_output = 0}
	g.nodes[3] = mb.Mb3_Node{instance_id = 104, tile_kind = .WV,   role = .REGULATOR, act_mode = .ALWAYS, period = 1, subgraph_id = 2, state_slot = 3, share_group = 0, cfg_a = 1, cfg_b = 6, cfg_c = 4, is_output = 0}
	g.edges[0] = mb.Mb3_Edge{edge_id = 1, src = 0, dst = 2, port_kind = .WORD, delay = 0, weight = 1}
	g.edges[1] = mb.Mb3_Edge{edge_id = 2, src = 2, dst = 3, port_kind = .MAG,  delay = 1, weight = 1, is_feedback = 1}
	g.edges[2] = mb.Mb3_Edge{edge_id = 3, src = 3, dst = 0, port_kind = .GATE, delay = 2, weight = 1, is_feedback = 1}
	g.edges[3] = mb.Mb3_Edge{edge_id = 4, src = 0, dst = 0, port_kind = .BIT,  delay = 1, weight = 1, is_feedback = 1}
	g.edges[4] = mb.Mb3_Edge{edge_id = 5, src = 0, dst = 2, port_kind = .GAIN, delay = 3, weight = 1, is_feedback = 1}

	rt: mb.Mb3_Runtime
	mb.mb3_runtime_init(&rt, &g, 0x7777)
	for k in 0 ..< 32 {
		mb.mb3_step_tick(&rt, u8((k * 5) & 63), u8(k & 1), u8((k * 3) & 1), true, nil, -1)
	}
	return rt
}

main :: proc() {
	if len(os.args) == 3 && os.args[1] == "--dump-state" {
		rt := build_sample_runtime()
		buf := make([]u8, 4 + mb.MB3_SNAP_BYTES)
		defer delete(buf)
		nb, ok := mb.mb3_runtime_pack(&rt, buf)
		if !ok { os.exit(2) }
		if os.write_entire_file(os.args[2], buf[:nb]) != nil { os.exit(3) }
		// Also advance 64 ticks in-process to print expected resumed digest!
		for t in 0 ..< 64 {
			mb.mb3_step_tick(&rt, u8((t * 7 + 3) & 63), u8(t & 1), u8((t * 13) & 1), true, nil, -1)
		}
		dig := mb.mb3_runtime_digest(&rt)
		hbuf: [64]u8
		fmt.printfln("DUMP_OK bytes=%d tick=%d nodes=%d edges=%d next64_sha256=%s",
			nb, 32, int(rt.graph.n_nodes), int(rt.graph.n_edges), hex32(dig, &hbuf))
		return
	}
	if len(os.args) == 3 && os.args[1] == "--restore-state" {
		data, err := os.read_entire_file(os.args[2], context.allocator)
		if err != nil { os.exit(4) }
		defer delete(data)
		rt, ok := mb.mb3_runtime_unpack(data)
		if !ok { os.exit(5) }
		for t in 0 ..< 64 {
			mb.mb3_step_tick(&rt, u8((t * 7 + 3) & 63), u8(t & 1), u8((t * 13) & 1), true, nil, -1)
		}
		dig := mb.mb3_runtime_digest(&rt)
		hbuf: [64]u8
		fmt.printfln("RESTORE_OK tick=%d nodes=%d edges=%d share0=%d next64_sha256=%s",
			rt.tick, int(rt.graph.n_nodes), int(rt.graph.n_edges), int(rt.graph.nodes[0].share_group), hex32(dig, &hbuf))
		return
	}

	dur_s: u64 = 605 // Full 10+ minute principal multi-instance crucible!
	if len(os.args) == 2 && os.args[1] == "--smoke" { dur_s = 2 }

	stats: mb.Mb3_Arena_Stats
	mb.mb3_run_crucible(dur_s, &stats)

	CONFIRM_SEED :: u64(0xCAFE_BEEF_2026)
	CONFIRM_SEEDS :: 64

	cb := strings.builder_make()
	defer strings.builder_destroy(&cb)
	fmt.sbprintf(&cb,
		"{{\n  \"schema\": \"PANTHEON-METABOLIA-A003-RESULTS-V01\",\n  \"duration_target_s\": %d,\n  \"elapsed_ms\": %d,\n  \"graphs_eval\": %d,\n  \"total_ticks\": %d,\n  \"ticks_per_sec\": %d,\n  \"max_nodes_seen\": %d,\n  \"max_edges_seen\": %d,\n  \"max_same_kind_seen\": %d,\n  \"coverage\": {{\n    \"multi_inst_same_tile\": %d,\n    \"self_recurrent_graphs\": %d,\n    \"multi_inst_loops\": %d,\n    \"multi_loop_graphs\": %d,\n    \"parallel_convergent\": %d,\n    \"multi_timescale\": %d,\n    \"hierarchical_graphs\": %d,\n    \"shared_state_graphs\": %d,\n    \"hetero_plus_repeat\": %d\n  }},\n  \"donor_calls\": [%d, %d, %d, %d, %d, %d, %d, %d],\n  \"champions\": [\n",
		dur_s, stats.elapsed_ms, stats.graphs_eval, stats.total_ticks, stats.ticks_per_sec,
		stats.max_nodes_seen, stats.max_edges_seen, stats.max_same_kind_seen,
		stats.multi_inst_same_tile, stats.self_recurrent_graphs, stats.multi_inst_loops,
		stats.multi_loop_graphs, stats.parallel_convergent, stats.multi_timescale,
		stats.hierarchical_graphs, stats.shared_state_graphs, stats.hetero_plus_repeat,
		stats.donor_calls[0], stats.donor_calls[1], stats.donor_calls[2], stats.donor_calls[3],
		stats.donor_calls[4], stats.donor_calls[5], stats.donor_calls[6], stats.donor_calls[7])

	for i in 0 ..< 6 {
		ch := stats.champions[i]
		csc := mb.mb3_eval_graph(&ch.graph, CONFIRM_SEED, CONFIRM_SEEDS, -1)
		lr := mb.mb3_causal_lesion(&ch.graph, CONFIRM_SEED, 16)
		tp := ch.topo
		comma := "," if i < 5 else ""
		fmt.sbprintf(&cb,
			"    {{\"role\": \"%s\", \"n_nodes\": %d, \"n_edges\": %d, \"unique_tile_kinds\": %d, \"max_same_kind\": %d, \"unique_configs\": %d, \"n_subgraphs\": %d, \"n_distinct_periods\": %d, \"n_self_loops\": %d, \"n_multi_loops\": %d, \"n_parallel_pairs\": %d, \"n_shared_instances\": %d, \"conf_overall_pm\": %d, \"h0_virg\": %d, \"h1_stab\": %d, \"h2_abrupt\": %d, \"h3_drift\": %d, \"h4_recur\": %d, \"h5_indep\": %d, \"h6_burst\": %d, \"h8_ctx\": %d, \"h9_hid\": %d, \"edges_delivered\": %d, \"delayed_delivered\": %d, \"oscillations\": %d, \"convergences\": %d, \"divergences\": %d, \"causal_nodes\": %d, \"total_nodes\": %d, \"max_lesion_delta_pm\": %d}}%s\n",
			ch.role, tp.n_nodes, tp.n_edges, tp.unique_tile_kinds, tp.max_same_kind,
			tp.unique_configs, tp.n_subgraphs, tp.n_distinct_periods, tp.n_self_loops,
			tp.n_multi_loops, tp.n_parallel_pairs, tp.n_shared_instances,
			csc.overall_pm, csc.h0_virgin_pm, csc.h1_stable_pm, csc.h2_abrupt_pm,
			csc.h3_drift_pm, csc.h4_recur_pm, csc.h5_indep_pm, csc.h6_burst_pm,
			csc.h8_ctx_pm, csc.h9_hid_pm,
			csc.edges_delivered, csc.delayed_delivered, csc.oscillations, csc.convergences, csc.divergences,
			lr.causal_nodes, lr.total_nodes, lr.max_delta_pm, comma)
	}
	fmt.sbprintf(&cb, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/POLYGENESIS-A003-RESULTS.json", strings.to_string(cb))

	// Cold-H complete network continuation receipt
	rt_snap := build_sample_runtime()
	ch_res := mb.mb3_run_coldh_check(&rt_snap)
	fh_buf, eh_buf: [64]u8
	fh := hex32(ch_res.frontier_digest, &fh_buf)
	eh := hex32(ch_res.envelope_digest, &eh_buf)
	hb := strings.builder_make()
	defer strings.builder_destroy(&hb)
	fmt.sbprintf(&hb,
		"{{\n  \"schema\": \"PANTHEON-METABOLIA-A003-COLDH-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"state_bytes\": %d,\n  \"frontier_digest\": \"%s\",\n  \"envelope_digest\": \"%s\",\n  \"seal_verdict\": \"%v\",\n  \"verify_ok\": \"%v\",\n  \"verify_tamper\": \"%v\",\n  \"verify_broken_chain\": \"%v\",\n  \"restore_exact\": %v,\n  \"resume_parity\": %v,\n  \"verified\": %v\n}}\n",
		ch_res.abi_version, ch_res.state_bytes, fh, eh, ch_res.seal_verdict, ch_res.verify_ok, ch_res.verify_tamper, ch_res.verify_broken, ch_res.restore_exact, ch_res.resume_parity, ch_res.verified)
	write_file_str(OUT_DIR + "/COLDH-CONTINUATION-RECEIPT.json", strings.to_string(hb))

	if !ch_res.verified { os.exit(1) }
	fmt.printfln("POLYGENESIS_A003_OK elapsed_ms=%d graphs=%d ticks=%d tps=%d multi_inst=%d self_loop=%d hier=%d shared=%d coldh=%v",
		stats.elapsed_ms, stats.graphs_eval, stats.total_ticks, stats.ticks_per_sec,
		stats.multi_inst_same_tile, stats.self_recurrent_graphs, stats.hierarchical_graphs, stats.shared_state_graphs, ch_res.verified)
}
