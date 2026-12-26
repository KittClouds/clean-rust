package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import skf "../src"

section_name :: proc(s: skf.Skf_Section) -> string {
	switch s {
	case .Eba:     return "eba"
	case .Dict:    return "dict"
	case .Regex:   return "regex"
	case .Equiv:   return "equiv"
	case .Compose: return "compose"
	case .Lens:    return "lens"
	case .Rope:    return "rope"
	case .Refusal: return "refusal"
	}
	return "unknown"
}

main :: proc() {
	args := os.args[1:]
	if len(args) >= 2 && args[0] == "--probe-atoms" {
		n, ok := strconv.parse_int(args[1])
		if !ok || n < 1 || n > 4096 { os.exit(2) }
		fmt.printf("SKF_PROBE_ATOMS begin n=%d\n", n)
		good := skf.skf_atom_limit_probe(n)
		fmt.printf("SKF_PROBE_ATOMS end n=%d transduce_ok=%v\n", n, good)
		if !good { os.exit(6) }
		return
	}
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := skf.skf_run_tile()
		if args[0] == "--cold-write" {
			res := skf.skf_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SKF_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := skf.skf_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SKF_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.refusals_verified = 99
			res := skf.skf_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SKF_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := skf.skf_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	sink: u64 = 0
	for _ in 0 ..< 5 {
		o2 := skf.skf_run_tile()
		sink ~= o2.snap[0] ~ u64(o2.receipt.checksum_crc32)
	}
	ns_5 := time.duration_nanoseconds(time.tick_since(t1))

	b := strings.builder_make()
	fmt.sbprintf(&b, "{{\n  \"tile\": \"st-00-kitsune-fst-a001\",\n  \"donor\": \"kitsune-fst/src\",\n  \"abi\": \"0x%08x\",\n  \"magic\": \"0x%08x\",\n", out.mother.abi_version, out.mother.magic)
	fmt.sbprintf(&b, "  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&b, "  \"belnap\": %d,\n  \"no_unexplained_mismatch\": %v,\n  \"all_ok\": %v,\n", out.receipt.belnap, out.checks_ok, out.all_ok)
	fmt.sbprintf(&b, "  \"cases_checked\": %d,\n  \"comparisons\": %d,\n  \"mismatches\": %d,\n  \"mismatches_attributed_to_SKF_D2\": %d,\n  \"refusals_verified\": %d,\n", out.receipt.cases_checked, out.receipt.comparisons, out.receipt.mismatches, out.receipt.known_defect_mismatches, out.receipt.refusals_verified)
	fmt.sbprintf(&b, "  \"equiv_reported_different_without_witness_len7\": %d,\n  \"output_digest\": \"0x%016x\",\n", out.receipt.equiv_unwitnessed, out.receipt.output_digest)
	fmt.sbprintf(&b, "  \"sections\": [\n")
	for sec in skf.Skf_Section {
		t := out.tally[sec]
		comma := "," if sec != .Refusal else ""
		fmt.sbprintf(&b, "    {{\"name\": \"%s\", \"cases\": %d, \"comparisons\": %d, \"mismatches\": %d, \"known_defect\": %d, \"first_bad_case\": %d}}%s\n", section_name(sec), t.cases, t.comparisons, t.mismatches, t.known_defect, t.first_bad_case if t.mismatches > 0 else -1, comma)
	}
	d := out.defects
	fmt.sbprintf(&b, "  ],\n  \"donor_defects_recorded\": %d,\n  \"donor_defects\": [\n", d.count)
	fmt.sbprintf(&b, "    {{\"id\": \"SKF-D1\", \"reproduced\": %v, \"proc\": \"lazy_sft_init / eager_compile -> pred_minterms\", \"minimal\": \"literal of 65 'a' atoms\", \"predicates_collected\": %d, \"distinct_predicates\": %d, \"limit\": 64, \"effect\": \"assert, process dies (see SKF-A001-PROBE.txt)\"}},\n", d.mask & skf.SKF_DEFECT_ATOM_LIMIT != 0, d.atom_preds, d.atom_distinct)
	p := d.eager_multirange
	fmt.sbprintf(&b, "    {{\"id\": \"SKF-D2\", \"reproduced\": %v, \"minimal\": \"[b] Echo | [a-c] Echo, input c, expected c (eager emits a)\", \"deriv_ok\": %v, \"lazy_sft_ok\": %v, \"eager_ok\": %v}},\n", d.mask & skf.SKF_DEFECT_EAGER_MULTI != 0, p.deriv_ok, p.sft_ok, p.eager_ok)
	p = d.frozen_output
	fmt.sbprintf(&b, "    {{\"id\": \"SKF-D3\", \"reproduced\": %v, \"minimal\": \"concat(eps/x, [a-b] Echo), input b, expected xb\", \"deriv_ok\": %v, \"lazy_sft_ok\": %v, \"eager_ok\": %v}},\n", d.mask & skf.SKF_DEFECT_FROZEN_OUTPUT != 0, p.deriv_ok, p.sft_ok, p.eager_ok)
	p = d.nested_compose
	fmt.sbprintf(&b, "    {{\"id\": \"SKF-D4\", \"reproduced\": %v, \"minimal\": \"(([a-b] Echo) o ([a-b] +2)) o (c/x | d/z), input b, expected z\", \"deriv_ok\": %v, \"lazy_sft_ok\": %v, \"eager_ok\": %v}}\n", d.mask & skf.SKF_DEFECT_NESTED_COMPOSE != 0, p.deriv_ok, p.sft_ok, p.eager_ok)
	fmt.sbprintf(&b, "  ],\n  \"checksum_crc32\": \"0x%08x\"\n}}\n", out.receipt.checksum_crc32)
	rec_json := strings.to_string(b)

	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nrun_tile_once_ns,%d,ns,single_invocation\nrun_tile_5x_ns,%d,ns,sink=0x%016x\n",
		ns_once, ns_5, sink,
	)
	if os.write_entire_file(strings.concatenate({out_dir, "\\SKF-A001-RECEIPT.json"}), transmute([]u8)rec_json) != nil { os.exit(3) }
	if os.write_entire_file(strings.concatenate({out_dir, "\\SKF-A001-BENCH.csv"}), transmute([]u8)bench_csv) != nil { os.exit(3) }
}
