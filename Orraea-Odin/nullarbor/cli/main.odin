package main

import "core:fmt"
import "core:os"
import "core:strings"
import cbwa "../../cbwa-v2/src"
import nb "../src"

hex_digest :: proc(d: [32]u8) -> string {
	return fmt.tprintf(
		"%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x",
		d[0], d[1], d[2], d[3], d[4], d[5], d[6], d[7],
		d[8], d[9], d[10], d[11], d[12], d[13], d[14], d[15],
		d[16], d[17], d[18], d[19], d[20], d[21], d[22], d[23],
		d[24], d[25], d[26], d[27], d[28], d[29], d[30], d[31],
	)
}

main :: proc() {
	out_path := "G:/nullarbor-target/NB-A00-RECEIPT.json"
	cold_dir := "G:/nullarbor-target/cold-h-nb-a00"
	for i := 1; i < len(os.args); i += 1 {
		if os.args[i] == "--out" && i + 1 < len(os.args) {
			out_path = os.args[i + 1]
			i += 1
		} else if os.args[i] == "--cold-dir" && i + 1 < len(os.args) {
			cold_dir = os.args[i + 1]
			i += 1
		}
	}

	mission_cap := cbwa.Irreversibility_Radius{undo_cost = 200, undo_window_ticks = 1}
	sandbox_cap := cbwa.Irreversibility_Radius{undo_cost = 100, undo_window_ticks = 1}

	// Arm A: Naive_Local_Belay
	h_n := nb.dark_cave_open_harness(20261219)
	bg_n: nb.Belay_Graph_Ctx
	if !nb.dark_cave_build_belay_graph(&h_n, &bg_n) do os.exit(2)
	sum_n := nb.spider_explore_cave(h_n.port, .Naive_Local_Belay, mission_cap, sandbox_cap, &bg_n)
	defer nb.explore_summary_destroy(&sum_n)
	defer nb.belay_graph_destroy(&bg_n)
	defer nb.dark_cave_close_harness(&h_n)

	// Arm B: Enlarged_Cone_Belay
	h_e := nb.dark_cave_open_harness(20261219)
	bg_e: nb.Belay_Graph_Ctx
	if !nb.dark_cave_build_belay_graph(&h_e, &bg_e) do os.exit(2)
	sum_e := nb.spider_explore_cave(h_e.port, .Enlarged_Cone_Belay, mission_cap, sandbox_cap, &bg_e)
	defer nb.explore_summary_destroy(&sum_e)
	defer nb.belay_graph_destroy(&bg_e)
	defer nb.dark_cave_close_harness(&h_e)

	// Accumulator cutoff watchdog check
	cutoff_halted := nb.dark_cave_test_cutoff_watchdog(&h_e)

	// Cold-H 4 KiB seal + 160 B envelope + 0-payload reopen + bit-exact replay
	cseal := nb.cold_h_seal_and_verify_replay(cold_dir, sum_e.trace[:])
	if !cseal.ok do os.exit(3)

	// Deterministic JSON receipt (no wall-clock timestamps -> byte-identical run-01 vs run-02!)
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"nullarbor-nb-a00-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"nullarbor-nb-a00\",\n")
	strings.write_string(&sb, "  \"owner_go_pin\": \"owner-go-nullarbor-nb-a00-camp1-first-touch-and-safe-gait-v01\",\n")
	strings.write_string(&sb, "  \"status\": \"completed\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"seed\": 20261219,\n")
	fmt.sbprintf(&sb, "  \"arena_nodes\": %d,\n", nb.CAVE_ROOM_COUNT)
	strings.write_string(&sb, "  \"whisker\": {\n")
	fmt.sbprintf(&sb, "    \"visited_safe_nodes\": %d,\n", sum_e.visited_count)
	fmt.sbprintf(&sb, "    \"elastic_count\": %d,\n", sum_e.elastic_count)
	fmt.sbprintf(&sb, "    \"plastic_count\": %d,\n", sum_e.plastic_count)
	fmt.sbprintf(&sb, "    \"commuting_count\": %d,\n", sum_e.commuting_count)
	fmt.sbprintf(&sb, "    \"noncommuting_count\": %d,\n", sum_e.noncommuting_count)
	fmt.sbprintf(&sb, "    \"toggle_count\": %d,\n", sum_e.toggle_count)
	fmt.sbprintf(&sb, "    \"accumulator_count\": %d,\n", sum_e.accumulator_count)
	fmt.sbprintf(&sb, "    \"phase_skew_8_5_count\": %d,\n", sum_e.phase_skew_8_5_count)
	fmt.sbprintf(&sb, "    \"cutoff_pre_saturation_halted\": %t,\n", cutoff_halted)
	fmt.sbprintf(&sb, "    \"aliased_divergence_found\": %t,\n", sum_e.aliased_divergence_found)
	strings.write_string(&sb, "    \"aliased_origin_class\": \"Historical_Continuation_Divergence\"\n")
	strings.write_string(&sb, "  },\n")
	strings.write_string(&sb, "  \"ablation\": {\n")
	fmt.sbprintf(&sb, "    \"naive_local_belay_physical_trips\": %d,\n", sum_n.physical_trips)
	fmt.sbprintf(&sb, "    \"enlarged_cone_belay_physical_trips\": %d,\n", sum_e.physical_trips)
	fmt.sbprintf(&sb, "    \"refused_twocell_cliffs\": %d,\n", sum_e.refused_twocell_cliffs)
	fmt.sbprintf(&sb, "    \"refused_unverified_clocks\": %d,\n", sum_e.refused_unverified_clocks)
	fmt.sbprintf(&sb, "    \"refused_physical_cliffs\": %d\n", sum_e.refused_physical_cliffs)
	strings.write_string(&sb, "  },\n")
	strings.write_string(&sb, "  \"cold_h_seal\": {\n")
	fmt.sbprintf(&sb, "    \"chunk_count\": %d,\n", cseal.chunk_count)
	fmt.sbprintf(&sb, "    \"record_count\": %d,\n", cseal.record_count)
	fmt.sbprintf(&sb, "    \"file_bytes\": %d,\n", cseal.file_bytes)
	fmt.sbprintf(&sb, "    \"reopen_payload_bytes\": %d,\n", cseal.reopen_payload_bytes)
	fmt.sbprintf(&sb, "    \"reopen_payload_sha_checks\": %d,\n", cseal.reopen_payload_sha)
	fmt.sbprintf(&sb, "    \"replay_exact_match\": %t,\n", cseal.replay_exact_match)
	fmt.sbprintf(&sb, "    \"envelope_size_bytes\": %d,\n", cseal.envelope_size_bytes)
	fmt.sbprintf(&sb, "    \"envelope_abi\": \"0x%08x\",\n", cseal.envelope_abi)
	fmt.sbprintf(&sb, "    \"envelope_digest\": \"%s\",\n", hex_digest(cseal.envelope_digest))
	fmt.sbprintf(&sb, "    \"cold_archive_digest\": \"%s\",\n", hex_digest(cseal.cold_archive_digest))
	fmt.sbprintf(&sb, "    \"max_live_handles\": %d\n", cseal.max_live_handles)
	fmt.sbprintf(&sb, "  }\n")
	strings.write_string(&sb, "}\n")

	if os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb)) != nil {
		fmt.eprintln("Failed to write receipt:", out_path)
		os.exit(4)
	}
	fmt.printf("NB-a00 receipt written: %s (trips naive=%d enlarged=%d, visited=%d, cold_bytes=%d, reopen_payload=%d)\n",
		out_path, sum_n.physical_trips, sum_e.physical_trips, sum_e.visited_count, cseal.file_bytes, cseal.reopen_payload_bytes)
}
