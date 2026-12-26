package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import saf "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := saf.saf_run_tile()
		if args[0] == "--cold-write" {
			res := saf.saf_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SAF_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := saf.saf_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SAF_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt; bad.af1_val_errors = 99
			res := saf.saf_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SAF_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)
	t0 := time.tick_now()
	out := saf.saf_run_tile()
	ns_run := time.duration_nanoseconds(time.tick_since(t0))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"sk-05-aeon-forge-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_slots_added\": %d,\n  \"donor_count\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"refusal_probe_ok\": %v,\n  \"af1_r1_full_evals\": %d,\n  \"af1_r2_nocomp_evals\": %d,\n  \"af1_r3_nod2_evals\": %d,\n  \"af1_r2_over_r3_x10\": %d,\n  \"af1_perm_total\": %d,\n  \"af1_perm_r2_solved\": %d,\n  \"af1_perm_r3_solved\": %d,\n  \"af1_val_positions\": %d,\n  \"af1_val_errors\": %d,\n  \"af2_tt_passed\": %d,\n  \"af2_tt_failed\": %d,\n  \"af2_small_oracle_miss\": %d,\n  \"af2_tariff_orig_pull\": [%d, %d],\n  \"af2_parent_orig_pull\": [%d, %d],\n  \"af2_dag_orig_pull\": [%d, %d],\n  \"af2_val_only_root_op\": [%d, %d],\n  \"af3_win_cost\": %d,\n  \"af3_cert_rows\": %d,\n  \"af3_ce_refused\": %d,\n  \"af3_used_mask\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.ocellus_slots_added, out.mother.donor_count, out.receipt.belnap, out.checks_ok, out.refusal_probe_ok,
		out.af1_r1_evals, out.af1_r2_evals, out.af1_r3_evals, out.receipt.af1_r2_over_r3_x10,
		out.receipt.af1_perm_total, out.receipt.af1_perm_r2_solved, out.receipt.af1_perm_r3_solved,
		out.receipt.af1_val_positions, out.receipt.af1_val_errors,
		out.receipt.af2_tt_passed, out.receipt.af2_tt_failed, out.receipt.af2_small_miss,
		out.af2_tariff_orig, out.af2_tariff_pull,
		out.af2_parent_orig, out.af2_parent_pull,
		out.af2_dag_orig, out.af2_dag_pull,
		out.af2_val_only_cost, out.af2_root_op_cost,
		out.receipt.af3_win_cost, out.receipt.af3_cert_rows, out.receipt.af3_ce_refused, out.af3_used_mask,
		out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf("metric,value,unit,notes\nsaf_run_tile_ns,%d,ns,af1+af2+af3\n", ns_run)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SAF-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SAF-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
