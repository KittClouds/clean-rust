package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import swl "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := swl.swl_run_tile()
		if !out.all_ok { os.exit(6) }
		if args[0] == "--cold-write" {
			res := swl.swl_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SWL_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := swl.swl_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SWL_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.tv32k_errs = 99
			res := swl.swl_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SWL_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := swl.swl_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))
	if !out.all_ok { os.exit(6) }

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"sk-10-warper-lab-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_slots_added\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"guard_cnt\": %d,\n  \"r2_cnt\": %d,\n  \"search_ops\": %d,\n  \"all_16_laws_ok\": %v,\n  \"tv32k_errs\": %d,\n  \"deep_and_solved\": %d,\n  \"deep_xnor_solved\": %d,\n  \"deep_or_dual_solved\": %d,\n  \"deep_comp_solved\": %d,\n  \"deep_lit_solved\": %d,\n  \"pi_and_fail_cnt\": %d,\n  \"raw_xor_fail_cnt\": %d,\n  \"not_pi_and_comb\": %d,\n  \"xor_pi_or_comb\": %d,\n  \"raw_survived_pi_or\": %d,\n  \"refusals_verified\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.ocellus_slots_added, out.receipt.belnap, out.all_ok,
		out.guard_cnt, out.r2_cnt, out.search_ops, out.disc.all_16_ok, out.receipt.tv32k_errs,
		out.receipt.deep_and_solved, out.receipt.deep_xnor_solved,
		out.receipt.deep_or_dual_solved, out.receipt.deep_comp_solved, out.receipt.deep_lit_solved,
		out.receipt.pi_and_fail_cnt, out.receipt.raw_xor_fail_cnt,
		out.receipt.not_pi_and_comb, out.receipt.xor_pi_or_comb, out.receipt.raw_survived_pi_or,
		out.refusals_verified, out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nswl_full_tile_ns,%d,ns,discover+stage4+neg_probe\n",
		ns_once,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SWL-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SWL-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
