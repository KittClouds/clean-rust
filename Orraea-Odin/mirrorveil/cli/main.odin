package main

import "core:fmt"
import "core:os"
import "core:strings"
import mv "../src"

mask_label :: proc(m: u8) -> string {
	switch m {
	case 0:  return "0000(none)"
	case 1:  return "1000(W)"
	case 2:  return "0100(C)"
	case 3:  return "1100(WC)"
	case 4:  return "0010(P)"
	case 5:  return "1010(WP)"
	case 6:  return "0110(CP)"
	case 7:  return "1110(WCP)"
	case 8:  return "0001(L)"
	case 9:  return "1001(WL)"
	case 10: return "0101(CL)"
	case 11: return "1101(WCL)"
	case 12: return "0011(PL)"
	case 13: return "1011(WPL)"
	case 14: return "0111(CPL)"
	case 15: return "1111(WCPL)"
	}
	return "????"
}

eff_name :: proc(s: int) -> string {
	names := [16]string{
		"MEAN", "A(WALSH)", "B(CAP)", "AB",
		"C(PRISM)", "AC", "BC", "ABC",
		"D(PAL)", "AD", "BD", "ABD",
		"CD", "ACD", "BCD", "ABCD",
	}
	return names[s & 15]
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
	root: u64 = 0x4D56_5354_0001
	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)

	rows: [16]mv.Mv_Cell_Row
	y_ne_pct: [16]i64  // UnseenNonExcExact scaled in 1/10000 (basis points!)
	y_mae: [16]i64     // UnseenAll MAE scaled x1000
	y_stel: [16]i64    // StellarJoint scaled in 1/10000

	fmt.println("==============================================================================================================================")
	fmt.println("  MIRRORVEIL-A001 · FULL 2^4 = 16 FACTORIAL  (W=WALSHVEIL, C=CAP-FROZEN, P=PRISMATIC, L=PALINDROMIA) · 16 paired seeds")
	fmt.println("==============================================================================================================================")
	fmt.println("CELL       | UnNEEx% | UnAllEx% | UnMAE  | NE_MAE | AvgF | PackB | Omeg | Drft | PoisQ | TampC | Rwnd  | AvalB | Stellar")

	fmt.sbprint(&b, "{\n  \"schema\": \"mirrorveil-a001-raw-v1\",\n  \"seeds\": 16,\n  \"cells\": [\n")
	for mi in 0..<16 {
		r := mv.mv_run_cell(u8(mi), root)
		rows[mi] = r
		root = r.origin_root
		y_ne_pct[mi] = i64((r.unseen_ne_ok * 10000) / r.unseen_ne_tot) if r.unseen_ne_tot > 0 else 0
		y_mae[mi] = i64((r.unseen_ae_sum * 1000) / r.unseen_all_tot) if r.unseen_all_tot > 0 else 0
		y_stel[mi] = i64((r.stellar_ok * 10000) / u64(r.trials))

		if mi > 0 { fmt.sbprint(&b, ",\n") }
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"mask\":%d,\"label\":\"%s\",\"trials\":%d,\"unseen_ne_ok\":%d,\"unseen_ne_tot\":%d,\"unseen_all_ok\":%d,\"unseen_all_tot\":%d,",
			r.mask, mask_label(r.mask), r.trials, r.unseen_ne_ok, r.unseen_ne_tot, r.unseen_all_ok, r.unseen_all_tot)
		fmt.sbprintf(&b, "\"unseen_ae_sum\":%d,\"unseen_ne_ae\":%d,\"omega_cnt_sum\":%d,\"conserve_drifts\":%d,\"active_f_sum\":%d,\"packed_b_sum\":%d,",
			r.unseen_ae_sum, r.unseen_ne_ae, r.omega_cnt_sum, r.conserve_drifts, r.active_f_sum, r.packed_b_sum)
		fmt.sbprintf(&b, "\"poison_seen\":%d,\"poison_quar\":%d,\"poison_admitted\":%d,\"dups_skipped\":%d,\"tamper_caught\":%d,\"clean_rewound\":%d,\"avalanche_sum\":%d,\"stellar_ok\":%d,\"origin_root\":\"0x%016x\"",
			r.poison_seen, r.poison_quar, r.poison_admitted, r.dups_skipped, r.tamper_caught, r.clean_rewound, r.avalanche_sum, r.stellar_ok, r.origin_root)
		fmt.sbprint(&b, "}")

		fmt.printf("%-10s | %6.2f%% | %7.2f%% | %6.3f | %6.3f | %4.2f | %5.0f | %4.0f | %4d | %2d/%-2d | %2d/%-2d | %2d/%-2d | %5.1f | %2d/%-2d (%5.1f%%)\n",
			mask_label(r.mask),
			pct(r.unseen_ne_ok, r.unseen_ne_tot),
			pct(r.unseen_all_ok, r.unseen_all_tot),
			f64(r.unseen_ae_sum) / f64(r.unseen_all_tot),
			f64(r.unseen_ne_ae) / f64(r.unseen_ne_tot),
			f64(r.active_f_sum) / f64(r.trials),
			f64(r.packed_b_sum) / f64(r.trials),
			f64(r.omega_cnt_sum) / f64(r.trials),
			r.conserve_drifts,
			r.poison_quar, r.poison_seen,
			r.tamper_caught, r.trials,
			r.clean_rewound, r.trials,
			f64(r.avalanche_sum) / f64(r.trials),
			r.stellar_ok, r.trials,
			pct(r.stellar_ok, u64(r.trials)))
	}

	eff_ne := mv.mv_yates_i64(y_ne_pct)
	eff_mae := mv.mv_yates_i64(y_mae)
	eff_st := mv.mv_yates_i64(y_stel)

	fmt.println("\n=== EXACT 16-POINT YATES / WALSH-HADAMARD FACTORIAL DECOMPOSITION (mean contrast = eff / 8; MEAN = eff[0] / 16) ===")
	fmt.println("EFFECT   | UnNEEx_pp | UnAllMAE  | Stellar_pp")
	fmt.sbprint(&b, "\n  ],\n  \"yates\": [\n")
	for s in 0..<16 {
		if s > 0 { fmt.sbprint(&b, ",\n") }
		fmt.sbprint(&b, "    {")
		fmt.sbprintf(&b, "\"term\":\"%s\",\"mask\":%d,\"eff_ne_bp\":%d,\"eff_mae_milli\":%d,\"eff_stellar_bp\":%d",
			eff_name(s), s, eff_ne[s], eff_mae[s], eff_st[s])
		fmt.sbprint(&b, "}")
		div := 16.0 if s == 0 else 8.0
		fmt.printf("%-8s | %+9.2f | %+9.3f | %+10.2f\n",
			eff_name(s),
			f64(eff_ne[s]) / (div * 100.0),
			f64(eff_mae[s]) / (div * 1000.0),
			f64(eff_st[s]) / (div * 100.0))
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
