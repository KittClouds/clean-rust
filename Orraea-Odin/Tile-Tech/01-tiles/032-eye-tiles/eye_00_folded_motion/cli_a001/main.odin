package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import efm "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := efm.efm_run_tile()
		if args[0] == "--cold-write" {
			res := efm.efm_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("EFM_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := efm.efm_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("EFM_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.refusals_verified = 99
			res := efm.efm_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("EFM_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := efm.efm_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	sink: u64 = 0
	for _ in 0 ..< 20 {
		o2 := efm.efm_run_tile()
		sink ~= o2.snap[0] ~ u64(o2.receipt.checksum_crc32)
	}
	ns_20 := time.duration_nanoseconds(time.tick_since(t1))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"eye-00-folded-motion-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_kind\": %d,\n  \"ocellus_slots_added\": %d,\n  \"donor_receipt_bytes\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"cases_checked\": %d,\n  \"escalated_count\": %d,\n  \"pool_slots_used\": %d,\n  \"refusals_verified\": %d,\n  \"nb2_perm_verified\": %d,\n  \"normal_rn32_bits\": \"0x%08x\",\n  \"spike_rn32_bits\": \"0x%08x\",\n  \"subnormal_rn32_bits\": \"0x%08x\",\n  \"signed_zero_distinct\": %v,\n  \"affine_drift_refused\": %v,\n  \"gauss_drift_refused\": %v,\n  \"conflict_contested\": %v,\n  \"unary_probe_cost\": %d,\n  \"spike_probe_cost\": %d,\n  \"pair_probe_cost\": %d,\n  \"flux_checksum_u64\": \"0x%016x\",\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.ocellus_kind, out.mother.ocellus_slots_added, out.mother.donor_receipt_bytes,
		out.receipt.belnap, out.all_ok, out.receipt.cases_checked, out.receipt.escalated_count, out.pool_slots_used,
		out.receipt.refusals_verified, out.receipt.nb2_perm_verified,
		out.receipt.normal_rn32_bits, out.receipt.spike_rn32_bits, out.receipt.subnormal_rn32_bits,
		out.signed_zero_distinct, out.affine_drift_refused, out.gauss_drift_refused, out.conflict_contested,
		out.unary_probe_cost, out.spike_probe_cost, out.pair_probe_cost,
		out.receipt.flux_checksum_u64, out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nrun_tile_once_ns,%d,ns,single_invocation\nrun_tile_20x_ns,%d,ns,sink=0x%016x\n",
		ns_once, ns_20, sink,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\EFM-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\EFM-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
