package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import s2 "../src"

hab_name :: proc(h: s2.S2_Habitat) -> string {
	switch h {
	case .H0_PARITY:         return "H0_PARITY"
	case .H1_DELAYED_PARITY: return "H1_DELAYED_PARITY"
	case .H2_BINARY_ADD:     return "H2_BINARY_ADD"
	case .H3_REVERSAL:       return "H3_REVERSAL"
	case .H4_BOUNDED_SORT:   return "H4_BOUNDED_SORT"
	case .H5_COMP_BOOLEAN:   return "H5_COMP_BOOLEAN"
	case .H6_CHANGING_RULE:  return "H6_CHANGING_RULE"
	case .H7_ROLE_PIPELINE:  return "H7_ROLE_PIPELINE"
	}
	return "UNKNOWN"
}

ctrl_name :: proc(c: s2.S2_Control) -> string {
	switch c {
	case .MONOLITHIC:        return "MONOLITHIC"
	case .INDEPENDENT:       return "INDEPENDENT"
	case .COMM_FIXED_SHARED: return "COMM_FIXED_SHARED"
	case .COMM_FIXED_DIFF:   return "COMM_FIXED_DIFF"
	case .MULTISTREAM_MIX:   return "MULTISTREAM_MIX"
	case .SHUFFLED_COMM:     return "SHUFFLED_COMM"
	case .DELAYED_COMM:      return "DELAYED_COMM"
	case .MATCHED_RANDOM:    return "MATCHED_RANDOM"
	case .ADAPTIVE_PRUNE_G:  return "ADAPTIVE_PRUNE_G"
	case .ORACLE_CEILING:    return "ORACLE_CEILING"
	}
	return "UNKNOWN"
}

topo_name :: proc(tp: s2.S2_Topology) -> string {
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

upd_name :: proc(u: s2.S2_Update_Mode) -> string {
	switch u {
	case .SYNC:       return "SYNC"
	case .ASYNC_FWD:  return "ASYNC_FWD"
	case .ASYNC_REV:  return "ASYNC_REV"
	case .ASYNC_SHUF: return "ASYNC_SHUF"
	}
	return "UNKNOWN"
}

pct :: proc(ok, tot: u64) -> f64 {
	if tot == 0 { return 0.0 }
	return 100.0 * f64(ok) / f64(tot)
}

emit_row :: proc(
	b: ^strings.Builder,
	sweep: string,
	h: s2.S2_Habitat,
	ctrl: s2.S2_Control,
	topo: s2.S2_Topology,
	n: int,
	sh: string,
	upd: s2.S2_Update_Mode,
	stp: s2.S2_Stop_Mode,
	met: s2.S2_Metrics,
	rec: s2.S2_Receipt_64,
	first: ^bool,
) {
	if !first^ { fmt.sbprint(b, ",\n") }
	first^ = false
	fmt.sbprint(b, "    {")
	fmt.sbprintf(b, "\"sweep\":\"%s\",\"habitat\":\"%s\",\"control\":\"%s\",\"topo\":\"%s\",\"n\":%d,",
		sweep, hab_name(h), ctrl_name(ctrl), topo_name(topo), n)
	fmt.sbprintf(b, "\"shared\":\"%s\",\"update\":\"%s\",\"stop\":\"%s\",",
		sh, upd_name(upd), "EARLY_STOP" if stp == .EARLY_STOP else "FIXED")
	fmt.sbprintf(b, "\"bit_ok\":%d,\"bit_tot\":%d,\"seq_ok\":%d,\"seq_tot\":%d,",
		met.bit_ok, met.bit_tot, met.seq_ok, met.seq_tot)
	fmt.sbprintf(b, "\"shift_bit_ok\":%d,\"shift_bit_tot\":%d,\"shift_seq_ok\":%d,\"shift_seq_tot\":%d,",
		met.shift_bit_ok, met.shift_bit_tot, met.shift_seq_ok, met.shift_seq_tot)
	fmt.sbprintf(b, "\"lo_bit_ok\":%d,\"lo_bit_tot\":%d,\"lo_seq_ok\":%d,\"lo_seq_tot\":%d,",
		met.lo_bit_ok, met.lo_bit_tot, met.lo_seq_ok, met.lo_seq_tot)
	fmt.sbprintf(b, "\"p1_ok\":%d,\"p1_tot\":%d,\"p2_ok\":%d,\"p2_tot\":%d,\"ret_a_ok\":%d,\"ret_a_tot\":%d,",
		met.p1_ok, met.p1_tot, met.p2_ok, met.p2_tot, met.ret_a_ok, met.ret_a_tot)
	fmt.sbprintf(b, "\"state_bytes\":%d,\"law_bytes\":%d,\"edges_init\":%d,\"edges_final\":%d,",
		met.state_bytes, met.law_bytes, met.edges_init, met.edges_final)
	fmt.sbprintf(b, "\"msg_bits\":%d,\"msg_bytes\":%d,\"prim_ops\":%d,\"passes_run\":%d,",
		met.cnt.msg_bits, (met.cnt.msg_bits + 7) >> 3, met.cnt.prim_ops, met.cnt.passes_run)
	fmt.sbprintf(b, "\"origin_root\":\"0x%016x\"", rec.origin_root)
	fmt.sbprint(b, "}")
}

main :: proc() {
	out_path := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) { out_path = os.args[i + 1]; i += 1 }
	}
	t0 := time.now()
	root: u64 = 0x594D_B200_0002_0002
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	fmt.sbprint(&b, "{\n")
	fmt.sbprint(&b, "  \"schema\": \"symbiogenesis-a002-raw-v1\",\n")
	fmt.sbprintf(&b, "  \"seeds\": %d,\n", s2.S2_SEEDS)
	fmt.sbprint(&b, "  \"runs\": [\n")
	first := true

	// === 1. P8 NUCLEAR RESOLUTION: H5_COMP_BOOLEAN on Cayley RING + ADAPTIVE_PRUNE_G on EXPANDER ===
	fmt.println("=== [1] P8 & P4 RESOLUTION: H5_COMP_BOOLEAN (N=8, 16, 32, 64, 8 seeds) ===")
	fmt.println("TOPO     | N  | CONTROL           | BitAcc  | ExAcc   | LawB | Edges  |   MsgB")
	for c in ([]s2.S2_Control{.INDEPENDENT, .COMM_FIXED_SHARED, .COMM_FIXED_DIFF, .SHUFFLED_COMM, .DELAYED_COMM, .MATCHED_RANDOM, .ORACLE_CEILING}) {
		sh := "SHARED" if c == .COMM_FIXED_SHARED else ("ORACLE" if c == .ORACLE_CEILING else "DIFF")
		met, rec := s2.s2_run_config(.H5_COMP_BOOLEAN, c, .RING, 8, -1, .SYNC, .FIXED, s2.S2_SEEDS, root)
		root = rec.origin_root
		emit_row(&b, "P8_H5_RING", .H5_COMP_BOOLEAN, c, s2.S2_Topology(rec.topo_id), int(rec.n_cells), sh, .SYNC, .FIXED, met, rec, &first)
		fmt.printf("%-8s | %2d | %-17s | %6.2f%% | %6.2f%% | %4d | %2d->%2d | %6d\n",
			topo_name(s2.S2_Topology(rec.topo_id)), 8, ctrl_name(c),
			pct(met.bit_ok, met.bit_tot), pct(met.seq_ok, met.seq_tot),
			met.law_bytes, met.edges_init, met.edges_final, (met.cnt.msg_bits + 7) >> 3)
	}
	for n in ([]int{16, 32, 64}) {
		met, rec := s2.s2_run_config(.H5_COMP_BOOLEAN, .COMM_FIXED_SHARED, .RING, n, 1, .SYNC, .FIXED, s2.S2_SEEDS, root)
		root = rec.origin_root
		emit_row(&b, "P2_H5_SCALE", .H5_COMP_BOOLEAN, .COMM_FIXED_SHARED, .RING, n, "SHARED", .SYNC, .FIXED, met, rec, &first)
		fmt.printf("%-8s | %2d | %-17s | %6.2f%% | %6.2f%% | %4d | %2d->%2d | %6d\n",
			"RING", n, "COMM_FIXED_SHARED",
			pct(met.bit_ok, met.bit_tot), pct(met.seq_ok, met.seq_tot),
			met.law_bytes, met.edges_init, met.edges_final, (met.cnt.msg_bits + 7) >> 3)
	}
	// P4: ADAPTIVE_PRUNE_G starting from EXPANDER (4-regular, 16 edges @ N=8, 128 @ N=64!)
	for n in ([]int{8, 32, 64}) {
		for c in ([]s2.S2_Control{.COMM_FIXED_SHARED, .ADAPTIVE_PRUNE_G}) {
			met, rec := s2.s2_run_config(.H5_COMP_BOOLEAN, c, .EXPANDER, n, 1, .SYNC, .FIXED, s2.S2_SEEDS, root)
			root = rec.origin_root
			emit_row(&b, "P4_PRUNE", .H5_COMP_BOOLEAN, c, .EXPANDER, n, "SHARED", .SYNC, .FIXED, met, rec, &first)
			fmt.printf("%-8s | %2d | %-17s | %6.2f%% | %6.2f%% | %4d | %3d->%3d | %6d\n",
				"EXPANDER", n, ctrl_name(c),
				pct(met.bit_ok, met.bit_tot), pct(met.seq_ok, met.seq_tot),
				met.law_bytes, met.edges_init, met.edges_final, (met.cnt.msg_bits + 7) >> 3)
		}
	}

	// === 2. P3 NUCLEAR RESOLUTION: SHARED (8 B) vs DIFF (64 B) across homogeneous vs heterogeneous ===
	fmt.println("\n=== [2] P3 RESOLUTION: SHARED (8 B) vs DIFF (64 B) (N=8, RING, 8 seeds) ===")
	fmt.println("HABITAT           | CONTROL           | BitAcc  | ExAcc   | LawB |   MsgB")
	for h in ([]s2.S2_Habitat{.H5_COMP_BOOLEAN, .H0_PARITY, .H1_DELAYED_PARITY, .H7_ROLE_PIPELINE}) {
		for c in ([]s2.S2_Control{.INDEPENDENT, .COMM_FIXED_SHARED, .COMM_FIXED_DIFF, .SHUFFLED_COMM, .DELAYED_COMM, .ORACLE_CEILING}) {
			sh := "SHARED" if c == .COMM_FIXED_SHARED else ("ORACLE" if c == .ORACLE_CEILING else "DIFF")
			met, rec := s2.s2_run_config(h, c, .RING, 8, -1, .SYNC, .FIXED, s2.S2_SEEDS, root)
			root = rec.origin_root
			emit_row(&b, "P3_SHARED_DIFF", h, c, s2.S2_Topology(rec.topo_id), int(rec.n_cells), sh, .SYNC, .FIXED, met, rec, &first)
			fmt.printf("%-17s | %-17s | %6.2f%% | %6.2f%% | %4d | %6d\n",
				hab_name(h), ctrl_name(c),
				pct(met.bit_ok, met.bit_tot), pct(met.seq_ok, met.seq_tot),
				met.law_bytes, (met.cnt.msg_bits + 7) >> 3)
		}
	}

	// === 3. P10 LAGGER LIFT: H2_BINARY_ADD (train 2..5 -> eval 12 & shift 20) ===
	fmt.println("\n=== [3] P10 LAGGER LIFT: H2_BINARY_ADD (len 2..5 -> eval 12 & len 20, 8 seeds) ===")
	fmt.println("CONTROL           | Bit12   | Ex12    | Bit20   | Ex20    | LawB |   MsgB")
	for c in ([]s2.S2_Control{.MONOLITHIC, .INDEPENDENT, .COMM_FIXED_SHARED, .COMM_FIXED_DIFF, .ORACLE_CEILING}) {
		sh := "SHARED" if c == .COMM_FIXED_SHARED else ("ORACLE" if c == .ORACLE_CEILING else "DIFF")
		met, rec := s2.s2_run_config(.H2_BINARY_ADD, c, .RING, 8, -1, .SYNC, .FIXED, s2.S2_SEEDS, root)
		root = rec.origin_root
		emit_row(&b, "P10_ADDER", .H2_BINARY_ADD, c, s2.S2_Topology(rec.topo_id), int(rec.n_cells), sh, .SYNC, .FIXED, met, rec, &first)
		fmt.printf("%-17s | %6.2f%% | %6.2f%% | %6.2f%% | %6.2f%% | %4d | %6d\n",
			ctrl_name(c),
			pct(met.bit_ok, met.bit_tot), pct(met.seq_ok, met.seq_tot),
			pct(met.shift_bit_ok, met.shift_bit_tot), pct(met.shift_seq_ok, met.shift_seq_tot),
			met.law_bytes, (met.cnt.msg_bits + 7) >> 3)
	}

	// === 4. P9 ASYNC SWEEP-ORDER CONFOUND ISOLATION (H4_BOUNDED_SORT, GRID, N=8) ===
	fmt.println("\n=== [4] P9 ASYNC SWEEP-ORDER ABLATION (H4_BOUNDED_SORT, GRID, N=8, equal MsgB/Ops) ===")
	fmt.println("UPDATE_MODE | Bit50   | Ex50    | Ex75    | Ex25    |   MsgB | PrimOps")
	for u in ([]s2.S2_Update_Mode{.SYNC, .ASYNC_FWD, .ASYNC_REV, .ASYNC_SHUF}) {
		met, rec := s2.s2_run_config(.H4_BOUNDED_SORT, .COMM_FIXED_SHARED, .GRID, 8, 1, u, .FIXED, s2.S2_SEEDS, root)
		root = rec.origin_root
		emit_row(&b, "P9_ASYNC_ORDER", .H4_BOUNDED_SORT, .COMM_FIXED_SHARED, .GRID, 8, "SHARED", u, .FIXED, met, rec, &first)
		fmt.printf("%-11s | %6.2f%% | %6.2f%% | %6.2f%% | %6.2f%% | %6d | %7d\n",
			upd_name(u),
			pct(met.bit_ok, met.bit_tot), pct(met.seq_ok, met.seq_tot),
			pct(met.shift_seq_ok, met.shift_seq_tot), pct(met.lo_seq_ok, met.lo_seq_tot),
			(met.cnt.msg_bits + 7) >> 3, met.cnt.prim_ops)
	}
	// Anti-shortcut comparison: DIFF INDEPENDENT vs SHARED across p=0.25/0.50/0.75!
	fmt.println("\n--- H4 Anti-Shortcut Check (p=0.50 vs p=0.75 vs p=0.25) ---")
	for c in ([]s2.S2_Control{.INDEPENDENT, .COMM_FIXED_SHARED, .COMM_FIXED_DIFF}) {
		sh := "SHARED" if c == .COMM_FIXED_SHARED else "DIFF"
		met, rec := s2.s2_run_config(.H4_BOUNDED_SORT, c, .EXPANDER, 8, -1, .SYNC, .FIXED, s2.S2_SEEDS, root)
		root = rec.origin_root
		emit_row(&b, "H4_ANTISHORTCUT", .H4_BOUNDED_SORT, c, s2.S2_Topology(rec.topo_id), 8, sh, .SYNC, .FIXED, met, rec, &first)
		fmt.printf("%-17s | p50=%5.2f%% | p75=%5.2f%% | p25=%5.2f%%\n",
			ctrl_name(c),
			pct(met.seq_ok, met.seq_tot),
			pct(met.shift_seq_ok, met.shift_seq_tot),
			pct(met.lo_seq_ok, met.lo_seq_tot))
	}

	// === 5. P5 & P7 CHECKS (H6_CHANGING_RULE & EARLY_STOP) ===
	fmt.println("\n=== [5] P5 (Forgetting) & P7 (EARLY_STOP) ===")
	for c in ([]s2.S2_Control{.MONOLITHIC, .COMM_FIXED_SHARED}) {
		sh := "SHARED" if c == .COMM_FIXED_SHARED else "DIFF"
		met, rec := s2.s2_run_config(.H6_CHANGING_RULE, c, .RING, 8, -1, .SYNC, .FIXED, s2.S2_SEEDS, root)
		root = rec.origin_root
		emit_row(&b, "P5_FORGET", .H6_CHANGING_RULE, c, s2.S2_Topology(rec.topo_id), int(rec.n_cells), sh, .SYNC, .FIXED, met, rec, &first)
		fmt.printf("H6 %-17s | P1_A=%6.2f%% | P2_B=%6.2f%% | Ret_A=%6.2f%%\n",
			ctrl_name(c), pct(met.p1_ok, met.p1_tot), pct(met.p2_ok, met.p2_tot), pct(met.ret_a_ok, met.ret_a_tot))
	}
	for stp in ([]s2.S2_Stop_Mode{.FIXED, .EARLY_STOP}) {
		met, rec := s2.s2_run_config(.H4_BOUNDED_SORT, .COMM_FIXED_SHARED, .EXPANDER, 8, 1, .SYNC, stp, s2.S2_SEEDS, root)
		root = rec.origin_root
		lbl := "EARLY_STOP" if stp == .EARLY_STOP else "FIXED"
		emit_row(&b, "P7_EARLY_STOP", .H4_BOUNDED_SORT, .COMM_FIXED_SHARED, .EXPANDER, 8, "SHARED", .SYNC, stp, met, rec, &first)
		fmt.printf("H4 %-10s | Bit=%6.2f%% | Ex=%6.2f%% | Passes=%5d | MsgB=%6d | Ops=%7d\n",
			lbl, pct(met.bit_ok, met.bit_tot), pct(met.seq_ok, met.seq_tot),
			met.cnt.passes_run, (met.cnt.msg_bits + 7) >> 3, met.cnt.prim_ops)
	}

	elapsed_ms := time.duration_milliseconds(time.since(t0))
	fmt.sbprint(&b, "\n  ],\n")
	fmt.sbprintf(&b, "  \"final_receipt_root\": \"0x%016x\"\n", root)
	fmt.sbprint(&b, "}\n")

	fmt.printf("\nFINAL_RECEIPT_ROOT=0x%016x elapsed=%.1f ms\n", root, elapsed_ms)
	if len(out_path) > 0 {
		err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
		if err != nil { fmt.eprintf("write failed: %v\n", err); os.exit(1) }
		fmt.printf("Wrote %s (%d bytes)\n", out_path, len(strings.to_string(b)))
	}
}
