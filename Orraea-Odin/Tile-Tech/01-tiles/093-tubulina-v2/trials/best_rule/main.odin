// Tries all 65,536 local rules: how far does one flipped dimer spread? Prints the best ones and the rule of a001.
// score: mean number of differing dimers over ticks 8, 12, 16, 20, 24 and a set of random states.
package main

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import tb "../../../tubulina/src"
import tb2 "../../src"

Row :: struct { score, low: int, table: u16 }

measure :: proc(table: u16, seed: u64, states: int) -> Row {
	s, r := seed, Row{0, 832, table}
	for _ in 0..<states {
		a: tb.Lattice
		for &w in a { s += 0x9e37_79b9_7f4a_7c15; w = tb.mix(s, 0) }
		b := a
		s += 0x9e37_79b9_7f4a_7c15
		at := tb.mix(s, 0)
		b[(at >> 32) % 13] ~= 1 << (at & 63)
		for t in 1..=24 {
			tb2.rule_run(&a, table, 1)
			tb2.rule_run(&b, table, 1)
			if t >= 8 && t & 3 == 0 {
				d := tb.lattice_distance(&a, &b)
				r.score += d
				r.low = min(r.low, d) if t == 24 else r.low
			}
		}
	}
	return r
}

main :: proc() {
	part, _ := strconv.parse_int(os.args[1])
	rows: [dynamic]Row
	for table := part; table < 65536; table += 4 {
		r := measure(u16(table), 1, 2)
		if r.score > 5 * 2 * 200 { append(&rows, measure(u16(table), 2, 24)) }
	}
	slice.sort_by(rows[:], proc(a, b: Row) -> bool { return a.score > b.score })
	for &r in rows[:40] { r = measure(r.table, 3, 400) }
	slice.sort_by(rows[:40], proc(a, b: Row) -> bool { return a.score > b.score })
	for r in rows[:6] { fmt.printfln("%4x mean %d.%02d lowest after 24: %d products %4x", r.table, r.score / 2000, r.score % 2000 / 20, r.low, tb2.rule_products(r.table)) }
	if part == 0 { r := measure(tb2.RULE_A001, 3, 400); fmt.printfln("a001 %4x mean %d.%02d lowest %d", r.table, r.score / 2000, r.score % 2000 / 20, r.low) }
}
