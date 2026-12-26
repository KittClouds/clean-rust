package main

import "core:fmt"
import "core:mem"
import "core:os"

USAGE :: "usage: kintsugi OUT_DIR [--quick | --timing | --byte-flip | --tamper-sweep]"

main :: proc() {
	if len(os.args) < 2 || len(os.args) > 3 {
		fmt.eprintln(USAGE)
		os.exit(2)
	}
	dir, mode := os.args[1], os.args[2] if len(os.args) == 3 else ""
	if !os.exists(dir) && os.make_directory_all(dir) != nil { os.exit(2) }
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	code := 2
	switch mode {
	case "", "--quick": // quick: no holes by the million, fewer random ones
		code = run_gates(dir, &track, mode != "")
	case "--timing":
		code = run_timing(dir)
	case "--byte-flip":
		code = byte_flip(dir)
	case "--tamper-sweep":
		code = tamper_sweep()
	case:
		fmt.eprintln(USAGE)
	}
	free_all(context.temp_allocator)
	if len(track.allocation_map) != 0 || len(track.bad_free_array) != 0 {
		fmt.printfln("LEAKS=%d BAD_FREES=%d", len(track.allocation_map), len(track.bad_free_array))
		code = 3
	}
	os.exit(code)
}
