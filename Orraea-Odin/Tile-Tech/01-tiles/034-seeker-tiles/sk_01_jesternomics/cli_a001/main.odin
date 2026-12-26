package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import sjn "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := sjn.sjn_run_tile()
		if args[0] == "--cold-write" {
			res := sjn.sjn_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SJN_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := sjn.sjn_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SJN_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.refusals_verified = 99
			res := sjn.sjn_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SJN_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := sjn.sjn_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	sink: u64 = 0
	for _ in 0 ..< 3 {
		o2 := sjn.sjn_run_tile()
		sink ~= o2.snap[0] ~ u64(o2.receipt.checksum_crc32)
	}
	ns_3 := time.duration_nanoseconds(time.tick_since(t1))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"sk-01-jesternomics-a001\",\n  \"abi\": \"0x%08x\",\n  \"magic\": \"0x%08x\",\n  \"ocellus_slots_added\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"jn_core_bytes\": %d,\n  \"jn2_core_bytes\": %d,\n  \"j02b_unified_tot\": %d,\n  \"j02b_last_only_missed\": %d,\n  \"j03_perm_mismatch\": %d,\n  \"j03_recon_err\": %d,\n  \"j03_select_k2\": %d,\n  \"j03_fourth_k3\": %d,\n  \"j04_tot_slv\": %d,\n  \"j05_molt_cost\": %d,\n  \"jn2_hom_and_admitted\": %v,\n  \"jn2_hom_or_refused\": %v,\n  \"jn2_deep_solved\": %d,\n  \"jn2_combined_270\": %d,\n  \"jn2_recover_errors\": %d,\n  \"jn2_j06_decided\": %d,\n  \"jn2_j06_errors\": %d,\n  \"jn2_shock_cost\": %d,\n  \"refusals_verified\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.magic, out.mother.ocellus_slots_added,
		out.receipt.belnap, out.all_ok, out.mother.jn_core_bytes, out.mother.jn2_core_bytes,
		out.receipt.j02b_unified_tot, out.receipt.j02b_last_only_miss,
		out.receipt.j03_perm_mismatch, out.receipt.j03_recon_err,
		out.receipt.j03_select_k2, out.receipt.j03_fourth_k3,
		out.j04_tot_slv, out.receipt.jn_molt_cost,
		out.jn2_hom_and_admitted, out.jn2_hom_or_refused,
		out.receipt.jn2_deep_solved, out.receipt.jn2_combined_270, out.receipt.jn2_recover_errors,
		out.jn2_j06_decided, out.receipt.jn2_j06_errors, out.receipt.jn2_shock_cost,
		out.receipt.refusals_verified, out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nrun_tile_once_ns,%d,ns,single_invocation\nrun_tile_3x_ns,%d,ns,sink=0x%016x\n",
		ns_once, ns_3, sink,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SJN-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SJN-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
