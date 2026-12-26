package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import edl "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := edl.edl_run_tile()
		if args[0] == "--cold-write" {
			res := edl.edl_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("EDL_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := edl.edl_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("EDL_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.refusals_verified = 99
			res := edl.edl_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("EDL_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := edl.edl_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	sink: u64 = 0
	for _ in 0 ..< 10 {
		o2 := edl.edl_run_tile()
		sink ~= o2.snap[0] ~ u64(o2.receipt.checksum_crc32)
	}
	ns_10 := time.duration_nanoseconds(time.tick_since(t1))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"eye-04-dialectic-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_kind\": %d,\n  \"ocellus_slots_added\": %d,\n  \"donor_receipt_bytes\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"echo_raw_support\": %d,\n  \"d_support_origins\": %d,\n  \"d_oppose_origins\": %d,\n  \"echo_verdict\": %d,\n  \"disclosure_lo_mb\": %d,\n  \"disclosure_hi_mb\": %d,\n  \"ariadne_xor_d2_net\": %d,\n  \"dcond_caught_4lit\": %d,\n  \"monoid_hazard_ok\": %v,\n  \"lp_gamma_lo_bits\": \"0x%016x\",\n  \"loo_delta0_lo_bits\": \"0x%016x\",\n  \"clone_dropped\": %v,\n  \"cov_unique_descent\": %v,\n  \"cov_law_holds\": %v,\n  \"holonomy_5_ok\": %v,\n  \"restrictor_vetoes\": %d,\n  \"mandatory_vetoed\": %v,\n  \"inf_refused\": %v,\n  \"causal_refused\": %v,\n  \"nb2_perm_ok\": %v,\n  \"refusals_verified\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.ocellus_kind, out.mother.ocellus_slots_added, out.mother.donor_receipt_bytes,
		out.receipt.belnap, out.all_ok,
		out.echo_raw_support, out.receipt.d_support_origins, out.receipt.d_oppose_origins, out.receipt.echo_verdict,
		out.disclosure_lo_mb, out.disclosure_hi_mb, out.receipt.ariadne_xor_d2_net,
		out.receipt.dcond_caught_4lit, out.monoid_hazard_ok,
		transmute(u64)out.lp_gamma_lo, transmute(u64)out.loo_delta0_lo,
		out.receipt.clone_dropped == 1, out.receipt.cov_unique_descent == 1, out.receipt.cov_law_holds == 1,
		out.holonomy_5_ok, out.receipt.restrictor_vetoes, out.mandatory_vetoed,
		out.inf_refused, out.causal_refused, out.nb2_perm_ok,
		out.receipt.refusals_verified, out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nrun_tile_once_ns,%d,ns,single_invocation\nrun_tile_10x_ns,%d,ns,sink=0x%016x\n",
		ns_once, ns_10, sink,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\EDL-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\EDL-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
