package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import sar "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := sar.sar_run_tile()
		if args[0] == "--cold-write" {
			res := sar.sar_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SAR_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := sar.sar_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SAR_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt; bad.wf_kind_violations = 99
			res := sar.sar_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SAR_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)
	t0 := time.tick_now()
	out := sar.sar_run_tile()
	ns_run := time.duration_nanoseconds(time.tick_since(t0))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"sk-06-arachne-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_slots_added\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"refusal_probe_ok\": %v,\n  \"wf_kind_violations\": %d,\n  \"wf_c_phys_mutations\": %d,\n  \"wf_bwd_retreat_pops\": %d,\n  \"wf_rand_1000_graphs\": %d,\n  \"wf_lex_false_exclusions\": %d,\n  \"wf_pareto4_false_exclusions\": %d,\n  \"mv_hub_ht_deg24\": %d,\n  \"mv_well_floor_w3\": %d,\n  \"mv_asc4_event_only_stuck\": %d,\n  \"mv_asc4_dual_clock_relaxed\": %d,\n  \"mv_grid128_mismatches\": %d,\n  \"mv_grid128_mean_touch_x100\": %d,\n  \"mv_asc2_repaired\": %d,\n  \"mv_asc2_nav_unresolved\": %d,\n  \"sr_obligation_pins\": %d,\n  \"sr_asc1_all_ok\": %v,\n  \"sr_refusals_ok\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.ocellus_slots_added, out.receipt.belnap, out.checks_ok, out.refusal_probe_ok,
		out.receipt.wf_kind_violations, out.receipt.wf_c_phys_mutations, out.receipt.wf_bwd_pops,
		out.receipt.wf_rand_graphs, out.receipt.wf_lex_false_excl, out.receipt.wf_p4_false_excl,
		out.receipt.mv_hub_ht_deg24, out.mv_well_floor_w3, out.mv_event_only_stuck, out.mv_dual_clock_relaxed,
		out.receipt.mv_grid128_mm, out.receipt.mv_grid128_touch100,
		out.receipt.mv_asc2_repaired, out.receipt.mv_asc2_unresolved,
		out.receipt.sr_obligation_pins, out.sr_asc1_all_ok, out.receipt.sr_refusals_ok,
		out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf("metric,value,unit,notes\nsar_run_tile_ns,%d,ns,wavefront+movement+silk_rim\n", ns_run)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SAR-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SAR-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
