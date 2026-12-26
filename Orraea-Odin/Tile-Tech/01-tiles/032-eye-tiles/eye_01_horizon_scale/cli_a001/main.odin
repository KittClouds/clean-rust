package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import ehs "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := ehs.ehs_run_tile()
		if args[0] == "--cold-write" {
			res := ehs.ehs_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("EHS_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := ehs.ehs_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("EHS_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.refusals_verified = 99
			res := ehs.ehs_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("EHS_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := ehs.ehs_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	sink: u64 = 0
	for _ in 0 ..< 20 {
		o2 := ehs.ehs_run_tile()
		sink ~= o2.snap[0] ~ u64(o2.receipt.checksum_crc32)
	}
	ns_20 := time.duration_nanoseconds(time.tick_since(t1))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"eye-01-horizon-scale-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_kind\": %d,\n  \"ocellus_slots_added\": %d,\n  \"donor_receipt_bytes\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"sat_h_lo_bits\": \"0x%016x\",\n  \"sat_h_hi_bits\": \"0x%016x\",\n  \"sat_refusals_ok\": %d,\n  \"pow2_exact_pass\": %d,\n  \"pow2_plus1_starved\": %d,\n  \"entropy_starved_deficit\": %d,\n  \"beta_mu_lo_bits\": \"0x%016x\",\n  \"beta_var_lo_bits\": \"0x%016x\",\n  \"beta_p025_lo_bits\": \"0x%016x\",\n  \"beta_q01_lo_bits\": \"0x%016x\",\n  \"beta_q01_hi_bits\": \"0x%016x\",\n  \"cantelli_q01_hi_bits\": \"0x%016x\",\n  \"ood_collision_refused\": %v,\n  \"ood_calib_accepted\": %v,\n  \"contradiction_ok\": %v,\n  \"inf_refused\": %v,\n  \"future_causal_refused\": %v,\n  \"nb2_perm_ok\": %v,\n  \"refusals_verified\": %d,\n  \"sat_probe_cost\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.ocellus_kind, out.mother.ocellus_slots_added, out.mother.donor_receipt_bytes,
		out.receipt.belnap, out.all_ok,
		transmute(u64)out.sat_h_lo, transmute(u64)out.sat_h_hi,
		out.receipt.sat_refusals_ok, out.receipt.pow2_exact_pass, out.receipt.pow2_plus1_starved, out.receipt.entropy_starved_def,
		transmute(u64)out.beta_mu_lo, transmute(u64)out.beta_var_lo, transmute(u64)out.beta_p025_lo,
		transmute(u64)out.beta_q01_lo, transmute(u64)out.beta_q01_hi, transmute(u64)out.cantelli_q01_hi,
		out.receipt.ood_collision_ref == 1, out.receipt.ood_calib_accepted == 1,
		out.contradiction_ok, out.inf_refused, out.future_causal_refused, out.nb2_perm_ok,
		out.receipt.refusals_verified, out.sat_probe_cost, out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nrun_tile_once_ns,%d,ns,single_invocation\nrun_tile_20x_ns,%d,ns,sink=0x%016x\n",
		ns_once, ns_20, sink,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\EHS-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\EHS-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
