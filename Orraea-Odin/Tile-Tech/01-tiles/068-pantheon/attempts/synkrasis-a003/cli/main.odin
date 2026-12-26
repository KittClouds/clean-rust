package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import syn "../src"

OUT_DIR :: "C:/orraea-odin-target/pantheon/runs/synkrasis-a003"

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

run_seq_workload :: proc(st: ^syn.Syn3_State) -> (ok: bool) {
	n := st.n
	env := syn.Syn3_Env{n = n, op_gen = 1}
	env.a_mat[0][1] = 7
	env.a_mat[0][2] = 7
	env.a_mat[0][3] = -7
	if n >= 8 { env.a_mat[0][5] = 11; env.a_mat[0][7] = -4 }
	x: [syn.MAX_N]i64
	for i in 0 ..< n { x[i] = 1 }
	cache: syn.Syn3_Baseline_Cache

	// Step 1: Objective O1 total interference
	_, v1, ok1 := syn.syn3_earned_dispatch_step(&env, x[:n], 0, false, &cache, st, 1)
	if !ok1 { return false }
	// Step 2: Cert reuse (same op_gen!)
	a2, _, ok2 := syn.syn3_earned_dispatch_step(&env, x[:n], 0, false, &cache, st, 2)
	if !ok2 || a2 != .Accept_Certified { return false }
	// Step 3: Full O3 via live walshveil FWHT
	_, _, ok3 := syn.syn3_earned_dispatch_step(&env, x[:n], 0, true, &cache, st, 3)
	if !ok3 { return false }
	// Step 4: Change operator epoch -> invalidates cache & cert!
	env.op_gen = 2
	env.a_mat[0][2] = -3
	_, _, ok4 := syn.syn3_earned_dispatch_step(&env, x[:n], 0, false, &cache, st, 4)
	if !ok4 { return false }
	_ = v1
	return syn.syn3_coloring_valid(st)
}

main :: proc() {
	// Fresh-process Cold-H dump / restore CLI modes!
	if len(os.args) == 3 && os.args[1] == "--dump-state" {
		st := syn.Syn3_State{n = 8, op_gen = 0}
		if !run_seq_workload(&st) { os.exit(2) }
		buf: [syn.SYN3_SNAP_BYTES]u8
		nb, ok := syn.syn3_state_pack(&st, buf[:])
		if !ok { os.exit(3) }
		err := os.write_entire_file(os.args[2], buf[:nb])
		if err != nil { os.exit(4) }
		fmt.printfln("DUMP_OK bytes=%d replay_hash=0x%016x", nb, st.replay_hash)
		return
	}
	if len(os.args) == 3 && os.args[1] == "--restore-state" {
		data, err := os.read_entire_file(os.args[2], context.allocator)
		if err != nil { os.exit(5) }
		defer delete(data)
		st, ok := syn.syn3_state_unpack(data)
		if !ok { os.exit(6) }
		fmt.printfln("RESTORE_OK n=%d op_gen=%d topo_gen=%d replay_hash=0x%016x", st.n, st.op_gen, st.topo_gen, st.replay_hash)
		return
	}

	t0 := time.tick_now()
	all_ok := true

	// General N = 4, 8, 16, 32 scaling & parity (exact B^{-1} == live FWHT == truth!)
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"PANTHEON-SYNKRASIS-A003-SCALING-V01\",\n  \"dims\": [\n")
	dims := [4]int{4, 8, 16, 32}
	for di in 0 ..< 4 {
		n := dims[di]
		env := syn.Syn3_Env{n = n, op_gen = 1}
		rng := syn.syn3_rng_init(u64(n * 1009))
		x: [syn.MAX_N]i64
		for i in 0 ..< n { x[i] = 1 }
		for r in 1 ..< n { env.a_mat[0][r] = i64(syn.syn3_rng_range(&rng, 21)) - 10 }
		if n == 4 { env.a_mat[0][1] = 7; env.a_mat[0][2] = 7; env.a_mat[0][3] = -7 }
		cache: syn.Syn3_Baseline_Cache
		bill: syn.Syn3_Bill
		b, v1, v2: [syn.MAX_N]i64
		ok_b := syn.syn3_acquire_full_b(&env, x[:n], 0, &cache, b[:n], &bill)
		ok_i := syn.syn3_reconstruct_exact_b_inv(b[:n], n, v1[:n], &bill)
		ok_f := syn.syn3_reconstruct_live_fwht(b[:n], n, v2[:n], &bill)
		exact := ok_b && ok_i && ok_f
		for r in 1 ..< n {
			if v1[r] != env.a_mat[0][r] || v2[r] != env.a_mat[0][r] { exact = false }
		}
		lam, q: [syn.MAX_N]i64
		for r in 1 ..< n { lam[r] = 2; q[r] = 1 }
		w_ok := syn.syn3_verify_general_witness(n, lam[:n], i64(n), q[:n], u32(1) << uint(n) - 2, &bill)
		// Echo row scan comparison
		st_echo := syn.Syn3_State{n = n}
		_ = syn.syn3_echo_scan_row(&env, 0, x[:n], &st_echo)
		if !exact || !w_ok { all_ok = false }
		comma := "," if di < 3 else ""
		fmt.sbprintf(&sb, "    {{\"n\": %d, \"exact\": %v, \"witness_ok\": %v, \"walsh_calls\": %d, \"cache_hits\": %d, \"echo_calls\": %d, \"fwht_ops\": %d, \"witness_ops\": %d, \"probe_arith\": %d}}%s\n",
			n, exact, w_ok, bill.op_calls, bill.cache_hits, st_echo.bill.op_calls, bill.fwht_ops, bill.witness_ops, bill.probe_arith, comma)
	}
	fmt.sbprintf(&sb, "  ]\n}}\n")
	write_file_str(OUT_DIR + "/SCALING-GENERAL-N.json", strings.to_string(sb))

	// Sequential replay check (canonical event-log hash!)
	st1 := syn.Syn3_State{n = 8}
	st2 := syn.Syn3_State{n = 8}
	ok_s1 := run_seq_workload(&st1)
	ok_s2 := run_seq_workload(&st2)
	det_ok := ok_s1 && ok_s2 && st1.replay_hash == st2.replay_hash && st1.bill == st2.bill
	if !det_ok { all_ok = false }

	rb := strings.builder_make()
	defer strings.builder_destroy(&rb)
	fmt.sbprintf(&rb, "{{\n  \"schema\": \"PANTHEON-SYNKRASIS-A003-REPLAY-V01\",\n  \"hash_run1\": \"0x%016x\",\n  \"hash_run2\": \"0x%016x\",\n  \"op_calls\": %d,\n  \"cache_hits\": %d,\n  \"fwht_ops\": %d,\n  \"edge_adds\": %d,\n  \"edge_retires\": %d,\n  \"color_repairs\": %d,\n  \"canonical_match\": %v\n}}\n",
		st1.replay_hash, st2.replay_hash, st1.bill.op_calls, st1.bill.cache_hits, st1.bill.fwht_ops, st1.bill.edge_adds, st1.bill.edge_retires, st1.bill.color_repairs, det_ok)
	write_file_str(OUT_DIR + "/CANONICAL-REPLAY-RECEIPT.json", strings.to_string(rb))

	// Cold-H live acquired-state seal/verify
	ch := syn.syn3_run_coldh_seal_verify(&st1)
	if !ch.verified { all_ok = false }
	fh_buf, eh_buf: [64]u8
	fh := hex32(ch.frontier_digest, &fh_buf)
	eh := hex32(ch.envelope_digest, &eh_buf)
	cb := strings.builder_make()
	defer strings.builder_destroy(&cb)
	fmt.sbprintf(&cb, "{{\n  \"schema\": \"PANTHEON-SYNKRASIS-A003-COLDH-V01\",\n  \"abi_version\": \"0x%08x\",\n  \"state_bytes\": %d,\n  \"frontier_digest\": \"%s\",\n  \"envelope_digest\": \"%s\",\n  \"seal_verdict\": \"%v\",\n  \"verify_ok\": \"%v\",\n  \"verify_tamper\": \"%v\",\n  \"verify_broken_chain\": \"%v\",\n  \"restore_exact\": %v,\n  \"verified\": %v\n}}\n",
		ch.abi_version, ch.state_bytes, fh, eh, ch.seal_verdict, ch.verify_ok, ch.verify_tamper, ch.verify_broken, ch.restore_exact, ch.verified)
	write_file_str(OUT_DIR + "/COLDH-CONTINUATION-RECEIPT.json", strings.to_string(cb))

	total_ms := u64(time.duration_milliseconds(time.tick_since(t0)))
	if !all_ok {
		fmt.eprintfln("SYN3_NATIVE_FAIL det=%v coldh=%v", det_ok, ch.verified)
		os.exit(1)
	}
	fmt.printfln("SYN3_NATIVE_OK det=%v replay=0x%016x coldh=%v total_ms=%d", det_ok, st1.replay_hash, ch.verified, total_ms)
}
