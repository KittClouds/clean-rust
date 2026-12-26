package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import sds "../src"

section_name :: proc(s: sds.Sds_Section) -> string {
	switch s {
	case .Simple:  return "simple_vs_own_matcher_and_donor_oracle"
	case .Layer2:  return "layer2_vs_donor_oracle_only"
	case .Wide:    return "wide_over_64_positions"
	case .Limits:  return "scan_limits"
	case .Refusal: return "refusal"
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
		out := sds.sds_run_tile()
		if args[0] == "--cold-write" {
			res := sds.sds_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SDS_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := sds.sds_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SDS_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.refusals_verified = 99
			res := sds.sds_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SDS_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := sds.sds_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	sink: u64 = 0
	for _ in 0 ..< 5 {
		o2 := sds.sds_run_tile()
		sink ~= o2.snap[0] ~ u64(o2.receipt.checksum_crc32)
	}
	ns_5 := time.duration_nanoseconds(time.tick_since(t1))

	b := strings.builder_make()
	fmt.sbprintf(&b, "{{\n  \"tile\": \"st-02-dragonfly-spanner-a002\",\n  \"donor\": \"dragonfly-spanner-a002/src\",\n  \"abi\": \"0x%08x\",\n  \"magic\": \"0x%08x\",\n", out.mother.abi_version, out.mother.magic)
	fmt.sbprintf(&b, "  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&b, "  \"belnap\": %d,\n  \"no_oracle_mismatch\": %v,\n  \"all_ok\": %v,\n", out.receipt.belnap, out.checks_ok, out.all_ok)
	fmt.sbprintf(&b, "  \"cases_checked\": %d,\n  \"comparisons\": %d,\n  \"mismatches\": %d,\n  \"refusals_verified\": %d,\n  \"rule_sets_rejected_for_size\": %d,\n", out.receipt.cases_checked, out.receipt.comparisons, out.receipt.mismatches, out.receipt.refusals_verified, out.receipt.compile_skips)
	fmt.sbprintf(&b, "  \"match_records_hashed\": %d,\n  \"output_digest\": \"0x%016x\",\n", out.receipt.oracle_matches, out.receipt.output_digest)
	fmt.sbprintf(&b, "  \"sections\": [\n")
	for sec in sds.Sds_Section {
		t := out.tally[sec]
		comma := "," if sec != .Refusal else ""
		fmt.sbprintf(&b, "    {{\"name\": \"%s\", \"cases\": %d, \"comparisons\": %d, \"mismatches\": %d, \"first_bad_case\": %d}}%s\n", section_name(sec), t.cases, t.comparisons, t.mismatches, t.first_bad_case if t.mismatches > 0 else -1, comma)
	}
	d := out.defects
	fmt.sbprintf(&b, "  ],\n  \"donor_defects_recorded\": %d,\n  \"donor_defects\": [\n", d.count)
	fmt.sbprintf(&b, "    {{\"id\": \"SDS-D1\", \"reproduced\": %v, \"proc\": \"dag_enumerate_paths (scan, capture rules, at most 64 positions)\", \"minimal\": \"class0 gap(0,24) capture0(any) gap(0,24) class0 on 24 tokens of class0, max_work 4000000\", \"expected_matches\": %d, \"oracle_matches\": %d, \"returned_matches\": %d, \"status_work_incomplete\": %v, \"gap_0_4_control_agrees\": %v}},\n", d.mask & sds.SDS_DEFECT_CAPTURE_PATHS != 0, d.paths_expected, d.paths_oracle, d.paths_returned, d.paths_work_stop, d.control_ok)
	fmt.sbprintf(&b, "    {{\"id\": \"SDS-D2\", \"reproduced\": %v, \"proc\": \"scan, anchorless rule without captures\", \"minimal\": \"alt(bind(r0, any), bind(r1, any)) on one token\", \"scan_records\": %d, \"oracle_records\": %d}}\n", d.mask & sds.SDS_DEFECT_REG_DUPLICATES != 0, d.dup_scan, d.dup_oracle)
	fmt.sbprintf(&b, "  ],\n  \"checksum_crc32\": \"0x%08x\"\n}}\n", out.receipt.checksum_crc32)
	rec_json := strings.to_string(b)

	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nrun_tile_once_ns,%d,ns,single_invocation\nrun_tile_5x_ns,%d,ns,sink=0x%016x\n",
		ns_once, ns_5, sink,
	)
	if os.write_entire_file(strings.concatenate({out_dir, "\\SDS-A002-RECEIPT.json"}), transmute([]u8)rec_json) != nil { os.exit(3) }
	if os.write_entire_file(strings.concatenate({out_dir, "\\SDS-A002-BENCH.csv"}), transmute([]u8)bench_csv) != nil { os.exit(3) }
}
