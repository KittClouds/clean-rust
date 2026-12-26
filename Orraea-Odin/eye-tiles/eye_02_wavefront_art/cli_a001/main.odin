package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import ewa "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := ewa.ewa_run_tile()
		if args[0] == "--cold-write" {
			res := ewa.ewa_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("EWA_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := ewa.ewa_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("EWA_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.refusals_verified = 99
			res := ewa.ewa_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("EWA_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := ewa.ewa_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	sink: u64 = 0
	for _ in 0 ..< 10 {
		o2 := ewa.ewa_run_tile()
		sink ~= o2.snap[0] ~ u64(o2.receipt.checksum_crc32)
	}
	ns_10 := time.duration_nanoseconds(time.tick_since(t1))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"eye-02-wavefront-art-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_kind\": %d,\n  \"ocellus_slots_added\": %d,\n  \"donor_receipt_bytes\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"osa_ca_abc\": %d,\n  \"osa_ca_ac\": %d,\n  \"dict_size\": %d,\n  \"matches_emitted\": %d,\n  \"probe_cost_query\": %d,\n  \"nodes_popped\": %d,\n  \"slabs_verified\": %d,\n  \"diff_ops_count\": %d,\n  \"diff_skipped_count\": %d,\n  \"twocell_w0_slabs\": %d,\n  \"twocell_w1_slabs\": %d,\n  \"acl_blocked_nodes\": %d,\n  \"contested_ok\": %v,\n  \"refused_ok\": %v,\n  \"inf_refused\": %v,\n  \"nb2_perm_ok\": %v,\n  \"refusals_verified\": %d,\n  \"match_digest_u64\": \"0x%016x\",\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.ocellus_kind, out.mother.ocellus_slots_added, out.mother.donor_receipt_bytes,
		out.receipt.belnap, out.all_ok,
		out.receipt.osa_ca_abc, out.receipt.osa_ca_ac, out.dict_size,
		out.receipt.matches_emitted, out.receipt.probe_cost_query, out.nodes_popped, out.slabs_verified,
		out.diff_ops_count, out.diff_skipped_count,
		out.receipt.w0_slabs_verified, out.receipt.w1_slabs_verified, out.receipt.acl_blocked_nodes,
		out.contested_ok, out.refused_ok, out.inf_refused, out.nb2_perm_ok,
		out.receipt.refusals_verified, out.receipt.match_digest_u64, out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nrun_tile_once_ns,%d,ns,single_invocation\nrun_tile_10x_ns,%d,ns,sink=0x%016x\n",
		ns_once, ns_10, sink,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\EWA-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\EWA-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
