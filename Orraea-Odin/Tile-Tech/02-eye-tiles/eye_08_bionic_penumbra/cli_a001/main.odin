package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:time"
import ebp "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		m, r, st, snap, _ := ebp.ebp_run_tile()
		if args[0] == "--cold-write" {
			res := ebp.ebp_cold_write(dir, &m, &r, &st, &snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("EBP_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := ebp.ebp_cold_verify(dir, &m, &r, &st, &snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("EBP_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := r
			bad.minimax_f0 = 0
			res := ebp.ebp_cold_verify(dir, &m, &bad, &st, &snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("EBP_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	m, r, _, _, d := ebp.ebp_run_tile()
	ns_run := time.duration_nanoseconds(time.tick_since(t0))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"eye-08-bionic-penumbra-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_kind\": %d,\n  \"ocellus_slots_added\": %d,\n  \"all_ok\": %v,\n  \"belnap\": %d,\n  \"crt_ok\": %v,\n  \"crt_deg\": %d,\n  \"crt_denom\": %d,\n  \"crt_pred_hits\": %d,\n  \"crt7_ok\": %v,\n  \"fp_k16_refused\": %v,\n  \"mealy_ok\": %v,\n  \"mealy_states\": %d,\n  \"mealy_queries\": %d,\n  \"mealy_dp_val\": %d,\n  \"prony2_locked\": %v,\n  \"prony2_snr_x100\": %d,\n  \"prony2_rel_err_1e6\": %d,\n  \"block2_ok\": %v,\n  \"block2_denom\": %d,\n  \"block2_m1\": [[%d,%d],[%d,%d]],\n  \"block2_m2\": [[%d,%d],[%d,%d]],\n  \"block2_pred_hits\": %d,\n  \"prony4_locked\": %v,\n  \"prony4_snr_x100\": %d,\n  \"prony4_rel_err_1e6\": %d,\n  \"prony4_noise_fp\": %d,\n  \"homing_found\": %v,\n  \"homing_len\": %d,\n  \"homing_word\": [%d,%d,%d,%d],\n  \"homing_ok\": %v,\n  \"minimax_ok\": %v,\n  \"minimax_f0\": %d,\n  \"minimax_f1\": %d,\n  \"minimax_f2\": %d,\n  \"abi_receipt_size\": %d,\n  \"abi_receipt_ok\": %v,\n  \"abi_ocellus_kind\": %d,\n  \"abi_belnap\": %d,\n  \"abi_witness\": \"0x%016x\",\n  \"feint_refusal_ok\": %v,\n  \"stoch_refusal_ok\": %v,\n  \"inf_pos_refused\": %v,\n  \"inf_neg_refused\": %v,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		m.abi_version, m.ocellus_kind, m.ocellus_slots_added, d.all_ok, r.belnap,
		d.crt_ok, d.crt_deg, d.crt_denom, d.crt_pred_hits, d.crt7_ok,
		d.fp_k16_refused,
		d.mealy_ok, d.mealy_states, d.mealy_queries, d.mealy_dp_val,
		d.prony2_locked, d.prony2_snr_x100, d.prony2_rel_err_1e6,
		d.block2_ok, d.block2_denom,
		d.block2_m1[0][0], d.block2_m1[0][1], d.block2_m1[1][0], d.block2_m1[1][1],
		d.block2_m2[0][0], d.block2_m2[0][1], d.block2_m2[1][0], d.block2_m2[1][1],
		d.block2_pred_hits,
		d.prony4_locked, d.prony4_snr_x100, d.prony4_rel_err_1e6, d.prony4_noise_fp,
		d.homing_found, d.homing_len, d.homing_word[0], d.homing_word[1], d.homing_word[2], d.homing_word[3], d.homing_ok,
		d.minimax_ok, d.minimax_f0, d.minimax_f1, d.minimax_f2,
		d.abi_receipt_size, d.abi_receipt_ok, d.abi_ocellus_kind, d.abi_belnap, d.abi_witness,
		d.feint_refusal_ok, d.stoch_refusal_ok, d.inf_pos_refused, d.inf_neg_refused,
		r.checksum_crc32,
	)
	bench_csv := fmt.tprintf("metric,value,unit,notes\nebp_full_tile_ns,%d,ns,single_run_src_plus_v2\n", ns_run)
	_ = os.write_entire_file(fmt.tprintf("%s\\EBP-A001-RECEIPT.json", out_dir), transmute([]u8)rec_json)
	_ = os.write_entire_file(fmt.tprintf("%s\\EBP-A001-BENCH.csv", out_dir), transmute([]u8)bench_csv)
}
