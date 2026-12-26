package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import eft "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := eft.eft_run_tile()
		if args[0] == "--cold-write" {
			res := eft.eft_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("EFT_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := eft.eft_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("EFT_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.refusals_verified = 99
			res := eft.eft_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("EFT_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := eft.eft_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	sink: u64 = 0
	for _ in 0 ..< 5 {
		o2 := eft.eft_run_tile()
		sink ~= o2.snap[0] ~ u64(o2.receipt.checksum_crc32)
	}
	ns_5 := time.duration_nanoseconds(time.tick_since(t1))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"eye-05-fiber-time-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_kind\": %d,\n  \"ocellus_slots_added\": %d,\n  \"donor_receipt_bytes\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"r_classic_lo_bits\": \"0x%016x\",\n  \"r_rest_lo_bits\": \"0x%016x\",\n  \"aegis_razor_refused\": %v,\n  \"cow_nodes_after_1\": %d,\n  \"rope_ok\": %v,\n  \"fate_break_tick\": %d,\n  \"lyap_h_safe_lo\": %d,\n  \"lyap_h_break_hi\": %d,\n  \"banach_ok\": %v,\n  \"q40_fast_mm\": %d,\n  \"inf_refused\": %v,\n  \"nan_refused\": %v,\n  \"causal_refused\": %v,\n  \"nb2_perm_ok\": %v,\n  \"refusals_verified\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.ocellus_kind, out.mother.ocellus_slots_added, out.mother.donor_receipt_bytes,
		out.receipt.belnap, out.all_ok,
		transmute(u64)out.r_classic_lo, transmute(u64)out.r_rest_lo,
		out.receipt.aegis_razor_ref == 1, out.cow_nodes_used, out.rope_ok,
		out.fate_break_tick, out.lyap_h_safe_lo, out.lyap_h_break_hi,
		out.banach_ok, out.q40_fast_mm,
		out.inf_refused, out.nan_refused, out.causal_refused, out.nb2_perm_ok,
		out.receipt.refusals_verified, out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nrun_tile_once_ns,%d,ns,single_invocation\nrun_tile_5x_ns,%d,ns,sink=0x%016x\n",
		ns_once, ns_5, sink,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\EFT-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\EFT-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
