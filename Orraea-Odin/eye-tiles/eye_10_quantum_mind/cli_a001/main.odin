package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:time"
import eqm "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		m, r, st, snap, _ := eqm.eqm_run_tile()
		if args[0] == "--cold-write" {
			res := eqm.eqm_cold_write(dir, &m, &r, &st, &snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("EQM_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := eqm.eqm_cold_verify(dir, &m, &r, &st, &snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("EQM_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := r
			bad.v_imposs_belnap = 0
			res := eqm.eqm_cold_verify(dir, &m, &bad, &st, &snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("EQM_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	m, r, _, _, d := eqm.eqm_run_tile()
	ns_run := time.duration_nanoseconds(time.tick_since(t0))

	part1 := fmt.tprintf(
		"{{\n  \"tile\": \"eye-10-quantum-mind-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_kind\": %d,\n  \"ocellus_slots_added\": %d,\n  \"all_ok\": %v,\n  \"belnap\": %d,\n  \"four_verdicts_ok\": %v,\n  \"verdicts\": {{\n    \"Impossible_Tapestry_Certified\": {{\"verdict\": %d, \"belnap\": %d, \"identity\": %d, \"ocellus\": %d, \"ok\": %v, \"size_b\": %d, \"witness\": \"0x%016x\", \"dual_mask\": \"0x%016x\"}},\n    \"Causal_Disturbance_Or_Drift\": {{\"verdict\": %d, \"belnap\": %d, \"identity\": %d, \"ocellus\": %d, \"ok\": %v, \"size_b\": %d, \"witness\": \"0x%016x\", \"dual_mask\": \"0x%016x\"}},\n    \"Observer_Disturbance_Signaling\": {{\"verdict\": %d, \"belnap\": %d, \"identity\": %d, \"ocellus\": %d, \"ok\": %v, \"size_b\": %d, \"witness\": \"0x%016x\", \"dual_mask\": \"0x%016x\"}},\n    \"Hidden_History_Stratified\": {{\"verdict\": %d, \"belnap\": %d, \"identity\": %d, \"ocellus\": %d, \"ok\": %v, \"size_b\": %d, \"witness\": \"0x%016x\", \"dual_mask\": \"0x%016x\"}}\n  }},\n",
		m.abi_version, m.ocellus_kind, m.ocellus_slots_added, d.all_ok, r.belnap, d.four_verdicts_ok,
		d.imposs.verdict, d.imposs.belnap, d.imposs.identity, d.imposs.ocellus, d.imposs.ok, d.imposs.size_b, d.imposs.witness, d.imposs.dual_mask,
		d.causal_drift.verdict, d.causal_drift.belnap, d.causal_drift.identity, d.causal_drift.ocellus, d.causal_drift.ok, d.causal_drift.size_b, d.causal_drift.witness, d.causal_drift.dual_mask,
		d.signaling.verdict, d.signaling.belnap, d.signaling.identity, d.signaling.ocellus, d.signaling.ok, d.signaling.size_b, d.signaling.witness, d.signaling.dual_mask,
		d.hidden_history.verdict, d.hidden_history.belnap, d.hidden_history.identity, d.hidden_history.ocellus, d.hidden_history.ok, d.hidden_history.size_b, d.hidden_history.witness, d.hidden_history.dual_mask,
	)
	part2 := fmt.tprintf(
		"  \"classical_belnap\": %d,\n  \"noisy_belnap\": %d,\n  \"controls_ok\": %v,\n  \"lossy_refused\": %v,\n  \"inf_refused\": %v,\n  \"pm_lift_ok\": %v,\n  \"specker_nolift_ok\": %v,\n  \"pm_cf_dual_x1e6\": %d,\n  \"clifford_2q_ok\": %d,\n  \"clifford_3q_ok\": %d,\n  \"tab_pm_ok\": %d,\n  \"tab_pm_trials\": %d,\n  \"tab_ghz_ok\": %d,\n  \"tab_ghz_trials\": %d,\n  \"pm_row0_xor\": %d,\n  \"pm_col2_xor\": %d,\n  \"ghz_outcomes\": [%d,%d,%d,%d],\n  \"ghz_xor\": %d,\n  \"betti1_12ctx\": %d,\n  \"hybrid_comps\": %d,\n  \"hybrid_cl\": %d,\n  \"hybrid_q\": %d,\n  \"hybrid_scar\": %d,\n  \"hybrid_splits\": %d,\n  \"pure_splits\": %d,\n  \"hybrid_ok\": %v,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		d.classical_belnap, d.noisy_belnap, d.controls_ok, d.lossy_refused, d.inf_refused,
		d.pm_lift_ok, d.specker_nolift_ok, d.pm_cf_dual_x1e6,
		d.clifford_2q_ok, d.clifford_3q_ok,
		d.tab_pm_ok, d.tab_pm_trials, d.tab_ghz_ok, d.tab_ghz_trials,
		d.pm_row0_xor, d.pm_col2_xor, d.ghz_outcomes[0], d.ghz_outcomes[1], d.ghz_outcomes[2], d.ghz_outcomes[3], d.ghz_xor,
		d.betti1_12ctx, d.hybrid_comps, d.hybrid_cl, d.hybrid_q, d.hybrid_scar, d.hybrid_splits, d.pure_splits, d.hybrid_ok,
		r.checksum_crc32,
	)
	rec_json := fmt.tprintf("%s%s", part1, part2)
	bench_csv := fmt.tprintf("metric,value,unit,notes\neqm_full_tile_ns,%d,ns,single_run_src_plus_v2\n", ns_run)
	_ = os.write_entire_file(fmt.tprintf("%s\\EQM-A001-RECEIPT.json", out_dir), transmute([]u8)rec_json)
	_ = os.write_entire_file(fmt.tprintf("%s\\EQM-A001-BENCH.csv", out_dir), transmute([]u8)bench_csv)
}
