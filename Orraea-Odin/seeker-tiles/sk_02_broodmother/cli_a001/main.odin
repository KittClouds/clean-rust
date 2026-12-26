package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import sbm "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := sbm.sbm_run_tile()
		if args[0] == "--cold-write" {
			res := sbm.sbm_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SBM_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := sbm.sbm_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SBM_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.refusals_verified = 99
			res := sbm.sbm_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SBM_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := sbm.sbm_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	sink: u64 = 0
	for _ in 0 ..< 3 {
		o2 := sbm.sbm_run_tile()
		sink ~= o2.snap[0] ~ u64(o2.receipt.checksum_crc32)
	}
	ns_3 := time.duration_nanoseconds(time.tick_since(t1))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"sk-02-broodmother-a001\",\n  \"abi\": \"0x%08x\",\n  \"magic\": \"0x%08x\",\n  \"ocellus_slots_added\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"bm_core_bytes\": %d,\n  \"mother_immutable_ok\": %v,\n  \"mother_sha_lo_u32\": \"0x%08x\",\n  \"bm1_calls\": %d,\n  \"bm1_safety_viols\": %d,\n  \"bm2_static_oracle\": %d,\n  \"bm2_loom_calls\": %d,\n  \"bm2_loom_clean\": %d,\n  \"bm2_robust_cap8\": %d,\n  \"bm2_best9_clean\": %d,\n  \"bm2_both_missing\": %d,\n  \"bm3_world_a_opt\": %d,\n  \"bm3_world_b_opt\": %d,\n  \"bm3_world_c_opt\": %d,\n  \"bm3_world_c_naive\": %d,\n  \"bm3_short_only_hits\": %d,\n  \"bm3_multi_hits_all\": %d,\n  \"pareto_cnt\": %d,\n  \"bm4_caught_partner\": %d,\n  \"bm4_sentinel_calls\": %d,\n  \"refusals_verified\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.magic, out.mother.ocellus_slots_added,
		out.receipt.belnap, out.all_ok, out.mother.bm_core_bytes,
		out.mother_immutable_ok, out.receipt.mother_sha_lo_u32,
		out.bm1_calls, out.bm1_safety_viols,
		out.receipt.bm2_static_oracle, out.receipt.bm2_loom_calls, out.receipt.bm2_loom_clean,
		out.receipt.bm2_robust_cap8, out.receipt.bm2_best9_clean, out.bm2_both_missing,
		out.receipt.bm3_world_a_opt, out.receipt.bm3_world_b_opt, out.receipt.bm3_world_c_opt,
		out.receipt.bm3_world_c_naive, out.bm3_short_only_hits, out.bm3_multi_hits_all,
		out.mother.pareto_cnt, out.receipt.bm4_caught_partner, out.receipt.bm4_sentinel_calls,
		out.receipt.refusals_verified, out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nrun_tile_once_ns,%d,ns,single_invocation\nrun_tile_3x_ns,%d,ns,sink=0x%016x\n",
		ns_once, ns_3, sink,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SBM-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SBM-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
