package kintsugi_fano

// Healing in beats, all cells at the same time. In a doubt beat every cell looks at its seven numbers. A number is denied if some of
// its lines are broken and none adds up, and confirmed if one adds up. When more numbers are denied than confirmed, by at least
// the bar, the cell takes itself for wrong and forgets everything. The bar falls 7, 5, 3, 1, so the worst go first and stop
// spoiling the lines of the others. In the mending beat every number becomes what most of its lines and itself say; it stays as it
// is when that is not clear.

BARS := [4]int{7, 5, 3, 1}
ROUNDS :: 12

@(private)
gather :: #force_inline proc "contextless" (s: ^Sheet, family: int) -> (v: [MEMBERS]u8, gone: u8) {
	for i in 0 ..< MEMBERS {
		c := &s[cell_of(family, i)]
		v[i] = c.v[i]
		gone |= c.gone & (1 << uint(i))
	}
	return
}

@(private)
lines_of :: #force_inline proc "contextless" (v: [MEMBERS]u8, gone: u8) -> (hold, broken: u8) {
	for l in 0 ..< MEMBERS {
		m := line(l)
		if (gone >> uint(m[0]) | gone >> uint(m[1]) | gone >> uint(m[2])) & 1 != 0 { continue }
		if v[m[0]] ~ v[m[1]] ~ v[m[2]] == 0 { hold |= 1 << uint(l) } else { broken |= 1 << uint(l) }
	}
	return
}

// One doubt beat; the number of cells that gave up.
doubt :: proc "contextless" (s: ^Sheet, bar: int) -> (gave_up: int) {
	against: [CELLS]i8 // denied less confirmed
	for f in 0 ..< CELLS {
		v, gone := gather(s, f)
		hold, broken := lines_of(v, gone)
		confirmed := touched(hold)
		denied := touched(broken) &~ confirmed
		for i in 0 ..< MEMBERS { against[cell_of(f, i)] += i8(denied >> uint(i) & 1) - i8(confirmed >> uint(i) & 1) }
	}
	for a, i in against { if int(a) >= bar { s[i] = LOST; gave_up += 1 } }
	return
}

// One mending beat; the number of members that changed.
mend :: proc "contextless" (s: ^Sheet) -> (changed: int) {
	for f in 0 ..< CELLS { // a family reads and writes its own members only, so the order of the families does not matter
		v, gone := gather(s, f)
		if gone == 0 { if _, broken := lines_of(v, gone); broken == 0 { continue } }
		for i in 0 ..< MEMBERS {
			now, clear := vote(v, gone, i)
			if !clear { continue }
			c := &s[cell_of(f, i)]
			c.v[i] = now
			c.gone &~= 1 << uint(i)
			changed += 1
		}
	}
	return
}

// What member i should become, if that is clear and it is not so already.
vote :: proc "contextless" (v: [MEMBERS]u8, gone: u8, i: int) -> (now: u8, clear: bool) {
	OTHERS := [3][2]int{{1, 3}, {6, 2}, {4, 5}} // the lines through i, seen from i
	said: [4]u8
	n := 0
	here := gone >> uint(i) & 1 == 0
	if here { said[0] = v[i]; n = 1 }
	for o in OTHERS {
		a, b := (i + o[0]) % MEMBERS, (i + o[1]) % MEMBERS
		if (gone >> uint(a) | gone >> uint(b)) & 1 == 0 { said[n] = v[a] ~ v[b]; n += 1 }
	}
	most, own := 0, 0
	for x, k in said[:n] {
		same := 0
		for y in said[:n] { same += int(x == y) }
		if k == 0 { own = same }
		if same > most { most = same; now = x; clear = true } else if same == most && x != now { clear = false }
	}
	if here && own == most { clear = false }
	return
}

End :: enum u8 {
	WHOLE, // every family adds up
	OPEN, // at rest, but something is lost or in doubt
}

// Beats until nothing changes any more. WHOLE says that the law holds everywhere, not that it is the old picture: damage that is
// large enough and fits together can be mended into something else.
heal :: proc "contextless" (s: ^Sheet) -> (end: End, rounds: int) {
	for rounds < ROUNDS {
		moved := 0
		for bar in BARS { moved += doubt(s, bar) }
		moved += mend(s)
		if moved == 0 { break }
		rounds += 1
	}
	return .WHOLE if sound(s) else .OPEN, rounds
}
