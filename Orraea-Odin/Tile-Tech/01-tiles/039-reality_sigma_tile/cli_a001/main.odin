package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import rst "../src"

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)

	out_dir := "C:/orraea-odin-target/reality-sigma-tile"
	verify_dir := ""
	horizon := u32(0)
	args := os.args[1:]
	i := 0
	for i < len(args) {
		switch args[i] {
		case "--out":
			if i + 1 < len(args) { out_dir = args[i + 1]; i += 1 }
		case "--cold-verify":
			if i + 1 < len(args) { verify_dir = args[i + 1]; i += 1 }
		case "--horizon":
			if i + 1 < len(args) {
				if args[i + 1] == "1" { horizon = 1 } else if args[i + 1] == "32" { horizon = 32 } else { horizon = 0 }
				i += 1
			}
		}
		i += 1
	}

	t0 := time.now()
	m, r, st, results, win_idx := rst.rst_run_hillclimb(rst.RST_SEED_START, rst.RST_SEED_COUNT)
	elapsed_ns := time.duration_nanoseconds(time.since(t0))

	rc := 0
	if len(verify_dir) > 0 {
		vr := rst.rst_cold_verify(verify_dir, &r, horizon)
		fmt.printf("COLD_VERIFY H=%d ok=%v reopen_bytes=%d sha_checks=%d handles=%d\n", horizon, vr.ok, vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles)
		if !vr.ok { rc = 4 }
	} else {
		_ = os.make_directory_all(out_dir)
		snames := rst.rst_scen_names()
		sb: strings.Builder
		strings.builder_init(&sb)
		defer strings.builder_destroy(&sb)
		fmt.sbprintf(&sb, "{{\n  \"schema\": \"rsig-tile-hillclimb-v1\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"review\": \"ai_only_self_audit\",\n  \"seed_start\": %d,\n  \"seed_count\": %d,\n  \"winner_arm\": \"%s\",\n  \"winner_id\": %d,\n  \"a0_mean_pm\": %d,\n  \"a8_mean_pm\": %d,\n  \"winner_mean_pm\": %d,\n  \"arms\": [\n",
			rst.RST_SEED_START, rst.RST_SEED_COUNT, results[win_idx].name, win_idx,
			r.a0_mean_pm, r.a8_mean_pm, r.winner_mean_pm)
		for ai in 0 ..< rst.RST_ARM_COUNT {
			ar := results[ai]
			fmt.sbprintf(&sb, "    {{\"id\": %d, \"name\": \"%s\", \"mean_pm\": %d, \"viols\": %d, \"stale\": %d, \"switches\": %d, \"clocks_x100\": %d, \"scens\": {{",
				ar.arm_id, ar.name, ar.mean_pm, ar.viols, ar.stale, ar.switches, ar.clocks_mu)
			for sc in 0 ..< rst.RST_SCEN_COUNT {
				fmt.sbprintf(&sb, "\"%s\": %d%s", snames[sc], ar.scen_pm[sc], ", " if sc < rst.RST_SCEN_COUNT - 1 else "")
			}
			fmt.sbprintf(&sb, "}}}}%s\n", "," if ai < rst.RST_ARM_COUNT - 1 else "")
		}
		fmt.sbprintf(&sb, "  ]\n}}\n")
		_ = os.write_entire_file(fmt.tprintf("%s/RST-A001-HILLCLIMB.json", out_dir), transmute([]u8)strings.to_string(sb))

		side := fmt.tprintf("{{\n  \"schema\": \"rsig-tile-timing-sidecar-v1\",\n  \"elapsed_ns\": %d,\n  \"total_episodes\": %d\n}}\n", elapsed_ns, r.total_episodes)
		_ = os.write_entire_file(fmt.tprintf("%s/RST-TIMING-SIDECAR.json", out_dir), transmute([]u8)side)

		for h in ([3]u32{0, 1, 32}) {
			cdir := fmt.tprintf("%s/cold_h%d", out_dir, h)
			wr := rst.rst_cold_write(cdir, &m, &r, &st, h)
			vr := rst.rst_cold_verify(cdir, &r, h)
			fmt.printf("COLD_H=%d write_ok=%v verify_ok=%v abi=0x%08x reopen_bytes=%d sha_checks=%d handles=%d\n",
				h, wr.ok, vr.ok, wr.envelope_abi, vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles)
			if !wr.ok || !vr.ok { rc = 4 }
		}
		fmt.printf("RST_WINNER=%s (id=%d) mean_pm=%d (A0=%d A8=%d delta_vs_A0=%+d delta_vs_A8=%+d) viols=%d elapsed_ns=%d\n",
			results[win_idx].name, win_idx, r.winner_mean_pm, r.a0_mean_pm, r.a8_mean_pm,
			r.winner_mean_pm - r.a0_mean_pm, r.winner_mean_pm - r.a8_mean_pm, r.budget_viols, elapsed_ns)
		for ai in 0 ..< rst.RST_ARM_COUNT {
			ar := results[ai]
			fmt.printf("  %-16s mean=%d | mix=%d trp=%d sw=%d col=%d prt=%d n25=%d | sw_cnt=%d\n",
				ar.name, ar.mean_pm, ar.scen_pm[0], ar.scen_pm[1], ar.scen_pm[2], ar.scen_pm[3], ar.scen_pm[4], ar.scen_pm[5], ar.switches)
		}
	}
	leaks := len(track.allocation_map); bad := len(track.bad_free_array)
	fmt.printf("MEM leaks=%d bad_frees=%d\n", leaks, bad)
	mem.tracking_allocator_destroy(&track)
	if leaks > 0 || bad > 0 { os.exit(9) }
	if rc != 0 { os.exit(rc) }
}
