package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import scd "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := scd.scd_run_tile()
		if !out.all_ok { os.exit(6) }
		if args[0] == "--cold-write" {
			res := scd.scd_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SCD_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := scd.scd_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SCD_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.oracle_mismatches = 99
			res := scd.scd_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SCD_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := scd.scd_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))
	if !out.all_ok { os.exit(6) }

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"sk-08-crown-dialectic-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_slots_added\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"mounted_mask\": \"0x%02x\",\n  \"xor_d1_cost\": %d,\n  \"xor_d2_cost\": %d,\n  \"fl08_cost\": %d,\n  \"oracle_cases\": %d,\n  \"oracle_mismatches\": %d,\n  \"adv_oracle_cases\": %d,\n  \"adv_oracle_mismatches\": %d,\n  \"narcissus_perms\": %d,\n  \"narcissus_flips\": %d,\n  \"clone100_d_testimony\": %d,\n  \"polarity_vetoes_ok\": %d,\n  \"polarity_vetoes_total\": %d,\n  \"fiber_pairs_total\": %d,\n  \"fiber_invariant_01\": %d,\n  \"fiber_align_dep_01\": %d,\n  \"blind_sc_cost\": %d,\n  \"refined_two_phase_cost\": %d,\n  \"vconst_blocked\": %d,\n  \"vconst_injected\": %d,\n  \"refusals_verified\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.ocellus_slots_added, out.receipt.belnap, out.all_ok, out.mother.mounted_mask,
		out.ariadne.xor_d1_cost, out.ariadne.xor_d2_cost, out.ariadne.fl08_cost,
		out.ariadne.oracle_cases, out.ariadne.oracle_mismatches,
		out.ariadne.adv_oracle_cases, out.ariadne.adv_oracle_mismatches,
		out.arbiter.narcissus_perms_checked, out.arbiter.narcissus_order_flips,
		out.arbiter.clone100_d_testimony, out.arbiter.polarity_vetoes_ok, out.arbiter.polarity_vetoes_total,
		out.arbiter.fiber_pairs_total, out.arbiter.fiber_invariant_01, out.arbiter.fiber_align_dep_01,
		out.court.blind_sc.total_cost, out.court.refined_two_phase.total_cost,
		out.court.vconst_blocked, out.court.vconst_injected,
		out.refusals_verified, out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nscd_full_tile_ns,%d,ns,ariadne+arbiter+court+veil\n",
		ns_once,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SCD-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SCD-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
