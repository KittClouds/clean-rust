package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import jv2 "../src"

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)

	out_dir := "C:/orraea-odin-target/jester-v2"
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

	m, r, st, arms, win := jv2.jv2_run_suite(70001, 1024)
	rc := 0
	if len(verify_dir) > 0 {
		vr := jv2.jv2_cold_verify(verify_dir, &r, 0)
		fmt.printf("COLD_VERIFY ok=%v reopen_bytes=%d sha_checks=%d handles=%d\n", vr.ok, vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles)
		if !vr.ok { rc = 4 }
	} else {
		_ = os.make_directory_all(out_dir)
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		fmt.sbprintf(&sb, "{{\n  \"schema\": \"jester-v2-a001-receipt-v1\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n  \"winner_arm\": \"%s\",\n  \"v1_ghosts\": %d,\n  \"v2_ghosts\": %d,\n  \"v2_clean_overref\": %d,\n  \"v2_needle_slips\": %d,\n  \"comm_false_uniq_v1\": %d,\n  \"comm_false_uniq_v2\": %d,\n  \"comm_unique_cert\": %d,\n  \"metanoia_qseeds_ok\": %d,\n  \"q_helpful_net_val\": %d,\n  \"q_scar_count\": %d,\n  \"crc32\": %d,\n  \"arms\": [\n",
			arms[win].name, r.v1_ghosts_caught, r.v2_ghosts_caught, r.v2_clean_overref, r.v2_needle_slips,
			r.comm_false_uniq_v1, r.comm_false_uniq_v2, r.comm_unique_cert, r.metanoia_qseeds_ok,
			r.q_helpful_net_val, r.q_scar_count, r.checksum_crc32)
		for ai in 0 ..< 4 {
			a := arms[ai]
			fmt.sbprintf(&sb, "    {{\"id\": %d, \"name\": \"%s\", \"ghosts\": %d, \"clean_overref\": %d, \"needle_slips\": %d, \"mean_probes_x10\": %d}}%s\n",
				a.arm_id, a.name, a.ghosts_caught, a.clean_overref, a.needle_slips, a.mean_probes_x10, "," if ai < 3 else "")
		}
		fmt.sbprintf(&sb, "  ]\n}}\n")
		_ = os.write_entire_file(fmt.tprintf("%s/JV2-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

		for h in ([3]u32{0, 1, 32}) {
			cdir := fmt.tprintf("%s/cold_h%d", out_dir, h)
			wr := jv2.jv2_cold_write(cdir, &m, &r, &st, h)
			vr := jv2.jv2_cold_verify(cdir, &r, h)
			fmt.printf("COLD_H=%d write_ok=%v verify_ok=%v abi=0x%08x reopen_bytes=%d sha_checks=%d handles=%d\n",
				h, wr.ok, vr.ok, wr.envelope_abi, vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles)
			if !wr.ok || !vr.ok { rc = 4 }
		}
		fmt.printf("JV2_WINNER=%s ghosts=%d/3072 (v1=%d) overref=%d/1024 needle_slips=%d/1024 comm_fu_v1=%d comm_fu_v2=%d cert_uniq=%d metanoia=%d q_net=%+d scars=%d\n",
			arms[win].name, r.v2_ghosts_caught, r.v1_ghosts_caught, r.v2_clean_overref, r.v2_needle_slips,
			r.comm_false_uniq_v1, r.comm_false_uniq_v2, r.comm_unique_cert, r.metanoia_qseeds_ok, r.q_helpful_net_val, r.q_scar_count)
	}
	leaks := len(track.allocation_map); bad := len(track.bad_free_array)
	fmt.printf("MEM leaks=%d bad_frees=%d\n", leaks, bad)
	mem.tracking_allocator_destroy(&track)
	if leaks > 0 || bad > 0 { os.exit(9) }
	if rc != 0 { os.exit(rc) }
}
