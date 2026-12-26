package theseus

Rng :: struct {
	s: u64,
}

next :: #force_inline proc(r: ^Rng) -> u64 {
	r.s += GOLD
	return mix(r.s)
}

GOLD :: 0x9E3779B97F4A7C15

mix :: #force_inline proc(z: u64) -> u64 {
	z := z
	z = (z ~ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ~ (z >> 27)) * 0x94D049BB133111EB
	return z ~ (z >> 31)
}

below :: #force_inline proc(r: ^Rng, n: int) -> int { return int((next(r) >> 32) * u64(n) >> 32) }

// True with chance p in 65536.
hit :: #force_inline proc(r: ^Rng, p: u32) -> bool { return u32(next(r) >> 48) < p }

Harm :: enum {
	Noise, // every bit of the body random
	Dark, // every bit zero
	Liar, // every bit of the program flipped, every value wrong with the right time: all failed cells agree
	Hasty, // the same, and the values claim to be one round of the four slots ahead
	Late, // the same, one round behind
	Traitor, // the program is right, the values lie like a Liar's
	Cancer, // another program that works, `enemy`, and values that lie like a Liar's
	Stranger, // the same with values untouched
	Slip, // one bit of the program or its tables flipped, the same one in every failed cell, values untouched
}

Setup :: struct {
	harm:         Harm,
	side:         int,
	p:            u32, // of 65536: chance that a cell is struck, per moment, and that a waking ends in damage
	wire:         u32, // of 65536: chance that a cell, for one waking, hears and hands over only lies on the wire to one other cell
	dead:         u32, // of 65536: cells that never wake and cannot be written
	spoiled:      u32, // of 65536: cells already damaged at the start
	meteor_every: int, // moments between meteors, 0 for none
	meteor:       int, // side of the square a meteor destroys, in every sheet at once
	enemy:        string, // the text of the rule a Cancer or a Stranger carries
	slip:         int, // which bit of the first 36 words a Slip flips
	hands:        int, // other cells a cell can write to in one waking, up to 64; 0 stands for 4
	seed:         u64,
	slow:         bool, // carry out every instruction of healthy cells too, instead of the shortcut in shortcut.odin
}

Machine :: struct {
	using setup:  Setup,
	places, area: int,
	cells:        []Body, // place * area + cell
	speed:        []u8, // of 64: how readily the cell wakes. Dead cells have 0
	rng:          Rng,
	// The measuring and the damaging side. No cell can read what follows.
	clean:        []bool, // the first 36 words are as they should be: only decides whether the shortcut may be tried
	dna:          [RING]u64,
	enemy_dna:    [RING]u64,
	history:      [][]u8, // the perfect line after every step; the last one stays
	reached:      []int, // time most of each sheet has reached
	moments:      int,
	strikes:      int, // cells failed or struck
	wakings:      int,
	by_hand:      int, // wakings that went through every single instruction
	spent:        int, // instructions those took
}

START :: 8 // the time of the start line. The slots of times 6 and 7 hold the same values, which nobody uses to compute with: that
// would need a value of time 5, and its slot starts with one of time 1

FIRST := [4]int{START, 1, 6, 7}

make_machine :: proc(s: Setup, rule: string, table: [64]u8, line: []u8, steps: int) -> (m: Machine) {
	m.setup = s
	if s.hands == 0 do m.hands = 4
	m.dna = make_dna(rule, table)
	if rule != HEALER do m.slow = true // the shortcut knows only this one rule
	m.enemy_dna = m.dna
	if s.harm == .Slip do m.enemy_dna[s.slip / 64] ~= 1 << uint(s.slip % 64)
	if s.harm == .Cancer || s.harm == .Stranger {
		code, _ := assemble(s.enemy)
		copy(m.enemy_dna[:], code[:])
	}
	m.places, m.area = len(line), s.side * s.side
	m.rng = {s.seed}
	m.history = make([][]u8, steps + 1)
	for &h in m.history do h = make([]u8, m.places)
	copy(m.history[0], line)
	for t in 1 ..= steps do for v, x in m.history[t - 1] do m.history[t][x] = table[v & 15 | (m.history[t - 1][max(x - 1, 0)] >> 4 & 3) << 4]
	m.reached = make([]int, m.places)
	m.cells = make([]Body, m.places * m.area)
	m.speed = make([]u8, len(m.cells))
	m.clean = make([]bool, len(m.cells))
	for &r in m.reached do r = START
	for &c, i in m.cells {
		copy(c[:], m.dna[:])
		for w in RING ..< WORDS do c[w] = truth(&m, i / m.area, w, FIRST[w % 4])
		m.clean[i] = true
		m.speed[i] = u8(16 + below(&m.rng, 33)) // a quarter to three quarters of the moments
		if hit(&m.rng, s.dead) do m.speed[i] = 0
		if m.speed[i] == 0 || hit(&m.rng, s.spoiled) do strike(&m, i)
	}
	return
}

free_machine :: proc(m: ^Machine) {
	for h in m.history do delete(h)
	delete(m.history)
	delete(m.reached)
	delete(m.cells)
	delete(m.speed)
	delete(m.clean)
}

true_value :: proc(m: ^Machine, place, time: int) -> u8 { return m.history[clamp(time - START, 0, len(m.history) - 1)][place] }

// What word w (36 to 47) of a cell of this place should hold for a time.
truth :: proc(m: ^Machine, place, w, time: int) -> u64 {
	of := place
	if w >= AFTER do of = min(place + 1, m.places - 1)
	else if w >= BEFORE do of = max(place - 1, 0)
	return u64(time) << 6 | u64(true_value(m, of, time))
}

// ---- damage

// Word w of a cell as damage would have it, `now` being what it holds.
lie :: proc(m: ^Machine, i, w: int, now, noise: u64) -> u64 {
	switch m.harm {
	case .Dark: return 0
	case .Noise: return mix(noise + u64(w) * GOLD)
	case .Traitor: if w < RING do return m.dna[w]
	case .Cancer: if w < RING do return m.enemy_dna[w]
	case .Stranger, .Slip: return m.enemy_dna[w] if w < RING else now
	case .Liar, .Hasty, .Late: if w < RING do return ~m.dna[w]
	}
	time := int(now >> 6)
	if time < 0 || time > 1 << 40 do time = 0 // damaged twice
	if m.harm == .Hasty do time += 4
	if m.harm == .Late do time -= 4
	return truth(m, i / m.area, w, time) ~ 63
}

strike :: proc(m: ^Machine, i: int) {
	noise := next(&m.rng)
	for &x, w in m.cells[i] do x = lie(m, i, w, x, noise)
	m.clean[i] = m.harm == .Traitor
	m.strikes += 1
}

// Whether the wire to cell `to` fails for the waking that drew `key`.
wire_fails :: #force_inline proc(m: ^Machine, to: int, key: u64) -> bool { return u32(mix(key + u64(to) * GOLD) >> 48) < m.wire }

// What a cell hears when it asks for a word of another.
heard :: proc(m: ^Machine, from, w: int, key: u64) -> u64 {
	x := m.cells[from][w]
	return lie(m, from, w, x, key ~ u64(from)) if wire_fails(m, from, key) else x
}

// What arrives when a cell writes a word into another, and whether that changed anything. Dead cells do not change.
deliver :: proc(m: ^Machine, to, w: int, x, key: u64) -> bool {
	if m.speed[to] == 0 do return false
	c := &m.cells[to]
	x := lie(m, to, w, c[w], key ~ u64(to)) if wire_fails(m, to, key) else x
	if c[w] == x do return false
	c[w] = x
	if w < RING {
		if x != m.dna[w] do m.clean[to] = false
		else if !m.clean[to] do look_over(m, to)
	}
	return true
}

look_over :: proc(m: ^Machine, i: int) {
	m.clean[i] = false
	for x, w in m.dna do if m.cells[i][w] != x do return
	m.clean[i] = true
}

// ---- time

wake :: proc(m: ^Machine, i: int) {
	dice, key := next(&m.rng), next(&m.rng)
	m.wakings += 1
	if m.slow || !m.clean[i] || !shortcut(m, i, key) {
		m.spent += run_body(m, i, dice, key)
		m.by_hand += 1
		look_over(m, i)
	}
	if hit(&m.rng, m.p) do strike(m, i)
}

// A cell drawn at random is struck, or it may wake.
event :: proc(m: ^Machine) {
	i := below(&m.rng, len(m.cells))
	if m.speed[i] == 0 do return
	if hit(&m.rng, m.p) do strike(m, i)
	else if u8(next(&m.rng) >> 58) < m.speed[i] do wake(m, i)
}

// As many events as there are cells.
moment :: proc(m: ^Machine) {
	for _ in 0 ..< len(m.cells) do event(m)
	m.moments += 1
	if m.meteor_every > 0 && m.moments % m.meteor_every == 0 do meteor(m, m.meteor)
}

meteor :: proc(m: ^Machine, side: int) {
	x0, y0 := below(&m.rng, m.side), below(&m.rng, m.side)
	for x in 0 ..< m.places do for dy in 0 ..< side do for dx in 0 ..< side {
		i := x * m.area + (y0 + dy) % m.side * m.side + (x0 + dx) % m.side
		if m.speed[i] > 0 do strike(m, i)
	}
}

// ---- the measuring side

// The newest value a cell holds.
newest :: proc(c: ^Body) -> u64 { return max(c[RING], c[RING + 1], c[RING + 2], c[RING + 3]) }

// Moves each sheet's time on while the newest value of more than half of its cells is for a later time, at most eight later.
follow :: proc(m: ^Machine) {
	for &r, x in m.reached {
		seen: [9]int
		for &c in m.cells[x * m.area:][:m.area] {
			late := int(newest(&c) >> 6) - r
			if late > 0 && late <= 8 do seen[late] += 1
		}
		n := 0
		for d := 8; d > 0; d -= 1 {
			n += seen[d]
			if 2 * n > m.area {
				r += d
				break
			}
		}
	}
}

finished :: proc(m: ^Machine) -> bool {
	for r in m.reached do if r - START < len(m.history) - 1 do return false
	return true
}

// Cells of a place whose newest value is wrong, or claims a time more than eight steps from what the sheet has reached.
wrong_cells :: proc(m: ^Machine, place: int) -> (n: int) {
	for &c in m.cells[place * m.area:][:m.area] {
		v := newest(&c)
		time := int(v >> 6)
		if abs(time - m.reached[place]) > 8 || u8(v & 63) != true_value(m, place, time) do n += 1
	}
	return
}

// Words that are not what they should be for the time they carry, or not of the rule. Zero in a value means: not known.
untrue_words :: proc(m: ^Machine) -> (n: int) {
	for &c, i in m.cells do for x, w in c {
		if w < RING do n += int(x != m.dna[w])
		else if x != 0 do n += int(x != truth(m, i / m.area, w, int(x >> 6)))
	}
	return
}

// Cells that carry the whole rule of the enemy.
turned :: proc(m: ^Machine) -> (n: int) {
	for &c in m.cells {
		diff := u64(0)
		for w in 0 ..< RING do diff |= c[w] ~ m.enemy_dna[w]
		if diff == 0 do n += 1
	}
	return
}

broken_rules :: proc(m: ^Machine) -> (n: int) {
	for c in m.clean do if !c do n += 1
	return
}


