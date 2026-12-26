package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import ssv "../src"

section_name :: proc(s: ssv.Ssv_Section) -> string {
	switch s {
	case .Search:  return "all_traversal_modes_vs_exhaustive_oracle"
	case .Router:  return "adaptive_router_33000_docs_vs_exhaustive_oracle"
	case .Codec:   return "block_codec_round_trip_delta_width_0_to_32"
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
		out := ssv.ssv_run_tile()
		if args[0] == "--cold-write" {
			res := ssv.ssv_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SSV_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := ssv.ssv_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SSV_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.refusals_verified = 99
			res := ssv.ssv_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SSV_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := ssv.ssv_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	sink: u64 = 0
	for _ in 0 ..< 5 {
		o2 := ssv.ssv_run_tile()
		sink ~= o2.snap[0] ~ u64(o2.receipt.checksum_crc32)
	}
	ns_5 := time.duration_nanoseconds(time.tick_since(t1))

	r := out.receipt
	b := strings.builder_make()
	fmt.sbprintf(&b, "{{\n  \"tile\": \"st-03-syve-a001\",\n  \"donor\": \"syve/src\",\n  \"abi\": \"0x%08x\",\n  \"magic\": \"0x%08x\",\n", out.mother.abi_version, out.mother.magic)
	fmt.sbprintf(&b, "  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&b, "  \"oracle_limit\": \"exhaustive oracle reuses donor score_posting and scorer_prior_scale; scoring formulas and ranking quality are not checked\",\n")
	fmt.sbprintf(&b, "  \"belnap\": %d,\n  \"all_ok\": %v,\n", r.belnap, out.all_ok)
	fmt.sbprintf(&b, "  \"cases_checked\": %d,\n  \"comparisons\": %d,\n  \"mismatches\": %d,\n  \"refusals_verified\": %d,\n", r.cases_checked, r.comparisons, r.mismatches, r.refusals_verified)
	fmt.sbprintf(&b, "  \"oracle_queries\": %d,\n  \"donor_searches_compared\": %d,\n  \"oracle_hits_compared\": %d,\n  \"scorers_covered\": %d,\n", r.queries, r.searches, r.hits_compared, r.scorers_covered)
	fmt.sbprintf(&b, "  \"pruned_or_windowed_searches\": %d,\n  \"blocks_or_windows_skipped_on_bound\": %d,\n  \"queries_with_tied_scores_in_top_k\": %d,\n", out.pruned_runs, out.bound_skips, out.tie_queries)
	fmt.sbprintf(&b, "  \"adaptive_modes_chosen_mask\": %d,\n  \"output_digest\": \"0x%016x\",\n", out.router_modes, r.output_digest)
	fmt.sbprintf(&b, "  \"sections\": [\n")
	for sec in ssv.Ssv_Section {
		t := out.tally[sec]
		comma := "," if sec != .Refusal else ""
		fmt.sbprintf(&b, "    {{\"name\": \"%s\", \"cases\": %d, \"comparisons\": %d, \"mismatches\": %d, \"first_bad_case\": %d}}%s\n", section_name(sec), t.cases, t.comparisons, t.mismatches, t.first_bad_case if t.mismatches > 0 else -1, comma)
	}
	fmt.sbprintf(&b, "  ],\n  \"donor_defects_recorded\": %d,\n", r.defects_recorded)
	fmt.sbprintf(&b, "  \"checksum_crc32\": \"0x%08x\"\n}}\n", r.checksum_crc32)
	rec_json := strings.to_string(b)

	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nrun_tile_once_ns,%d,ns,single_invocation\nrun_tile_5x_ns,%d,ns,sink=0x%016x\n",
		ns_once, ns_5, sink,
	)
	if os.write_entire_file(strings.concatenate({out_dir, "\\SSV-A001-RECEIPT.json"}), transmute([]u8)rec_json) != nil { os.exit(3) }
	if os.write_entire_file(strings.concatenate({out_dir, "\\SSV-A001-BENCH.csv"}), transmute([]u8)bench_csv) != nil { os.exit(3) }
}
