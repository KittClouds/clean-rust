package main

import "core:fmt"
import "core:os"
import "core:strings"
import cap "../src"

sc_name :: proc(sc: cap.Cap_Scenario) -> string {
	switch sc {
	case .S1_SHARED_LAW_EXC:       return "S1_SHARED_LAW_EXC"
	case .S2_PURE_NOISE_REFUSE:    return "S2_PURE_NOISE_REFUSE"
	case .S3_OVERLAPPING_RANK3:    return "S3_OVERLAPPING_RANK3"
	case .S4_MIGRATING_EXCEPTIONS: return "S4_MIGRATING_EXCEPTIONS"
	case .S5_FACTOR_CHANGE_REV:    return "S5_FACTOR_CHANGE_REV"
	case .S6_RECURRING_LAW_WAKE:   return "S6_RECURRING_LAW_WAKE"
	}
	return "UNKNOWN"
}

arm_name :: proc(arm: cap.Cap_Arm) -> string {
	switch arm {
	case .DIRECT_SPARSE:    return "DIRECT_SPARSE"
	case .JOINT_LR_SPARSE:  return "JOINT_LR_SPARSE"
	case .BATCH_L1_CRYST:   return "BATCH_L1_CRYST"
	case .ONLINE_MDL_CRYST: return "ONLINE_MDL_CRYST"
	case .ONLINE_CAP_FULL:  return "ONLINE_CAP_FULL"
	}
	return "UNKNOWN"
}

safe_div_f :: proc(num, den: u64) -> f64 {
	if den == 0 { return 0.0 }
	return f64(num) / f64(den)
}

main :: proc() {
	out_path := ""
	args := os.args
	for i := 1; i < len(args); i += 1 {
		if args[i] == "--out" && i + 1 < len(args) {
			out_path = args[i + 1]
			i += 1
		}
	}

	fmt.println("=== SYNAPTOGENESIS-a003: Conservative Abstraction Plasticity (CAP) ===")
	fmt.printf("Seeds: %d paired/arm | size_of(Cap_Factor)=%d B | size_of(Cap_Sparse_E)=%d B | size_of(Cap_Omega)=%d B | size_of(Cap_Model)=%d B | size_of(Cap_Joint_LR)=%d B | size_of(Cap_Receipt_64)=%d B\n",
		cap.CAP_SEEDS,
		size_of(cap.Cap_Factor),
		size_of(cap.Cap_Sparse_E),
		size_of(cap.Cap_Omega),
		size_of(cap.Cap_Model),
		size_of(cap.Cap_Joint_LR),
		size_of(cap.Cap_Receipt_64),
	)

	root: u64 = 0x5741_4E47_A003_0001
	reports: [cap.CAP_NUM_SCENARIOS * cap.CAP_NUM_ARMS]cap.Cap_Agg_Report
	idx := 0

	for s_i in 0..<cap.CAP_NUM_SCENARIOS {
		sc := cap.Cap_Scenario(s_i)
		fmt.printf("\n--- %s (%d paired seeds) ---\n", sc_name(sc), cap.CAP_SEEDS)
		fmt.println("Arm               | TrMAE | UnMAE | ExMAE | P1_Un | P2_Un | P3_Un | PackB |  ResB |   NE | ActF | ShF | Brt | Rev | Wak | Ref | Drft")
		for a_i in 0..<cap.CAP_NUM_ARMS {
			arm := cap.Cap_Arm(a_i)
			rep := cap.cap_run_scenario_agg(sc, arm, root)
			root = rep.receipt.origin_root
			reports[idx] = rep
			idx += 1

			fmt.printf("%-17s | %5.3f | %5.3f | %5.3f | %5.3f | %5.3f | %5.3f | %5.1f | %5.1f | %4.1f | %4.2f | %3.2f | %3d | %3d | %3d | %3d | %4d\n",
				arm_name(arm),
				safe_div_f(rep.tr_sum, rep.tr_n),
				safe_div_f(rep.un_sum, rep.un_n),
				safe_div_f(rep.ex_sum, rep.ex_n),
				safe_div_f(rep.p1_un_sum, rep.p1_un_n),
				safe_div_f(rep.p2_un_sum, rep.p2_un_n),
				safe_div_f(rep.p3_un_sum, rep.p3_un_n),
				safe_div_f(rep.packed_b_sum, u64(rep.seeds)),
				safe_div_f(rep.resident_b_sum, u64(rep.seeds)),
				safe_div_f(rep.n_e_sum, u64(rep.seeds)),
				safe_div_f(rep.active_f_sum, u64(rep.seeds)),
				safe_div_f(rep.sheltered_f_sum, u64(rep.seeds)),
				rep.births_sum,
				rep.reversals_sum,
				rep.wakes_sum,
				rep.refused_sum,
				rep.drifts_sum,
			)
		}
	}

	fmt.printf("\nFINAL_RECEIPT_ROOT=0x%016x\n", root)

	if len(out_path) > 0 {
		b: strings.Builder
		strings.builder_init(&b)
		defer strings.builder_destroy(&b)

		fmt.sbprint(&b, "{\n")
		fmt.sbprintf(&b, "  \"schema\": \"synaptogenesis-a003-cap-v1\",\n")
		fmt.sbprintf(&b, "  \"seeds\": %d,\n", cap.CAP_SEEDS)
		fmt.sbprintf(&b, "  \"fac_pack_b\": %d,\n", cap.CAP_FAC_PACK_B)
		fmt.sbprintf(&b, "  \"ent_pack_b\": %d,\n", cap.CAP_ENT_PACK_B)
		fmt.sbprintf(&b, "  \"omg_pack_b\": %d,\n", cap.CAP_OMG_PACK_B)
		fmt.sbprintf(&b, "  \"size_of_cap_factor\": %d,\n", size_of(cap.Cap_Factor))
		fmt.sbprintf(&b, "  \"size_of_cap_sparse_e\": %d,\n", size_of(cap.Cap_Sparse_E))
		fmt.sbprintf(&b, "  \"size_of_cap_omega\": %d,\n", size_of(cap.Cap_Omega))
		fmt.sbprintf(&b, "  \"size_of_cap_model\": %d,\n", size_of(cap.Cap_Model))
		fmt.sbprintf(&b, "  \"size_of_cap_joint_lr\": %d,\n", size_of(cap.Cap_Joint_LR))
		fmt.sbprintf(&b, "  \"size_of_cap_receipt_64\": %d,\n", size_of(cap.Cap_Receipt_64))
		fmt.sbprintf(&b, "  \"final_receipt_root\": \"0x%016x\",\n", root)
		fmt.sbprint(&b, "  \"results\": [\n")

		for i in 0..<len(reports) {
			r := reports[i]
			comma := "," if i + 1 < len(reports) else ""
			fmt.sbprint(&b, "    {")
			fmt.sbprintf(&b, "\"scenario\":\"%s\",\"arm\":\"%s\",\"seeds\":%d,", sc_name(r.scenario), arm_name(r.arm), r.seeds)
			fmt.sbprintf(&b, "\"tr_sum\":%d,\"tr_n\":%d,\"un_sum\":%d,\"un_n\":%d,\"ex_sum\":%d,\"ex_n\":%d,",
				r.tr_sum, r.tr_n, r.un_sum, r.un_n, r.ex_sum, r.ex_n)
			fmt.sbprintf(&b, "\"p1_un_sum\":%d,\"p1_un_n\":%d,\"p2_un_sum\":%d,\"p2_un_n\":%d,\"p3_un_sum\":%d,\"p3_un_n\":%d,",
				r.p1_un_sum, r.p1_un_n, r.p2_un_sum, r.p2_un_n, r.p3_un_sum, r.p3_un_n)
			fmt.sbprintf(&b, "\"packed_b_sum\":%d,\"resident_b_sum\":%d,\"struct_b\":%d,",
				r.packed_b_sum, r.resident_b_sum, r.struct_b)
			fmt.sbprintf(&b, "\"n_e_sum\":%d,\"active_f_sum\":%d,\"sheltered_f_sum\":%d,",
				r.n_e_sum, r.active_f_sum, r.sheltered_f_sum)
			fmt.sbprintf(&b, "\"births_sum\":%d,\"reversals_sum\":%d,\"wakes_sum\":%d,\"refused_sum\":%d,",
				r.births_sum, r.reversals_sum, r.wakes_sum, r.refused_sum)
			fmt.sbprintf(&b, "\"checks_sum\":%d,\"drifts_sum\":%d,",
				r.checks_sum, r.drifts_sum)
			fmt.sbprintf(&b, "\"origin_root\":\"0x%016x\"", r.receipt.origin_root)
			fmt.sbprintf(&b, "}%s\n", comma)
		}

		fmt.sbprint(&b, "  ]\n}\n")
		err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b))
		if err != nil {
			fmt.eprintf("Failed to write %s: %v\n", out_path, err)
			os.exit(1)
		}
		fmt.printf("Wrote %s (%d bytes)\n", out_path, len(strings.to_string(b)))
	}
}
