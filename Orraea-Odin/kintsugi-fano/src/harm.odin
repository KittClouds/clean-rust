package kintsugi_fano

// Damage of all kinds, and the exact question which holes heal.

rand :: proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E3779B97F4A7C15
	z := s^
	z = (z ~ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ~ (z >> 27)) * 0x94D049BB133111EB
	return z ~ (z >> 31)
}
below :: #force_inline proc "contextless" (s: ^u64, n: int) -> int { return int((rand(s) >> 32) * u64(n) >> 32) }

Harm :: enum u8 {
	HOLE, // cells are lost
	SCRIBBLE, // every number is drawn anew
	BLANK, // everything zero
	STAMP, // all cells the same drawn numbers
	FOREIGN, // cut out of another whole sheet
	SHIFTED, // cut out of the same sheet, elsewhere
	COLOURS_ONLY, // one drawn colour painted over, the notes untouched
}

// `other` is needed for FOREIGN only. The square closes at the edges like the sheet.
hurt :: proc "contextless" (s: ^Sheet, how: Harm, x, y, w, h: int, r: ^u64, other: ^Sheet = nil) {
	before := s^
	drawn := draw_cell(r)
	for dy in 0 ..< h {
		for dx in 0 ..< w {
			i := (y + dy) % SIDE * SIDE + (x + dx) % SIDE
			switch how {
			case .HOLE:
				s[i] = LOST
			case .SCRIBBLE:
				s[i] = draw_cell(r)
			case .BLANK:
				s[i] = {}
			case .STAMP:
				s[i] = drawn
			case .FOREIGN:
				if other != nil { s[i] = other[i] }
			case .SHIFTED:
				s[i] = before[(y + dy + 3) % SIDE * SIDE + (x + dx + 5) % SIDE]
			case .COLOURS_ONLY:
				s[i].v[0], s[i].v[1], s[i].v[2] = drawn.v[0], drawn.v[1], drawn.v[2]
			}
		}
	}
}
@(private)
draw_cell :: proc "contextless" (r: ^u64) -> (c: Cell) {
	z := rand(r)
	for &v, i in c.v { v = u8(z >> uint(8 * i)) }
	return
}

// Can a family come back when these members are lost? If and only if the others do not all lie on one line, which means that
// their points still give all three colours.
comes_back :: proc "contextless" (gone: u8) -> bool {
	reach := u8(1) // sums that can be made of the points that are left, one bit each
	for i in 0 ..< MEMBERS {
		if gone >> uint(i) & 1 != 0 { continue }
		more := reach
		for s in u8(0) ..< 8 { if reach >> s & 1 != 0 { more |= 1 << (s ~ POINT[i]) } }
		reach = more
	}
	return reach == 0xFF
}

// Families that a w x h hole at the corner of the sheet leaves beyond repair, and the most members any family loses. The place
// of the hole does not matter, because all families are built alike and the sheet closes at the edges.
lost_families :: proc "contextless" (w, h: int) -> (bad, most: int) {
	for f in 0 ..< CELLS {
		gone: u8
		n := 0
		for i in 0 ..< MEMBERS { c := cell_of(f, i); if c % SIDE < w && c / SIDE < h { gone |= 1 << uint(i); n += 1 } }
		bad += int(!comes_back(gone))
		most = max(most, n)
	}
	return
}
