package main

import "core:fmt"
import "core:os"
import "core:strings"
import ep "../src"

fenv_name :: proc(e: ep.Epi_Field_Env) -> string {
	switch e {
	case .E0_NOISE_STABLE: return "E0_NOISE_STBL"
	case .E1_TEMP_CYCLE:   return "E1_TEMP_CYC"
	case .E2_NOISY_CYCLE:  return "E2_NOIS_CYC"
	case .E3_CHIMERA_XOR:  return "E3_CHIM_XOR"
	case .E4_CHIMERA_ROW:  return "E4_CHIM_ROW"
	case .E5_NOVEL_D:      return "E5_NOVEL_D"
	}
	return "?"
}

tenv_name :: proc(e: ep.Epi_Tr_Env) -> string {
	switch e {
	case .T1_NOISY_CYCLE:    return "T1_NOIS_CYC"
	case .T2_CONTEXT_BRANCH: return "T2_CTX_BRCH"
	case .T3_COMPOUND_SHIFT: return "T3_CMP_SHFT"
	}
	return "?"
}

arm_name :: proc(a: ep.Epi_Arm) -> string {
	switch a {
	case .A0_PLASTIC_SINGLE: return "A0_PLASTIC1"
	case .A1_HARD_SWITCH:    return "A1_HARD_SW"
	case .A2_SYNAPSE_MUTATE: return "A2_SYN_MUT"
	case .A3_EPI_GLOBAL:     return "A3_EPI_GLOB"
	case .A4_EPI_COND:       return "A4_EPI_COND"
	case .A5_EPI_GROW:       return "A5_EPI_GROW"
	}
	return "?"
}

pct :: proc(ok, tot: u64) -> f64 {
	if tot == 0 { return 0.0 }
	return 100.0 * f64(ok) / f64(tot)
}

emit_frow :: proc(b: ^strings.Builder, r: ^ep.Epi_Field_Row, first: ^bool) {
	if !first^ { fmt.sbprint(b, ",\n") }
	first^ = false
	fmt.sbprint(b, "    {")
	fmt.sbprintf(b, "\"env\":\"%s\",\"arm\":\"%s\",\"trials\":%d,\"all_ok\":%d,\"all_tot\":%d,\"ret_ok\":%d,\"ret_tot\":%d,\"nov_ok\":%d,\"nov_tot\":%d,\"nov_ret_ok\":%d,\"nov_ret_tot\":%d,\"chi_ok\":%d,\"chi_tot\":%d,",
		fenv_name(r.env), arm_name(r.arm), r.trials, r.all_ok, r.all_tot, r.ret_ok, r.ret_tot, r.nov_ok, r.nov_tot, r.nov_ret_ok, r.nov_ret_tot, r.chi_ok, r.chi_tot)
	fmt.sbprintf(b, "\"abs_err_sum\":%d,\"switches\":%d,\"cond_locks\":%d,\"births\":%d,\"frozen_edits\":%d,\"mut_edits\":%d,\"final_genes\":%d,\"origin_root\":\"0x%016x\"",
		r.abs_err_sum, r.switches_sum, r.cond_locks_sum, r.births_sum, r.frozen_edits, r.genome_mut_edits, r.final_genes, r.origin_root)
	fmt.sbprint(b, "}")
	fmt.printf("%-13s | %-11s | %6.2f%% | %6.2f%% | %6.2f%% | %6.2f%% | %6.2f%% | %5.1f | %4.1f | %2d | %4d | %d\n",
		fenv_name(r.env), arm_name(r.arm),
		pct(r.all_ok, r.all_tot),
		pct(r.ret_ok, r.ret_tot),
		pct(r.chi_ok, r.chi_tot),
		pct(r.nov_ok, r.nov_tot),
		pct(r.nov_ret_ok, r.nov_ret_tot),
		f64(r.switches_sum) / f64(r.trials),
		f64(r.cond_locks_sum) / f64(r.trials),
		r.births_sum,
		r.frozen_edits,
		r.genome_mut_edits)
}

emit_trow :: proc(b: ^strings.Builder, r: ^ep.Epi_Tr_Row, first: ^bool) {
	if !first^ { fmt.sbprint(b, ",\n") }
	first^ = false
	fmt.sbprint(b, "    {")
	fmt.sbprintf(b, "\"env\":\"%s\",\"arm\":\"%s\",\"trials\":%d,\"all_ok\":%d,\"all_tot\":%d,\"ret_ok\":%d,\"ret_tot\":%d,\"switches\":%d,\"cond_locks\":%d,\"frozen_edits\":%d,\"origin_root\":\"0x%016x\"",
		tenv_name(r.env), arm_name(r.arm), r.trials, r.all_ok, r.all_tot, r.ret_ok, r.ret_tot, r.switches_sum, r.cond_locks, r.frozen_edits, r.origin_root)
	fmt.sbprint(b, "}")
	fmt.printf("%-13s | %-11s | %6.2f%% | %6.2f%% | %5.1f | %4.1f | %d\n",
		tenv_name(r.env), arm_name(r.arm),
		pct(r.all_ok, r.all_tot),
		pct(r.ret_ok, r.ret_tot),
		f64(r.switches_sum) / f64(r.trials),
		f64(r.cond_locks) / f64(r.trials),
		r.frozen_edits)
}

main :: proc() {
	out_path := ""
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) { out_path = os.args[i + 1]; i += 1 }
	}
	SALT :: u64(0xE910_0001)
	b: strings.Builder; strings.builder_init(&b); defer strings.builder_destroy(&b)
	root: u64 = 0x4550_A001_0001

	fmt.sbprint(&b, "{\n  \"schema\": \"epigenesis-a001-raw-v1\",\n  \"field_rows\": [\n")
	fmt.println("==============================================================================================================")
	fmt.println("  EPIGENESIS-A001 · PART 1: .FIELD Immutable Genome + Epigenetic Chromatin Regulation · 16 paired seeds/row")
	fmt.println("==============================================================================================================")
	fmt.println("ENV           | ARM         |  AllEx% |  RetEx% |  ChiEx% |  NovEx% | NovRet% | AvgSw | CLck | Br | FrzE | MutE")

	first_f := true
	envs := []ep.Epi_Field_Env{.E0_NOISE_STABLE, .E1_TEMP_CYCLE, .E2_NOISY_CYCLE, .E3_CHIMERA_XOR, .E4_CHIMERA_ROW, .E5_NOVEL_D}
	arms := []ep.Epi_Arm{.A0_PLASTIC_SINGLE, .A1_HARD_SWITCH, .A2_SYNAPSE_MUTATE, .A3_EPI_GLOBAL, .A4_EPI_COND, .A5_EPI_GROW}
	for e in envs {
		for a in arms {
			r := ep.epi_run_field_row(e, a, SALT, root)
			root = r.origin_root
			emit_frow(&b, &r, &first_f)
		}
	}

	fmt.sbprint(&b, "\n  ],\n  \"transform_rows\": [\n")
	fmt.println("\n==============================================================================================================")
	fmt.println("  EPIGENESIS-A001 · PART 2: .TRANSFORM (LIVE palindromia + qst-v3) · 12 paired seeds/row")
	fmt.println("==============================================================================================================")
	fmt.println("ENV           | ARM         |  AllEx% |  RetEx% | AvgSw | CLck | FrzE")

	first_t := true
	tenvs := []ep.Epi_Tr_Env{.T1_NOISY_CYCLE, .T2_CONTEXT_BRANCH, .T3_COMPOUND_SHIFT}
	tarms := []ep.Epi_Arm{.A1_HARD_SWITCH, .A3_EPI_GLOBAL, .A4_EPI_COND}
	for e in tenvs {
		for a in tarms {
			r := ep.epi_run_tr_row(e, a, SALT, root)
			root = r.origin_root
			emit_trow(&b, &r, &first_t)
		}
	}

	fmt.sbprint(&b, "\n  ],\n")
	fmt.sbprintf(&b, "  \"final_receipt_root\": \"0x%016x\"\n}\n", root)
	fmt.printf("\nFINAL_RECEIPT_ROOT=0x%016x\n", root)
	fmt.printf("BYTE_COSTS sizeof(Epi_Genome)=%d sizeof(Epi_Regulator)=%d sizeof(PINS6_32)=32\n",
		size_of(ep.Epi_Genome), size_of(ep.Epi_Regulator))

	if len(out_path) > 0 {
		if err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b)); err != nil {
			fmt.eprintf("write failed: %v\n", err); os.exit(1)
		}
	}
}
