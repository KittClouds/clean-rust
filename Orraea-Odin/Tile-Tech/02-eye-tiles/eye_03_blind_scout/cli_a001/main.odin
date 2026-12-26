package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import ebs "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := ebs.ebs_run_tile()
		if args[0] == "--cold-write" {
			res := ebs.ebs_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("EBS_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := ebs.ebs_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("EBS_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.refusals_verified = 99
			res := ebs.ebs_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("EBS_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := ebs.ebs_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	sink: u64 = 0
	for _ in 0 ..< 100 {
		o2 := ebs.ebs_run_tile()
		sink ~= o2.snap[0] ~ u64(o2.receipt.checksum_crc32)
	}
	ns_100 := time.duration_nanoseconds(time.tick_since(t1))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"eye-03-blind-scout-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_kind\": %d,\n  \"ocellus_slots_added\": %d,\n  \"donor_receipt_bytes\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"cases_projected\": %d,\n  \"refusals_verified\": %d,\n  \"quiet_ok\": %v,\n  \"hole_ok\": %v,\n  \"linear_pos_bounds\": [%d, %d],\n  \"linear_neg_bounds\": [%d, %d],\n  \"corr_noise_quarantined\": %v,\n  \"belay_veto_provisional\": %v,\n  \"refused_kind_ok\": %v,\n  \"bad_den_refused\": %v,\n  \"bad_mag_refused\": %v,\n  \"bad_causal_refused\": %v,\n  \"consult_folded_u32\": \"0x%08x\",\n  \"linear_probe_cost\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.ocellus_kind, out.mother.ocellus_slots_added, out.mother.donor_receipt_bytes,
		out.receipt.belnap, out.all_ok, out.receipt.cases_projected, out.receipt.refusals_verified,
		out.quiet_ok, out.hole_ok, out.receipt.pos_lo_i64, out.receipt.pos_hi_i64,
		out.receipt.neg_lo_i64, out.receipt.neg_hi_i64,
		out.corr_noise_ok, out.belay_veto_ok, out.refused_kind_ok,
		out.bad_den_refused, out.bad_mag_refused, out.bad_causal_refused,
		out.consult_folded_u32, out.linear_probe_cost, out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nrun_tile_once_ns,%d,ns,single_invocation\nrun_tile_100x_ns,%d,ns,sink=0x%016x\n",
		ns_once, ns_100, sink,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\EBS-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\EBS-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
