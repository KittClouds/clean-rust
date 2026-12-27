package main

import "core:fmt"
import "core:os"
import "core:strconv"

// golden <gate> <size k> <seed>. Every gate prints lines of comma separated values, the first says what they are.
main :: proc() {
	k, seed := uint(6), u64(1)
	if len(os.args) > 2 { k, _ = strconv.parse_uint(os.args[2]) }
	if len(os.args) > 3 { seed, _ = strconv.parse_u64(os.args[3]) }
	if len(os.args) < 2 { fmt.println("golden every | ways | learn | thin | full | read | shadow | parent | life | price, size 5 to 10, seed"); return }
	switch os.args[1] {
	case "every": every()
	case "ways": ways(k, seed)
	case "learn": learn(k, seed)
	case "thin": book(k, seed, {.THIN})
	case "full": book(k, seed, {.FULL})
	case "read": read(k, seed)
	case "shadow": shadow(k, seed)
	case "parent": parent(seed)
	case "life": life(k, seed)
	case "price": price(k)
	}
}
