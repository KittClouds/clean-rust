package kintsugi_fano

Cell :: struct {
	v:    [MEMBERS]u8, // red, green, blue, four notes, each of another family
	gone: u8, // members that are lost, one bit each; a lost member reads zero
}
#assert(size_of(Cell) == 8)

Sheet :: [CELLS]Cell
Picture :: [CELLS][COLOURS]u8

LOST :: Cell{gone = ALL}

// Any picture at all; the notes follow.
draw :: proc "contextless" (p: ^Picture, s: ^Sheet) {
	for f in 0 ..< CELLS {
		c: [COLOURS]u8
		for &x, i in c { x = p[cell_of(f, i)][i] }
		for i in 0 ..< MEMBERS { s[cell_of(f, i)].v[i] = member(c, i) }
	}
	for &c in s { c.gone = 0 }
}

@(private)
member :: #force_inline proc "contextless" (c: [COLOURS]u8, i: int) -> (v: u8) {
	for x, b in c { if POINT[i] >> uint(b) & 1 != 0 { v ~= x } }
	return
}

// A new colour with the notes that go with it. Without the notes the others would take it for damage and undo it.
// The families concerned must be whole; otherwise nothing changes.
paint :: proc "contextless" (s: ^Sheet, cell: int, colour: [COLOURS]u8) -> bool {
	if cell < 0 || cell >= CELLS { return false }
	for i in 0 ..< COLOURS { if !whole(s, family_of(cell, i)) { return false } }
	for i in 0 ..< COLOURS {
		change := s[cell].v[i] ~ colour[i]
		f := family_of(cell, i)
		for j in 0 ..< MEMBERS { if POINT[j] >> uint(i) & 1 != 0 { s[cell_of(f, j)].v[j] ~= change } }
	}
	return true
}

// No lost member and every line adds up.
whole :: proc "contextless" (s: ^Sheet, family: int) -> bool {
	v, gone := gather(s, family)
	_, broken := lines_of(v, gone)
	return gone == 0 && broken == 0
}
sound :: proc "contextless" (s: ^Sheet) -> bool {
	for f in 0 ..< CELLS { if !whole(s, f) { return false } }
	return true
}
