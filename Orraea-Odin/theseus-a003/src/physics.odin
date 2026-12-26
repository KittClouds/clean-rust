// The physics: all that is fixed. A cell is 48 words of memory. When it wakes, sixteen ordinary instructions are carried out on
// that memory, starting at word 0. There is no instruction to vote, to heal, to copy a body, to count steps or to compute
// anything, and nothing here knows which program is right. What a cell does is what its memory says, broken or not.
package theseus

WORDS :: 48
BUDGET :: 40_000 // instructions a cell can carry out before it falls asleep again

Body :: [WORDS]u64

Op :: enum u8 {
	Rest, // fall asleep
	Set, // a = the number in the low byte
	Inc, // a += the low byte, -128 to 127
	Get, // a = word b of cell c
	Put, // word b of cell c = a
	Byte, // a = byte b + c of the own body
	Add,
	Sub,
	And,
	Or,
	Xor,
	Shr, // a = b shifted by the number c
	Shl,
	Less, // a = 1 if b < c, else 0
	Jz, // if a is 0, go on as many instructions further as the low byte says, -128 to 127
	Jnz,
}

// Where a register points when it names a cell: dx and dy in four bits each, -8 to 7, then two bits for the sheet: own, the one
// before, the one after, own. All zero is the cell itself, which it reaches without a wire.
cell_at :: #force_inline proc(m: ^Machine, i: int, who: u64) -> int {
	place, cell := i / m.area, i % m.area
	x := (cell % m.side + int(i8(u8(who) << 4) >> 4) + m.side) % m.side
	y := (cell / m.side + int(i8(u8(who)) >> 4) + m.side) % m.side
	switch who >> 8 & 3 {
	case 1: place = max(place - 1, 0)
	case 2: place = min(place + 1, m.places - 1)
	}
	return place * m.area + y * m.side + x
}

// One waking. Reads go over wires that may lie; `key` decides which. A cell has one hand (`hands` can give all cells more): the
// first other cell it writes to is the only one it can write to before it sleeps again.
run_body :: proc(m: ^Machine, i: int, dice, key: u64) -> (spent: int) {
	r: [16]u64
	r[15] = dice
	pc := 0
	held: [8]int // the cells its hands are on
	used := 0
	self := &m.cells[i]
	for spent = 0; spent < BUDGET; spent += 1 {
		code := u16(self[pc / 4] >> uint(16 * (pc % 4)))
		pc = (pc + 1) % (4 * WORDS)
		op, a, b, c := Op(code >> 12), code >> 8 & 15, code >> 4 & 15, code & 15
		switch op {
		case .Rest: return
		case .Set: r[a] = u64(code & 255)
		case .Inc: r[a] += u64(i64(i8(code & 255)))
		case .Get:
			w := r[b]
			if w >= WORDS {
				r[a] = 0
				continue
			}
			at := cell_at(m, i, r[c])
			r[a] = m.cells[at][w] if at == i else heard(m, at, int(w), key)
		case .Put:
			w := r[b]
			if w >= WORDS do continue
			at := cell_at(m, i, r[c])
			if at == i {
				self[w] = r[a]
				continue
			}
			on := false
			for h in held[:used] do if h == at do on = true
			if !on {
				if used == m.hands do continue
				held[used] = at
				used += 1
			}
			deliver(m, at, int(w), r[a], key)
		case .Byte:
			w := r[b] + r[c]
			r[a] = self[w / 8] >> (8 * (w % 8)) & 255 if w < 8 * WORDS else 0
		case .Add: r[a] = r[b] + r[c]
		case .Sub: r[a] = r[b] - r[c]
		case .And: r[a] = r[b] & r[c]
		case .Or: r[a] = r[b] | r[c]
		case .Xor: r[a] = r[b] ~ r[c]
		case .Shr: r[a] = r[b] >> uint(c)
		case .Shl: r[a] = r[b] << uint(c)
		case .Less: r[a] = 1 if r[b] < r[c] else 0
		case .Jz: if r[a] == 0 do pc = (pc + int(i8(code & 255)) + 4 * WORDS) % (4 * WORDS)
		case .Jnz: if r[a] != 0 do pc = (pc + int(i8(code & 255)) + 4 * WORDS) % (4 * WORDS)
		}
	}
	return
}
