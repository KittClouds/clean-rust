// A sheet of cells that together store one qubit, and between the cells the tiles: tiny computers that mend it. Nobody sees the
// whole sheet. A tile sees whether its own cells are odd or even, and the memory of the eight tiles around it.
//
// This file is the physics, all that is fixed. When a tile wakes, sixteen ordinary instructions are carried out on its own
// memory, starting at word 0. Nothing here knows what healing, a light, a distance, a vote or the right program is. A
// tile does what its memory says, broken or not.
package ariadne

MAX_D :: 17
SPAN :: MAX_D + 1 // tiles sit on the corners of the cells: rows and columns 0..d
WORDS :: 128
BUDGET :: 6000 // instructions a tile can carry out before it falls asleep again

Body :: [WORDS]u16
Kind :: enum u8 {FLIP, PHASE} // what a tile sees and can undo: X or Z

Op :: enum u8 {
	Rest, // fall asleep
	Set, // a = the number in the low byte
	Inc, // a += the low byte, -128 to 127
	Get, // a = word b of the tile at c
	Put, // word b of the tile at c = a
	Look, // a = 1 if the own cells are odd, else 0
	Turn, // turn the own cell that lies towards a
	Add, // a = b + c
	Sub,
	And,
	Or,
	Xor,
	Shr, // a = b shifted by c
	Less, // a = 1 if b < c, else 0
	Jz, // if a is 0, go on as many instructions further as the low byte says, -128 to 127
	Jnz,
}

Rates :: struct { // all of a million
	cell: u32, // a cell is hit by X, Y or Z, for each waking of a tile; one hit falls on one random cell
	look: u32, // a look at the cells says the opposite
	tile: u32, // the whole memory of the waking tile is replaced
	wire: u32, // the wire to one neighbour brings only lies during a waking, and garbles what is handed over
}

World :: struct {
	d:         int,
	cells:     [2][MAX_D * MAX_D]bool, // the damage, by kind
	tiles:     [SPAN * SPAN]Body,
	there:     [SPAN * SPAN]bool,
	whole:     [SPAN * SPAN]bool, // the memory below VALUES equals the healthy rule; only `shortcut` and counting use it
	order:     [MAX_D * MAX_D]u16, // the places that have a tile
	n:         int,
	healthy:   Body,
	enemy:     Body, // what a struck tile becomes, unless junk is set
	junk:      bool,
	rates:     Rates,
	dice:      Dice,
	tied:      bool, // no tile can write to a neighbour: the same rule, but nobody mends anybody
	fast:      bool, // take the shortcut; only true to the physics if `healthy` is rules/healer.rule
	moments:   int,
	struck:    int,
	hits:      int,
	turns:     int,
	carried:   int, // wakings carried out instruction by instruction
}

place :: #force_inline proc "contextless" (i, j: int) -> int {return i * SPAN + j}

valid_d :: proc "contextless" (d: int) -> bool {return d >= 3 && d <= MAX_D && d & 1 == 1}

create :: proc "contextless" (w: ^World, d: int, healthy: ^Body, seed: u32) -> bool {
	if !valid_d(d) {return false}
	w^ = {d = d, healthy = healthy^}
	w.dice = dice_from(seed)
	for i in 0 ..= d {
		for j in 0 ..= d {
			inner_i, inner_j := i > 0 && i < d, j > 0 && j < d
			if inner_i && inner_j || (inner_i if (i + j) & 1 == 0 else inner_j) {
				at := place(i, j)
				w.there[at], w.whole[at] = true, true
				w.tiles[at] = healthy^
				w.order[w.n] = u16(i << 8 | j)
				w.n += 1
			}
		}
	}
	return true
}

// What stands where there is no tile: stone. All its words are ones, but where damage may end unseen behind it, the words from VALUES
// on are zero.
@(private)
stone :: #force_inline proc "contextless" (w: ^World, i, j, di, dj, word: int) -> u16 {
	if word < VALUES || di & dj & 1 == 0 {return 0xFFFF}
	r, c := i + (di - 1) >> 1, j + (dj - 1) >> 1
	return 0 if r >= 0 && c >= 0 && r < w.d && c < w.d else 0xFFFF
}

// A neighbour is named by dy and dx in four bits each, -1 to 1; anything else names nobody.
@(private)
towards :: #force_inline proc "contextless" (who: u16) -> (di, dj: int, ok: bool) {
	di, dj = int(i8(who) >> 4), int(i8(who << 4) >> 4)
	return di, dj, who < 256 && di >= -1 && di <= 1 && dj >= -1 && dj <= 1
}

Waking :: struct {
	dice:   u16,
	wrong:  bool, // the look lies
	wires:  u16, // bit (di + 1) * 3 + dj + 1: that wire lies
	lies:   u32,
}

@(private)
lie :: #force_inline proc "contextless" (k: ^Waking, word: int) -> u16 { // half of all lies are 0
	x := scramble(k.lies ~ u32(word))
	return u16(x >> 16) if x & 1 == 1 else 0
}

odd :: proc "contextless" (w: ^World, i, j: int) -> bool {
	cells := &w.cells[(i + j) & 1]
	sum := false
	for r in max(i - 1, 0) ..= min(i, w.d - 1) {
		for c in max(j - 1, 0) ..= min(j, w.d - 1) {sum ~= cells[r * w.d + c]}
	}
	return sum
}

@(private)
turn_cell :: proc "contextless" (w: ^World, i, j, di, dj: int) {
	r, c := i + (di - 1) >> 1, j + (dj - 1) >> 1
	if di & dj & 1 == 0 || r < 0 || c < 0 || r >= w.d || c >= w.d {return}
	w.cells[(i + j) & 1][r * w.d + c] ~= true
	w.turns += 1
}

@(private)
note_whole :: proc "contextless" (w: ^World, at: int, right: bool) {
	if !right {w.whole[at] = false}
	if !right || w.whole[at] {return}
	same := true
	for v, k in w.healthy[:VALUES] {same &= w.tiles[at][k] == v}
	w.whole[at] = same
}

// One waking, instruction by instruction. A tile has one hand for each thing: it can turn one cell, and write to one neighbour.
run_body :: proc "contextless" (w: ^World, i, j: int, k: ^Waking) {
	r: [16]u16
	r[15] = k.dice
	at := place(i, j)
	self := &w.tiles[at]
	pc := 0
	turned := false
	held := -1
	w.carried += 1
	for _ in 0 ..< BUDGET {
		if pc >= WORDS {return}
		code := self[pc]
		pc += 1
		op, a, b, c := Op(code >> 12), code >> 8 & 15, code >> 4 & 15, code & 15
		switch op {
		case .Rest: return
		case .Set: r[a] = code & 255
		case .Inc: r[a] += u16(i16(i8(code)))
		case .Get:
			word := int(r[b])
			di, dj, ok := towards(r[c])
			if word >= WORDS || !ok {
				r[a] = 0xFFFF
			} else if di == 0 && dj == 0 {
				r[a] = self[word]
			} else if k.wires >> uint((di + 1) * 3 + dj + 1) & 1 == 1 {
				r[a] = lie(k, word)
			} else {
				y, x := i + di, j + dj
				if y < 0 || x < 0 || y > w.d || x > w.d || !w.there[place(y, x)] {r[a] = stone(w, i, j, di, dj, word)} else {r[a] = w.tiles[place(y, x)][word]}
			}
		case .Put:
			word := int(r[b])
			di, dj, ok := towards(r[c])
			if word >= WORDS || !ok {continue}
			y, x := i + di, j + dj
			if y < 0 || x < 0 || y > w.d || x > w.d || !w.there[place(y, x)] {continue}
			to := place(y, x)
			value := r[a]
			if to != at {
				if w.tied {continue}
				if held >= 0 && held != to {continue}
				held = to
				if k.wires >> uint((di + 1) * 3 + dj + 1) & 1 == 1 {value = lie(k, word)}
			}
			w.tiles[to][word] = value
			if word < VALUES {note_whole(w, to, value == w.healthy[word])}
		case .Look: r[a] = u16(odd(w, i, j) != k.wrong)
		case .Turn:
			di, dj, ok := towards(r[a])
			if turned || !ok {continue}
			turned = true
			turn_cell(w, i, j, di, dj)
		case .Add: r[a] = r[b] + r[c]
		case .Sub: r[a] = r[b] - r[c]
		case .And: r[a] = r[b] & r[c]
		case .Or: r[a] = r[b] | r[c]
		case .Xor: r[a] = r[b] ~ r[c]
		case .Shr: r[a] = r[b] >> uint(r[c] & 15)
		case .Less: r[a] = u16(r[b] < r[c])
		case .Jz: if r[a] == 0 {pc = (pc + int(i8(code))) & 127}
		case .Jnz: if r[a] != 0 {pc = (pc + int(i8(code))) & 127}
		}
	}
}
