package main

import "core:fmt"
import "core:os"
import bn "../../src"

// Tiny fast BLAKE3-256 CLI helper used by offline compile_ubrt01.py.
// Zero Python is used at Odin runtime.
main :: proc() {
	if len(os.args) != 2 {
		fmt.eprintln("usage: b3sum <path>")
		os.exit(2)
	}
	data, err := os.read_entire_file_from_path(os.args[1], context.allocator)
	if err != nil {
		fmt.eprintf("read failed: %v\n", err)
		os.exit(1)
	}
	defer delete(data)
	d := bn.blake3_sum_256(data)
	hb: [64]u8
	fmt.println(bn.blake3_to_hex(d, &hb))
}
