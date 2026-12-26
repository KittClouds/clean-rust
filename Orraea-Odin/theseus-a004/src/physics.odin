// The physics: all that is fixed. A cell is 48 words of memory. When it wakes, sixteen ordinary instructions are carried out on
// that memory, starting at word 0. There is no instruction to vote, to heal, to copy a body, to count steps or to compute
// anything, and nothing here knows which program is right. What a cell does is what its memory says, broken or not.
package theseus

WORDS :: 48
BUDGET :: 200_000 // instructions a cell can carry out before it falls asleep again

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

// A cell has a few hands, all cells equally many: once each is on another cell, it can write to no further one before it sleeps.
Hands :: struct {
	on:   [64]int, // the cells they are on
	used: int,
}

// False if the cell needs another hand and has none left.
lay_hand :: #force_inline proc(m: ^Machine, h: ^Hands, at: int) -> bool {
	for c in h.on[:h.used] do if c == at do return true
	if h.used == m.hands do return false
	h.on[h.used] = at
	h.used += 1
	return true
}

// One waking. Reads go over wires that may lie; `key` decides which.
run_body :: proc(m: ^Machine, i: int, dice, key: u64, budget := BUDGET) -> (spent: int) {
	r: [16]u64
	r[15] = dice
	pc := 0
	h: Hands
	self := &m.cells[i]
	// Only to save time: a cell that is back in a state it was in before, with nothing written since that changed anything, will
	// go round until it falls asleep. It is compared with its state at steps 1, 2, 4, 8 and so on.
	old_r: [16]u64
	old_pc, compare_at := -1, 1
	for spent = 0; spent < budget; spent += 1 {
		if pc == old_pc && r == old_r do return budget
		if spent == compare_at do old_r, old_pc, compare_at = r, pc, 2 * compare_at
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
			changed := at == i && self[w] != r[a]
			if at == i do self[w] = r[a]
			else {
				used := h.used
				if lay_hand(m, &h, at) do changed = deliver(m, at, int(w), r[a], key) || h.used > used
			}
			if changed do old_pc = -1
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
