package main

import "core:mem"
import "core:os"
import "core:strconv"

main :: proc() {
	a := strconv.parse_int(os.args[2]) or_else 0
	c := strconv.parse_int(os.args[3]) or_else 1
	seed := u64(strconv.parse_int(os.args[4]) or_else 1)
	room := make([]byte, 96 << 20)
	arena: mem.Arena
	mem.arena_init(&arena, room)
	context.allocator = mem.arena_allocator(&arena)
	switch os.args[1] { case "sleep": sleep(a, c, seed, 6); case "wide": sleep(a, c, seed, 7); case "beds": beds(c, seed) }
}
