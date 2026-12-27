package main

// Live Quantum Mind Eye companion that ingests the ACTUAL GF(2) equations
// extracted from MIMESIS's live Glasswing masks by `seven_law_minds_a002.exe`!
// Runs live `qm.triage_context_system` on:
//   1. Organism's live Regime A equations (expects Classical_Consistent)
//   2. Organism's live Mixed A+B equations UNTAGGED (expects Impossible_Tapestry_Certified, dual_mask=0x7)
//   3. Organism's live Mixed A+B equations WITH regime history tags (expects Hidden_History_Stratified!)
// PLUS live `eqm.eqm_run_tile()` verification.

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import eqm "../../eye-tiles/eye_10_quantum_mind/src"
import qm  "../../orraea-eyes/quantum_mind_ocellus/src"

parse_u64 :: proc(s: string) -> u64 {
	v, _ := strconv.parse_u64(strings.trim_space(s))
	return v
}

main :: proc() {
	if len(os.args) < 3 {
		fmt.eprintln("Usage: slm2_eye_a002.exe <handoff.txt> <out_eye.json>")
		os.exit(2)
	}
	handoff_path := os.args[1]
	out_json := os.args[2]

	raw_bytes, err_r := os.read_entire_file(handoff_path, context.allocator)
	if err_r != nil {
		fmt.eprintf("ERROR reading handoff %s: %v\n", handoff_path, err_r)
		os.exit(2)
	}
	defer delete(raw_bytes)

	text := string(raw_bytes)
	lines := strings.split_lines(text)
	defer delete(lines)

	sys_a, sys_mix_untagged, sys_mix_tagged: qm.Context_System_64
	if len(lines) > 0 {
		hdr := strings.fields(lines[0])
		defer delete(hdr)
		if len(hdr) >= 3 {
			nv := u8(parse_u64(hdr[0]))
			sys_a.n_vars = nv
			sys_mix_untagged.n_vars = nv
			sys_mix_tagged.n_vars = nv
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
			sys_a.rows[idx] = row
			sys_a.rhs[idx] = rhs
			sys_a.sat_lo[idx] = 1.0
			sys_a.sat_hi[idx] = 1.0
			sys_a.shots[idx] = 10000
			sys_a.history_id[idx] = hid
			sys_a.n_ctx += 1
		} else if tag == "M" {
			idx := int(sys_mix_untagged.n_ctx)
			sys_mix_untagged.rows[idx] = row
			sys_mix_untagged.rhs[idx] = rhs
			sys_mix_untagged.sat_lo[idx] = 1.0
			sys_mix_untagged.sat_hi[idx] = 1.0
			sys_mix_untagged.shots[idx] = 10000
			sys_mix_untagged.n_ctx += 1

			sys_mix_tagged.rows[idx] = row
			sys_mix_tagged.rhs[idx] = rhs
			sys_mix_tagged.sat_lo[idx] = 1.0
			sys_mix_tagged.sat_hi[idx] = 1.0
			sys_mix_tagged.shots[idx] = 10000
			sys_mix_tagged.history_id[idx] = hid
			sys_mix_tagged.has_history_tags = true
			sys_mix_tagged.n_ctx += 1
		}
	}

	t0 := time.tick_now()
	tr_a     := qm.triage_context_system(&sys_a)
	tr_untag := qm.triage_context_system(&sys_mix_untagged)
	tr_tag   := qm.triage_context_system(&sys_mix_tagged)
	_, _, _, snap, det := eqm.eqm_run_tile()
	dt_ms := time.duration_milliseconds(time.tick_since(t0))

	live_handoff_ok :=
		sys_a.n_ctx == 3 && sys_mix_untagged.n_ctx == 3 &&
		tr_a.verdict == .Classical_Consistent &&
		tr_untag.verdict == .Impossible_Tapestry_Certified && tr_untag.core_size == 3 && tr_untag.dual_mask == 7 &&
		tr_tag.verdict == .Hidden_History_Stratified &&
		det.all_ok

	fmt.printf("=== SEVEN-LAW-MINDS-A002 · LIVE QUANTUM MIND EYE ON ORGANISM HANDOFF (%.2f ms) ===\n", dt_ms)
	fmt.printf("  Organism Regime A (3 live Mimesis eqs):          verdict=%v\n", tr_a.verdict)
	fmt.printf("  Organism Mixed A+B UNTAGGED (3 live Mimesis eqs): verdict=%v  core_size=%d  dual_mask=0x%x\n",
		tr_untag.verdict, tr_untag.core_size, tr_untag.dual_mask)
	fmt.printf("  Organism Mixed A+B WITH REGIME TAGS (1,1,2):      verdict=%v\n", tr_tag.verdict)
	fmt.printf("  Eye Self-Check: all_ok=%v pm_lift=%v specker_nolift=%v betti1=%d | live_handoff_ok=%v\n",
		det.all_ok, det.pm_lift_ok, det.specker_nolift_ok, det.betti1_12ctx, live_handoff_ok)

	b: strings.Builder
	strings.builder_init(&b)
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "{")
	fmt.sbprintf(&b, "\"donor\":\"eye_10_quantum_mind\",\"n_eq_a\":%d,\"n_eq_mix\":%d,\"verdict_a\":%d,\"verdict_mix_untagged\":%d,\"untagged_core_size\":%d,\"untagged_dual_mask\":%d,\"verdict_mix_tagged\":%d,\"eye_all_ok\":%v,\"pm_lift_ok\":%v,\"specker_nolift_ok\":%v,\"betti1_12ctx\":%d,\"snap0\":\"0x%016x\",\"live_handoff_ok\":%v",
		sys_a.n_ctx, sys_mix_untagged.n_ctx,
		u8(tr_a.verdict), u8(tr_untag.verdict), tr_untag.core_size, tr_untag.dual_mask, u8(tr_tag.verdict),
		det.all_ok, det.pm_lift_ok, det.specker_nolift_ok, det.betti1_12ctx, snap[0], live_handoff_ok)
	strings.write_string(&b, "}\n")
	err_w := os.write_entire_file(out_json, transmute([]u8)strings.to_string(b))
	if err_w != nil {
		fmt.eprintln("ERROR writing eye JSON:", err_w)
		os.exit(1)
	}
	if !live_handoff_ok { os.exit(1) }
}
