package main

import "core:fmt"
import "core:os"
import "core:strings"
import pf "../src"

wire_name :: proc(w: pf.Wire_Kind) -> string {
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

layout_name :: proc(l: pf.Weird_Layout) -> string {
	switch l {
	case .ISLANDS_2_0W:       return "ISLANDS_2_0W"
	case .ISLANDS_3_0W:       return "ISLANDS_3_0W"
	case .TOTAL_VOID_7I_0W:   return "TOTAL_VOID_7I"
	case .GHOST_MOAT_0W:      return "GHOST_MOAT_0W"
	case .LIFELINE_1W_CHIRAL: return "LIFELINE_1W"
	case .DORSAL_PERP_CROSS:  return "DORSAL_PERP"
	case .SANDWICH_3D_STACK:  return "SANDWICH_3D"
	case .SUBMARINE_CAP:      return "SUBMARINE_CAP"
	case .MOBIUS_TWIST_LOOP:  return "MOBIUS_LOOP"
	case .PARASITIC_DUAL_ARC: return "PARASITIC_ARC"
	}
	return "?"
}

cap_name :: proc(c: pf.Cap_Mode) -> string {
	switch c {
	case .NO_CAP:              return "NO_CAP"
	case .SINGLE_DORSAL:       return "1_DORSAL"
	case .DUAL_DORSAL:         return "2_DORSAL"
	case .PERPENDICULAR:       return "PERP_CAP"
	case .COMPETING_DUAL_CAPS: return "COMPETE_2"
	case .COOP_TRIAD_CAPS:     return "TRIAD_3"
	case .CAP_ON_CAP_META:     return "META_CAP"
	case .PARASITIC_ERROR_CAP: return "PARASITIC_CAP"
	}
	return "?"
}

route_name :: proc(r: pf.Cap_Route) -> string {
	switch r {
	case .DIRECT_DORSAL_TAP:    return "DIRECT_TAP"
	case .KINESIN_UP_DYNEIN_DN: return "KIN_UP_DYN_DN"
	case .RESIDUAL_BOOST_ONLY:  return "RESID_BOOST"
	case .ELITZUR_SILENT_POLL:  return "ELZ_SILENT"
	case .QUORUM_SYMBIO_LOCK:   return "QUORUM_SYMBIO"
	}
	return "?"
}

eff_short :: proc(e: u8) -> string {
	switch e {
	case 0: return "E1_PALIN"
	case 1: return "E2_SYMPH"
	case 2: return "E3_MIMESIS"
	case 3: return "E4_JESTER"
	case 4: return "E5_GEL"
	case 5: return "E6_GTPSHLD"
	case 6: return "E7_Q8BRAID"
	}
	return "?"
}

eff_mask_str :: proc(mask: u8, allocator := context.allocator) -> string {
	if mask == 0 { return strings.clone("NONE", allocator) }
	sb := strings.builder_make(allocator)
	tags := [7]string{"P", "S", "M", "J", "G", "T", "Q"} // Palin, Symph, Mimesis, Jester, Gel, gTp, Q8
	first := true
	for i in u32(0) ..< 7 {
		if (mask & (u8(1) << i)) != 0 {
			if !first { strings.write_byte(&sb, '+') }
			strings.write_string(&sb, tags[i])
			first = false
		}
	}
	return strings.to_string(sb)
}

paradox_label :: proc(idx: int) -> string {
	names := [12]string{
		"P00_BASE_W15_0W",
		"P01_3ISLANDS_0W",
		"P02_VOID_7I_0W",
		"P03_GHOST_MOAT",
		"P04_PHOENIX_0W",
		"P05_IMMUNE_0W",
		"P06_FULL_CROWN",
		"P07_1W_LIFELINE",
		"P08_MOBIUS_TUB",
		"P09_PARA_VOID7",
		"P10_SANDWICH_3D",
		"P11_NAKED_VOID",
	}
	return names[idx]
}

main :: proc() {
	rep := pf.run_paradox_forge_a002()

	fmt.println("============================================================================")
	fmt.println("GMN-AEROSMITH-A002 · THE PARADOX FORGE")
	fmt.println("============================================================================")
	fmt.printf("ALL_OK=%v  TOTAL_OPS=%d  ORIGIN_ROOT=0x%016x  GEL_LED_ERR=%d\n",
		rep.all_ok, rep.total_ops, rep.origin_root, rep.arena1.gel_max_ledger_err)

	fmt.println("\n--- ARENA 1: REAL PHYSICAL KERNEL PROOFS ---")
	fmt.printf("  Tubulina Storm BASE (A001): Kin=%d/4 Dyn=%d/2 -> %d pm\n",
		rep.arena1.tub_base_kin_ok, rep.arena1.tub_base_dyn_ok, rep.arena1.tub_base_storm_pm)
	fmt.printf("  Tubulina Storm E6 SHIELD  : Kin=%d/4 Dyn=%d/2 -> %d pm (sidesteps=%d, RULE_BEST=%v)\n",
		rep.arena1.tub_shield_kin_ok, rep.arena1.tub_shield_dyn_ok, rep.arena1.tub_shield_storm_pm,
		rep.arena1.tub_shield_sidesteps, rep.arena1.tub_rule_best_ok)
	fmt.printf("  PHYSIS Gel Moat (0-wire)  : gap2=%d gap3=%d gap4=%d crater=%d famine=%d scars=%d err=%d\n",
		rep.arena1.gel_gap2_rx, rep.arena1.gel_gap3_rx, rep.arena1.gel_gap4_rx,
		rep.arena1.gel_crater_rx, rep.arena1.gel_famine_rx, rep.arena1.gel_gap2_scars, rep.arena1.gel_max_ledger_err)
	fmt.printf("  Palin 2-bit=%v | Palin Lie-Blind=%v | Q8 Braid=%v | Chiralia 12/16=%d pm\n",
		rep.arena1.palin_2bit_ok, rep.arena1.palin_lie_blind, rep.arena1.q8_braid_ok, rep.arena1.chiralia_detour_pm)

	fmt.println("\n--- ARENA 2: PUSHING THE ZERO-WIRE PARADOX (12 ARCHETYPES x 9 REGIMES) ---")
	for i in 0 ..< 12 {
		c := rep.arena2.rows[i]
		es := eff_mask_str(c.effect_mask)
		defer delete(es)
		fmt.printf("  %-15s [%-13s %-13s %-15s] ALL=%4d | R0=%4d R1=%4d R2=%4d R3=%4d R4=%4d R5d=%4d R6p=%4d R7s=%4d | N=%3d E=%3d eff=%3d\n",
			paradox_label(i), layout_name(c.layout), cap_name(c.cap_mode), es,
			c.all_score_pm, c.r0_clean_pm, c.r1_storm_pm, c.r2_crater_pm, c.r3_lag_q8_pm,
			c.r4_famine_pm, c.r5_cap_decap, c.r6_cap_poison, c.r7_fast_shift, c.r8_null_pm, c.energy_cost, c.pareto_eff)
	}

	fmt.println("\n--- ARENA 3: SINGLE EFFECTS & TOP/WORST SYNERGY PAIRS (I_ij) ---")
	fmt.printf("  BASE (0 effects): ALL=%d (R1=%d R3=%d R5d=%d R6p=%d R7s=%d) E=%d eff=%d\n",
		rep.arena3.base_row.all_score_pm, rep.arena3.base_row.r1_storm_pm, rep.arena3.base_row.r3_lag_q8_pm,
		rep.arena3.base_row.r5_cap_decap, rep.arena3.base_row.r6_cap_poison, rep.arena3.base_row.r7_fast_shift,
		rep.arena3.base_row.energy_cost, rep.arena3.base_row.pareto_eff)
	for i in u8(0) ..< 7 {
		s := rep.arena3.single_rows[i]
		d := i32(s.all_score_pm) - i32(rep.arena3.base_row.all_score_pm)
		fmt.printf("  +%-10s: ALL=%4d (d=%+4d) | R1=%4d R3=%4d R5d=%4d R6p=%4d R7s=%4d | E=%3d eff=%3d\n",
			eff_short(i), s.all_score_pm, d, s.r1_storm_pm, s.r3_lag_q8_pm, s.r5_cap_decap, s.r6_cap_poison, s.r7_fast_shift, s.energy_cost, s.pareto_eff)
	}
	fmt.printf("  ALL 7 STACKED : ALL=%4d (d=%+4d) | E=%3d eff=%3d | Synergistic=%d Antagonistic=%d\n",
		rep.arena3.all7_row.all_score_pm, i32(rep.arena3.all7_row.all_score_pm) - i32(rep.arena3.base_row.all_score_pm),
		rep.arena3.all7_row.energy_cost, rep.arena3.all7_row.pareto_eff,
		rep.arena3.n_synergistic, rep.arena3.n_antagonistic)
	bp := rep.arena3.pairs[rep.arena3.best_pair_idx]
	wp := rep.arena3.pairs[rep.arena3.worst_pair_idx]
	fmt.printf("  BEST SYNERGY  : %s x %s -> U(AB)=%d vs U(A)=%d U(B)=%d (I=%+d!)\n",
		eff_short(bp.eff_a), eff_short(bp.eff_b), bp.u_ab, bp.u_a, bp.u_b, bp.interaction_i)
	fmt.printf("  WORST CLASH   : %s x %s -> U(AB)=%d vs U(A)=%d U(B)=%d (I=%+d!)\n",
		eff_short(wp.eff_a), eff_short(wp.eff_b), wp.u_ab, wp.u_a, wp.u_b, wp.interaction_i)

	fmt.println("\n--- ARENA 4: TOP 10 & BOTTOM 5 OF 64 WEIRD CHIMERAS ---")
	for k in 0 ..< 10 {
		c := rep.arena4.configs[rep.arena4.top10_idx[k]]
		es := eff_mask_str(c.effect_mask)
		defer delete(es)
		tag := "rand" if c.id >= 16 else "hand"
		fmt.printf("  #%2d C%02d(%s) [%-10s %-13s %-13s %-13s %-13s] ALL=%4d (R1=%4d R5d=%4d R6p=%4d R7s=%4d N=%3d) E=%3d eff=%3d\n",
			k + 1, c.id, tag, wire_name(c.wire_kind), layout_name(c.layout), cap_name(c.cap_mode), route_name(c.cap_route), es,
			c.all_score_pm, c.r1_storm_pm, c.r5_cap_decap, c.r6_cap_poison, c.r7_fast_shift, c.r8_null_pm, c.energy_cost, c.pareto_eff)
	}
	fmt.println("  -- BOTTOM 5 --")
	for k in 0 ..< 5 {
		c := rep.arena4.configs[rep.arena4.bottom5_idx[k]]
		es := eff_mask_str(c.effect_mask)
		defer delete(es)
		fmt.printf("  #%2d C%02d [%-10s %-13s %-13s %-13s] ALL=%4d (R2=%4d R4=%4d R5d=%4d R6p=%4d)\n",
			64 - k, c.id, wire_name(c.wire_kind), layout_name(c.layout), cap_name(c.cap_mode), es,
			c.all_score_pm, c.r2_crater_pm, c.r4_famine_pm, c.r5_cap_decap, c.r6_cap_poison)
	}

	fmt.printf("\n  SPECIALISTS: Pareto=C%02d(eff=%d,ALL=%d,E=%d) | Void7=C%02d(ALL=%d,E=%d) | Decap=C%02d(%d) | Poison=C%02d(%d) | Shift=C%02d(%d)\n",
		rep.arena4.best_pareto_idx, rep.arena4.configs[rep.arena4.best_pareto_idx].pareto_eff, rep.arena4.configs[rep.arena4.best_pareto_idx].all_score_pm, rep.arena4.configs[rep.arena4.best_pareto_idx].energy_cost,
		rep.arena4.best_void7_idx, rep.arena4.configs[rep.arena4.best_void7_idx].all_score_pm, rep.arena4.configs[rep.arena4.best_void7_idx].energy_cost,
		rep.arena4.best_decap_idx, rep.arena4.configs[rep.arena4.best_decap_idx].r5_cap_decap,
		rep.arena4.best_poison_idx, rep.arena4.configs[rep.arena4.best_poison_idx].r6_cap_poison,
		rep.arena4.best_shift_idx, rep.arena4.configs[rep.arena4.best_shift_idx].r7_fast_shift)

	fmt.println("\n  EFFECT DELTAS ACROSS ALL 64 CHIMERAS (mean_with - mean_without):")
	for e in u8(0) ..< 7 {
		fmt.printf("    %-10s: with=%4d vs without=%4d (delta=%+4d)\n",
			eff_short(e), rep.arena4.mean_with_eff[e], rep.arena4.mean_without_eff[e], rep.arena4.delta_by_eff[e])
	}

	// ---- Write JSON & CSV Artifacts ----
	out_dir := "C:\\orraea-odin-target\\gmn-aerosmith-a002"
	os.make_directory(out_dir)

	// 1. report.json
	jb := strings.builder_make()
	defer strings.builder_destroy(&jb)
	strings.write_string(&jb, "{\n")
	fmt.sbprintf(&jb, "  \"campaign\": \"physis-mycelium-v01\",\n")
	fmt.sbprintf(&jb, "  \"attempt\": \"gmn-aerosmith-a002\",\n")
	fmt.sbprintf(&jb, "  \"standing\": \"proposed\",\n")
	fmt.sbprintf(&jb, "  \"qualification\": \"HOLD\",\n")
	fmt.sbprintf(&jb, "  \"all_ok\": %v,\n", rep.all_ok)
	fmt.sbprintf(&jb, "  \"total_ops\": %d,\n", rep.total_ops)
	fmt.sbprintf(&jb, "  \"origin_root\": \"0x%016x\",\n", rep.origin_root)
	strings.write_string(&jb, "  \"arena1\": {\n")
	fmt.sbprintf(&jb, "    \"tub_base_kin\": %d, \"tub_base_dyn\": %d, \"tub_base_storm_pm\": %d,\n",
		rep.arena1.tub_base_kin_ok, rep.arena1.tub_base_dyn_ok, rep.arena1.tub_base_storm_pm)
	fmt.sbprintf(&jb, "    \"tub_shield_kin\": %d, \"tub_shield_dyn\": %d, \"tub_shield_storm_pm\": %d,\n",
		rep.arena1.tub_shield_kin_ok, rep.arena1.tub_shield_dyn_ok, rep.arena1.tub_shield_storm_pm)
	fmt.sbprintf(&jb, "    \"tub_rule_best_ok\": %v,\n", rep.arena1.tub_rule_best_ok)
	fmt.sbprintf(&jb, "    \"gel_gap2_rx\": %d, \"gel_gap3_rx\": %d, \"gel_gap4_rx\": %d, \"gel_crater_rx\": %d, \"gel_famine_rx\": %d, \"gel_max_ledger_err\": %d,\n",
		rep.arena1.gel_gap2_rx, rep.arena1.gel_gap3_rx, rep.arena1.gel_gap4_rx, rep.arena1.gel_crater_rx, rep.arena1.gel_famine_rx, rep.arena1.gel_max_ledger_err)
	fmt.sbprintf(&jb, "    \"palin_2bit_ok\": %v, \"palin_lie_blind\": %v, \"q8_braid_ok\": %v, \"chiralia_detour_pm\": %d, \"ok\": %v\n",
		rep.arena1.palin_2bit_ok, rep.arena1.palin_lie_blind, rep.arena1.q8_braid_ok, rep.arena1.chiralia_detour_pm, rep.arena1.ok)
	strings.write_string(&jb, "  },\n")
	fmt.sbprintf(&jb, "  \"arena2\": {{ \"base_w15_decap_pm\": %d, \"phoenix_decap_pm\": %d, \"void7_all_pm\": %d, \"naked_void_all_pm\": %d, \"null_all_ok\": %v, \"ok\": %v }},\n",
		rep.arena2.base_w15_decap_pm, rep.arena2.phoenix_decap_pm, rep.arena2.void7_all_pm, rep.arena2.naked_void_all_pm, rep.arena2.null_all_ok, rep.arena2.ok)
	fmt.sbprintf(&jb, "  \"arena3\": {{ \"base_all_pm\": %d, \"all7_all_pm\": %d, \"best_pair\": \"%s x %s\", \"best_i\": %d, \"worst_pair\": \"%s x %s\", \"worst_i\": %d, \"n_synergistic\": %d, \"n_antagonistic\": %d, \"ok\": %v }},\n",
		rep.arena3.base_row.all_score_pm, rep.arena3.all7_row.all_score_pm,
		eff_short(bp.eff_a), eff_short(bp.eff_b), bp.interaction_i,
		eff_short(wp.eff_a), eff_short(wp.eff_b), wp.interaction_i,
		rep.arena3.n_synergistic, rep.arena3.n_antagonistic, rep.arena3.ok)
	fmt.sbprintf(&jb, "  \"arena4\": {{ \"best_overall_id\": %d, \"best_overall_pm\": %d, \"best_pareto_id\": %d, \"best_pareto_eff\": %d, \"best_void7_id\": %d, \"best_void7_pm\": %d, \"null_all_ok\": %v, \"ok\": %v }}\n",
		rep.arena4.best_overall_idx, rep.arena4.configs[rep.arena4.best_overall_idx].all_score_pm,
		rep.arena4.best_pareto_idx, rep.arena4.configs[rep.arena4.best_pareto_idx].pareto_eff,
		rep.arena4.best_void7_idx, rep.arena4.configs[rep.arena4.best_void7_idx].all_score_pm,
		rep.arena4.null_all_ok, rep.arena4.ok)
	strings.write_string(&jb, "}\n")
	_ = os.write_entire_file("C:\\orraea-odin-target\\gmn-aerosmith-a002\\report.json", transmute([]byte)strings.to_string(jb))

	// 2. paradox12.csv
	p2b := strings.builder_make()
	defer strings.builder_destroy(&p2b)
	fmt.sbprintln(&p2b, "id,label,wire,layout,cap_mode,cap_route,effects,n_wires,n_caps,n_eff,all_pm,r0_clean,r1_storm,r2_crater,r3_lag_q8,r4_famine,r5_decap,r6_poison,r7_shift,r8_null,energy,pareto_eff")
	for i in 0 ..< 12 {
		c := rep.arena2.rows[i]
		es := eff_mask_str(c.effect_mask)
		defer delete(es)
		fmt.sbprintf(&p2b, "P%02d,%s,%s,%s,%s,%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
			i, paradox_label(i), wire_name(c.wire_kind), layout_name(c.layout), cap_name(c.cap_mode), route_name(c.cap_route), es,
			c.n_wires, c.n_caps, c.n_effects, c.all_score_pm, c.r0_clean_pm, c.r1_storm_pm, c.r2_crater_pm, c.r3_lag_q8_pm,
			c.r4_famine_pm, c.r5_cap_decap, c.r6_cap_poison, c.r7_fast_shift, c.r8_null_pm, c.energy_cost, c.pareto_eff)
	}
	_ = os.write_entire_file("C:\\orraea-odin-target\\gmn-aerosmith-a002\\paradox12.csv", transmute([]byte)strings.to_string(p2b))

	// 3. synergy21.csv
	s3b := strings.builder_make()
	defer strings.builder_destroy(&s3b)
	fmt.sbprintln(&s3b, "idx,eff_a,eff_b,u_base,u_a,u_b,u_ab,interaction_i,pareto_ab")
	for i in 0 ..< 21 {
		p := rep.arena3.pairs[i]
		fmt.sbprintf(&s3b, "%d,%s,%s,%d,%d,%d,%d,%d,%d\n",
			i, eff_short(p.eff_a), eff_short(p.eff_b), p.u_base, p.u_a, p.u_b, p.u_ab, p.interaction_i, p.pareto_ab)
	}
	_ = os.write_entire_file("C:\\orraea-odin-target\\gmn-aerosmith-a002\\synergy21.csv", transmute([]byte)strings.to_string(s3b))

	// 4. chimeras64.csv
	c4b := strings.builder_make()
	defer strings.builder_destroy(&c4b)
	fmt.sbprintln(&c4b, "id,origin,wire,layout,cap_mode,cap_route,effects,n_wires,n_caps,n_eff,all_pm,r0_clean,r1_storm,r2_crater,r3_lag_q8,r4_famine,r5_decap,r6_poison,r7_shift,r8_null,energy,pareto_eff")
	for i in 0 ..< 64 {
		c := rep.arena4.configs[i]
		es := eff_mask_str(c.effect_mask)
		defer delete(es)
		tag := "rand" if c.id >= 16 else "hand"
		fmt.sbprintf(&c4b, "C%02d,%s,%s,%s,%s,%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
			c.id, tag, wire_name(c.wire_kind), layout_name(c.layout), cap_name(c.cap_mode), route_name(c.cap_route), es,
			c.n_wires, c.n_caps, c.n_effects, c.all_score_pm, c.r0_clean_pm, c.r1_storm_pm, c.r2_crater_pm, c.r3_lag_q8_pm,
			c.r4_famine_pm, c.r5_cap_decap, c.r6_cap_poison, c.r7_fast_shift, c.r8_null_pm, c.energy_cost, c.pareto_eff)
	}
	_ = os.write_entire_file("C:\\orraea-odin-target\\gmn-aerosmith-a002\\chimeras64.csv", transmute([]byte)strings.to_string(c4b))

	fmt.println("\nWrote report.json, paradox12.csv, synergy21.csv, chimeras64.csv to C:\\orraea-odin-target\\gmn-aerosmith-a002\\")
}
