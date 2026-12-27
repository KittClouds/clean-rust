package main

// ============================================================================
// EPISTEME-A003 · Companion Quantum Mind Eye Binary (`epi_eye_a003.exe`)
// Reads the live 6-var `Mx ^ y = c` handoff from `episteme_a003.exe` + inferred
// Anamnesis-Kodi histories (`1` vs `2`) and executes `qm.triage_context_system`
// + `eqm.eqm_run_tile()`.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import eqm "../../eye-tiles/eye_10_quantum_mind/src"
import qm  "../../orraea-eyes/quantum_mind_ocellus/src"

parse_u64 :: proc(s: string) -> u64 {
	v, _ := strconv.parse_u64(strings.trim_space(s))
	return v
}

main :: proc() {
	if len(os.args) < 3 {
		fmt.eprintln("Usage: epi_eye_a003.exe <handoff.txt> <out_eye.json>")
		os.exit(2)
	}
	raw, err := os.read_entire_file(os.args[1], context.allocator)
	if err != nil { os.exit(2) }
	defer delete(raw)

	lines := strings.split_lines(string(raw))
	defer delete(lines)

	sys_a, sys_mix_same_j, sys_mix_strat: qm.Context_System_64
	if len(lines) > 0 {
		hdr := strings.fields(lines[0])
		defer delete(hdr)
		if len(hdr) >= 1 {
			nv := u8(parse_u64(hdr[0]))
			sys_a.n_vars = nv
			sys_mix_same_j.n_vars = nv
			sys_mix_strat.n_vars = nv
		}
	}

	for li in 1 ..< len(lines) {
		ln := strings.trim_space(lines[li])
		if len(ln) == 0 { continue }
		fs := strings.fields(ln)
		defer delete(fs)
		if len(fs) < 4 { continue }
		tag := fs[0]
		row := parse_u64(fs[1])
		rhs := u8(parse_u64(fs[2]))
		hid := u32(parse_u64(fs[3]))
		if tag == "A" {
			idx := int(sys_a.n_ctx)
			sys_a.rows[idx] = row; sys_a.rhs[idx] = rhs
			sys_a.sat_lo[idx] = 1.0; sys_a.sat_hi[idx] = 1.0; sys_a.shots[idx] = 10000
			sys_a.history_id[idx] = hid; sys_a.n_ctx += 1
		} else if tag == "M" {
			idx := int(sys_mix_same_j.n_ctx)
			sys_mix_same_j.rows[idx] = row; sys_mix_same_j.rhs[idx] = rhs
			sys_mix_same_j.sat_lo[idx] = 1.0; sys_mix_same_j.sat_hi[idx] = 1.0; sys_mix_same_j.shots[idx] = 10000
			sys_mix_same_j.n_ctx += 1

			sys_mix_strat.rows[idx] = row; sys_mix_strat.rhs[idx] = rhs
			sys_mix_strat.sat_lo[idx] = 1.0; sys_mix_strat.sat_hi[idx] = 1.0; sys_mix_strat.shots[idx] = 10000
			sys_mix_strat.history_id[idx] = hid
			sys_mix_strat.has_history_tags = true
			sys_mix_strat.n_ctx += 1
		}
	}

	res_a    := qm.triage_context_system(&sys_a)
	res_same := qm.triage_context_system(&sys_mix_same_j)
	res_str  := qm.triage_context_system(&sys_mix_strat)

	_, _, _, snap, det := eqm.eqm_run_tile()

	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, `{{"n_vars":%d,"reg_a_verdict":%d,"same_j_verdict":%d,"same_j_dual":%d,"strat_verdict":%d,"eqm_all_ok":%v,"eqm_betti1":%d,"eqm_snap0":"0x%016x"}}` + "\n",
		sys_a.n_vars, int(res_a.verdict), int(res_same.verdict), res_same.dual_mask, int(res_str.verdict),
		det.all_ok, det.betti1_12ctx, snap[0])

	if os.write_entire_file(os.args[2], transmute([]u8)strings.to_string(sb)) != nil { os.exit(1) }
	fmt.printf("EPI_EYE_A003: n_vars=%d reg_a=%d same_j=%d(dual=%d) strat=%d eqm_ok=%v\n",
		sys_a.n_vars, int(res_a.verdict), int(res_same.verdict), res_same.dual_mask, int(res_str.verdict), det.all_ok)
}
