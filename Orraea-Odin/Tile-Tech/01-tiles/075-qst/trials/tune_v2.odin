package main

import qst "../src"
import v2 "../v2"
import "core:fmt"
import "core:os"
import "core:strconv"

// Tuning only: the gates never use these seeds. Argument: percentage of wrong signs.
main :: proc() {
	pct64, _ := strconv.parse_int(os.args[1])
	pct := u32(pct64)
	c: qst.Qst_Chain
	fmt.printf("{{\"noise\": %d", pct)
	for fixed, i in ([?]i16{8, 12, 16, 20, 24, 32, 48, 64, 96}) {
		a := v2.parity_tournament(16, 1, 0x7E57 + u64(pct), pct, 50, fixed, &c)
		b := v2.parity_tournament(64, 1, 0x7E58 + u64(pct), pct, 50, fixed, &c)
		d := v2.parity_tournament(256, 4, 0x7E59 + u64(pct), pct, 50, fixed, &c)
		if i == 0 {
			fmt.printf(", \"follow\": [%d, %d, %d], \"always\": [%d, %d, %d], \"leaky\": [%d, %d, %d], \"v1\": %d", a.v2.hits, b.v2.hits, d.v2.hits, a.always.hits, b.always.hits, d.always.hits, a.leaky.hits, b.leaky.hits, d.leaky.hits, a.v1.hits)
		}
		fmt.printf(", \"fixed_%d\": [%d, %d, %d]", fixed, a.v2_fixed.hits, b.v2_fixed.hits, d.v2_fixed.hits)
	}
	fmt.println("}")
}
