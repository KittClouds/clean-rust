package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import sdx "../src"

section_name :: proc(s: sdx.Sdx_Section) -> string {
	switch s {
	case .Overlap:  return "overlapping_single"
	case .Leftmost: return "leftmost_single"
	case .Mlp:      return "mlp_4lane_vs_single"
	case .Long:     return "long_patterns_scratch_ring"
	case .Dynamic:  return "dynamic_tiers_insert_delete"
	case .Slp:      return "slp_compressed_scan"
	case .Refusal:  return "refusal"
	}
	return "unknown"
}

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := sdx.sdx_run_tile()
		if args[0] == "--cold-write" {
			res := sdx.sdx_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SDX_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := sdx.sdx_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SDX_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.refusals_verified = 99
			res := sdx.sdx_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SDX_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := sdx.sdx_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	sink: u64 = 0
	for _ in 0 ..< 5 {
		o2 := sdx.sdx_run_tile()
		sink ~= o2.snap[0] ~ u64(o2.receipt.checksum_crc32)
	}
	ns_5 := time.duration_nanoseconds(time.tick_since(t1))

	b := strings.builder_make()
	fmt.sbprintf(&b, "{{\n  \"tile\": \"st-01-dragonfly-x-a002\",\n  \"donor\": \"dragonfly-x-a002/src\",\n  \"abi\": \"0x%08x\",\n  \"magic\": \"0x%08x\",\n", out.mother.abi_version, out.mother.magic)
	fmt.sbprintf(&b, "  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&b, "  \"belnap\": %d,\n  \"no_oracle_mismatch\": %v,\n  \"all_ok\": %v,\n", out.receipt.belnap, out.checks_ok, out.all_ok)
	fmt.sbprintf(&b, "  \"cases_checked\": %d,\n  \"comparisons\": %d,\n  \"mismatches\": %d,\n  \"refusals_verified\": %d,\n", out.receipt.cases_checked, out.receipt.comparisons, out.receipt.mismatches, out.receipt.refusals_verified)
	fmt.sbprintf(&b, "  \"oracle_matches\": %d,\n  \"output_digest\": \"0x%016x\",\n", out.receipt.oracle_matches, out.receipt.output_digest)
	fmt.sbprintf(&b, "  \"sections\": [\n")
	for sec in sdx.Sdx_Section {
		t := out.tally[sec]
		comma := "," if sec != .Refusal else ""
		fmt.sbprintf(&b, "    {{\"name\": \"%s\", \"cases\": %d, \"comparisons\": %d, \"mismatches\": %d, \"first_bad_case\": %d}}%s\n", section_name(sec), t.cases, t.comparisons, t.mismatches, t.first_bad_case if t.mismatches > 0 else -1, comma)
	}
	d := out.defects
	fmt.sbprintf(&b, "  ],\n  \"inserts_with_a_reused_id\": %d,\n  \"compressed_cases_with_boundary_rules\": %d,\n  \"donor_defects_recorded\": %d,\n  \"donor_defects\": [\n", out.reused_ids, out.slp_ruled, d.count)
	fmt.sbprintf(&b, "    {{\"id\": \"SDX-D1\", \"reproduced\": %v, \"proc\": \"dyn_delete then dyn_insert with the same id\", \"minimal\": \"insert abc id 1; scan; delete 1; insert xyz id 1; scan 'abc xyz'; expected 1 match at 4\", \"matches\": %d, \"first_start\": %d, \"same_bytes_reinsert_scan_errors\": %v}},\n", d.mask & sdx.SDX_DEFECT_DYN_ID_REUSE != 0, d.reuse_matches, d.reuse_first_start, d.reuse_same_bytes_error)
	fmt.sbprintf(&b, "    {{\"id\": \"SDX-D2\", \"reproduced\": %v, \"proc\": \"slp_scan_ac\", \"minimal\": \"pattern a with Both_Word on aaa\", \"static_scan_matches\": %d, \"slp_match_count\": %d}}\n", d.mask & sdx.SDX_DEFECT_SLP_BOUNDARY != 0, d.static_rule_count, d.slp_rule_count)
	fmt.sbprintf(&b, "  ],\n  \"checksum_crc32\": \"0x%08x\"\n}}\n", out.receipt.checksum_crc32)
	rec_json := strings.to_string(b)

	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nrun_tile_once_ns,%d,ns,single_invocation\nrun_tile_5x_ns,%d,ns,sink=0x%016x\n",
		ns_once, ns_5, sink,
	)
	if os.write_entire_file(strings.concatenate({out_dir, "\\SDX-A002-RECEIPT.json"}), transmute([]u8)rec_json) != nil { os.exit(3) }
	if os.write_entire_file(strings.concatenate({out_dir, "\\SDX-A002-BENCH.csv"}), transmute([]u8)bench_csv) != nil { os.exit(3) }
}
