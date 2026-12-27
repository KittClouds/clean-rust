// Homes: one byte in every small gel that says how much old road lies about there.
//
// The byte is TwinTsugi's (twintsugi-beam-a001), bit for bit: a word of three bits, three bits that repair any one of these six, and two for doubt.
// Its answer to old words is that it has no room for them. A home knows one word, and whoever tells it something else three times in a row has changed it.
// What says something else once or twice was only noise.
//
// The word is how much road there is for every letter that comes by: 0 is a busy road, 4 a lane of one pair, 7 a road that nobody walks. The old words of a
// tissue are its roads. Who has most of them gets most tickets in the lottery for the next dream.
package dream

import g "../../bc-goldentimegel-a00/src"

Home :: distinct u8
home_of :: proc "contextless" (word, doubt: u8) -> Home { d := word & 7; a, b, c := d & 1, d >> 1 & 1, d >> 2; return Home(d | (a ~ b) << 3 | (a ~ c) << 4 | (b ~ c) << 5 | doubt << 6) }
// The word, mended. sure is false when two bits are wrong and that can be seen
word :: proc "contextless" (h: Home) -> (v: u8, sure: bool) {
	x := u8(h)
	a, b, c := x & 1, x >> 1 & 1, x >> 2 & 1
	switch (x >> 3 & 1 ~ a ~ b) | (x >> 4 & 1 ~ a ~ c) << 1 | (x >> 5 & 1 ~ b ~ c) << 2 {
	case 3: x ~= 1
	case 5: x ~= 2
	case 6: x ~= 4
	case 7: return x & 7, false
	}
	return x & 7, true
}
tell :: proc "contextless" (h: ^Home, news: u8) {
	v, sure := word(h^)
	doubt := u8(h^) >> 6
	if sure && v == news & 7 { h^ = home_of(v, 0) } else if doubt >= 2 { h^ = home_of(news, 0) } else if sure { h^ = home_of(v, doubt + 1) } else { h^ = Home(u8(h^) & 63 | (doubt + 1) << 6) }
}
WINDOW :: 128 // ticks between two words
// passed: for every small gel, how many steps letters took there since the last time
listen :: proc "contextless" (d: ^Dreamer, passed: []i32) {
	for p in 0 ..< d.t.total { u := &d.b.used[d.flat[p]]; passed[p >> d.t.shift[1]] += i32(u[0]) + i32(u[1]) + i32(u[2]) + i32(u[3]) }
}
speak :: proc "contextless" (d: ^Dreamer, passed: []i32, homes: []Home) {
	small := 1 << d.t.shift[1]
	for &h, gel in homes {
		road := i32(0)
		for p in gel * small ..< (gel + 1) * small { a := anatomy(d, p); road += i32(a & 1) + i32(a >> 1) }
		v := u8(0)
		for ; v < 7 && road << 4 >= passed[gel] * i32(v + 1) && road > 0; v += 1 {}
		tell(&h, v)
		passed[gel] = 0
	}
}
// Could the others wake them? All thin gels across have lost the same places, so one of them answers for all.
can_wake :: proc "contextless" (d: ^Dreamer, who: []bool) -> bool {
	b := &d.t.book[1]
	for &c in b.cells { c = 0 }
	for x in 0 ..< b.size.n { d.w.lost[x] = 1 << uint(b.rungs) - 1 if who[x] else 0 }
	return g.mend(b, d.w.lost[:b.size.n], &d.w.fibre).whole
}
// Who dreams tonight? At most `count`, drawn by lot, with one ticket for everybody or with as many as the home says and its square. Nobody falls asleep whom the others could not wake.
fall_asleep :: proc "contextless" (d: ^Dreamer, homes: []Home, by_word: bool, count: int, dice: ^u64, who: []bool) -> (asleep: int) {
	for &x in who { x = false }
	gels := d.t.book[1].size.n
	refused: [8]u64
	for asleep < count {
		all := u32(0)
		ticket :: proc "contextless" (h: Home, by_word: bool) -> u32 { if !by_word { return 1 }; v, _ := word(h); return u32(v) * u32(v) }
		for x in 0 ..< gels { if !who[x] && refused[x >> 6] >> uint(x & 63) & 1 == 0 { all += ticket(homes[x], by_word) } }
		if all == 0 { return }
		dice^ = dice^ * 6364136223846793005 + 1442695040888963407
		draw := u32(dice^ >> 32 * u64(all) >> 32)
		for x in 0 ..< gels {
			if who[x] || refused[x >> 6] >> uint(x & 63) & 1 != 0 { continue }
			w := ticket(homes[x], by_word)
			if draw >= w { draw -= w; continue }
			who[x] = true
			if can_wake(d, who) { asleep += 1 } else { who[x] = false; refused[x >> 6] |= 1 << uint(x & 63) }
			break
		}
	}
	return
}
