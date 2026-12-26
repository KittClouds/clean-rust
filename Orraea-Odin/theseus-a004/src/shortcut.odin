package theseus

// What running the healing rule comes to for a cell whose rule is intact and most of whose neighbours are too, worked out
// directly. It changes nothing in the outcome, only the time it takes: `slow` runs give the same digest. Returns false, with
// nothing changed, if the cell has to be run instruction by instruction.
shortcut :: proc(m: ^Machine, i: int, key: u64) -> bool {
	place, cell := i / m.area, i % m.area
	x0, y0 := cell % m.side, cell / m.side
	at: [32]int // cell of the sheet, in the order they are asked
	self := &m.cells[i]
	h: Hands
	for n in 0 ..< 32 {
		k := uint(31 - n)
		b := u8(self[ASKS + k / 8] >> (8 * (k % 8)))
		x := x0 + int(i8(b << 4) >> 4)
		y := y0 + int(i8(b) >> 4)
		if x < 0 do x += m.side
		else if x >= m.side do x -= m.side
		if y < 0 do y += m.side
		else if y >= m.side do y -= m.side
		at[n] = y * m.side + x
	}
	own := ask(m, i, &at, place, key)
	odd: [32]Told
	odds := 0
	for t in own do if t.bad || !m.clean[t.at] {
		odd[odds] = t
		odds += 1
	}
	if odds > 15 do return false
	before := ask(m, i, &at, max(place - 1, 0), key)
	after := ask(m, i, &at, min(place + 1, m.places - 1), key)
	told: [4][32]u64 // what each says about its own four values
	for w := WORDS - 1; w >= RING; w -= 1 {
		p := w % 4
		if p == 3 {
			from := &own
			if w >= AFTER do from = &after
			else if w >= BEFORE do from = &before
			for t, n in from do hear(m, &told, t, n, key)
		}
		said := &told[p]
		best, n := u64(0), 0
		for x in said[:16] { // if 17 agree, one of them is among any 16
			best, n = x, 0
			for y in said do n += int(x == y)
			if n >= 17 do break
		}
		if n < 17 do continue
		self[w] = best
		if n == 32 || w >= BEFORE do continue
		for t, k in own do if said[k] != best && said[k] >> 6 == best >> 6 {
			give(m, i, t, key, &h)
			hear(m, &told, t, k, key)
		}
	}
	// of the rule more than half have the same, so only the odd ones can disagree
	for w := RING - 1; w >= 0; w -= 1 do for t in odd[:odds] do if says(m, t, w, key) != m.dna[w] do give(m, i, t, key, &h)
	for p := 3; p >= 0; p -= 1 {
		x, y, z := self[RING + p], self[BEFORE + p], self[AFTER + p ~ 2]
		t := x >> 6
		if z >> 6 + 2 != t || y >> 6 != t do continue
		v := table_byte(m, x & 15 | y & 48)
		self[RING + (t + 1) & 3] = (t + 1) << 6 | u64(v)
	}
	return true
}

@(private = "file")
Told :: struct {
	at:  int,
	bad: bool, // the wire to it fails
}

@(private = "file")
ask :: #force_inline proc(m: ^Machine, i: int, at: ^[32]int, place: int, key: u64) -> (told: [32]Told) {
	for a, n in at {
		told[n].at = place * m.area + a
		told[n].bad = told[n].at != i && wire_fails(m, told[n].at, key)
	}
	return
}

@(private = "file")
says :: #force_inline proc(m: ^Machine, t: Told, w: int, key: u64) -> u64 {
	x := m.cells[t.at][w]
	return lie(m, t.at, w, x, key ~ u64(t.at)) if t.bad else x
}

@(private = "file")
hear :: #force_inline proc(m: ^Machine, told: ^[4][32]u64, t: Told, n: int, key: u64) {
	if t.bad do for &row, p in told do row[n] = says(m, t, RING + p, key)
	else do for &row, p in told do row[n] = m.cells[t.at][RING + p]
}

@(private = "file")
give :: proc(m: ^Machine, i: int, t: Told, key: u64, h: ^Hands) {
	if t.at == i do return // a cell asks itself too, and its body is already its own
	used := h.used
	if !lay_hand(m, h, t.at) || m.speed[t.at] == 0 do return // dead cells take nothing
	if t.bad && used == h.used && m.harm != .Hasty && m.harm != .Late do return // the same lies once more
	for w := WORDS - 1; w >= 0; w -= 1 do deliver(m, t.at, w, m.cells[i][w], key)
}

table_byte :: #force_inline proc(m: ^Machine, k: u64) -> u8 { return u8(m.dna[TABLE + k / 8] >> (8 * (k % 8))) }
