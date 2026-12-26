package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:time"
import ebc "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		m, r, st, snap, _ := ebc.ebc_run_tile()
		if args[0] == "--cold-write" {
			res := ebc.ebc_cold_write(dir, &m, &r, &st, &snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("EBC_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := ebc.ebc_cold_verify(dir, &m, &r, &st, &snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("EBC_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := r
			bad.rstdp_hits = 0
			res := ebc.ebc_cold_verify(dir, &m, &bad, &st, &snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("EBC_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	m, r, _, _, d := ebc.ebc_run_tile()
	ns_run := time.duration_nanoseconds(time.tick_since(t0))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"eye-07-bionic-chronos-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_kind\": %d,\n  \"ocellus_slots_added\": %d,\n  \"all_ok\": %v,\n  \"belnap\": %d,\n  \"dvs_scale_ok\": %v,\n  \"dvs_stasis_skips\": %d,\n  \"ttfs_scale_ok\": %v,\n  \"jeffress_tau_q8\": %d,\n  \"jeffress_peak_votes\": %d,\n  \"jeffress_noise_refused\": %v,\n  \"saccade_static_cnt\": %d,\n  \"saccade_exo_cnt\": %d,\n  \"saccade_exo_caught\": %v,\n  \"j2d_tau_x_q8\": %d,\n  \"j2d_tau_y_q8\": %d,\n  \"j2d_votes_x\": %d,\n  \"j2d_votes_y\": %d,\n  \"rstdp_init_w\": [[%d,%d],[%d,%d]],\n  \"rstdp_final_w\": [[%d,%d],[%d,%d]],\n  \"rstdp_rew_w00\": %d,\n  \"rstdp_pun_w00\": %d,\n  \"rstdp_hits\": %d,\n  \"rstdp_trials\": %d,\n  \"rstdp_adapted_ok\": %v,\n  \"multi_locked_mask\": %d,\n  \"multi_ttc\": [%d,%d,%d,%d],\n  \"multi_kinds\": [%d,%d,%d,%d],\n  \"abi_receipt_size\": %d,\n  \"abi_receipt_ok\": %v,\n  \"abi_ocellus_kind\": %d,\n  \"abi_belnap\": %d,\n  \"abi_witness\": \"0x%016x\",\n  \"refusal_stale_ok\": %v,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		m.abi_version, m.ocellus_kind, m.ocellus_slots_added, d.all_ok, r.belnap,
		d.dvs_scale_ok, d.dvs_stasis_skips, d.ttfs_scale_ok,
		d.jeffress_tau_q8, d.jeffress_peak_votes, d.jeffress_noise_ref,
		d.saccade_static_cnt, d.saccade_exo_cnt, d.saccade_exo_caught,
		d.j2d_tau_x_q8, d.j2d_tau_y_q8, d.j2d_votes_x, d.j2d_votes_y,
		d.rstdp_init_w[0][0], d.rstdp_init_w[0][1], d.rstdp_init_w[1][0], d.rstdp_init_w[1][1],
		d.rstdp_final_w[0][0], d.rstdp_final_w[0][1], d.rstdp_final_w[1][0], d.rstdp_final_w[1][1],
		d.rstdp_rew_w00, d.rstdp_pun_w00,
		d.rstdp_hits, d.rstdp_trials, d.rstdp_adapted_ok,
		d.multi_locked_mask, d.multi_ttc[0], d.multi_ttc[1], d.multi_ttc[2], d.multi_ttc[3],
		d.multi_kinds[0], d.multi_kinds[1], d.multi_kinds[2], d.multi_kinds[3],
		d.abi_receipt_size, d.abi_receipt_ok, d.abi_ocellus_kind, d.abi_belnap, d.abi_witness,
		d.refusal_stale_ok, r.checksum_crc32,
	)
	bench_csv := fmt.tprintf("metric,value,unit,notes\nebc_full_tile_ns,%d,ns,single_run_src_plus_v2\n", ns_run)
	_ = os.write_entire_file(fmt.tprintf("%s\\EBC-A001-RECEIPT.json", out_dir), transmute([]u8)rec_json)
	_ = os.write_entire_file(fmt.tprintf("%s\\EBC-A001-BENCH.csv", out_dir), transmute([]u8)bench_csv)
}
