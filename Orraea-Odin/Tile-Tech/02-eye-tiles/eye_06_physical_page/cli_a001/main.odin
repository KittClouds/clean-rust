package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import epp "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := epp.epp_run_tile()
		if args[0] == "--cold-write" {
			res := epp.epp_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("EPP_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := epp.epp_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("EPP_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.refusals_verified = 99
			res := epp.epp_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("EPP_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := epp.epp_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	sink: u64 = 0
	for _ in 0 ..< 5 {
		o2 := epp.epp_run_tile()
		sink ~= o2.snap[0] ~ u64(o2.receipt.checksum_crc32)
	}
	ns_5 := time.duration_nanoseconds(time.tick_since(t1))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"eye-06-physical-page-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_kind\": %d,\n  \"ocellus_slots_added\": %d,\n  \"donor_receipt_bytes\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"blake3_ok\": %v,\n  \"merkle_ok\": %v,\n  \"merkle_root_hex\": \"%s\",\n  \"cold_rehashes\": %d,\n  \"galois_fast_hits\": %d,\n  \"galois_mismatches\": %d,\n  \"tile_sum_4x4\": %d,\n  \"parity_opt_even\": %d,\n  \"parity_common_opt\": %d,\n  \"coalesce_blocked\": %d,\n  \"ewma_flicker_switches\": %d,\n  \"aba_reactivated\": %v,\n  \"inf_refused\": %v,\n  \"causal_refused\": %v,\n  \"nb2_perm_ok\": %v,\n  \"probe_cost_billed\": %d,\n  \"refusals_verified\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.ocellus_kind, out.mother.ocellus_slots_added, out.mother.donor_receipt_bytes,
		out.receipt.belnap, out.all_ok, out.blake3_ok, out.merkle_ok, string(out.merkle_root_hex[:]),
		out.cold_rehashes, out.galois_fast_hits, out.galois_mismatches,
		out.receipt.tile_sum_4x4, out.receipt.parity_opt_even, out.receipt.parity_common_opt,
		out.coalesce_blocked, out.receipt.ewma_flicker_sw, out.receipt.aba_reactivated == 1,
		out.inf_refused, out.causal_refused, out.nb2_perm_ok,
		out.probe_cost_billed, out.receipt.refusals_verified, out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nrun_tile_once_ns,%d,ns,single_invocation\nrun_tile_5x_ns,%d,ns,sink=0x%016x\n",
		ns_once, ns_5, sink,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\EPP-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\EPP-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
