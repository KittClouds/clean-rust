package kintsugi

// A picture on an endless plane of empty cells. A cell is empty (0) or in one of `states` states and sees its eight
// neighbours, nothing else. An empty cell that knows what it must be becomes that; no cell ever changes otherwise.

SIDE :: 20
WIDE :: SIDE + 2 // with one ring of outside cells, the only empty ones that ever see anything
ROOM :: WIDE * WIDE
WORDS :: (ROOM + 63) / 64

Plane :: [ROOM]u8 // row by row; the ring is row and column 0 and the last ones in use

Picture :: struct {
	w, h:   int,
	states: int, // 1..states are in use, at most 255
	cells:  Plane,
}

// Neighbours clockwise from north.
@(rodata)
AROUND := [8]int{-WIDE, 1 - WIDE, 1, 1 + WIDE, WIDE, WIDE - 1, -1, -1 - WIDE}

at :: proc "contextless" (x, y: int) -> int { return (y + 1) * WIDE + x + 1 }

Places :: [WORDS]u64

// Where in the picture and its ring each state is seen in each direction, and where it is.
Atlas :: struct {
	seen: [8][256]Places,
	home: [256]Places,
}

put :: #force_inline proc "contextless" (s: ^Places, i: int) { s[i >> 6] |= 1 << uint(i & 63) }

map_out :: proc "contextless" (a: ^Atlas, p: ^Picture) {
	for d in 0 ..< 8 { for s in 0 ..= p.states { a.seen[d][s] = {} } }
	for s in 0 ..= p.states { a.home[s] = {} }
	for y in -1 ..= p.h {
		for x in -1 ..= p.w {
			i := at(x, y)
			put(&a.home[p.cells[i]], i)
			for step, d in AROUND {
				xx, yy := x + DX[d], y + DY[d]
				if xx < 0 || yy < 0 || xx >= p.w || yy >= p.h { continue }
				put(&a.seen[d][p.cells[i + step]], i)
			}
		}
	}
}

@(rodata)
DX := [8]int{0, 1, 1, 1, 0, -1, -1, -1}
@(rodata)
DY := [8]int{-1, -1, 0, 1, 1, 1, 0, -1}

// What an empty cell with these neighbours must be if they are right, or 0 if that is not certain.
certain :: proc "contextless" (a: ^Atlas, around: [8]u8, states: int) -> u8 {
	could: Places
	any := false
	for s, d in around {
		if s == 0 { continue }
		if !any { could = a.seen[d][s]; any = true } else { could &= a.seen[d][s] }
	}
	if !any || could == {} { return 0 }
	first := 0
	for w, i in could { if w != 0 { first = i; break } }
	low := could[first] & -could[first]
	for s in 1 ..= states {
		if a.home[s][first] & low == 0 { continue }
		return u8(s) if could &~ a.home[s] == {} else 0
	}
	return 0
}
