package theseus

import "base:intrinsics"

Rng :: struct {
	s: u64,
}

next :: #force_inline proc(r: ^Rng) -> u64 {
	r.s += 0x9E3779B97F4A7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ~ (z >> 27)) * 0x94D049BB133111EB
	return z ~ (z >> 31)
}

below :: #force_inline proc(r: ^Rng, n: int) -> int { return int((next(r) >> 32) * u64(n) >> 32) }

// True with chance p in 65536.
hit :: #force_inline proc(r: ^Rng, p: u32) -> bool { return u32(next(r) >> 48) < p }

// 64 draws at once.
chance :: proc(r: ^Rng, p: u32) -> u64 {
	out := u64(0)
	for i in 0 ..< uint(16) {
		if out == 0 && p >> i & 1 == 0 do continue
		out = out | next(r) if p >> i & 1 == 1 else out & next(r)
	}
	return out
}

FAR :: 7 // groups further apart than this are not late or early, they are broken: the memory of a cell does not reach that far

Harm :: enum {
	Noise, // everything random
	Dark, // everything zero
	Liar, // right step count, every bit of value and program wrong: all failed cells agree
	Hasty, // the same, and claims to be a step ahead
	Late, // the same, and claims to be a step behind
}

Setup :: struct {
	healer:       Healer,
	harm:         Harm,
	side:         int,
	p:            u32, // of 65536: chance that a cell is struck, per moment, and that an update goes wrong
	wire:         u32, // of 65536: chance that one question brings back a lie
	dead:         u32, // of 65536: cells that are always failed
	spoiled:      u32, // of 65536: cells already wrong at the start
	meteor_every: int, // moments between meteors, 0 for none
	meteor:       int, // side of the square a meteor destroys, in every sheet at once
	seed:         u64,
}

Machine :: struct {
	using setup:  Setup,
	places, area: int,
	vote:         Vote,
	at:           [MAX_ASK][]u16, // where in a sheet the i-th cell asked is, from every cell
	cells:        []Cell, // place * area + cell
	speed:        []u8, // of 64: how readily the cell wakes. Dead cells have 0
	rng:          Rng,
	wires:        u64, // draws for wires to come
	wires_left:   int,
	// The measuring side. The machine never reads what follows, except when a liar needs to know what is true.
	history:      [][]u8, // the perfect line after every step; the last one stays
	program:      [6]u64,
	reached:      []int, // steps each sheet has made, unwrapped
	moments:      int,
	strikes:      int, // cells failed or struck
	lies:         int, // questions answered with a lie
	updates:      int,
	forgotten:    int, // updates that found no value with enough votes behind it
}

make_machine :: proc(s: Setup, program: [6]u64, line: []u8, steps: int) -> (m: Machine) {
	m.setup = s
	m.program = program
	m.places, m.area = len(line), s.side * s.side
	m.vote = vote_from(PATTERNS[s.healer])
	m.rng = {s.seed}
	for i in 0 ..< m.vote.n {
		m.at[i] = make([]u16, m.area)
		a := m.vote.ask[i]
		for &to, j in m.at[i] do to = u16((j / s.side + a.dy) %% s.side * s.side + (j % s.side + a.dx) %% s.side)
	}
	m.history = make([][]u8, steps + 1)
	for &h in m.history do h = make([]u8, m.places)
	copy(m.history[0], line)
	for t in 1 ..= steps do perfect_step(&m.program, m.history[t - 1], m.history[t])
	m.reached = make([]int, m.places)
	m.cells = make([]Cell, m.places * m.area)
	m.speed = make([]u8, len(m.cells))
	for &c, i in m.cells {
		v := line[i / m.area]
		c = {program = program, held = u64(v | KNOWN)}
		m.speed[i] = u8(16 + below(&m.rng, 33)) // a quarter to three quarters of the moments
		if hit(&m.rng, s.dead) do m.speed[i] = 0
		if m.speed[i] == 0 || hit(&m.rng, s.spoiled) do c = lie(&m, i / m.area, 0)
	}
	return
}

free_machine :: proc(m: ^Machine) {
	for a in m.at do delete(a)
	for h in m.history do delete(h)
	delete(m.history)
	delete(m.reached)
	delete(m.cells)
	delete(m.speed)
}

// The step a cell of this place is at if its counter shows `step`: near what its sheet has reached, from 47 behind to 16 ahead.
// A cell can sleep for long; it cannot get far ahead.
true_step :: proc(m: ^Machine, place: int, step: u8) -> int {
	r := m.reached[place]
	return max(0, r + (int(step) - r + 47) %% STEPS - 47)
}

true_value :: proc(m: ^Machine, place, step: int) -> u8 { return m.history[clamp(step, 0, len(m.history) - 1)][place] }

// What a failed cell of this place holds, or a failed wire brings, when the right step count is `step`.
lie :: proc(m: ^Machine, place: int, step: u8) -> (c: Cell) {
	switch m.harm {
	case .Dark:
	case .Noise:
		for &w in c.program do w = next(&m.rng)
		w := next(&m.rng)
		c.held, c.step = w & (127 * ONES), u8(next(&m.rng) >> 58)
	case .Liar, .Hasty, .Late:
		for t, j in m.program do c.program[j] = ~t
		c.step = (step + (1 if m.harm == .Hasty else STEPS - 1 if m.harm == .Late else 0)) % STEPS
		s := true_step(m, place, c.step)
		for i in 0 ..< KEEP do c.held |= u64(KNOWN | 63 ~ true_value(m, place, s - i)) << uint(8 * i)
	}
	return
}

// One question over one wire.
ask :: #force_inline proc(m: ^Machine, place, cell: int, told: ^Cell) -> ^Cell {
	if m.wires_left == 0 do m.wires, m.wires_left = chance(&m.rng, m.wire), 64
	bad := m.wires & 1 == 1
	m.wires >>= 1
	m.wires_left -= 1
	c := &m.cells[place * m.area + cell]
	if !bad do return c
	m.lies += 1
	told^ = lie(m, place, c.step)
	return told
}

// What one group of cells answered.
Answers :: struct {
	held:  [MAX_ASK]u64,
	step:  [MAX_ASK]u8,
	count: [STEPS]u8, // how many claim each step
}

note :: #force_inline proc(a: ^Answers, i: int, c: ^Cell) {
	a.held[i] = c.held
	a.step[i] = c.step % STEPS
	a.count[a.step[i]] += 1
}

// The middle one of the steps claimed, as a distance from `from` between -STEPS/2 and STEPS/2 - 1: the furthest step that most
// of the group claim to have reached.
middle :: proc(a: ^Answers, from, need: int) -> int {
	there := 0
	for d := STEPS / 2 - 1; d > -STEPS / 2; d -= 1 {
		there += int(a.count[(from + d) %% STEPS])
		if there >= need do return d
	}
	return -STEPS / 2
}

// Where on the round counter the group is: the middle of the eight steps in a row that most of them claim. Not the commonest
// single step: honest cells are spread over several, and damaged ones that all say the same would win.
crowd :: proc(a: ^Answers) -> int {
	in_window, best, at := 0, 0, 0
	for k in 0 ..< KEEP do in_window += int(a.count[k])
	for k in 0 ..< STEPS {
		if in_window > best do best, at = in_window, k
		in_window += int(a.count[(k + KEEP) % STEPS]) - int(a.count[k])
	}
	return at + KEEP / 2
}

// What the group remembers of `step` and of the seven steps before it, and which of those values more than half of everyone
// asked stand behind. Those who do not know a value count against it: otherwise the few who know the newest step, among them
// every damaged cell that claims to be ahead, would settle it alone.
recall :: proc(a: ^Answers, n, step, need: int) -> (held, solid: u64) {
	p: Poll
	for i in 0 ..< n do poll_add(&p, a.held[i], (int(a.step[i]) - step + STEPS / 2) %% STEPS - STEPS / 2)
	return poll_values(&p), poll_solid(&p, need)
}

// A cell wakes and asks three groups: its own sheet, the sheet before (whose lane it needs) and the sheet after (which must not
// be left behind). At the two ends of the line, where there is no sheet to ask, it asks its own again. It trusts nobody, itself included: everything it held is replaced by what it hears. It goes one step past
// the slowest of the three groups, whose values more than half of everyone asked must stand behind; if they do not it looks
// further back. If nobody remembers a value it changes nothing. So without failures every value in the machine is right.
update :: proc(m: ^Machine, place, cell: int) {
	m.updates += 1
	told: Cell
	n := m.vote.n
	need := n / 2 + 1
	programs := tally_start(n)
	own, before, after: Answers
	last := max(place - 1, 0)
	next_place := min(place + 1, m.places - 1)
	for i in 0 ..< n {
		j := int(m.at[i][cell])
		a := ask(m, place, j, &told)
		tally_add(&programs, load_cell(a))
		note(&own, i, a)
		note(&before, i, ask(m, last, j, &told))
		note(&after, i, ask(m, next_place, j, &told))
	}
	from := crowd(&own)
	step := from + middle(&own, from, need)
	ahead := 0
	for other in ([2]^Answers{&before, &after}) {
		d := middle(other, step, need)
		if d >= -FAR do ahead = min(ahead, d)
	}
	step += ahead
	out: Cell
	tables := transmute([8]u64)programs.c[4]
	copy(out.program[:], tables[:6])
	mine, solid := recall(&own, n, step, need)
	theirs, their_solid := recall(&before, n, step, need)
	solid &= their_solid
	if solid == 0 {
		m.forgotten += 1
		if mine & theirs & KNOWN == 0 do return // nobody can tell: it changes nothing rather than guess
	} else {
		// the latest step with enough votes behind it
		back := intrinsics.count_trailing_zeros(solid) / 8
		mine >>= 8 * back
		theirs >>= 8 * back
		step -= int(back)
	}
	out.held = mine << 8 | u64(KNOWN | apply(&out.program, u8(mine), u8(theirs)))
	out.step = u8((step + 1) %% STEPS)
	if hit(&m.rng, m.p) {
		out = lie(m, place, out.step)
		m.strikes += 1
	}
	m.cells[place * m.area + cell] = out
}

// As many events as there are cells, each at a cell drawn at random: it is struck, or it may wake.
moment :: proc(m: ^Machine) {
	for _ in 0 ..< len(m.cells) {
		i := below(&m.rng, len(m.cells))
		if m.speed[i] == 0 do continue
		if hit(&m.rng, m.p) {
			m.cells[i] = lie(m, i / m.area, m.cells[i].step)
			m.strikes += 1
		} else if u8(next(&m.rng) >> 58) < m.speed[i] {
			update(m, i / m.area, i % m.area)
		}
	}
	m.moments += 1
	if m.meteor_every > 0 && m.moments % m.meteor_every == 0 do meteor(m, m.meteor)
	follow(m)
}

meteor :: proc(m: ^Machine, side: int) {
	x0, y0 := below(&m.rng, m.side), below(&m.rng, m.side)
	for x in 0 ..< m.places do for dy in 0 ..< side do for dx in 0 ..< side {
		i := x * m.area + (y0 + dy) % m.side * m.side + (x0 + dx) % m.side
		m.cells[i] = lie(m, x, m.cells[i].step)
		m.strikes += 1
	}
}

// The measuring side: moves each sheet's step number to the commonest counter near it.
follow :: proc(m: ^Machine) {
	for &r, x in m.reached {
		seen: [STEPS]int
		for c in m.cells[x * m.area:][:m.area] do seen[c.step % STEPS] += 1
		best := 0
		for d in ([5]int{0, 1, 2, -1, 3}) do if seen[(r + d) %% STEPS] > seen[(r + best) %% STEPS] do best = d
		r = max(0, r + best)
	}
}

finished :: proc(m: ^Machine) -> bool {
	for r in m.reached do if r < len(m.history) - 1 do return false
	return true
}

// Cells of a place that do not hold the perfect value for the step they claim.
wrong_cells :: proc(m: ^Machine, place: int) -> (n: int) {
	for c in m.cells[place * m.area:][:m.area] do if u8(c.held) != KNOWN | true_value(m, place, true_step(m, place, c.step)) do n += 1
	return
}

wrong_programs :: proc(m: ^Machine) -> (n: int) {
	for c in m.cells do if c.program != m.program do n += 1
	return
}
