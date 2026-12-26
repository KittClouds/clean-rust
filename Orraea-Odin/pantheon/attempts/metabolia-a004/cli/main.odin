package main

import "core:fmt"
import "core:os"
import "core:strings"
import mb "../src"

OUT_DIR :: "C:/orraea-odin-target/pantheon/runs/metabolia-a004"

hex32 :: proc(b: [32]u8, buf: ^[64]u8) -> string {
	digits := "0123456789abcdef"
	for i in 0 ..< 32 {
		buf[i * 2] = digits[(b[i] >> 4) & 0xF]
		buf[i * 2 + 1] = digits[b[i] & 0xF]
	}
	return string(buf[:])
}

write_file_str :: proc(path: string, content: string) {
	if os.write_entire_file(path, transmute([]u8)content) != nil {
		fmt.eprintfln("WRITE_ERR %s", path)
		os.exit(1)
	}
}

build_sample_runtime :: proc() -> mb.Mb4_Runtime {
	g: mb.Mb4_Graph
	g.n_nodes = 4; g.n_edges = 5; g.next_inst_id = 4; g.next_edge_id = 5
	g.nodes[0] = mb.Mb4_Node{instance_id = 10, tile_kind = .LST,  role = .FAST_ADAPT, act_mode = .ALWAYS, period = 1, subgraph_id = 1, state_slot = 0, share_group = 1, cfg_a = 2, is_output = 1}
	g.nodes[1] = mb.Mb4_Node{instance_id = 11, tile_kind = .LST,  role = .PERSISTENT, act_mode = .PERIODIC, period = 4, subgraph_id = 1, state_slot = 0, share_group = 1, cfg_a = 2, is_output = 0}
	g.nodes[2] = mb.Mb4_Node{instance_id = 12, tile_kind = .QST3, role = .VERIFIER,   act_mode = .ALWAYS, period = 1, subgraph_id = 2, state_slot = 2, share_group = 0, cfg_a = 1, is_output = 0}
	g.nodes[3] = mb.Mb4_Node{instance_id = 13, tile_kind = .SG2,  role = .ROUTER,     act_mode = .ALWAYS, period = 1, subgraph_id = 2, state_slot = 3, share_group = 0, cfg_a = 1, is_output = 1}
	g.edges[0] = mb.Mb4_Edge{edge_id = 0, src = 0, dst = 2, port_kind = .WORD, delay = 0, weight = 1}
	g.edges[1] = mb.Mb4_Edge{edge_id = 1, src = 2, dst = 3, port_kind = .MAG,  delay = 1, weight = 1, is_feedback = 1}
	g.edges[2] = mb.Mb4_Edge{edge_id = 2, src = 3, dst = 0, port_kind = .GATE, delay = 2, weight = 1, is_feedback = 1}
	g.edges[3] = mb.Mb4_Edge{edge_id = 3, src = 0, dst = 0, port_kind = .BIT,  delay = 1, weight = 1, is_feedback = 1}
	g.edges[4] = mb.Mb4_Edge{edge_id = 4, src = 0, dst = 2, port_kind = .GAIN, delay = 3, weight = 1, is_feedback = 1}
	rt: mb.Mb4_Runtime; sc: mb.Mb4_Query_Scratch
	mb.mb4_runtime_init(&rt, &g, 0xA004)
	for k in 0 ..< 48 {
		p := mb.mb4_query_pre(&rt, u8((k * 5) & 63), u8(k & 1), &sc, -1)
		mb.mb4_adapt_step(&rt, u8((k * 5) & 63), u8(k & 1), u8((k * 3) & 1), p, nil, -1)
	}
	return rt
}

main :: proc() {
	if len(os.args) == 3 && os.args[1] == "--dump-state" {
		rt := build_sample_runtime()
		buf := make([]u8, 4 + mb.MB4_SNAP_BYTES); defer delete(buf)
		nb, ok := mb.mb4_runtime_pack(&rt, buf)
		if !ok { os.exit(2) }
		if os.write_entire_file(os.args[2], buf[:nb]) != nil { os.exit(3) }
		sc: mb.Mb4_Query_Scratch
		for t in 0 ..< 128 {
			p := mb.mb4_query_pre(&rt, u8((t * 11 + 5) & 63), u8(t & 1), &sc, -1)
			mb.mb4_adapt_step(&rt, u8((t * 11 + 5) & 63), u8(t & 1), u8((t * 7 + 1) & 1), p, nil, -1)
		}
		dig := mb.mb4_runtime_digest(&rt); hbuf: [64]u8
		fmt.printfln("DUMP_OK bytes=%d tick=%d nodes=%d edges=%d next128_sha256=%s", nb, 48, int(rt.graph.n_nodes), int(rt.graph.n_edges), hex32(dig, &hbuf))
		return
	}
	if len(os.args) == 3 && os.args[1] == "--restore-state" {
		data, err := os.read_entire_file(os.args[2], context.allocator)
		if err != nil { os.exit(4) }
		defer delete(data)
		rt, verr := mb.mb4_runtime_unpack_validated(data)
		if verr != .OK { fmt.eprintfln("UNPACK_ERR %v", verr); os.exit(5) }
		sc: mb.Mb4_Query_Scratch
		for t in 0 ..< 128 {
			p := mb.mb4_query_pre(&rt, u8((t * 11 + 5) & 63), u8(t & 1), &sc, -1)
			mb.mb4_adapt_step(&rt, u8((t * 11 + 5) & 63), u8(t & 1), u8((t * 7 + 1) & 1), p, nil, -1)
		}
		dig := mb.mb4_runtime_digest(&rt); hbuf: [64]u8
		fmt.printfln("RESTORE_OK tick=%d nodes=%d edges=%d share0=%d next128_sha256=%s", rt.tick, int(rt.graph.n_nodes), int(rt.graph.n_edges), int(rt.graph.nodes[0].share_group), hex32(dig, &hbuf))
		return
	}

	dur_s: u64 = 605 // Full 10+ minute principal VIVARIUM crucible!
	if len(os.args) == 2 && os.args[1] == "--smoke" { dur_s = 2 }

	stats: mb.Mb4_Arena_Stats
	mb.mb4_run_crucible(dur_s, &stats)

	CONFIRM_SEED :: u64(0xDEAD_BEEF_A004)
	CONFIRM_SEEDS :: 32

	// Single-donor baselines on untouched confirmation population!
	bl_lst  := mb.mb4_make_single_donor(.LST)
	bl_qst3 := mb.mb4_make_single_donor(.QST3)
	bl_sg2  := mb.mb4_make_single_donor(.SG2)
	s_lst, _  := mb.mb4_eval_graph(&bl_lst, CONFIRM_SEED, CONFIRM_SEEDS, 64, -1, nil)
	s_qst3, _ := mb.mb4_eval_graph(&bl_qst3, CONFIRM_SEED, CONFIRM_SEEDS, 64, -1, nil)
	s_sg2, _  := mb.mb4_eval_graph(&bl_sg2, CONFIRM_SEED, CONFIRM_SEEDS, 64, -1, nil)

	// Address-space sweep for Best_Overall (A = 16, 32, 64)
	sw16, _ := mb.mb4_eval_graph(&stats.champions[0].graph, CONFIRM_SEED, 16, 16, -1, nil)
	sw32, _ := mb.mb4_eval_graph(&stats.champions[0].graph, CONFIRM_SEED, 16, 32, -1, nil)
	sw64, _ := mb.mb4_eval_graph(&stats.champions[0].graph, CONFIRM_SEED, 16, 64, -1, nil)

	cb := strings.builder_make(); defer strings.builder_destroy(&cb)
	fmt.sbprintf(&cb,
		"{{\n  \"schema\": \"PANTHEON-METABOLIA-A004-VIVARIUM-V01\",\n  \"duration_target_s\": %d,\n  \"elapsed_ms\": %d,\n  \"graphs_eval\": %d,\n  \"rejected_invalid\": %d,\n  \"total_ticks\": %d,\n  \"ticks_per_sec\": %d,\n  \"max_nodes_seen\": %d,\n  \"max_edges_seen\": %d,\n  \"max_same_kind_seen\": %d,\n  \"coverage\": {{\n    \"multi_inst_same_tile\": %d,\n    \"self_recurrent\": %d,\n    \"nontrivial_sccs\": %d,\n    \"multi_timescale\": %d,\n    \"hierarchical\": %d,\n    \"shared_state\": %d\n  }},\n  \"donor_calls\": [%d, %d, %d, %d, %d, %d, %d, %d, %d, %d, %d, %d],\n  \"baselines_confirm_pm\": {{\"LST\": %d, \"QST3\": %d, \"SG2\": %d}},\n  \"best_overall_addr_sweep_pm\": {{\"A16\": %d, \"A32\": %d, \"A64\": %d}},\n  \"champions\": [\n",
		dur_s, stats.elapsed_ms, stats.graphs_eval, stats.rejected_invalid, stats.total_ticks, stats.ticks_per_sec,
		stats.max_nodes_seen, stats.max_edges_seen, stats.max_same_kind_seen,
		stats.multi_inst_same_tile, stats.self_recurrent, stats.nontrivial_sccs,
		stats.multi_timescale, stats.hierarchical, stats.shared_state,
		stats.donor_calls[0], stats.donor_calls[1], stats.donor_calls[2], stats.donor_calls[3],
		stats.donor_calls[4], stats.donor_calls[5], stats.donor_calls[6], stats.donor_calls[7],
		stats.donor_calls[8], stats.donor_calls[9], stats.donor_calls[10], stats.donor_calls[11],
		s_lst.overall_pm, s_qst3.overall_pm, s_sg2.overall_pm,
		sw16.overall_pm, sw32.overall_pm, sw64.overall_pm)

	for i in 0 ..< 6 {
		ch := stats.champions[i]
		csc, _ := mb.mb4_eval_graph(&ch.graph, CONFIRM_SEED, CONFIRM_SEEDS, 64, -1, nil)
		cr := mb.mb4_causal_verify(&ch.graph, CONFIRM_SEED, 8)
		tp := ch.topo
		comma := "," if i < 5 else ""
		fmt.sbprintf(&cb,
			"    {{\"role\": \"%s\", \"n_nodes\": %d, \"n_edges\": %d, \"unique_kinds\": %d, \"max_same_kind\": %d, \"unique_configs\": %d, \"n_subgraphs\": %d, \"n_periods\": %d, \"n_sccs\": %d, \"n_nontrivial_sccs\": %d, \"max_scc_size\": %d, \"n_self_loops\": %d, \"n_shared\": %d, \"conf_overall_pm\": %d, \"h0_virg\": %d, \"h1_stab\": %d, \"h2_abrupt\": %d, \"h3_drift\": %d, \"h4_recur\": %d, \"h5_indep\": %d, \"h6_burst\": %d, \"h7_apate\": %d, \"h8_ctx\": %d, \"h9_hid\": %d, \"h10_comp\": %d, \"h11_lag\": %d, \"h12_walsh\": %d, \"h13_ret\": %d, \"edges_delivered\": %d, \"edges_consumed\": %d, \"delayed_delivered\": %d, \"state_changing_nodes\": %d, \"pred_changing_nodes\": %d, \"beneficial_nodes\": %d, \"harmful_nodes\": %d, \"max_benefit_pm\": %d}}%s\n",
			ch.role, tp.n_nodes, tp.n_edges, tp.unique_tile_kinds, tp.max_same_kind,
			tp.unique_configs, tp.n_subgraphs, tp.n_distinct_periods, tp.n_sccs, tp.n_nontrivial_sccs,
			tp.max_scc_size, tp.n_self_loops, tp.n_shared_instances,
			csc.overall_pm, csc.hab_pm[0], csc.hab_pm[1], csc.hab_pm[2], csc.hab_pm[3], csc.hab_pm[4],
			csc.hab_pm[5], csc.hab_pm[6], csc.hab_pm[7], csc.hab_pm[8], csc.hab_pm[9], csc.hab_pm[10],
			csc.hab_pm[11], csc.hab_pm[12], csc.hab_pm[13],
			csc.edges_delivered, csc.edges_consumed, csc.delayed_delivered,
			cr.state_changing_nodes, cr.pred_changing_nodes, cr.beneficial_nodes, cr.harmful_nodes, cr.max_benefit_pm, comma)
	}
	fmt.sbprintf(&cb, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/VIVARIUM-A004-RESULTS.json", strings.to_string(cb))

	rt_snap := build_sample_runtime()
	ch_res := mb.mb4_run_coldh_check(&rt_snap)
	fh_buf, eh_buf: [64]u8
	fh := hex32(ch_res.frontier_digest, &fh_buf)
	eh := hex32(ch_res.envelope_digest, &eh_buf)
	hb := strings.builder_make(); defer strings.builder_destroy(&hb)
	fmt.sbprintf(&hb,
		"{{\n  \"schema\": \"PANTHEON-METABOLIA-A004-COLDH-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"state_bytes\": %d,\n  \"frontier_digest\": \"%s\",\n  \"envelope_digest\": \"%s\",\n  \"seal_verdict\": \"%v\",\n  \"verify_ok\": \"%v\",\n  \"verify_tamper\": \"%v\",\n  \"verify_broken_chain\": \"%v\",\n  \"restore_exact\": %v,\n  \"resume_parity\": %v,\n  \"reject_malformed\": %v,\n  \"reject_bad_share\": %v,\n  \"reject_bad_pend\": %v,\n  \"verified\": %v\n}}\n",
		ch_res.abi_version, ch_res.state_bytes, fh, eh, ch_res.seal_verdict, ch_res.verify_ok, ch_res.verify_tamper, ch_res.verify_broken,
		ch_res.restore_exact, ch_res.resume_parity, ch_res.reject_malformed, ch_res.reject_bad_share, ch_res.reject_bad_pend, ch_res.verified)
	write_file_str(OUT_DIR + "/COLDH-CONTINUATION-RECEIPT.json", strings.to_string(hb))

	if !ch_res.verified { os.exit(1) }
	fmt.printfln("VIVARIUM_A004_OK elapsed_ms=%d graphs=%d ticks=%d tps=%d bl_lst=%d bl_qst3=%d bl_sg2=%d best=%d coldh=%v",
		stats.elapsed_ms, stats.graphs_eval, stats.total_ticks, stats.ticks_per_sec,
		s_lst.overall_pm, s_qst3.overall_pm, s_sg2.overall_pm, stats.champions[0].score.overall_pm, ch_res.verified)
}
