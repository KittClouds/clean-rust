package main

import "core:fmt"
import "core:mem"
import "core:os"

SEED :: #config(SEED, 0x4C41_0200)

main :: proc() {
	if len(os.args) < 2 || len(os.args) > 3 || (len(os.args) == 3 && os.args[2] != "--timing") {
		fmt.eprintln("usage: labyrinthia2 OUT_DIR [--timing]")
		os.exit(2)
	}
	dir := os.args[1]
	if !os.exists(dir) && os.make_directory_all(dir) != nil {os.exit(2)}
	if len(os.args) == 3 {os.exit(run_timing(dir))}
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	code := run_gates(dir, &track)
	free_all(context.temp_allocator)
	leaks, bad := len(track.allocation_map), len(track.bad_free_array)
	if leaks != 0 || bad != 0 {code = 3}
	fmt.printfln("LEAKS=%d BAD_FREES=%d", leaks, bad)
	mem.tracking_allocator_destroy(&track)
	os.exit(code)
}
