package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:time"
import ebm "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		m, r, st, snap, _ := ebm.ebm_run_tile()
		if args[0] == "--cold-write" {
			res := ebm.ebm_cold_write(dir, &m, &r, &st, &snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("EBM_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := ebm.ebm_cold_verify(dir, &m, &r, &st, &snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("EBM_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := r
			bad.paley_mask = 0
			res := ebm.ebm_cold_verify(dir, &m, &bad, &st, &snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("EBM_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	m, r, _, _, d := ebm.ebm_run_tile()
	ns_run := time.duration_nanoseconds(time.tick_since(t0))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"eye-09-bionic-metasurface-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_kind\": %d,\n  \"ocellus_slots_added\": %d,\n  \"all_ok\": %v,\n  \"belnap\": %d,\n  \"aperture_ok\": %v,\n  \"aperture_rows\": %d,\n  \"simd4_rows_ok\": %d,\n  \"simd4_dot0\": %d,\n  \"fog_dot0\": %d,\n  \"dead_dot0\": %d,\n  \"fog_delta_mm\": %d,\n  \"spell_w53_sig\": %d,\n  \"spell_w53_fog\": %d,\n  \"spell_lap_sig\": %d,\n  \"spell_lap_fog\": %d,\n  \"spell_haar_sig\": %d,\n  \"spell_haar_fog\": %d,\n  \"spells_fog_ok\": %v,\n  \"fwht_orders_ok\": %d,\n  \"paley_11_ok\": %v,\n  \"paley_19_ok\": %v,\n  \"paley_23_ok\": %v,\n  \"paley_31_ok\": %v,\n  \"paley_mask\": %d,\n  \"zi_pairs_ok\": %d,\n  \"zoom_hits\": %d,\n  \"zoom_shots\": %d,\n  \"zoom_ok\": %v,\n  \"infeasible_ref_ok\": %v,\n  \"stale_ref_ok\": %v,\n  \"abi_receipt_size\": %d,\n  \"abi_receipt_ok\": %v,\n  \"abi_ocellus_kind\": %d,\n  \"abi_belnap\": %d,\n  \"abi_witness\": \"0x%016x\",\n  \"row0_pos_mask\": \"0x%016x\",\n  \"row0_neg_mask\": \"0x%016x\",\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		m.abi_version, m.ocellus_kind, m.ocellus_slots_added, d.all_ok, r.belnap,
		d.aperture_ok, d.aperture_rows, d.simd4_rows_ok,
		d.simd4_dot0, d.fog_dot0, d.dead_dot0, d.fog_delta_mm,
		d.spell_w53_sig, d.spell_w53_fog, d.spell_lap_sig, d.spell_lap_fog, d.spell_haar_sig, d.spell_haar_fog, d.spells_fog_ok,
		d.fwht_orders_ok, d.paley_11_ok, d.paley_19_ok, d.paley_23_ok, d.paley_31_ok, d.paley_mask,
		d.zi_pairs_ok, d.zoom_hits, d.zoom_shots, d.zoom_ok,
		d.infeasible_ref_ok, d.stale_ref_ok,
		d.abi_receipt_size, d.abi_receipt_ok, d.abi_ocellus_kind, d.abi_belnap, d.abi_witness,
		d.row0_pos_mask, d.row0_neg_mask, r.checksum_crc32,
	)
	bench_csv := fmt.tprintf("metric,value,unit,notes\nebm_full_tile_ns,%d,ns,single_run_src_plus_v2\n", ns_run)
	_ = os.write_entire_file(fmt.tprintf("%s\\EBM-A001-RECEIPT.json", out_dir), transmute([]u8)rec_json)
	_ = os.write_entire_file(fmt.tprintf("%s\\EBM-A001-BENCH.csv", out_dir), transmute([]u8)bench_csv)
}
