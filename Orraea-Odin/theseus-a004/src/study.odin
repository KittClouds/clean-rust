package theseus

import "core:strings"

// What one trial does to a machine, all at once.
Trial :: struct {
	using setup: Setup,
	rule:        string, // the text every cell starts with
	m, n:        int, // the machine works out m ^ n
	digits:      int, // room for the answer
	hold:        int, // moments it must go on holding the answer after it has finished
	limit:       int, // moments after which it counts as stuck
}

Outcome :: struct {
	finished:       int, // the moment every sheet had made its last step, 0 for never
	right:          bool, // it finished, held as long as asked, and at the end every place still had most of its cells right
	first_wrong:    int, // first moment, of those looked at, with a place mostly wrong; 0 for none
	wrong, broken:  int, // cells with a wrong value, cells with a damaged body, at the end
	astray:         int, // machines without failures only: how often a cell held any untrue word after a moment
	turned:         int, // cells with the enemy's body at the end
	cells, places:  int,
	moments:        int,
	strikes:        int,
	wakings:        int,
	by_hand, spent: int,
	reads:          [3]int, // of 1,000 readings of the whole answer, asking 1, 9 and 99 cells per digit: how many right
	answer:         string, // the digits as most cells of each place hold them
	digest:         u64, // of every cell, for the independent check
}

LOOK :: 10 // moments between looks

run_trial :: proc(t: Trial, stop_early := false) -> (o: Outcome) {
	line := start_line(t.n, t.digits)
	defer delete(line)
	m := make_machine(t.setup, t.rule, multiply_table(t.m), line, 2 * t.n + t.digits + 1)
	defer free_machine(&m)
	o.cells, o.places = len(m.cells), m.places
	for m.moments < t.limit {
		moment(&m)
		follow(&m)
		if t.p + t.wire + t.dead + t.spoiled == 0 && t.meteor_every == 0 do o.astray += untrue_words(&m)
		if o.finished == 0 && finished(&m) do o.finished = m.moments
		if o.first_wrong == 0 && m.moments % LOOK == 0 do for x in 0 ..< m.places do if 2 * wrong_cells(&m, x) >= m.area {
			o.first_wrong = m.moments
			break
		}
		if o.first_wrong > 0 && stop_early do break
		if o.finished > 0 && m.moments >= o.finished + t.hold do break
	}
	most := true
	for x in 0 ..< m.places {
		w := wrong_cells(&m, x)
		o.wrong += w
		if 2 * w >= m.area do most = false
	}
	o.right = o.finished > 0 && m.moments == o.finished + t.hold && most
	o.broken, o.turned = broken_rules(&m), turned(&m)
	o.moments, o.strikes, o.wakings, o.by_hand, o.spent = m.moments, m.strikes, m.wakings, m.by_hand, m.spent
	o.digest = digest(&m)
	o.answer = answer(&m, t.n + 1, t.digits)
	if o.finished > 0 do for asked, k in ([3]int{1, 9, 99}) do for _ in 0 ..< 1000 do if read_all(&m, t.n + 1, t.digits, asked) do o.reads[k] += 1
	return
}

// One reading of all digits, by a reader who asks `asked` cells drawn at random for each, over wires that can lie, and takes
// what it hears most often. True if every digit came out right.
read_all :: proc(m: ^Machine, first, digits, asked: int) -> bool {
	for x in first ..< first + digits {
		votes: [64]int
		for _ in 0 ..< asked do votes[heard(m, x * m.area + below(&m.rng, m.area), RING, next(&m.rng)) & 63] += 1
		best := 0
		for n, v in votes do if n > votes[best] do best = v
		if u8(best & 15) != true_value(m, x, max(int)) & 15 do return false
	}
	return true
}

// What the sheets themselves say, highest digit first. The perfect line is not looked at. '?' for anything but a digit.
answer :: proc(m: ^Machine, first, digits: int, allocator := context.allocator) -> string {
	b := strings.builder_make(allocator)
	for x := first + digits - 1; x >= first; x -= 1 {
		votes: [16]int
		for &c in m.cells[x * m.area:][:m.area] do votes[newest(&c) & 15] += 1
		best := 0
		for n, d in votes do if n > votes[best] do best = d
		strings.write_byte(&b, u8('0' + best) if best < 10 else '?')
	}
	return strings.to_string(b)
}

digest :: proc(m: ^Machine) -> u64 {
	h := u64(0xcbf29ce484222325)
	for &c in m.cells do for w in c do h = (h ~ w) * 0x100000001b3
	return h
}
