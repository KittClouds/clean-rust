package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import spx "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := spx.spx_run_tile()
		if !out.all_ok { os.exit(6) }
		if args[0] == "--cold-write" {
			res := spx.spx_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SPX_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := spx.spx_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SPX_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.canon_mismatches = 99
			res := spx.spx_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SPX_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := spx.spx_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))
	if !out.all_ok { os.exit(6) }

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"sk-09-praxis-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_slots_added\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"pathological_mismatches\": %d,\n  \"random_4000_mismatches\": %d,\n  \"pathological_max_nodes\": %d,\n  \"random_max_nodes\": %d,\n  \"parity_valid_popcnt\": %d,\n  \"po_false_admissions\": %d,\n  \"fuzz_dags_checked\": %d,\n  \"fuzz_conservation_violations\": %d,\n  \"dual_survivor_l2_credit\": %d,\n  \"d1_chosen_id\": %d,\n  \"trace_commutation_violations\": %d,\n  \"stale_physical_resurrections\": %d,\n  \"tombstone_cooldown_1\": %d,\n  \"tombstone_cooldown_2\": %d,\n  \"anamnesis_net_savings_vs_r0\": %d,\n  \"constitutional_blocks\": %d,\n  \"refusals_verified\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.ocellus_slots_added, out.receipt.belnap, out.all_ok,
		out.canon.pathological_mismatches, out.canon.random_4000_mismatches,
		out.canon.pathological_max_nodes, out.canon.random_max_nodes,
		out.guard.parity_valid_popcnt, out.guard.po_false_admissions,
		out.shelves.fuzz_dags_checked, out.shelves.fuzz_conservation_violations,
		out.shelves.dual_survivor_l2_credit, out.decide.d1_chosen_id,
		out.decide.trace_commutation_violations, out.anamnesis.stale_physical_resurrections,
		out.anamnesis.tombstone_cooldown_1, out.anamnesis.tombstone_cooldown_2,
		out.anamnesis.anamnesis_net_savings_vs_r0, out.anamnesis.constitutional_blocks,
		out.refusals_verified, out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nspx_full_tile_ns,%d,ns,canonical+guard+shelves+decide+anamnesis\n",
		ns_once,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SPX-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SPX-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
