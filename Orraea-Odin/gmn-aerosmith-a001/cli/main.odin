package main

import "core:fmt"
import "core:os"
import "core:strings"
import ga "../src"

wire_name :: proc(w: ga.Wire_Kind) -> string {
	switch w {
	case .GOO_MYCELIUM:             return "GOO_MYC"
	case .TUBULINA_ONLY:            return "TUB_ONLY"
	case .CHIRALIA_ONLY:            return "CHI_ONLY"
	case .ONE_OF_EACH_ZOO:          return "WIRE_ZOO"
	case .TUBULINA_INSIDE_MYCELIUM: return "TUB_IN_MYC"
	case .RANDOM_PER_EDGE_MIX:      return "RAND_MIX"
	}
	return "?"
}

layout_name :: proc(l: ga.Cluster_Layout) -> string {
	switch l {
	case .SPARSE_CLUSTERS_1W: return "SPARSE_1W"
	case .RUSSIAN_DOLL_NEST:  return "RUSSIAN_DOLL"
	case .STACK_3D_SANDWICH:  return "3D_SANDWICH"
	case .DORSAL_PERP_CROSS:  return "DORSAL_PERP"
	case .BRIDGE_ISLANDS:     return "ISLANDS_0W"
	case .BRAIDED_HELIX:      return "BRAID_HELIX"
	case .STAR_ORBITAL:       return "STAR_ORBIT"
	case .ERDOS_SPAGHETTI:    return "SPAGHETTI"
	}
	return "?"
}

cap_name :: proc(c: ga.Cap_Mode) -> string {
	switch c {
	case .NO_CAP:              return "NO_CAP"
	case .SINGLE_DORSAL:       return "1_DORSAL"
	case .DUAL_DORSAL:         return "2_DORSAL"
	case .PERPENDICULAR:       return "PERP_CAP"
	case .NESTED_MICRO_CAPS:   return "7_NESTED"
	case .COMPETING_DUAL_CAPS: return "COMPETE_2"
	case .COOP_TRIAD_CAPS:     return "TRIAD_3"
	case .CAP_ON_CAP_META:     return "META_CAP"
	}
	return "?"
}

route_name :: proc(r: ga.Cap_Route) -> string {
	switch r {
	case .DIRECT_DORSAL_TAP:    return "DIRECT_TAP"
	case .KINESIN_UP_DYNEIN_DN: return "KIN_UP_DYN_DN"
	case .RESIDUAL_BOOST_ONLY:  return "RESID_BOOST"
	case .ELITZUR_SILENT_POLL:  return "ELZ_SILENT"
	case .QUORUM_SYMBIO_LOCK:   return "QUORUM_SYMBIO"
	}
	return "?"
}

sig_name :: proc(id: u8) -> string {
	switch id {
	case 0: return "GOO_UNCLAD"
	case 1: return "GOO_CLAD_K2"
	case 2: return "GOO_RELAY_R6"
	case 3: return "TUBULINA_ONLY"
	case 4: return "ONE_OF_EACH_ZOO"
	}
	return "?"
}

main :: proc() {
	rep := ga.run_gmn_aerosmith_a001()

	fmt.printf("=== GMN-AEROSMITH-A001 · I Don't Wanna Miss a Thing (64 Wild Configs) ===\n")
	fmt.printf("ALL_OK = %v | TOTAL_OPS = %d | ORIGIN_ROOT = 0x%016x | LED_ERR = %d\n\n",
		rep.all_ok, rep.total_ops, rep.origin_root, rep.arena1.max_ledger_err)

	fmt.printf("[ARENA 1] GMN Scaling & All 6 Signaling Characteristics (ok=%v)\n", rep.arena1.ok)
	fmt.printf("  %-16s  d4    d8   d16   d31 | stlth scar xtalk prbs24 cratr famine Q8\n", "Substrate")
	for r in rep.arena1.rows {
		fmt.printf("  %-16s %4d  %4d  %4d  %4d |  %4d  %3d  %4d   %4d  %4d   %4d  %v\n",
			sig_name(r.substrate_id), r.reach_d4_pm, r.reach_d8_pm, r.reach_d16_pm, r.reach_d31_pm,
			r.stealth_eff_pm, r.stealth_scars, r.xtalk_isol_pm, r.prbs15_t24_ok_pm,
			r.crater_storm_pm, r.famine_wake_pm, r.order_q8_ok)
	}
	fmt.printf("\n")

	fmt.printf("[ARENA 2] Wire Family x CAP Placement Matrix (ok=%v, null_ok=%v)\n", rep.arena2.ok, rep.arena2.null_trap_clean_ok)
	fmt.printf("  Means: GOO_MYC = %dpm | TUB_ONLY = %dpm | WIRE_ZOO = %dpm\n",
		rep.arena2.goo_mean_pm, rep.arena2.tub_mean_pm, rep.arena2.zoo_mean_pm)
	for r in rep.arena2.rows {
		fmt.printf("  %-9s + %-9s -> ALL=%4dpm (clean=%3d storm=%3d cratr=%3d lagQ8=%3d fam=%3d | null=%3d E=%3d)\n",
			wire_name(r.wire_kind), cap_name(r.cap_mode), r.all_score_pm,
			r.r0_clean_pm, r.r1_storm_pm, r.r2_crater_pm, r.r3_lag_ord_pm, r.r4_famine_pm, r.r5_null_pm, r.energy_cost)
	}
	fmt.printf("\n")

	fmt.printf("[ARENA 3] TOP 10 OF 64 WILD AEROSMITH CONFIGS (ok=%v, null_all_ok=%v)\n", rep.arena3.ok, rep.arena3.null_trap_all_ok)
	for rank in 0 ..< 10 {
		c := rep.arena3.configs[rep.arena3.top10_idx[rank]]
		fmt.printf("  #%02d W%02d %-10s | %-12s | %-9s | %-13s -> ALL=%4dpm (R0=%3d R1=%3d R2=%3d R3=%3d R4=%3d | null=%3d E=%3d eff=%3d)\n",
			rank + 1, c.id, wire_name(c.wire_kind), layout_name(c.layout), cap_name(c.cap_mode), route_name(c.cap_route),
			c.all_score_pm, c.r0_clean_pm, c.r1_storm_pm, c.r2_crater_pm, c.r3_lag_ord_pm, c.r4_famine_pm,
			c.r5_null_pm, c.energy_cost, c.pareto_eff)
	}
	fmt.printf("\n  BOTTOM 5 SPECTACULAR CRASHES:\n")
	for k in 0 ..< 5 {
		c := rep.arena3.configs[rep.arena3.bottom5_idx[k]]
		fmt.printf("  CRASH W%02d %-10s | %-12s | %-9s | %-13s -> ALL=%4dpm (R0=%3d R1=%3d R2=%3d R3=%3d R4=%3d E=%3d)\n",
			c.id, wire_name(c.wire_kind), layout_name(c.layout), cap_name(c.cap_mode), route_name(c.cap_route),
			c.all_score_pm, c.r0_clean_pm, c.r1_storm_pm, c.r2_crater_pm, c.r3_lag_ord_pm, c.r4_famine_pm, c.energy_cost)
	}

	fmt.printf("\n  SPECIALIST & PARETO CHAMPIONS:\n")
	cp := rep.arena3.configs[rep.arena3.best_pareto_idx]
	cs := rep.arena3.configs[rep.arena3.best_storm_idx]
	cc := rep.arena3.configs[rep.arena3.best_crater_idx]
	cl := rep.arena3.configs[rep.arena3.best_lag_order_idx]
	cf := rep.arena3.configs[rep.arena3.best_famine_idx]
	fmt.printf("  - Best Pareto   : W%02d (%s + %s + %s + %s) eff=%d (ALL=%dpm, E=%d)\n",
		cp.id, wire_name(cp.wire_kind), layout_name(cp.layout), cap_name(cp.cap_mode), route_name(cp.cap_route), cp.pareto_eff, cp.all_score_pm, cp.energy_cost)
	fmt.printf("  - Best Storm R1 : W%02d (%s + %s + %s + %s) R1=%dpm\n",
		cs.id, wire_name(cs.wire_kind), layout_name(cs.layout), cap_name(cs.cap_mode), route_name(cs.cap_route), cs.r1_storm_pm)
	fmt.printf("  - Best Crater R2: W%02d (%s + %s + %s + %s) R2=%dpm\n",
		cc.id, wire_name(cc.wire_kind), layout_name(cc.layout), cap_name(cc.cap_mode), route_name(cc.cap_route), cc.r2_crater_pm)
	fmt.printf("  - Best Lag/Q8 R3: W%02d (%s + %s + %s + %s) R3=%dpm\n",
		cl.id, wire_name(cl.wire_kind), layout_name(cl.layout), cap_name(cl.cap_mode), route_name(cl.cap_route), cl.r3_lag_ord_pm)
	fmt.printf("  - Best Famine R4: W%02d (%s + %s + %s + %s) R4=%dpm\n",
		cf.id, wire_name(cf.wire_kind), layout_name(cf.layout), cap_name(cf.cap_mode), route_name(cf.cap_route), cf.r4_famine_pm)

	fmt.printf("\n  MAIN EFFECTS (mean ALL score across 64 wild configs):\n")
	fmt.printf("  - Wire   : ")
	for w in 0 ..< 6 { fmt.printf("%s=%d(n=%d) ", wire_name(ga.Wire_Kind(w)), rep.arena3.mean_by_wire[w], rep.arena3.count_by_wire[w]) }
	fmt.printf("\n  - CAP    : ")
	for m in 0 ..< 8 { fmt.printf("%s=%d(n=%d) ", cap_name(ga.Cap_Mode(m)), rep.arena3.mean_by_cap[m], rep.arena3.count_by_cap[m]) }
	fmt.printf("\n  - Route  : ")
	for r in 0 ..< 5 { fmt.printf("%s=%d(n=%d) ", route_name(ga.Cap_Route(r)), rep.arena3.mean_by_route[r], rep.arena3.count_by_route[r]) }
	fmt.printf("\n  - Layout : ")
	for l in 0 ..< 8 { fmt.printf("%s=%d(n=%d) ", layout_name(ga.Cluster_Layout(l)), rep.arena3.mean_by_layout[l], rep.arena3.count_by_layout[l]) }
	fmt.printf("\n")

	// Write deterministic JSON report & full 64-config CSV
	out_json := "C:/orraea-odin-target/gmn-aerosmith-a001/report.json"
	out_csv  := "C:/orraea-odin-target/gmn-aerosmith-a001/wild64.csv"
	if len(os.args) >= 2 { out_json = os.args[1] }
	if len(os.args) >= 3 { out_csv  = os.args[2] }

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "{\n")
	fmt.sbprintf(&b, "  \"experiment\": \"GMN-AEROSMITH-A001\",\n")
	fmt.sbprintf(&b, "  \"all_ok\": %v,\n", rep.all_ok)
	fmt.sbprintf(&b, "  \"total_ops\": %d,\n", rep.total_ops)
	fmt.sbprintf(&b, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)
	fmt.sbprintf(&b, "  \"max_ledger_err\": %d,\n", rep.arena1.max_ledger_err)
	strings.write_string(&b, "  \"arena1_signaling\": [\n")
	for r, idx in rep.arena1.rows {
		sep := "," if idx < 4 else ""
		strings.write_string(&b, "    {")
		fmt.sbprintf(&b, "\"name\":\"%s\",\"d4\":%d,\"d8\":%d,\"d16\":%d,\"d31\":%d,\"stealth\":%d,\"scars\":%d,\"xtalk\":%d,\"prbs24\":%d,\"crater\":%d,\"famine\":%d,\"q8\":%v",
			sig_name(r.substrate_id), r.reach_d4_pm, r.reach_d8_pm, r.reach_d16_pm, r.reach_d31_pm,
			r.stealth_eff_pm, r.stealth_scars, r.xtalk_isol_pm, r.prbs15_t24_ok_pm,
			r.crater_storm_pm, r.famine_wake_pm, r.order_q8_ok)
		fmt.sbprintf(&b, "}%s\n", sep)
	}
	strings.write_string(&b, "  ],\n")
	strings.write_string(&b, "  \"arena2_means\": {")
	fmt.sbprintf(&b, "\"goo_pm\":%d,\"tub_pm\":%d,\"zoo_pm\":%d,\"best_idx\":%d,\"null_ok\":%v",
		rep.arena2.goo_mean_pm, rep.arena2.tub_mean_pm, rep.arena2.zoo_mean_pm, rep.arena2.best_row_idx, rep.arena2.null_trap_clean_ok)
	strings.write_string(&b, "},\n")
	strings.write_string(&b, "  \"arena3_summary\": {\n")
	fmt.sbprintf(&b, "    \"best_overall_id\": %d, \"best_overall_pm\": %d,\n", rep.arena3.best_overall_idx, rep.arena3.configs[rep.arena3.best_overall_idx].all_score_pm)
	fmt.sbprintf(&b, "    \"best_pareto_id\": %d, \"best_pareto_eff\": %d,\n", rep.arena3.best_pareto_idx, rep.arena3.configs[rep.arena3.best_pareto_idx].pareto_eff)
	fmt.sbprintf(&b, "    \"best_storm_id\": %d, \"best_crater_id\": %d, \"best_lag_order_id\": %d, \"best_famine_id\": %d,\n",
		rep.arena3.best_storm_idx, rep.arena3.best_crater_idx, rep.arena3.best_lag_order_idx, rep.arena3.best_famine_idx)
	fmt.sbprintf(&b, "    \"worst_id\": %d, \"worst_pm\": %d, \"null_all_ok\": %v\n",
		rep.arena3.bottom5_idx[0], rep.arena3.configs[rep.arena3.bottom5_idx[0]].all_score_pm, rep.arena3.null_trap_all_ok)
	strings.write_string(&b, "  }\n")
	strings.write_string(&b, "}\n")

	if err := os.write_entire_file(out_json, transmute([]u8)strings.to_string(b)); err != nil {
		fmt.eprintf("ERROR writing JSON: %v\n", err); os.exit(1)
	}

	cb := strings.builder_make()
	defer strings.builder_destroy(&cb)
	strings.write_string(&cb, "id,wire,layout,cap_mode,cap_route,n_wires,n_caps,all_pm,r0_clean,r1_storm,r2_crater,r3_lag_q8,r4_famine,r5_null,energy,pareto_eff\n")
	for c in rep.arena3.configs {
		fmt.sbprintf(&cb, "W%02d,%s,%s,%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
			c.id, wire_name(c.wire_kind), layout_name(c.layout), cap_name(c.cap_mode), route_name(c.cap_route),
			c.n_wires, c.n_caps, c.all_score_pm, c.r0_clean_pm, c.r1_storm_pm, c.r2_crater_pm,
			c.r3_lag_ord_pm, c.r4_famine_pm, c.r5_null_pm, c.energy_cost, c.pareto_eff)
	}
	if err := os.write_entire_file(out_csv, transmute([]u8)strings.to_string(cb)); err != nil {
		fmt.eprintf("ERROR writing CSV: %v\n", err); os.exit(1)
	}
	if !rep.all_ok { os.exit(2) }
}
