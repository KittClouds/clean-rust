// rent.exe once|again|thousand <first life> <lives> <seed>
package main

import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:strconv"

main :: proc() {
	arena: virtual.Arena
	if len(os.args) != 5 || virtual.arena_init_growing(&arena) != nil { fmt.eprintln("rent once|again|thousand <first life> <lives> <seed>"); os.exit(2) }
	context.allocator = virtual.arena_allocator(&arena)
	first, _ := strconv.parse_int(os.args[2]); n, _ := strconv.parse_int(os.args[3]); seed, _ := strconv.parse_int(os.args[4])
	part := one
	switch os.args[1] { case "again": part = rhythms; case "thousand": part = thousand }
	if part == thousand { fmt.println("life,check_up,asleep,harm,nights,wrong,lied") } else { fmt.print(HEAD); for i in 0 ..< AFTER / BIN { fmt.printf(",t%d,l%d,b%d", i, i, i) }; fmt.println() }
	for i in first ..< first + n { part(i, u64(seed) * 100000 + u64(i) * 7919) }
}
