package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import nb "../src"

ocellus_name :: proc(i: int) -> string {
	switch i {
	case 0: return "Folded_Motion"
	case 1: return "Horizon_Scale"
	case 2: return "Wavefront_Art"
	case 3: return "Blind_Scout"
	case 4: return "Dialectic"
	case 5: return "Fiber_Time"
	case 6: return "Physical_Page"
	}
	return "Unknown"
}

intake_str :: proc(s: nb.Intake_Status) -> string {
	switch s {
	case .Accepted:                 return "Accepted"
	case .Refused_Fail_Closed:      return "Refused_Fail_Closed"
	case .Refused_Reserved_Flags:   return "Refused_Reserved_Flags"
	case .Refused_Overflow:         return "Refused_Overflow"
	case .Refused_Missing_Contract: return "Refused_Missing_Contract"
	case .Refused_Causal_Violation: return "Refused_Causal_Violation"
	case .Refused_Missing_Witness:  return "Refused_Missing_Witness"
	case .Invalidated_By_Baffle:    return "Invalidated_By_Baffle"
	}
	return "Unknown"
}

main :: proc() {
	out_path    := "G:/nullarbor-target/NB-A04A-RECEIPT.json"
	timing_path := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) {
			out_path = os.args[i + 1]; i += 1
		} else if os.args[i] == "--timing" && i + 1 < len(os.args) {
			timing_path = os.args[i + 1]; i += 1
		}
	}

	t0 := time.now()
	rep := nb.run_nb4a_seven_ocelli_harness()
	t1 := time.now()

	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"nullarbor-nb-a04a-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"nullarbor-nb-a04a\",\n")
	strings.write_string(&sb, "  \"parent_attempt\": \"nullarbor-nb-a04\",\n")
	strings.write_string(&sb, "  \"mode\": \"Option_A_Self_Contained_Exact_64B_Ocellus_ABI_Harness\",\n")
	strings.write_string(&sb, "  \"status\": \"completed\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprintf(&sb, "  \"abi_exact_64_offsets\": %t,\n", rep.abi_exact_64_offsets)
	fmt.sbprintf(&sb, "  \"zero_external_deps\": %t,\n", rep.zero_external_deps)
	fmt.sbprintf(&sb, "  \"valid_accepted_count\": %d,\n", rep.valid_accepted_count)
	fmt.sbprintf(&sb, "  \"mirage_refused_count\": %d,\n", rep.mirage_refused_count)
	fmt.sbprintf(&sb, "  \"baffle_dropped_count\": %d,\n", rep.baffle_dropped_count)
	fmt.sbprintf(&sb, "  \"baffle_kept_count\": %d,\n", rep.baffle_kept_count)
	fmt.sbprintf(&sb, "  \"outward_q16_widened\": %t,\n", rep.outward_q16_widened)
	fmt.sbprintf(&sb, "  \"belnap_contested_ok\": %t,\n", rep.belnap_contested_ok)
	fmt.sbprintf(&sb, "  \"perm_s256_mismatches\": %d,\n", rep.perm_s256_mismatches)
	strings.write_string(&sb, "  \"ocelli\": [\n")
	for i in 0..<7 {
		comma := "," if i < 6 else ""
		strings.write_string(&sb, "    {")
		fmt.sbprintf(&sb, "\"id\": %d, \"name\": \"%s\", \"valid_status\": \"%s\", \"mirage_status\": \"%s\", \"consult_mask\": %d, \"probe_cost\": %d",
			i, ocellus_name(i), intake_str(rep.valid_statuses[i]), intake_str(rep.mirage_statuses[i]), rep.consult_masks[i], rep.probe_costs[i])
		strings.write_string(&sb, "}")
		strings.write_string(&sb, comma)
		strings.write_string(&sb, "\n")
	}
	strings.write_string(&sb, "  ]\n")
	strings.write_string(&sb, "}\n")

	if os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb)) != nil {
		fmt.eprintln("Failed writing receipt:", out_path)
		os.exit(4)
	}

	if len(timing_path) > 0 {
		tb := strings.builder_make()
		defer strings.builder_destroy(&tb)
		strings.write_string(&tb, "{\n")
		strings.write_string(&tb, "  \"schema\": \"nullarbor-nb-a04a-timing-sidecar-v1\",\n")
		strings.write_string(&tb, "  \"attempt\": \"nullarbor-nb-a04a\",\n")
		fmt.sbprintf(&tb, "  \"seven_ocelli_harness_ns\": %d\n", time.duration_nanoseconds(time.diff(t0, t1)))
		strings.write_string(&tb, "}\n")
		if os.write_entire_file(timing_path, transmute([]u8)strings.to_string(tb)) != nil {
			fmt.eprintln("Failed writing timing sidecar:", timing_path)
			os.exit(5)
		}
	}

	fmt.printf("NB-a04a written: %s | valid=%d/7 mirages_refused=%d/7 baffle=%d/%d perm_div=%d\n",
		out_path, rep.valid_accepted_count, rep.mirage_refused_count, rep.baffle_dropped_count, rep.baffle_kept_count, rep.perm_s256_mismatches)
}
