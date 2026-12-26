package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import sje "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := sje.sje_run_tile()
		if args[0] == "--cold-write" {
			res := sje.sje_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SJE_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := sje.sje_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SJE_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.refusals_verified = 99
			res := sje.sje_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SJE_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := sje.sje_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	sink: u64 = 0
	for _ in 0 ..< 5 {
		o2 := sje.sje_run_tile()
		sink ~= o2.snap[0] ~ u64(o2.receipt.checksum_crc32)
	}
	ns_5 := time.duration_nanoseconds(time.tick_since(t1))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"sk-00-jester-echo-a001\",\n  \"abi\": \"0x%08x\",\n  \"magic\": \"0x%08x\",\n  \"ocellus_slots_added\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"arena_bytes\": %d,\n  \"perms_checked\": %d,\n  \"slot6_survived\": %d,\n  \"c3_blind_4parities\": %d,\n  \"c4_baseline_len\": %d,\n  \"c4_baseline_checked\": %d,\n  \"c4_q_max_bound\": %d,\n  \"k5_mixed_escapes\": %d,\n  \"block4_len\": %d,\n  \"block4_bytes\": %d,\n  \"block4_intra_checked\": %d,\n  \"foil_queries\": %d,\n  \"fiber_pairs_total\": %d,\n  \"fiber_invariant_01\": %d,\n  \"fiber_align_dep_01\": %d,\n  \"transitive_t_elig\": %d,\n  \"refusals_verified\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.magic, out.mother.ocellus_slots_added,
		out.receipt.belnap, out.all_ok, out.mother.arena_bytes,
		out.receipt.perms_checked, out.receipt.slot6_survived,
		out.c3_blind_4parities, out.receipt.c4_baseline_len, out.receipt.c4_baseline_checked,
		out.c4_q_max_bound, out.k5_mixed_escapes,
		out.receipt.block4_len, out.mother.block4_bytes, out.receipt.block4_intra_checked,
		out.receipt.foil_queries, out.receipt.fiber_pairs_total, out.receipt.fiber_invariant_01, out.receipt.fiber_align_dep_01,
		out.receipt.transitive_t_elig, out.receipt.refusals_verified, out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nrun_tile_once_ns,%d,ns,single_invocation\nrun_tile_5x_ns,%d,ns,sink=0x%016x\n",
		ns_once, ns_5, sink,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SJE-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SJE-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
