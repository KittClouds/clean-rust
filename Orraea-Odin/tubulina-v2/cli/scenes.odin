package main

import tb "../../tubulina/src"

next :: proc(s: ^u64) -> u64 {
	s^ += 0x9e37_79b9_7f4a_7c15
	return tb.mix(s^, 0)
}

draw :: proc(s: ^u64, below: int) -> int {
	return int(u128(next(s)) * u128(below) >> 64)
}

fill :: proc(l: ^tb.Lattice, s: ^u64) {
	for &w in l { w = next(s) }
}

random_lattice :: proc(seed: u64) -> (l: tb.Lattice) {
	s := seed
	fill(&l, &s)
	return l
}

// Two-way traffic as in trials/traffic: 12 Taus, 16 Kinesins near the soma, 16 Dyneins near the tip.
rush :: proc(s: ^u64) -> tb.Track {
	t, _ := tb.track_init(48 + draw(s, 17))
	for _ in 0..<12 { t.tau[draw(s, 13)] |= 1 << uint(1 + draw(s, t.tip_len - 1)) }
	for t.count < 16 { _ = tb.motor_add(&t, .KINESIN, draw(s, 13), draw(s, 16)) }
	for t.count < 32 { _ = tb.motor_add(&t, .DYNEIN, draw(s, 13), t.tip_len - 1 - draw(s, 16)) }
	return t
}
