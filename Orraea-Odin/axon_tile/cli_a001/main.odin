package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import axt "../src"

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)

	out_dir := "C:/orraea-odin-target/axon-tile"
	n_msgs := u32(65536)
	verify_dir := ""
	horizon := u32(0)
	args := os.args[1:]
	i := 0
	for i < len(args) {
		switch args[i] {
		case "--out":
			if i + 1 < len(args) { out_dir = args[i + 1]; i += 1 }
		case "--msgs":
			if i + 1 < len(args) { v, _ := strconv.parse_int(args[i + 1], 10); n_msgs = u32(v); i += 1 }
		case "--cold-verify":
			if i + 1 < len(args) { verify_dir = args[i + 1]; i += 1 }
		case "--horizon":
			if i + 1 < len(args) { v, _ := strconv.parse_int(args[i + 1], 10); horizon = u32(v); i += 1 }
		}
		i += 1
	}

	m, r, st, bt := axt.axt_run_suite(n_msgs)
	rc := 0
	if len(verify_dir) > 0 {
		vr := axt.axt_cold_verify(verify_dir, &r, horizon)
		fmt.printf("COLD_VERIFY H=%d ok=%v reopen_bytes=%d sha_checks=%d handles=%d\n", horizon, vr.ok, vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles)
		if !vr.ok { rc = 4 }
	} else {
		_ = os.make_directory_all(out_dir)
		rec_json := fmt.tprintf(
			"{{\n  \"schema\": \"axon-tile-a001-receipt-v1\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n  \"msgs\": %d,\n  \"spsc_delivered\": %d,\n  \"mpsc_delivered\": %d,\n  \"xbar_delivered\": %d,\n  \"xbar_deadlocks\": %d,\n  \"xbar_drops\": %d,\n  \"credit_viols\": %d,\n  \"dormant_bw_bytes\": %d,\n  \"wrap_accept_ok\": %d,\n  \"lin_cycle_dedup\": %d,\n  \"lin_ambig_abstain\": %d,\n  \"fence_stale_rej\": %d,\n  \"plastic_ops_ok\": %d,\n  \"winner_transport\": %d,\n  \"crc32\": %d\n}}\n",
			n_msgs, r.spsc_delivered, r.mpsc_delivered, r.xbar_delivered, r.xbar_deadlocks,
			r.xbar_drops, r.credit_viols, r.dormant_bw_bytes, r.wrap_accept_ok,
			r.lin_cycle_dedup, r.lin_ambig_abstain, r.fence_stale_rej, r.plastic_ops_ok,
			r.winner_transport, r.checksum_crc32,
		)
		_ = os.write_entire_file(fmt.tprintf("%s/AXT-A001-RECEIPT.json", out_dir), transmute([]u8)rec_json)
		side_json := fmt.tprintf(
			"{{\n  \"schema\": \"axon-tile-timing-sidecar-v1\",\n  \"msgs\": %d,\n  \"spsc_ns\": %d,\n  \"mpsc_ns\": %d,\n  \"xbar_ns\": %d\n}}\n",
			bt.msgs, bt.spsc_ns, bt.mpsc_ns, bt.xbar_ns,
		)
		_ = os.write_entire_file(fmt.tprintf("%s/AXT-TIMING-SIDECAR.json", out_dir), transmute([]u8)side_json)
		for h in ([3]u32{0, 1, 32}) {
			cdir := fmt.tprintf("%s/cold_h%d", out_dir, h)
			wr := axt.axt_cold_write(cdir, &m, &r, &st, h)
			vr := axt.axt_cold_verify(cdir, &r, h)
			fmt.printf("COLD_H=%d write_ok=%v verify_ok=%v abi=0x%08x reopen_bytes=%d sha_checks=%d handles=%d\n",
				h, wr.ok, vr.ok, wr.envelope_abi, vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles)
			if !wr.ok || !vr.ok { rc = 4 }
		}
		fmt.printf("AXT_DONE msgs=%d spsc_ns=%d mpsc_ns=%d xbar_ns=%d xbar_del=%d drops=%d wrap=%d plastic=%d\n",
			bt.msgs, bt.spsc_ns, bt.mpsc_ns, bt.xbar_ns, r.xbar_delivered, r.xbar_drops, r.wrap_accept_ok, r.plastic_ops_ok)
	}
	leaks := len(track.allocation_map); bad := len(track.bad_free_array)
	fmt.printf("MEM leaks=%d bad_frees=%d\n", leaks, bad)
	mem.tracking_allocator_destroy(&track)
	if leaks > 0 || bad > 0 { os.exit(9) }
	if rc != 0 { os.exit(rc) }
}
