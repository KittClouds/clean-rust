package theseus

// What running the healing rule comes to for a cell whose rule is intact and most of whose neighbours are too, worked out
// directly. It changes nothing in the outcome, only the time it takes: `slow` runs give the same digest. Returns false, with
// nothing changed, if the cell has to be run instruction by instruction.
shortcut :: proc(m: ^Machine, i: int, dice, key: u64) -> bool {
	place, cell := i / m.area, i % m.area
	x0, y0 := cell % m.side, cell / m.side
	Told :: struct {
		at:  int,
		bad: bool,
	}
	at: [32]int // cell of the sheet, in the order they are asked
	self := &m.cells[i]
	for n in 0 ..< 32 {
		k := uint(31 - n + int(dice & 31)) & 31
		b := u8(self[ASKS + k / 8] >> (8 * (k % 8)))
		x := x0 + int(i8(b << 4) >> 4)
		y := y0 + int(i8(b) >> 4)
		if x < 0 do x += m.side
		else if x >= m.side do x -= m.side
		if y < 0 do y += m.side
		else if y >= m.side do y -= m.side
		at[n] = y * m.side + x
	}
	ask :: #force_inline proc(m: ^Machine, i: int, at: ^[32]int, place: int, key: u64) -> (told: [32]Told) {
		for a, n in at {
			told[n].at = place * m.area + a
			told[n].bad = told[n].at != i && wire_fails(m, told[n].at, key)
		}
		return
	}
	own := ask(m, i, &at, place, key)
	odd: [32]Told
	odds := 0
	for t in own do if t.bad || !m.clean[t.at] {
		odd[odds] = t
		odds += 1
	}
	if odds > 15 do return false
	word :: #force_inline proc(m: ^Machine, t: Told, w: int, key: u64) -> u64 {
		x := m.cells[t.at][w]
		return lie(m, t.at, w, x, key ~ u64(t.at)) if t.bad else x
	}
	before := ask(m, i, &at, max(place - 1, 0), key)
	after := ask(m, i, &at, min(place + 1, m.places - 1), key)
	sick := i // itself: nobody
	best := u64(0)
	for w := WORDS - 1; w >= RING; w -= 1 {
		from := &own
		if w >= AFTER do from = &after
		else if w >= BEFORE do from = &before
		said: [32]u64 = ---
		for t, n in from do said[n] = word(m, t, RING + w % 4, key)
		lead := 0
		for s in said {
			best = s if lead == 0 else best
			lead += 1 if s == best else -1
		}
		n := 0
		for s, k in said {
			if s == best do n += 1
			else if w < BEFORE && s >> 6 == best >> 6 do sick = from[k].at
		}
		if n < 17 && w >= BEFORE do best = 0
		if n >= 17 || w >= BEFORE do self[w] = best
	}
	// the last one to disagree on the lowest word of the rule that anyone disagrees on
	found := false
	for w in 0 ..< RING {
		for t in odd[:odds] do if word(m, t, w, key) != m.dna[w] do found, sick = true, t.at
		if found do break
	}
	for p := 3; p >= 0; p -= 1 {
		x, y, z := self[RING + p], self[BEFORE + p], self[AFTER + p ~ 2]
		t := x >> 6
		if z >> 6 + 2 != t || y >> 6 != t do continue
		v := table_byte(m, x & 15 | y & 48)
		self[RING + (t + 1) & 3] = (t + 1) << 6 | u64(v)
	}
	if sick != i do for w := WORDS - 1; w >= 0; w -= 1 do deliver(m, sick, w, self[w], key)
	return true
}

table_byte :: #force_inline proc(m: ^Machine, k: u64) -> u8 { return u8(m.dna[TABLE + k / 8] >> (8 * (k % 8))) }
