package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import je2 "../src"

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)

	out_dir := "C:/orraea-odin-target/jester-echo-v2"
	verify_dir := ""
	args := os.args[1:]
	i := 0
	for i < len(args) {
		switch args[i] {
		case "--out": if i + 1 < len(args) { out_dir = args[i + 1]; i += 1 }
		case "--cold-verify": if i + 1 < len(args) { verify_dir = args[i + 1]; i += 1 }
		}
		i += 1
	}

	m, r, st, arms, win := je2.je2_run_suite(80001, 128)
	rc := 0
	if len(verify_dir) > 0 {
		vr := je2.je2_cold_verify(verify_dir, &r, 0)
		fmt.printf("COLD_VERIFY ok=%v reopen_bytes=%d sha_checks=%d handles=%d\n", vr.ok, vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles)
		if !vr.ok { rc = 4 }
	} else {
		_ = os.make_directory_all(out_dir)
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		fmt.sbprintf(&sb, "{{\n  \"schema\": \"jester-echo-v2-a001-receipt-v1\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n  \"winner_arm\": \"%s\",\n  \"always_echo_evals\": %d,\n  \"winner_evals\": %d,\n  \"never_echo_blowups\": %d,\n  \"naive_first_ambush\": %d,\n  \"winner_blowups\": %d,\n  \"aba_reauth_ok\": %d,\n  \"inv_ok\": %d,\n  \"quot_compat_ok\": %d,\n  \"quot_incompat_ref\": %d,\n  \"corrupt_writes\": %d,\n  \"sel_act_saved_ops\": %d,\n  \"crc32\": %d,\n  \"arms\": [\n",
			arms[win].name, r.always_echo_evals, r.winner_evals, r.never_echo_blowups, r.naive_first_ambush,
			r.winner_blowups, r.aba_reauth_ok, r.inv_ok, r.quot_compat_ok, r.quot_incompat_ref,
			r.corrupt_writes, r.sel_act_saved_ops, r.checksum_crc32)
		for ai in 0 ..< 4 {
			a := arms[ai]
			fmt.sbprintf(&sb, "    {{\"id\": %d, \"name\": \"%s\", \"mean_loss\": %d, \"evals\": %d, \"calm_evals\": %d, \"blowups\": %d, \"first_ambush\": %d, \"rollbacks\": %d}}%s\n",
				a.arm_id, a.name, a.mean_loss, a.evals_total, a.calm_evals, a.blowups, a.first_spike_ambush, a.rollbacks, "," if ai < 3 else "")
		}
		fmt.sbprintf(&sb, "  ]\n}}\n")
		_ = os.write_entire_file(fmt.tprintf("%s/JE2-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

		for h in ([3]u32{0, 1, 32}) {
			cdir := fmt.tprintf("%s/cold_h%d", out_dir, h)
			wr := je2.je2_cold_write(cdir, &m, &r, &st, h)
			vr := je2.je2_cold_verify(cdir, &r, h)
			fmt.printf("COLD_H=%d write_ok=%v verify_ok=%v abi=0x%08x reopen_bytes=%d sha_checks=%d handles=%d\n",
				h, wr.ok, vr.ok, wr.envelope_abi, vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles)
			if !wr.ok || !vr.ok { rc = 4 }
		}
		fmt.printf("JE2_WINNER=%s evals=%d (always=%d) blowups=%d (never=%d) naive_ambush=%d aba=%d/128 quot=%d/%d corrupt=%d\n",
			arms[win].name, r.winner_evals, r.always_echo_evals, r.winner_blowups, r.never_echo_blowups,
			r.naive_first_ambush, r.aba_reauth_ok, r.quot_compat_ok, r.quot_incompat_ref, r.corrupt_writes)
		for ai in 0 ..< 4 {
			a := arms[ai]
			fmt.printf("  %-22s evals=%6d calm=%5d blowups=%5d ambush=%3d rb=%5d mean_loss=%d\n",
				a.name, a.evals_total, a.calm_evals, a.blowups, a.first_spike_ambush, a.rollbacks, a.mean_loss)
		}
	}
	leaks := len(track.allocation_map); bad := len(track.bad_free_array)
	fmt.printf("MEM leaks=%d bad_frees=%d\n", leaks, bad)
	mem.tracking_allocator_destroy(&track)
	if leaks > 0 || bad > 0 { os.exit(9) }
	if rc != 0 { os.exit(rc) }
}
