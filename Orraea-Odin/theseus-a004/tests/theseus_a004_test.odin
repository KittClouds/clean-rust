package tests

import "core:strings"
import "core:testing"
import th "../src"

rate :: proc(per_10000: int) -> u32 { return u32(per_10000 * 65536 / 10000) }

run :: proc(t: th.Trial) -> th.Outcome {
	context.allocator = context.temp_allocator
	return th.run_trial(t)
}

// A small quiet machine whose cells carry `rule`.
quiet :: proc(rule: string, side := 9, s := th.Setup{}) -> th.Machine {
	line := th.start_line(2, 2)
	defer delete(line)
	s := s
	s.side = side
	return th.make_machine(s, rule, th.multiply_table(2), line, 7)
}

// Runs a rule once in one cell and gives back its machine.
once :: proc(rule: string, i := 100, dice := u64(0)) -> (m: th.Machine, spent: int) {
	m = quiet(rule)
	spent = th.run_body(&m, i, dice, 5)
	return
}

swap :: proc(text, old, new: string) -> string {
	s, changed := strings.replace(text, old, new, 1, context.temp_allocator)
	assert(changed)
	return s
}

@(test)
rules_fit_and_assemble :: proc(t: ^testing.T) {
	code, size := th.assemble(th.HEALER)
	testing.expect_value(t, size, 92)
	testing.expect_value(t, code[0] & 0xffff, 0x1ec0) // set r14 192
	code, size = th.assemble("a = r2\nb = 7\nback: inc a -1 # comment\n get a r3 r4\n jnz a back\n rest\n jz a on\non: less r1 a r9")
	testing.expect_value(t, size, 6)
	testing.expect_value(t, code[0], 0x0000_f2fd_3234_22ff)
	testing.expect_value(t, code[1], 0xd129_e200)
}

// Every instruction does what the physics says, seen in word 47 of the cell.
@(test)
instructions :: proc(t: ^testing.T) {
	cases := []struct {
		rule: string,
		want: u64,
	} {
		{"set r1 200", 200},
		{"set r1 5\n inc r1 -7", max(u64) - 1},
		{"set r2 255\n shl r2 r2 15\n shl r2 r2 15\n shl r2 r2 15\n shl r2 r2 15\n or r1 r2 r0", 15 << 60},
		{"set r2 200\n shr r1 r2 3", 25},
		{"set r2 12\n set r3 10\n and r1 r2 r3", 8},
		{"set r2 12\n set r3 10\n or r1 r2 r3", 14},
		{"set r2 12\n set r3 10\n xor r1 r2 r3", 6},
		{"set r2 12\n set r3 10\n add r1 r2 r3", 22},
		{"set r2 12\n set r3 10\n sub r1 r3 r2", max(u64) - 1},
		{"set r2 12\n set r3 10\n less r1 r3 r2", 1},
		{"set r2 12\n less r1 r2 r2", 0},
		{"set r2 224\n set r3 1\n byte r1 r2 r3", 1}, // the table: 1 without a token stays 1
		{"set r2 255\n shl r2 r2 1\n byte r1 r2 r2", 0}, // beyond the body
		{"set r1 9\n set r2 48\n get r1 r2 r0", 0}, // beyond the body
		{"set r2 36\n get r1 r2 r0", 8 << 6 | 31}, // the own value: a token waiting in a blank place
		{"or r1 r15 r15", 77}, // the dice
		{"set r1 1\n jz r1 far\n set r1 2\nfar: inc r1 4", 6},
		{"set r1 1\n jnz r1 far\n set r1 2\nfar: inc r1 4", 5},
	}
	for c in cases {
		m, _ := once(strings.concatenate({c.rule, "\n set r9 47\n put r1 r9 r0\n rest"}, context.temp_allocator), dice = 77)
		defer th.free_machine(&m)
		testing.expectf(t, m.cells[100][47] == c.want, "%s: %x", c.rule, m.cells[100][47])
	}
}

@(test)
a_cell_that_never_rests_falls_asleep :: proc(t: ^testing.T) {
	m, spent := once("again: inc r1 1\n set r9 47\n put r1 r9 r0\n jz r0 again")
	defer th.free_machine(&m)
	testing.expect_value(t, spent, th.BUDGET)
	testing.expect_value(t, m.cells[100][47], u64(th.BUDGET / 4))
	m2, none := once("rest")
	defer th.free_machine(&m2)
	testing.expect_value(t, none, 0)
}

// Endless loops are not carried out to the end, but only if nothing changes any more: neither these registers, nor this memory.
@(test)
endless_loops_that_still_do_something_go_on :: proc(t: ^testing.T) {
	cases := []struct {
		rule: string,
		want: u64, // in word 47
	} {
		{"set r9 47\nround: get r1 r9 r0\n inc r1 1\n put r1 r9 r0\n set r1 0\n jz r0 round", (th.BUDGET - 1) / 5}, // counts in its memory only
		{"set r9 47\n put r0 r9 r0\nround: jz r0 round", 0},
		{"set r9 47\n set r3 1\n put r0 r9 r0\nround: put r3 r9 r3\n get r1 r9 r3\n put r1 r9 r0\n jz r0 round", 1}, // over a neighbour
	}
	for c in cases {
		m, spent := once(c.rule)
		defer th.free_machine(&m)
		testing.expect_value(t, spent, th.BUDGET)
		got := m.cells[100][47] - (0 if c.want < 2 else 7 << 6 | 31) // it began with the value for time 7
		testing.expectf(t, abs(int(got) - int(c.want)) <= 1, "%d, expected %d", got, c.want)
	}
}

// A cell counts as clean exactly if all of its rule is right, in whatever order the words arrive.
@(test)
clean_means_clean :: proc(t: ^testing.T) {
	m := quiet(th.HEALER)
	defer th.free_machine(&m)
	for w in ([]int{5, 0, 35, 12}) {
		th.deliver(&m, 100, w, 1, 5)
		testing.expect(t, !m.clean[100], "a broken cell counts as clean")
	}
	for w in ([]int{0, 35, 12, 5}) {
		testing.expect(t, !m.clean[100], "a cell with a broken word counts as clean")
		th.deliver(&m, 100, w, m.dna[w], 5)
	}
	testing.expect(t, m.clean[100], "a whole cell does not count as clean")
	testing.expect(t, !th.deliver(&m, 100, 5, m.dna[5], 5), "nothing changed")
}

// Whom a register names, the ends of the line included, and no more hands than there are.
@(test)
reach_and_hands :: proc(t: ^testing.T) {
	m := quiet("rest")
	defer th.free_machine(&m)
	last := (m.places - 1) * 81
	testing.expect_value(t, th.cell_at(&m, 81, 0), 81)
	testing.expect_value(t, th.cell_at(&m, 81, 1), 82)
	testing.expect_value(t, th.cell_at(&m, 81, 15), 89) // one to the left, around the edge
	testing.expect_value(t, th.cell_at(&m, 81, 16), 90)
	testing.expect_value(t, th.cell_at(&m, 81, 256), 0)
	testing.expect_value(t, th.cell_at(&m, 81, 512), 162)
	testing.expect_value(t, th.cell_at(&m, 3, 256), 3) // the first place has nobody before it
	testing.expect_value(t, th.cell_at(&m, last, 512), last) // and the last nobody after it

	for hands in ([]int{0, 1, 2, 3}) {
		// twice 9 into every cell from 5 to 1 to the right of it, then 9 into itself
		busy := quiet("set r9 47\n set r1 9\n set r2 5\nmore: put r2 r9 r2\n put r1 r9 r2\n inc r2 -1\n jnz r2 more\n put r1 r9 r0\n rest", s = {hands = hands})
		defer th.free_machine(&busy)
		testing.expect_value(t, th.run_body(&busy, 100, 0, 5), 24)
		reached := 0
		for i in 101 ..= 105 do reached += int(busy.cells[i][47] == 9)
		testing.expect_value(t, reached, hands if hands > 0 else 4)
		testing.expect_value(t, busy.cells[105][47], 9)
		testing.expect_value(t, busy.cells[100][47], 9)
	}
}

@(test)
the_dead_cannot_be_written :: proc(t: ^testing.T) {
	m := quiet("set r1 9\n set r9 47\n set r2 1\n put r1 r9 r2\n rest")
	defer th.free_machine(&m)
	m.speed[101] = 0
	was := m.cells[101]
	th.run_body(&m, 100, 0, 5)
	testing.expect_value(t, m.cells[101], was)
}

// The physics runs other rules as readily: here every cell takes the largest number near it, and nothing votes or heals.
@(test)
another_rule_does_another_thing :: proc(t: ^testing.T) {
	LARGEST :: "set r9 47\n set r8 192\n get r1 r9 r0\n set r2 32\nmore: inc r2 -1\n byte r3 r2 r8\n get r4 r9 r3\n less r5 r1 r4\n jz r5 no\n or r1 r4 r4\nno: jnz r2 more\n put r1 r9 r0\n rest"
	m := quiet(LARGEST)
	defer th.free_machine(&m)
	for &c, i in m.cells do c[47] = u64(i * 7919 % 1000)
	for _ in 0 ..< 30 do th.moment(&m)
	for x in 0 ..< m.places {
		largest := u64(0)
		for i in x * 81 ..< (x + 1) * 81 do largest = max(largest, u64(i * 7919 % 1000))
		for c in m.cells[x * 81:][:81] do testing.expect_value(t, c[47], largest)
	}
}

@(test)
table_is_multiplication :: proc(t: ^testing.T) {
	for m in 2 ..= 3 do for v, at in th.multiply_table(m) {
		s, token := at & 15, at >> 4
		switch {
		case s == th.BLANK: testing.expect_value(t, int(v), s | token << 4)
		case s < 10 && token > 0: testing.expect_value(t, int(v & 15) + 10 * (int(v >> 4) - 1), m * s + token - 1)
		case: testing.expect_value(t, int(v), s)
		}
	}
}

@(test)
thirty_two_different_cells_are_asked :: proc(t: ^testing.T) {
	words := th.ask_list()
	seen: [256]bool
	for w in words do for k in 0 ..< 8 {
		b := u8(w >> uint(8 * k))
		testing.expect(t, !seen[b], "asked twice")
		seen[b] = true
	}
}

// Without failures no word of any cell is ever untrue, at any moment, also when every instruction is carried out.
@(test)
calm_machines_are_never_wrong :: proc(t: ^testing.T) {
	for seed in u64(1) ..= 6 {
		trial := th.Trial{rule = th.HEALER, side = 12, seed = seed, m = 3, n = 6, digits = 3, hold = 20, limit = 200, slow = seed == 6}
		if seed == 6 do trial.side = 9
		o := run(trial)
		testing.expect(t, o.right && o.first_wrong == 0, "not right")
		testing.expect_value(t, o.astray, 0)
		testing.expect_value(t, o.answer, "729")
	}
}

rough :: proc(h: th.Harm, seed: u64) -> th.Trial {
	return {rule = th.HEALER, enemy = th.THRIFTY, slip = 354, harm = h, side = 9, p = rate(300), wire = rate(300), dead = rate(300), spoiled = rate(1500), meteor = 3, meteor_every = 5, seed = seed, m = 2, n = 2, digits = 1, hold = 3, limit = 16}
}

// The shortcut changes nothing but the time it takes.
@(test)
shortcut_changes_nothing :: proc(t: ^testing.T) {
	for h in th.Harm do for seed in u64(1) ..= 3 {
		trial := rough(h, seed)
		trial.hands = int(3 * seed - 2) // 1, 4 and 7
		a := run(trial)
		trial.slow = true
		b := run(trial)
		testing.expectf(t, a.digest == b.digest, "%v differs", h)
		testing.expect_value(t, b.by_hand, b.wakings)
		testing.expect(t, a.by_hand < a.wakings * 3 / 4, "the shortcut was hardly used")
	}
}

// Nor for the same rule in other words. (The study never uses it there; the page does.)
@(test)
shortcut_fits_the_rewritten_rule_too :: proc(t: ^testing.T) {
	other := swap(swap(th.HEALER, "x = r5", "x = r6"), "best = r6", "best = r5")
	digests: [2]u64
	for &d, k in digests {
		m := quiet(other, s = {harm = .Late, p = rate(300), wire = rate(300), dead = rate(300), seed = 6})
		defer th.free_machine(&m)
		testing.expect(t, m.slow, "the study would use the shortcut")
		m.slow = k == 0
		for _ in 0 ..< 10 do th.moment(&m)
		d = th.digest(&m)
	}
	testing.expect_value(t, digests[0], digests[1])
}

@(test)
shortcut_is_only_for_the_healer :: proc(t: ^testing.T) {
	trial := rough(.Dark, 3)
	trial.rule = swap(th.HEALER, "put x k who", "put x k zero")
	o := run(trial)
	testing.expect_value(t, o.by_hand, o.wakings)
}

// A cell whose rule is gone is mended by others and never by itself; without a hand it stays broken.
@(test)
only_others_can_mend_a_broken_rule :: proc(t: ^testing.T) {
	for hand in ([]bool{true, false}) {
		m := quiet(th.HEALER if hand else swap(th.HEALER, "put x k who", "put x k zero"), s = {harm = .Dark})
		defer th.free_machine(&m)
		for i in ([]int{100, 200, 300}) do th.strike(&m, i)
		testing.expect_value(t, th.broken_rules(&m), 3)
		for _ in 0 ..< 12 do th.moment(&m)
		testing.expect_value(t, th.broken_rules(&m), 0 if hand else 3)
	}
}

// One cancer does spread when nobody mends, and is gone when they do.
@(test)
cancer_spreads_and_is_beaten :: proc(t: ^testing.T) {
	for healing in ([]bool{false, true}) {
		m := quiet(th.HEALER if healing else "rest", s = {harm = .Cancer, enemy = th.THRIFTY})
		defer th.free_machine(&m)
		th.strike(&m, 120)
		for _ in 0 ..< 25 do th.moment(&m)
		n := th.turned(&m)
		testing.expectf(t, n == 0 if healing else n == 81, "%d cancers", n) // it stays in its own sheet
	}
}

// The k-th of the cells that cell i asks.
asked :: proc(m: ^th.Machine, i, k: int) -> int {
	words := th.ask_list()
	return th.cell_at(m, i, words[k / 8] >> uint(8 * (k % 8)) & 255)
}

// One waking mends every neighbour that is broken, as far as the hands reach; the rule of theseus-a003 mends only one of them.
@(test)
all_hands_mend :: proc(t: ^testing.T) {
	for rule in ([]string{th.HEALER, th.ONE_HAND}) do for slow in ([]bool{false, true}) do for hands in ([]int{1, 3, 8}) {
		m := quiet(rule, s = {harm = .Dark, hands = hands})
		defer th.free_machine(&m)
		m.slow = slow || rule != th.HEALER
		for k in 0 ..< 5 do th.strike(&m, asked(&m, 100, k))
		th.wake(&m, 100)
		testing.expect_value(t, 5 - th.broken_rules(&m), min(hands, 5) if rule == th.HEALER else 1)
	}
}

// A cell that finds no majority changes nobody: half of those it asks tell one lie about the values and half another.
@(test)
whoever_is_not_sure_keeps_its_hands_off :: proc(t: ^testing.T) {
	for slow in ([]bool{false, true}) {
		m := quiet(th.HEALER)
		defer th.free_machine(&m)
		m.slow = slow
		for k in 0 ..< 32 do for w in th.RING ..< th.WORDS do m.cells[asked(&m, 100, k)][w] ~= u64(1 + k % 2)
		was := make([]th.Body, len(m.cells))
		defer delete(was)
		copy(was, m.cells)
		th.wake(&m, 100)
		for c, i in m.cells do testing.expectf(t, c == was[i] || i == 100, "cell %d was changed", i)
	}
}

@(test)
the_majority_rule_wins_a_change_of_rule :: proc(t: ^testing.T) {
	other := swap(swap(th.HEALER, "x = r5", "x = r6"), "best = r6", "best = r5")
	for share in ([]int{2500, 7500}) {
		trial := th.Trial{rule = th.HEALER, enemy = other, harm = .Stranger, side = 12, spoiled = rate(share), seed = 4, m = 2, n = 2, digits = 1, hold = 15, limit = 60}
		o := run(trial)
		testing.expect(t, o.right && o.first_wrong == 0, "the sum suffered")
		testing.expect_value(t, o.turned, o.cells if share > 5000 else 0)
		testing.expect_value(t, o.broken, o.turned)
	}
}

@(test)
damage_is_real :: proc(t: ^testing.T) {
	m := quiet("rest", 24, {harm = .Liar, p = rate(1000), wire = rate(1000), dead = rate(1000), spoiled = rate(1000), seed = 2})
	defer th.free_machine(&m)
	dead, spoiled := 0, 0
	for s, i in m.speed {
		dead += int(s == 0)
		spoiled += int(s > 0 && !m.clean[i])
	}
	n := len(m.cells)
	near :: proc(t: ^testing.T, got, want: int, part := 5) { testing.expectf(t, abs(got - want) < want / part, "%d, expected about %d", got, want) }
	near(t, dead, n / 10)
	near(t, spoiled, n * 9 / 100)
	before := m.strikes
	for _ in 0 ..< 5 do th.moment(&m)
	near(t, m.strikes - before, 5 * n * 9 / 10 * (1000 + 9 * 50) / 10000, 20) // struck outright, or at the end of one waking in two
	fails := 0
	for k in 0 ..< 10000 do fails += int(th.wire_fails(&m, 50 + k % 7, u64(k) * 1234567))
	near(t, fails, 1000)
	was := m.strikes
	th.meteor(&m, 5)
	near(t, m.strikes - was, 25 * m.places * 9 / 10)
}

// What each kind of damage leaves behind, and that damage to the table alone is noticed.
@(test)
damage_leaves_what_it_says :: proc(t: ^testing.T) {
	for h in th.Harm {
		m := quiet(th.HEALER, s = {harm = h, enemy = th.THRIFTY, slip = 64 * th.TABLE + 3})
		defer th.free_machine(&m)
		cancer, _ := th.assemble(th.THRIFTY)
		was := m.cells[200]
		th.strike(&m, 200)
		c := m.cells[200]
		for w in 0 ..< th.WORDS {
			want := was[w]
			switch h {
			case .Noise: want = c[w] if c[w] != was[w] else 0
			case .Dark: want = 0
			case .Liar, .Hasty, .Late: want = ~was[w] if w < th.RING else was[w] ~ 63
			case .Traitor: if w >= th.RING do want ~= 63
			case .Cancer: want = cancer[w] if w < th.CODE else was[w] if w < th.RING else was[w] ~ 63
			case .Stranger: if w < th.CODE do want = cancer[w]
			case .Slip: if w == th.TABLE do want ~= 8
			}
			if h == .Hasty && w >= th.RING do want = c[w] if c[w] >> 6 == was[w] >> 6 + 4 else 0
			if h == .Late && w >= th.RING do want = c[w] if c[w] >> 6 == was[w] >> 6 - 4 || was[w] >> 6 == 1 else 0
			testing.expectf(t, c[w] == want, "%v word %d", h, w)
		}
		testing.expect_value(t, th.broken_rules(&m), 0 if h == .Traitor else 1)
	}
}

@(test)
what_is_handed_over_can_be_a_lie :: proc(t: ^testing.T) {
	for p in ([]u32{0, 65536}) {
		m := quiet(th.HEALER, s = {harm = .Dark, wire = p})
		defer th.free_machine(&m)
		th.deliver(&m, 101, 5, 77, 9)
		testing.expect_value(t, m.cells[101][5], 77 if p == 0 else 0)
	}
}

// A machine that finished and then lost everything is not right.
@(test)
judge_looks_again_at_the_end :: proc(t: ^testing.T) {
	trial := th.Trial{rule = th.HEALER, harm = .Liar, side = 9, meteor = 9, meteor_every = 22, seed = 1, m = 2, n = 1, digits = 1, hold = 16, limit = 60}
	o := run(trial)
	testing.expect(t, o.finished > 6 && o.finished < 22 && o.moments == o.finished + 16, "not the case wanted")
	testing.expect(t, !o.right, "a lost answer passed")
}

@(test)
judge_can_say_no :: proc(t: ^testing.T) {
	idle := rough(.Noise, 1)
	idle.rule = "rest"
	testing.expect(t, !run(idle).right, "a machine that does nothing passed")
	drowned := rough(.Liar, 1)
	drowned.p = rate(3000)
	testing.expect(t, !run(drowned).right, "a drowned machine passed")
	m := quiet(th.HEALER)
	defer th.free_machine(&m)
	m.cells[300][th.RING] ~= 1
	testing.expect_value(t, th.wrong_cells(&m, 3), 1)
	testing.expect_value(t, th.untrue_words(&m), 1)
}

@(test)
reader_hears_lies :: proc(t: ^testing.T) {
	m := quiet(th.HEALER, s = {harm = .Liar, wire = rate(2000), seed = 5})
	defer th.free_machine(&m)
	delete(m.history[len(m.history) - 1])
	m.history[len(m.history) - 1] = make([]u8, m.places)
	copy(m.history[len(m.history) - 1], m.history[0]) // the start is the answer: 01
	right: [2]int
	for n, k in ([]int{1, 99}) do for _ in 0 ..< 500 do right[k] += int(th.read_all(&m, 3, 2, n))
	testing.expect(t, abs(right[0] - 320) < 60, "one cell per digit should be right in 64 of 100") // .8 * .8
	testing.expect_value(t, right[1], 500)
}
