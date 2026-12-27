package main

import "core:mem"
import "core:os"
import "core:strconv"

main :: proc() {
	from := strconv.parse_int(os.args[2]) or_else 0
	n := strconv.parse_int(os.args[3]) or_else 1
	seed := u64(strconv.parse_int(os.args[4]) or_else 1)
	room := make([]byte, 64 << 20)
	arena: mem.Arena
	mem.arena_init(&arena, room)
	context.allocator = mem.arena_allocator(&arena)
	switch os.args[1] {
	case "maps": maps(n, seed)
	case "lives": lives(from, n, seed)
	}
}
