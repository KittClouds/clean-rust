package main

import "core:fmt"
import "core:os"
import "core:strings"
import mg "../src"

w_name :: proc(w: mg.Mg_World_Id) -> string {
	switch w {
	case .W0_PURE_NOISE:      return "W0_NOISE"
	case .W1_RANK1:           return "W1_RANK1"
	case .W2_XOR_DYADIC:      return "W2_XOR"
	case .W3_CIRCULANT:       return "W3_CIRC"
	case .W4_2ADIC_ULTRA:     return "W4_2ADIC"
	case .W5_TRIPLE_COMPOUND: return "W5_TRIPLE"
	case .W6_METAMORPHOSIS:   return "W6_META"
	}
	return "?"
}

a_name :: proc(a: mg.Mg_Arm_Id) -> string {
	switch a {
	case .DIRECT_SPARSE:  return "DIRECT_SP"
	case .MONO_RANK1:     return "MONO_R1"
	case .MONO_XOR:       return "MONO_XOR"
	case .MONO_CIRC:      return "MONO_CIRC"
	case .MONO_2ADIC:     return "MONO_2AD"
	case .MORPH_RANDOM:   return "MORPH_RND"
	case .MORPH_BLIND_OM: return "MORPH_BLND"
	case .MORPH_FULL:     return "MORPH_FULL"
	}
	return "?"
}

pct :: proc(ok, tot: u64) -> f64 {
	if tot == 0 { return 0.0 }
	return 100.0 * f64(ok) / f64(tot)
}

main :: proc() {
	out_path := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) { out_path = os.args[i + 1]; i += 1 }
	}
	root: u64 = 0x4D47_A001_0001
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	fmt.sbprint(&b, "{\n  \"schema\": \"morphogen-a001-raw-v1\",\n  \"seeds\": 16,\n  \"rows\": [\n")
	fmt.println("===========================================================================================================================")
	fmt.println("  MORPHOGEN-A001 · Residual-Directed Organogenesis (LIVE cap-frozen + walshveil + yggdrasil + credit) · 16 paired seeds")
	fmt.println("===========================================================================================================================")
	fmt.println("WORLD     | ARM        | UnNEEx% | NE_MAE | AllMAE | PackB | Brth | Rev | Drft | Born[R1,XO,CI,2A]   | P1/P2/P3(W6)")

	first := true
	for w in mg.Mg_World_Id {
		for a in mg.Mg_Arm_Id {
			r := mg.mg_run_cell(w, a, root)
			root = r.origin_root
			if !first { fmt.sbprint(&b, ",\n") }
			first = false
			fmt.sbprint(&b, "    {")
			fmt.sbprintf(&b, "\"world\":\"%s\",\"arm\":\"%s\",\"trials\":%d,\"un_ne_ok\":%d,\"un_ne_tot\":%d,\"un_all_ok\":%d,\"un_all_tot\":%d,",
				w_name(w), a_name(a), r.trials, r.un_ne_ok, r.un_ne_tot, r.un_all_ok, r.un_all_tot)
			fmt.sbprintf(&b, "\"un_ne_ae\":%d,\"un_all_ae\":%d,\"packed_b_sum\":%d,\"births_sum\":%d,\"reversals_sum\":%d,\"drifts_sum\":%d,",
				r.un_ne_ae, r.un_all_ae, r.packed_b_sum, r.births_sum, r.reversals_sum, r.drifts_sum)
			fmt.sbprintf(&b, "\"born_r1\":%d,\"born_xo\":%d,\"born_ci\":%d,\"born_2a\":%d,\"xor_spec_nz\":%d,",
				r.born_by_kind[1], r.born_by_kind[2], r.born_by_kind[3], r.born_by_kind[4], r.xor_spec_nz_sum)
			fmt.sbprintf(&b, "\"p1_ok\":%d,\"p1_tot\":%d,\"p2_ok\":%d,\"p2_tot\":%d,\"p3_ok\":%d,\"p3_tot\":%d,\"origin_root\":\"0x%016x\"",
				r.p1_ne_ok, r.p1_ne_tot, r.p2_ne_ok, r.p2_ne_tot, r.p3_ne_ok, r.p3_ne_tot, r.origin_root)
			fmt.sbprint(&b, "}")

			// Print key showcase rows cleanly (full 56 rows saved in JSON!).
			if a == .DIRECT_SPARSE || a == .MONO_RANK1 || a == .MONO_XOR || a == .MORPH_RANDOM || a == .MORPH_BLIND_OM || a == .MORPH_FULL ||
			   (w == .W3_CIRCULANT && a == .MONO_CIRC) || (w == .W4_2ADIC_ULTRA && a == .MONO_2ADIC) ||
			   (w == .W5_TRIPLE_COMPOUND && (a == .MONO_CIRC || a == .MONO_2ADIC)) {
				ph_s := "-"
				if w == .W6_METAMORPHOSIS {
					ph_s = fmt.tprintf("%.0f/%.0f/%.0f%%", pct(r.p1_ne_ok, r.p1_ne_tot), pct(r.p2_ne_ok, r.p2_ne_tot), pct(r.p3_ne_ok, r.p3_ne_tot))
				}
				fmt.printf("%-9s | %-10s | %6.2f%% | %6.3f | %6.3f | %5.0f | %4.2f | %3.1f | %4d | [%2d,%2d,%2d,%2d]       | %s\n",
					w_name(w), a_name(a),
					pct(r.un_ne_ok, r.un_ne_tot),
					f64(r.un_ne_ae) / f64(r.un_ne_tot),
					f64(r.un_all_ae) / f64(r.un_all_tot),
					f64(r.packed_b_sum) / f64(r.trials),
					f64(r.births_sum) / f64(r.trials),
					f64(r.reversals_sum) / f64(r.trials),
					r.drifts_sum,
					r.born_by_kind[1], r.born_by_kind[2], r.born_by_kind[3], r.born_by_kind[4],
					ph_s)
			}
		}
	}

	fmt.sbprint(&b, "\n  ],\n")
	fmt.sbprintf(&b, "  \"final_receipt_root\": \"0x%016x\"\n", root)
	fmt.sbprint(&b, "}\n")

	fmt.printf("\nFINAL_RECEIPT_ROOT=0x%016x\n", root)
	if len(out_path) > 0 {
		err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
		if err != nil { fmt.eprintf("write failed: %v\n", err); os.exit(1) }
		fmt.printf("Wrote %s (%d bytes)\n", out_path, len(strings.to_string(b)))
	}
}
