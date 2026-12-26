package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import snb "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := snb.snb_run_tile()
		if !out.all_ok { os.exit(6) }
		if args[0] == "--cold-write" {
			res := snb.snb_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SNB_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := snb.snb_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SNB_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.ocelli_mirage = 99
			res := snb.snb_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SNB_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := snb.snb_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))
	if !out.all_ok { os.exit(6) }

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"sk-11-nullarbor-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_slots_added\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"perm_invariance\": %v,\n  \"c2_cells\": %d,\n  \"c2_threads\": %d,\n  \"c2_splits\": %d,\n  \"c2_contested\": %d,\n  \"c2_pitons_recovered\": %d,\n  \"c2_scars\": %d,\n  \"c2_trips\": %d,\n  \"ac_volterra_d_act\": %d,\n  \"ac_touch_splits\": %d,\n  \"ac_linear_false_trig\": %d,\n  \"molting_ok\": %v,\n  \"cane_perm_mismatches\": %d,\n  \"cane_trips\": %d,\n  \"ocelli_valid_accepted\": %d,\n  \"ocelli_mirage_refused\": %d,\n  \"ocelli_baffle_dropped\": %d,\n  \"ocelli_s256_mismatches\": %d,\n  \"refusals_verified\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.ocellus_slots_added, out.receipt.belnap, out.all_ok, out.perm_invariance,
		out.c2.cell_count, out.c2.thread_count, out.c2.split_count, out.c2.contested_threads,
		out.c2.pitons_recovered, out.c2.scars_accumulated, out.c2.physical_trips,
		out.ac.volterra_d_act_found, out.ac.cross_modal_touch_splits, out.ac.linear_foil_false_trig,
		out.molting_ok, out.bc.perm_reuse_mismatches, out.bc.cracked_cane_physical_trips,
		out.oc.valid_accepted_count, out.oc.mirage_refused_count, out.oc.baffle_dropped_count, out.oc.perm_s256_mismatches,
		out.refusals_verified, out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nsnb_full_tile_ns,%d,ns,camp2+acoustics+molt+cane+ocelli7\n",
		ns_once,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SNB-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SNB-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
