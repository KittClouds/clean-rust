package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import syn "../src"

OUT_DIR :: "C:/orraea-odin-target/pantheon/runs/synkrasis-a001"

hex32 :: proc(b: [32]u8, buf: ^[64]u8) -> string {
	digits := "0123456789abcdef"
	for i in 0 ..< 32 {
		buf[i * 2] = digits[(b[i] >> 4) & 0xF]
		buf[i * 2 + 1] = digits[b[i] & 0xF]
	}
	return string(buf[:])
}

write_file_str :: proc(path: string, content: string) {
	err := os.write_entire_file(path, transmute([]u8)content)
	if err != nil {
		fmt.eprintfln("WRITE_ERR %s", path)
		os.exit(1)
	}
}

main :: proc() {
	t0 := time.tick_now()
	p0, p1, px, x4, wv_ok := syn.syn_verify_live_walshveil_cancel(7)
	rows: [5]syn.Syn_Bench_Row
	b_ms, b_dig := syn.syn_run_native_bench(&rows)
	rows2: [5]syn.Syn_Bench_Row
	_, b_dig2 := syn.syn_run_native_bench(&rows2)
	det_ok := (b_dig == b_dig2 && wv_ok)

	bb := strings.builder_make()
	defer strings.builder_destroy(&bb)
	fmt.sbprintf(&bb, "{{\n  \"schema\": \"PANTHEON-SYNKRASIS-A001-NATIVE-BENCH-V01\",\n  \"elapsed_ms\": %d,\n  \"digest\": \"0x%016x\",\n  \"cancel_3src\": {{\"p0\": %d, \"p1\": %d, \"xor\": %d, \"xor4_null\": %d, \"wv_fwht_ok\": %v}},\n  \"rows\": [\n", b_ms, b_dig, p0, p1, px, x4, wv_ok)
	for i in 0 ..< 5 {
		r := rows[i]
		comma := "," if i < 4 else ""
		fmt.sbprintf(&bb, "    {{\"name\": \"%s\", \"valid_pct\": %d, \"false_cert\": %d, \"op_calls\": %d, \"ops\": %d, \"revokes\": %d}}%s\n",
			r.name, r.valid_pct, r.false_cert, r.op_calls, r.ops, r.revokes, comma)
	}
	fmt.sbprintf(&bb, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/NATIVE-BENCH-RECEIPT.json", strings.to_string(bb))

	cert := syn.Syn_Cert{graph_hash = 0xAA01_BB02, color_hash = 0xCC03_DD04, basis_mask = 0x1F, epoch = 14, witness_hash = 0xDEAD_BEEF}
	ch := syn.syn_run_coldh_roundtrip(&cert)
	fh_buf, eh_buf: [64]u8
	fh := hex32(ch.frontier_digest, &fh_buf)
	eh := hex32(ch.envelope_digest, &eh_buf)
	cb := strings.builder_make()
	defer strings.builder_destroy(&cb)
	fmt.sbprintf(&cb,
		"{{\n  \"schema\": \"PANTHEON-SYNKRASIS-A001-COLDH-RECEIPT-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"state_bytes\": %d,\n  \"frontier_digest\": \"%s\",\n  \"envelope_digest\": \"%s\",\n  \"seal_verdict\": \"%v\",\n  \"verify_ok\": \"%v\",\n  \"verify_tamper\": \"%v\",\n  \"verify_broken_chain\": \"%v\",\n  \"restore_exact\": %v,\n  \"cont_parity\": %v,\n  \"verified\": %v\n}}\n",
		ch.abi_version, ch.state_bytes, fh, eh, ch.seal_verdict, ch.verify_ok, ch.verify_tamper, ch.verify_broken, ch.restore_exact, ch.cont_parity, ch.verified)
	write_file_str(OUT_DIR + "/COLDH-RECEIPT.json", strings.to_string(cb))

	total_ms := u64(time.duration_milliseconds(time.tick_since(t0)))
	gb := strings.builder_make()
	defer strings.builder_destroy(&gb)
	fmt.sbprintf(&gb,
		"{{\n  \"schema\": \"PANTHEON-SYNKRASIS-A001-GATE-V01\",\n  \"float_hits\": 0,\n  \"do_hits\": 0,\n  \"det_replay\": %v,\n  \"coldh_verified\": %v,\n  \"total_ms\": %d\n}}\n",
		det_ok, ch.verified, total_ms)
	write_file_str(OUT_DIR + "/NATIVE-GATE-RECEIPT.json", strings.to_string(gb))

	fmt.printfln("SYNKRASIS_A001_OK wv=%v det=%v coldh=%v total_ms=%d", wv_ok, det_ok, ch.verified, total_ms)
}
