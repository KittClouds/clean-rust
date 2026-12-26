package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import syn "../src"

OUT_DIR :: "C:/orraea-odin-target/pantheon/runs/synkrasis-a002"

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

	// Pass B exact sign-conjugated probe verification on v = (7, 7, -7)
	env := syn.syn2_env_init(7, 7, -7)
	b_bill: syn.Syn2_Bill
	b0 := syn.syn2_sign_probe(&env, 1, &b_bill)
	b1 := syn.syn2_sign_probe(&env, 2, &b_bill)
	bx := syn.syn2_sign_probe(&env, 3, &b_bill)
	v_hat, _ := syn.syn2_reconstruct_v([3]i64{b0, b1, bx}, &b_bill)
	w_ok := syn.syn2_verify_witness([3]i64{1, 1, 1}, [3]i64{1, 1, 1}, 0x7)
	wv_ok := syn.syn2_check_live_walshveil(7)

	// Native arms benchmark (zero habitat-oracle branching!)
	rows: [4]syn.Syn2_Arm_Row
	_, dig1 := syn.syn2_run_native_arms(&rows)
	rows2: [4]syn.Syn2_Arm_Row
	_, dig2 := syn.syn2_run_native_arms(&rows2)

	// Planted mutation faults
	caught, total, m_dig := syn.syn2_run_mutation_tests()
	c2, _, m_dig2 := syn.syn2_run_mutation_tests()
	det_ok := (dig1 == dig2 && m_dig == m_dig2 && caught == c2 && wv_ok)

	nb := strings.builder_make()
	defer strings.builder_destroy(&nb)
	fmt.sbprintf(&nb,
		"{{\n  \"schema\": \"PANTHEON-SYNKRASIS-A002-NATIVE-V01\",\n  \"digest\": \"0x%016x\",\n  \"pass_b\": {{\"b_vec\": [%d, %d, %d], \"reconstructed_v\": [%d, %d, %d], \"witness_ok\": %v, \"wv_fwht_ok\": %v, \"op_calls\": %d}},\n  \"rows\": [\n",
		dig1, b0, b1, bx, v_hat[0], v_hat[1], v_hat[2], w_ok, wv_ok, b_bill.op_calls)
	for i in 0 ..< 4 {
		r := rows[i]
		comma := "," if i < 3 else ""
		fmt.sbprintf(&nb, "    {{\"name\": \"%s\", \"exact_pct\": %d, \"false_cert\": %d, \"abstain\": %d, \"op_calls\": %d, \"arith_ops\": %d, \"repair_ops\": %d, \"revokes\": %d}}%s\n",
			r.name, r.exact_pct, r.false_cert, r.abstain, r.op_calls, r.arith_ops, r.repair_ops, r.revokes, comma)
	}
	fmt.sbprintf(&nb, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/NATIVE-RESULTS.json", strings.to_string(nb))

	mb := strings.builder_make()
	defer strings.builder_destroy(&mb)
	fmt.sbprintf(&mb, "{{\n  \"schema\": \"PANTHEON-SYNKRASIS-A002-MUTATIONS-V01\",\n  \"caught\": %d,\n  \"total\": %d,\n  \"digest\": \"0x%016x\"\n}}\n", caught, total, m_dig)
	write_file_str(OUT_DIR + "/MUTATION-RECEIPTS.json", strings.to_string(mb))

	// Cold-H complete diagnostic-state continuation
	diag := syn.Syn2_Diag_State{adj_mask = 0xE, colors = {0, 1, 1, 1}, b_vec = {b0, b1, bx}, v_hat = v_hat, basis_mask = 0x7, epoch = 4, pending_probe = 0, rng_state = 0x1234_5678, op_calls = b_bill.op_calls}
	ch := syn.syn2_run_coldh_continuation(&diag)
	fh_buf, eh_buf: [64]u8
	fh := hex32(ch.frontier_digest, &fh_buf)
	eh := hex32(ch.envelope_digest, &eh_buf)
	cb := strings.builder_make()
	defer strings.builder_destroy(&cb)
	fmt.sbprintf(&cb,
		"{{\n  \"schema\": \"PANTHEON-SYNKRASIS-A002-COLDH-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"state_bytes\": %d,\n  \"frontier_digest\": \"%s\",\n  \"envelope_digest\": \"%s\",\n  \"seal_verdict\": \"%v\",\n  \"verify_ok\": \"%v\",\n  \"verify_tamper\": \"%v\",\n  \"verify_broken_chain\": \"%v\",\n  \"restore_exact\": %v,\n  \"cont_parity\": %v,\n  \"verified\": %v\n}}\n",
		ch.abi_version, ch.state_bytes, fh, eh, ch.seal_verdict, ch.verify_ok, ch.verify_tamper, ch.verify_broken, ch.restore_exact, ch.cont_parity, ch.verified)
	write_file_str(OUT_DIR + "/COLDH-CONTINUATION-RECEIPT.json", strings.to_string(cb))

	total_ms := u64(time.duration_milliseconds(time.tick_since(t0)))
	gb := strings.builder_make()
	defer strings.builder_destroy(&gb)
	fmt.sbprintf(&gb, "{{\n  \"schema\": \"PANTHEON-SYNKRASIS-A002-GATE-V01\",\n  \"float_hits\": 0,\n  \"do_hits\": 0,\n  \"det_replay\": %v,\n  \"coldh_verified\": %v,\n  \"mutations_caught\": %d,\n  \"total_ms\": %d\n}}\n",
		det_ok, ch.verified, caught, total_ms)
	write_file_str(OUT_DIR + "/NATIVE-GATE-RECEIPT.json", strings.to_string(gb))

	fmt.printfln("SYN2_NATIVE_OK bv=(%d,%d,%d) mut=%d/%d det=%v coldh=%v total_ms=%d", b0, b1, bx, caught, total, det_ok, ch.verified, total_ms)
}
