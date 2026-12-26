package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import sac "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := sac.sac_run_tile()
		if args[0] == "--cold-write" {
			res := sac.sac_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SAC_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := sac.sac_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SAC_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt; bad.clocks_ilv_errors = 99
			res := sac.sac_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SAC_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)
	t0 := time.tick_now()
	out := sac.sac_run_tile()
	ns_run := time.duration_nanoseconds(time.tick_since(t0))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"sk-04-aeon-c1-a001\",\n  \"abi\": \"0x%08x\",\n  \"ocellus_slots_added\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"refusal_probe_ok\": %v,\n  \"clocks_total_configs\": %d,\n  \"clocks_s2_errors\": %d,\n  \"clocks_s6_errors\": %d,\n  \"clocks_ilv_errors\": %d,\n  \"clocks_fw60_errors\": %d,\n  \"clocks_fixed_lcm23_fails\": %d,\n  \"clocks_noise1_exact_fails\": %d,\n  \"clocks_noise1_majority_fails\": %d,\n  \"sentinel_lucky_unguarded_deaths\": %d,\n  \"sentinel_lucky_touchgated_deaths\": %d,\n  \"sentinel_grand_vfuture_net\": %d,\n  \"sentinel_grand_stop4_net\": %d,\n  \"stillness_idtc_cliff_deaths\": %d,\n  \"stillness_shock_dormant_x8\": %d,\n  \"stillness_shock_never_x8\": %d,\n  \"mem_exp1_viols\": %d,\n  \"mem_exp2_val\": %d,\n  \"mem_exp2_lost\": %d,\n  \"mem_exp4_consq_deaths\": %d,\n  \"mem_exp4_recon_deaths\": %d,\n  \"mem_exp4_consq_net\": %d,\n  \"mem_exp4_recon_net\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.ocellus_slots_added, out.receipt.belnap, out.checks_ok, out.refusal_probe_ok,
		out.receipt.clocks_total_configs, out.receipt.clocks_s2_errors, out.receipt.clocks_s6_errors,
		out.receipt.clocks_ilv_errors, out.receipt.clocks_fw60_errors, out.clocks_fixed_lcm_err,
		out.clocks_noise1_exact, out.receipt.clocks_noise1_maj_err,
		out.receipt.sentinel_ung_deaths, out.receipt.sentinel_tg_deaths,
		out.sentinel_vfuture_net, out.sentinel_stop4_net,
		out.receipt.stillness_idtc_deaths, out.stillness_shock_dorm, out.stillness_shock_nevr,
		out.receipt.mem_exp1_viols, out.mem_exp2_val, out.receipt.mem_exp2_lost,
		out.receipt.mem_exp4_consq_deaths, out.receipt.mem_exp4_recon_deaths,
		out.mem_exp4_consq_net, out.mem_exp4_recon_net,
		out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf("metric,value,unit,notes\nsac_run_tile_ns,%d,ns,clocks+sentinel+stillness+memory\n", ns_run)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SAC-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SAC-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
