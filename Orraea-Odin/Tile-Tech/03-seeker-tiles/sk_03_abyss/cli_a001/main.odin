package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import sab "../src"

main :: proc() {
	args := os.args[1:]
	if len(args) >= 3 && (args[0] == "--cold-write" || args[0] == "--cold-verify" || args[0] == "--cold-tamper") {
		dir := args[1]
		hz_v, ok := strconv.parse_int(args[2])
		if !ok || hz_v < 0 { os.exit(2) }
		hz := u32(hz_v)
		out := sab.sab_run_tile()
		if args[0] == "--cold-write" {
			res := sab.sab_cold_write(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(3) }
			fmt.printf("SAB_COLD_WRITE ok=true horizon=%d abi=0x%08x records=%d inc_w=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.incarnation_written, string(res.digest_hex[:]))
			return
		} else if args[0] == "--cold-verify" {
			res := sab.sab_cold_verify(dir, &out.mother, &out.receipt, &out.state, &out.snap, hz)
			if !res.ok { os.exit(4) }
			fmt.printf("SAB_COLD_VERIFY ok=true horizon=%d abi=0x%08x records=%d reopen_bytes=%d sha_checks=%d handles=%d sha=%s\n", hz, res.envelope_abi, res.record_count, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
			return
		} else {
			bad := out.receipt
			bad.refusals_verified = 99
			res := sab.sab_cold_verify(dir, &out.mother, &bad, &out.state, &out.snap, hz)
			if res.ok { os.exit(5) }
			fmt.printf("SAB_COLD_TAMPER_REFUSED horizon=%d receipt_ok=%v\n", hz, res.receipt_ok)
			return
		}
	}
	if len(args) < 1 { os.exit(2) }
	out_dir := args[0]
	_ = os.make_directory_all(out_dir)

	t0 := time.tick_now()
	out := sab.sab_run_tile()
	ns_once := time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	sink: u64 = 0
	for _ in 0 ..< 5 {
		o2 := sab.sab_run_tile()
		sink ~= o2.snap[0] ~ u64(o2.receipt.checksum_crc32)
	}
	ns_5 := time.duration_nanoseconds(time.tick_since(t1))

	rec_json := fmt.tprintf(
		"{{\n  \"tile\": \"sk-03-abyss-a001\",\n  \"abi\": \"0x%08x\",\n  \"magic\": \"0x%08x\",\n  \"ocellus_slots_added\": %d,\n  \"belnap\": %d,\n  \"all_ok\": %v,\n  \"ab_core_bytes\": %d,\n  \"ab2_core_bytes\": %d,\n  \"ab1_holdout_exact\": %d,\n  \"ab3_savings_pct_x10\": %d,\n  \"ab4_paired_ok_cnt\": %d,\n  \"ab2_luz4_silent2\": %d,\n  \"ab2_paley5_hollow\": %d,\n  \"ab2_paley5_err1_ok\": %d,\n  \"ab2_paley5_erasure\": %d,\n  \"ab2_lin6_hollow\": %d,\n  \"ab2_lin6_err1_ok\": %d,\n  \"ab2_lin6_err2_unk\": %d,\n  \"plotkin_m_bound\": %d,\n  \"ab2_interr_rounds\": %d,\n  \"ab2_interr_wtouch\": %d,\n  \"ab2_naive_cliff\": %d,\n  \"ab2_sleep_cert_dead\": %d,\n  \"ab2_sleep_awakened\": %d,\n  \"ab2_sleep_shadowed\": %d,\n  \"ab2_iso_marg_hist\": %d,\n  \"ab2_iso_marg_homog\": %d,\n  \"refusals_verified\": %d,\n  \"checksum_crc32\": \"0x%08x\"\n}}\n",
		out.mother.abi_version, out.mother.magic, out.mother.ocellus_slots_added,
		out.receipt.belnap, out.all_ok, out.mother.ab_core_bytes, out.mother.ab2_core_bytes,
		out.receipt.ab1_holdout_exact, out.receipt.ab3_savings_pct_x10, out.receipt.ab4_paired_ok_cnt,
		out.receipt.ab2_luz4_silent2, out.receipt.ab2_paley5_hollow, out.receipt.ab2_paley5_err1_ok, out.ab2_paley5_erasure,
		out.receipt.ab2_lin6_hollow, out.ab2_lin6_err1_ok, out.receipt.ab2_lin6_err2_unk, out.mother.plotkin_m_bound,
		out.receipt.ab2_interr_rounds, out.receipt.ab2_interr_wtouch, out.ab2_naive_cliff,
		out.receipt.ab2_sleep_cert_dead, out.receipt.ab2_sleep_awakened, out.ab2_sleep_shadowed,
		out.ab2_iso_marg_hist, out.receipt.ab2_iso_marg_homog,
		out.receipt.refusals_verified, out.receipt.checksum_crc32,
	)
	bench_csv := fmt.tprintf(
		"metric,value,unit,notes\nrun_tile_once_ns,%d,ns,single_invocation\nrun_tile_5x_ns,%d,ns,sink=0x%016x\n",
		ns_once, ns_5, sink,
	)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SAB-A001-RECEIPT.json"}), transmute([]u8)rec_json)
	_ = os.write_entire_file(strings.concatenate({out_dir, "\\SAB-A001-BENCH.csv"}), transmute([]u8)bench_csv)
}
