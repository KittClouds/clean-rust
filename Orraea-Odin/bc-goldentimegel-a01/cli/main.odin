// nest price | heal | ways | life  nest(0..3) seed [part 0..3]        nest flat - seed part
package main

import "core:os"
import "core:strconv"

main :: proc() {
	nests := [][]uint{{5, 3}, {5, 4}, {5, 5}, {3, 3, 3}}
	ks := nests[strconv.parse_int(os.args[2]) or_else 0]
	seed := u64(strconv.parse_int(os.args[3]) or_else 1)
	part := (strconv.parse_int(os.args[4]) or_else 0) if len(os.args) > 4 else 0
	switch os.args[1] {
	case "price": price(ks, seed)
	case "heal": heal(ks, seed, part)
	case "flat": flat(seed, part)
	case "ways": ways(ks, seed)
	case "life": life(ks, seed)
	}
}
