package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import sex "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := sex.sex_run_tile()
		if args[0] == "--cold-write" {
			res := sex.sex_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SEX_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := sex.sex_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SEX_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt; bad.ebch_k1_5_cancel = 99
			res := sex.sex_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SEX_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)
	t0 := time.tick_now()
	out := sex.sex_run_tile()
	ns_run := time.duration_nanoseconds(time.tick_since(t0))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"sk-07-exuvia-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_slots_added\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"refusal_probe_ok\": %v,\n  \"aporia_ec2_qb_gain\": %d,\n  \"aporia_ec2_qa_gain\": %d,\n  \"chorus_max_skins\": %d,\n  \"chorus_cross_contam\": %d,\n  \"chorus_focus_tax_k1_k7\": [%d, %d],\n  \"dark_abi_secret_swap_div\": %d,\n  \"ebch_rom_bytes\": %d,\n  \"ebch_k1_5_subsets\": %d,\n  \"ebch_k1_5_cancellations\": %d,\n  \"ebch_k_le_2_unique_ok\": %d,\n  \"ebch_all_2016_latches_ok\": %d,\n  \"ebch_bilinear_probes_max\": %d,\n  \"devour_max_macros\": %d,\n  \"devour_stale_commits\": %d,\n  \"devour_meal1_n12_ops\": %d,\n  \"devour_meal1_n12_val\": %d,\n  \"devour_artisan_twist_traps\": %d,\n  \"pluck_max_passports\": %d,\n  \"pluck_foil_physical_trips\": %d,\n  \"pluck_perm_s256_mismatches\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.ocellus_slots_added, out.receipt.belnap, out.checks_ok, out.refusal_probe_ok,
		out.receipt.aporia_ec2_qb_gain, out.aporia_ec2_qa_gain,
		out.receipt.chorus_max_skins, out.receipt.chorus_contam, out.chorus_focus_k1, out.chorus_focus_k7,
		out.receipt.dark_abi_secret_div,
		out.receipt.ebch_rom_bytes, out.receipt.ebch_k1_5_subsets, out.receipt.ebch_k1_5_cancel,
		out.receipt.ebch_k_le_2_ok, out.receipt.ebch_latches_ok, out.ebch_bilinear_max,
		out.receipt.devour_max_macros, out.receipt.devour_stale_commits,
		out.devour_meal1_ops, out.devour_meal1_val, out.devour_artisan_traps,
		out.receipt.pluck_max_passports, out.receipt.pluck_foil_trips, out.pluck_perm_mm,
		out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf("metric,value,unit,notes\nsex_run_tile_ns,%d,ns,aporia+chorus+dark_abi+ebch+devour+pluck\n", ns_run)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SEX-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SEX-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
