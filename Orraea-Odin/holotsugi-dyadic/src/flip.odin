package dyadic

// Wrong cells mended by vote, on sheets of any size (one byte per cell, so sheets beyond 1,024 cells work too).
//
// Every cell counts the laws it is in that are broken. A cell where more than half of its laws are broken turns over; all such
// cells turn at once. If none qualifies but some law is still broken, the cells with the most broken laws turn. This repeats
// until no law is broken (the sheet is sound) or the rounds run out (the cells give up). A sound sheet can still be the wrong
// one: that is a silent failure, and it is counted apart from giving up.

MAX_ROUNDS :: 100

Flipper :: struct {
	L:      ^Laws,
	broken: []u8, // per law
	votes:  []u8, // per cell
}

make_flipper :: proc(L: ^Laws, n: int) -> (f: Flipper) {
	f.L = L
	f.broken = make([]u8, len(L.law))
	f.votes = make([]u8, n)
	return
}

free_flipper :: proc(f: ^Flipper) {
	delete(f.broken)
	delete(f.votes)
}

// Mends the sheet in place. Returns whether it ended sound and how many rounds it took.
vote :: proc(f: ^Flipper, cells: []u8) -> (sound: bool, rounds: int) {
	L := f.L
	for round in 0 ..< MAX_ROUNDS {
		any := false
		for law, i in L.law {
			v := u8(0)
			for c in law { if c >= 0 { v ~= cells[c] } }
			f.broken[i] = v
			if v != 0 { any = true }
		}
		if !any { return true, round }
		most := u8(0)
		turned := false
		for c in 0 ..< len(cells) {
			n := u8(0)
			for j in L.member[L.start[c]:L.start[c + 1]] { n += f.broken[j] }
			f.votes[c] = n
			most = max(most, n)
			if 2 * int(n) > int(L.start[c + 1] - L.start[c]) { turned = true }
		}
		for c in 0 ..< len(cells) {
			deg := int(L.start[c + 1] - L.start[c])
			hit := 2 * int(f.votes[c]) > deg if turned else f.votes[c] == most
			if hit { cells[c] ~= 1 }
		}
	}
	return false, MAX_ROUNDS
}

// A legal sheet of any size whose every first row comes back (w a power of two and h a multiple of w/2): rule 150 from a
// random first row. Returns false if the first row did not come back.
sow_big :: proc(r: ^Rng, w, h: int, cells: []u8) -> bool {
	for x in 0 ..< w { cells[x] = u8(next(r) >> 63) }
	for y in 1 ..= h {
		for x in 0 ..< w {
			v := cells[(x - 1) %% w + w * (y - 1)] ~ cells[x + w * (y - 1)] ~ cells[(x + 1) %% w + w * (y - 1)]
			if y == h {
				if v != cells[x] { return false }
			} else {
				cells[x + w * y] = v
			}
		}
	}
	return true
}

// The sheet grown from one lit cell: on the doubling family its weight is the distance up to 32 x 16 (an upper bound beyond).
seed_sheet :: proc(w, h: int, cells: []u8) -> bool {
	for x in 0 ..< w { cells[x] = 0 }
	cells[0] = 1
	for y in 1 ..= h {
		for x in 0 ..< w {
			v := cells[(x - 1) %% w + w * (y - 1)] ~ cells[x + w * (y - 1)] ~ cells[(x + 1) %% w + w * (y - 1)]
			if y == h {
				if v != cells[x] { return false }
			} else {
				cells[x + w * y] = v
			}
		}
	}
	return true
}

breaks_any :: proc "contextless" (L: ^Laws, cells: []u8) -> bool {
	for law in L.law {
		v := u8(0)
		for c in law { if c >= 0 { v ~= cells[c] } }
		if v != 0 { return true }
	}
	return false
}
