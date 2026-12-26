package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import sym "../src"

hab_name :: proc(h: sym.Sym_Habitat) -> string {
	switch h {
	case .H0_PARITY:         return "H0_PARITY"
	case .H1_DELAYED_PARITY: return "H1_DELAYED_PARITY"
	case .H2_BINARY_ADD:     return "H2_BINARY_ADD"
	case .H3_REVERSAL:       return "H3_REVERSAL"
	case .H4_BOUNDED_SORT:   return "H4_BOUNDED_SORT"
	case .H5_COMP_BOOLEAN:   return "H5_COMP_BOOLEAN"
	case .H6_CHANGING_RULE:  return "H6_CHANGING_RULE"
	}
	return "UNKNOWN"
}

ctrl_name :: proc(c: sym.Sym_Control) -> string {
	switch c {
	case .MONOLITHIC:        return "MONOLITHIC"
	case .INDEPENDENT:       return "INDEPENDENT"
	case .COMM_FIXED_SHARED: return "COMM_FIXED_SHARED"
	case .COMM_FIXED_DIFF:   return "COMM_FIXED_DIFF"
	case .MULTISTREAM_MIX:   return "MULTISTREAM_MIX"
	case .SHUFFLED_COMM:     return "SHUFFLED_COMM"
	case .DELAYED_COMM:      return "DELAYED_COMM"
	case .MATCHED_RANDOM:    return "MATCHED_RANDOM"
	case .ORACLE_CEILING:    return "ORACLE_CEILING"
	}
	return "UNKNOWN"
}

topo_name :: proc(tp: sym.Sym_Topology) -> string {
	switch tp {
	case .INDEPENDENT: return "INDEPENDENT"
	case .RING:        return "RING"
	case .GRID:        return "GRID"
	case .STAR:        return "STAR"
	case .RANDOM:      return "RANDOM"
	case .EXPANDER:    return "EXPANDER"
	case .HYPERCUBE:   return "HYPERCUBE"
	case .ALL_TO_ALL:  return "ALL_TO_ALL"
	}
	return "UNKNOWN"
}

pct :: proc(ok, tot: u64) -> f64 {
	if tot == 0 { return 0.0 }
	return 100.0 * f64(ok) / f64(tot)
}

emit_json_row :: proc(
	b: ^strings.Builder,
	sweep: string,
	h: sym.Sym_Habitat,
	ctrl: sym.Sym_Control,
	topo: sym.Sym_Topology,
	n: int,
	shared_s: string,
	adapt: bool,
	upd: sym.Sym_Update_Mode,
	stp: sym.Sym_Stop_Mode,
	met: sym.Sym_Metrics,
	rec: sym.Sym_Receipt_64,
	first: ^bool,
) {
	if !first^ { fmt.sbprint(b, ",\n") }
	first^ = false
	fmt.sbprint(b, "    {")
	fmt.sbprintf(b, "\"sweep\":\"%s\",\"habitat\":\"%s\",\"control\":\"%s\",\"topo\":\"%s\",\"n\":%d,",
		sweep, hab_name(h), ctrl_name(ctrl), topo_name(topo), n)
	fmt.sbprintf(b, "\"shared\":\"%s\",\"adaptive_g\":%v,\"update\":\"%s\",\"stop\":\"%s\",",
		shared_s, adapt, "ASYNC" if upd == .ASYNC else "SYNC", "EARLY_STOP" if stp == .EARLY_STOP else "FIXED")
	fmt.sbprintf(b, "\"bit_ok\":%d,\"bit_tot\":%d,\"seq_ok\":%d,\"seq_tot\":%d,",
		met.bit_ok, met.bit_tot, met.seq_ok, met.seq_tot)
	fmt.sbprintf(b, "\"shift_bit_ok\":%d,\"shift_bit_tot\":%d,\"shift_seq_ok\":%d,\"shift_seq_tot\":%d,",
		met.shift_bit_ok, met.shift_bit_tot, met.shift_seq_ok, met.shift_seq_tot)
	fmt.sbprintf(b, "\"p1_ok\":%d,\"p1_tot\":%d,\"p2_ok\":%d,\"p2_tot\":%d,\"ret_a_ok\":%d,\"ret_a_tot\":%d,\"recov_evals\":%d,",
		met.p1_bit_ok, met.p1_bit_tot, met.p2_bit_ok, met.p2_bit_tot, met.ret_a_ok, met.ret_a_tot, met.recov_evals)
	fmt.sbprintf(b, "\"state_bits\":%d,\"state_bytes\":%d,\"law_bytes\":%d,",
		met.state_bits, met.state_bytes, met.law_bytes)
	fmt.sbprintf(b, "\"msg_bits\":%d,\"msg_bytes\":%d,\"prim_ops\":%d,\"passes_run\":%d,\"passes_max\":%d,",
		met.cnt.msg_bits, (met.cnt.msg_bits + 7) >> 3, met.cnt.prim_ops, met.cnt.passes_run, met.cnt.passes_max)
	fmt.sbprintf(b, "\"search_evals\":%d,\"obs_count\":%d,",
		met.cnt.search_evals, met.cnt.obs_count)
	fmt.sbprintf(b, "\"origin_root\":\"0x%016x\"", rec.origin_root)
	fmt.sbprint(b, "}")
}

main :: proc() {
	out_path := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) {
			out_path = os.args[i + 1]
			i += 1
		}
	}

	t0 := time.now()
	root: u64 = 0x594D_B100_0001_0001
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	fmt.sbprint(&b, "{\n")
	fmt.sbprintf(&b, "  \"schema\": \"symbiogenesis-a001-raw-v1\",\n")
	fmt.sbprintf(&b, "  \"seeds\": %d,\n", sym.SYM_SEEDS)
	fmt.sbprintf(&b, "  \"size_of_proc_8\": %d,\n", size_of(sym.Sym_Proc_8))
	fmt.sbprintf(&b, "  \"size_of_receipt_64\": %d,\n", size_of(sym.Sym_Receipt_64))

	// Topology invariant table for N in {4, 8, 16, 32, 64}
	fmt.sbprint(&b, "  \"graph_stats\": [\n")
	g_first := true
	topos := [6]sym.Sym_Topology{.RING, .GRID, .STAR, .RANDOM, .EXPANDER, .HYPERCUBE}
	sizes := [5]int{4, 8, 16, 32, 64}
	fmt.println("=== GRAPH INVARIANTS (N in {4,8,16,32,64}) ===")
	for n in sizes {
		for tp in topos {
			g: sym.Sym_Graph
			sym.sym_build_graph(&g, tp, n, 12345)
			if !g_first { fmt.sbprint(&b, ",\n") }
			g_first = false
			fmt.sbprint(&b, "    {")
			fmt.sbprintf(&b, "\"n\":%d,\"topo\":\"%s\",\"edges\":%d,\"min_deg\":%d,\"max_deg\":%d,\"diam\":%d",
				n, topo_name(tp), g.edges, g.min_deg, g.max_deg, g.diam)
			fmt.sbprint(&b, "}")
		}
		// Print compact row for N=8, 16, 32, 64 summary
		if n == 64 {
			fmt.printf("N=%d:", n)
			for tp in topos {
				g: sym.Sym_Graph
				sym.sym_build_graph(&g, tp, n, 12345)
				fmt.printf(" %s(e=%d,d=%d)", topo_name(tp), g.edges, g.diam)
			}
			fmt.println()
		}
	}
	fmt.sbprint(&b, "\n  ],\n  \"runs\": [\n")
	first := true

	// === SWEEP A: Cell-Count x Geometry on H4_BOUNDED_SORT & H5_COMP_BOOLEAN ===
	fmt.println("\n=== SWEEP A: N in {4,8,16,32,64} x 6 Geometries (COMM_FIXED_SHARED, 8 seeds) ===")
	for h in ([]sym.Sym_Habitat{.H4_BOUNDED_SORT, .H5_COMP_BOOLEAN}) {
		fmt.printf("\n--- %s ---\n", hab_name(h))
		fmt.println("N  | TOPO      | BitAcc | ExAcc  | StateB | LawB |   MsgB |    PrimOps")
		for n in sizes {
			for tp in topos {
				met, rec := sym.sym_run_config(h, .COMM_FIXED_SHARED, tp, n, 1, false, .SYNC, .FIXED, sym.SYM_SEEDS, root)
				root = rec.origin_root
				emit_json_row(&b, "A_SCALE_GEOM", h, .COMM_FIXED_SHARED, tp, n, "SHARED", false, .SYNC, .FIXED, met, rec, &first)
				if n == 8 || n == 32 || n == 64 {
					fmt.printf("%2d | %-9s | %5.2f%% | %5.2f%% | %6d | %4d | %6d | %10d\n",
						n, topo_name(tp), pct(met.bit_ok, met.bit_tot), pct(met.seq_ok, met.seq_tot),
						met.state_bytes, met.law_bytes, (met.cnt.msg_bits + 7) >> 3, met.cnt.prim_ops)
				}
			}
		}
	}

	// === SWEEP B: Full 9-Control x 7-Habitat Matrix (N=8, base_topo=RING/HYPERCUBE) ===
	fmt.println("\n=== SWEEP B: 9 Controls (incl. labelled ORACLE_CEILING) x 7 Habitats (N=8, 8 seeds) ===")
	ctrls := [9]sym.Sym_Control{
		.MONOLITHIC, .INDEPENDENT, .COMM_FIXED_SHARED, .COMM_FIXED_DIFF,
		.MULTISTREAM_MIX, .SHUFFLED_COMM, .DELAYED_COMM, .MATCHED_RANDOM, .ORACLE_CEILING,
	}
	for hi in 0..<7 {
		h := sym.Sym_Habitat(hi)
		base_tp := sym.Sym_Topology.RING if (h == .H0_PARITY || h == .H1_DELAYED_PARITY || h == .H2_BINARY_ADD || h == .H6_CHANGING_RULE) else sym.Sym_Topology.EXPANDER
		fmt.printf("\n--- %s (base=%s) ---\n", hab_name(h), topo_name(base_tp))
		fmt.println("CONTROL            | BitAcc | ExAcc  | ShftEx | StB | LawB |   MsgB |    PrimOps")
		for c in ctrls {
			sh_s := "SHARED" if c == .COMM_FIXED_SHARED else ("DIFF" if c != .ORACLE_CEILING else "ORACLE")
			met, rec := sym.sym_run_config(h, c, base_tp, 8, -1, false, .SYNC, .FIXED, sym.SYM_SEEDS, root)
			root = rec.origin_root
			emit_json_row(&b, "B_CONTROLS", h, c, sym.Sym_Topology(rec.topo_id), int(rec.n_cells), sh_s, false, .SYNC, .FIXED, met, rec, &first)
			fmt.printf("%-18s | %5.2f%% | %5.2f%% | %5.2f%% | %3d | %4d | %6d | %10d\n",
				ctrl_name(c),
				pct(met.bit_ok, met.bit_tot), pct(met.seq_ok, met.seq_tot), pct(met.shift_seq_ok, met.shift_seq_tot),
				met.state_bytes, met.law_bytes, (met.cnt.msg_bits + 7) >> 3, met.cnt.prim_ops)
		}
	}

	// === SWEEP C: Factorial Axes (STATIC vs ADAPTIVE G, SYNC vs ASYNC, FIXED vs EARLY_STOP) ===
	fmt.println("\n=== SWEEP C: Architectural Axes (N=8, 8 seeds) ===")
	fmt.println("AXIS     | HABITAT          | CFG              | BitAcc | ExAcc  | Passes |   MsgB |    PrimOps")
	for h in ([]sym.Sym_Habitat{.H3_REVERSAL, .H5_COMP_BOOLEAN, .H6_CHANGING_RULE}) {
		for adapt in ([]bool{false, true}) {
			met, rec := sym.sym_run_config(h, .COMM_FIXED_DIFF, .RING, 8, 0, adapt, .SYNC, .FIXED, sym.SYM_SEEDS, root)
			root = rec.origin_root
			lbl := "ADAPTIVE_G" if adapt else "STATIC_G"
			emit_json_row(&b, "C_ADAPTIVE", h, .COMM_FIXED_DIFF, .RING, 8, "DIFF", adapt, .SYNC, .FIXED, met, rec, &first)
			fmt.printf("EDGE_G   | %-16s | %-16s | %5.2f%% | %5.2f%% | %6d | %6d | %10d\n",
				hab_name(h), lbl, pct(met.bit_ok, met.bit_tot), pct(met.seq_ok, met.seq_tot),
				met.cnt.passes_run, (met.cnt.msg_bits + 7) >> 3, met.cnt.prim_ops)
		}
	}
	for h in ([]sym.Sym_Habitat{.H4_BOUNDED_SORT, .H5_COMP_BOOLEAN}) {
		for upd in ([]sym.Sym_Update_Mode{.SYNC, .ASYNC}) {
			met, rec := sym.sym_run_config(h, .COMM_FIXED_SHARED, .GRID, 8, 1, false, upd, .FIXED, sym.SYM_SEEDS, root)
			root = rec.origin_root
			lbl := "ASYNC" if upd == .ASYNC else "SYNC"
			emit_json_row(&b, "C_SYNC_ASYNC", h, .COMM_FIXED_SHARED, .GRID, 8, "SHARED", false, upd, .FIXED, met, rec, &first)
			fmt.printf("UPD_MODE | %-16s | %-16s | %5.2f%% | %5.2f%% | %6d | %6d | %10d\n",
				hab_name(h), lbl, pct(met.bit_ok, met.bit_tot), pct(met.seq_ok, met.seq_tot),
				met.cnt.passes_run, (met.cnt.msg_bits + 7) >> 3, met.cnt.prim_ops)
		}
		for stp in ([]sym.Sym_Stop_Mode{.FIXED, .EARLY_STOP}) {
			met, rec := sym.sym_run_config(h, .COMM_FIXED_SHARED, .EXPANDER, 8, 1, false, .SYNC, stp, sym.SYM_SEEDS, root)
			root = rec.origin_root
			lbl := "EARLY_STOP" if stp == .EARLY_STOP else "FIXED"
			emit_json_row(&b, "C_STOP_MODE", h, .COMM_FIXED_SHARED, .EXPANDER, 8, "SHARED", false, .SYNC, stp, met, rec, &first)
			fmt.printf("STOP     | %-16s | %-16s | %5.2f%% | %5.2f%% | %6d | %6d | %10d\n",
				hab_name(h), lbl, pct(met.bit_ok, met.bit_tot), pct(met.seq_ok, met.seq_tot),
				met.cnt.passes_run, (met.cnt.msg_bits + 7) >> 3, met.cnt.prim_ops)
		}
	}

	// === SWEEP D: H6_CHANGING_RULE Retention / Forgetting Detail ===
	fmt.println("\n=== SWEEP D: H6_CHANGING_RULE (Rule A -> unannounced Rule B, N=8, 8 seeds) ===")
	fmt.println("CONFIG                 | P1_A   | P2_B   | Ret_A  | RecovEvals")
	for c in ([]sym.Sym_Control{.MONOLITHIC, .COMM_FIXED_SHARED, .COMM_FIXED_DIFF}) {
		met, rec := sym.sym_run_config(.H6_CHANGING_RULE, c, .RING, 8, -1, false, .SYNC, .FIXED, sym.SYM_SEEDS, root)
		root = rec.origin_root
		sh_s := "SHARED" if c == .COMM_FIXED_SHARED else "DIFF"
		emit_json_row(&b, "D_FORGETTING", .H6_CHANGING_RULE, c, sym.Sym_Topology(rec.topo_id), int(rec.n_cells), sh_s, false, .SYNC, .FIXED, met, rec, &first)
		fmt.printf("%-22s | %5.2f%% | %5.2f%% | %5.2f%% | %10d\n",
			ctrl_name(c), pct(met.p1_bit_ok, met.p1_bit_tot), pct(met.p2_bit_ok, met.p2_bit_tot),
			pct(met.ret_a_ok, met.ret_a_tot), met.recov_evals)
	}

	elapsed_ms := time.duration_milliseconds(time.since(t0))
	fmt.sbprint(&b, "\n  ],\n")
	fmt.sbprintf(&b, "  \"final_receipt_root\": \"0x%016x\",\n", root)
	fmt.sbprintf(&b, "  \"elapsed_ms_non_det\": %.3f\n", elapsed_ms)
	fmt.sbprint(&b, "}\n")

	// Strip non-deterministic wall time from output JSON for byte-identical dual-pass determinism!
	raw := strings.to_string(b)
	idx := strings.last_index(raw, ",\n  \"elapsed_ms_non_det\"")
	det_raw := raw
	if idx > 0 {
		det_raw = strings.concatenate({raw[:idx], "\n}\n"})
	}
	fmt.printf("\nFINAL_RECEIPT_ROOT=0x%016x elapsed=%.1f ms\n", root, elapsed_ms)
	if len(out_path) > 0 {
		err := os.write_entire_file(out_path, transmute([]u8)det_raw)
		if err != nil {
			fmt.eprintf("write failed: %v\n", err)
			os.exit(1)
		}
		fmt.printf("Wrote %s (%d bytes)\n", out_path, len(det_raw))
	}
}
