package tests

import "core:math/bits"
import "core:testing"
import th "../src"

@(test)
votes_have_the_right_sizes :: proc(t: ^testing.T) {
	want := [th.Healer]int{.Alone = 1, .Block = 9, .Classic = 3, .Tee = 5, .Great = 31}
	for h in th.Healer do testing.expect_value(t, th.vote_from(th.PATTERNS[h]).n, want[h])
}

// The program multiplies: checked against carrying by hand for every symbol and token.
@(test)
program_is_multiplication :: proc(t: ^testing.T) {
	for m in 2 ..= 3 {
		p := th.multiply_program(m)
		for s in u8(0) ..< 16 do for token in u8(0) ..< 4 {
			v := th.apply(&p, s | 3 << 4, token << 4 | 7) // the own lane and the neighbour's symbol must not matter
			switch {
			case s == th.BLANK: testing.expect_value(t, v, s | token << 4)
			case s < 10 && token > 0:
				testing.expect_value(t, int(v & 15) + 10 * (int(v >> 4) - 1), m * int(s) + int(token) - 1)
			case: testing.expect_value(t, v, s)
			}
		}
	}
}

@(test)
perfect_line_halts_with_the_answer :: proc(t: ^testing.T) {
	line := th.start_line(100, 31)
	defer delete(line)
	p := th.multiply_program(2)
	next := make([]u8, len(line))
	defer delete(next)
	for _ in 0 ..< 231 {
		th.perfect_step(&p, line, next)
		copy(line, next)
	}
	want := "1267650600228229401496703205376" // 2^100
	for i in 0 ..< 31 do testing.expect_value(t, line[131 - i], want[i] - '0')
	th.perfect_step(&p, line, next)
	for v, x in line do testing.expect_value(t, next[x], v)
}

// Counting eight values at once gives what counting each alone gives.
@(test)
polls_count_right :: proc(t: ^testing.T) {
	r := th.Rng{3}
	for round in 0 ..< 2000 {
		n := 1 + round % 31
		need := n / 2 + 1
		held: [31]u64
		late: [31]int
		p: th.Poll
		for i in 0 ..< n {
			held[i] = th.next(&r) & (th.next(&r) | (0 if round % 2 == 0 else max(u64)))
			late[i] = th.below(&r, 64) - 32 if round % 3 == 0 else th.below(&r, 5) - 2
			th.poll_add(&p, held[i], late[i])
		}
		got, solid := th.poll_values(&p), th.poll_solid(&p, need)
		for back in 0 ..< th.KEEP {
			known := 0
			lit: [6]int
			for i in 0 ..< n do if at := late[i] + back; at >= 0 && at < th.KEEP && held[i] >> uint(8 * at + 6) & 1 == 1 {
				known += 1
				for &c, b in lit do c += int(held[i] >> uint(8 * at + b) & 1)
			}
			value, all := th.KNOWN if known > 0 else 0, true
			for c, b in lit {
				if 2 * c > known do value |= 1 << uint(b)
				if c < need && known - c < need do all = false
			}
			testing.expect_value(t, int(got >> uint(8 * back) & 255), value)
			testing.expect_value(t, solid >> uint(8 * back) & 255, u64(1) if all else 0)
		}
	}
}

@(test)
tally_is_a_majority :: proc(t: ^testing.T) {
	r := th.Rng{4}
	for n in ([]int{1, 3, 5, 9, 31}) {
		tally := th.tally_start(n)
		count: [64]int
		for _ in 0 ..< n {
			w := th.next(&r)
			for &c, b in count do c += int(w >> uint(b) & 1)
			th.tally_add(&tally, w)
		}
		words := transmute([8]u64)tally.c[4]
		for c, b in count do testing.expect_value(t, words[3] >> uint(b) & 1, u64(1) if 2 * c > n else 0)
	}
}

// Damaged cells that all name one step do not outvote honest ones spread over several.
@(test)
crowd_beats_the_single_loudest :: proc(t: ^testing.T) {
	a: th.Answers
	for s, i in ([?]u8{8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 44, 44, 44, 44, 44}) do th.note(&a, i, &{step = s})
	from := th.crowd(&a)
	testing.expect_value(t, from + th.middle(&a, from, 8), 9) // the five at 44 look far behind: eight of the fifteen are at 9 or ahead
}

// A minority that alone knows the newest step cannot decide its value.
@(test)
silence_counts_against :: proc(t: ^testing.T) {
	a: th.Answers
	for i in 0 ..< 9 do th.note(&a, i, &{step = 6 if i < 3 else 5, held = 0x4141 if i < 3 else 0x42})
	held, solid := th.recall(&a, 9, 6, 5)
	testing.expect_value(t, held & 255, 0x41)
	testing.expect_value(t, solid & 255, 0)
	testing.expect_value(t, solid >> 8 & 255, 1) // step 5: three say 1, six say 2
	testing.expect_value(t, held >> 8 & 255, 0x42)
	testing.expect_value(t, held >> 16 & 255, 0) // step 4: nobody
}

calm :: proc(h: th.Healer, side: int, seed: u64) -> th.Trial {
	return {healer = h, side = side, seed = seed, m = 3, n = 8, digits = 4, hold = 20, limit = 400}
}

// Without failures no cell ever holds a wrong value, whatever the vote, and the machine always finishes.
@(test)
calm_machines_are_never_wrong :: proc(t: ^testing.T) {
	for h in th.Healer do for side in ([]int{3, 9, 20}) do for seed in u64(1) ..= 3 {
		c := calm(h, side, seed)
		line := th.start_line(c.n, c.digits)
		defer delete(line)
		m := th.make_machine(c.setup, th.multiply_program(3), line, 21)
		defer th.free_machine(&m)
		for m.moments < 400 && !th.finished(&m) {
			th.moment(&m)
			for x in 0 ..< m.places do testing.expectf(t, th.wrong_cells(&m, x) == 0, "%v side %d seed %d moment %d place %d reached %v", h, side, seed, m.moments, x, m.reached)
		}
		testing.expect(t, th.finished(&m) && th.wrong_programs(&m) == 0)
		a := th.answer(&m, c.n + 1, c.digits)
		defer delete(a)
		testing.expect_value(t, a, "6561")
	}
}

// Damage arrives at the rate asked for, and each kind does what it says.
@(test)
damage_is_what_it_says :: proc(t: ^testing.T) {
	line := th.start_line(4, 3)
	defer delete(line)
	for harm in th.Harm {
		m := th.make_machine({healer = .Block, harm = harm, side = 40, p = 6554, wire = 6554, dead = 6554, spoiled = 13107, seed = 2}, th.multiply_program(2), line, 12)
		defer th.free_machine(&m)
		cells := len(m.cells)
		dead := 0
		for s in m.speed do if s == 0 do dead += 1
		testing.expect(t, abs(dead - cells / 10) < cells / 50)
		broken := th.wrong_programs(&m)
		testing.expect(t, abs(broken - cells * 28 / 100) < cells / 40)
		th.moment(&m)
		testing.expect(t, abs(m.lies * 10 - m.updates * 27) < m.updates)
		testing.expect(t, m.strikes * 10 > cells && m.strikes * 10 < cells * 2)
		m.reached[2] = 9
		c := th.lie(&m, 2, 9)
		v := u64(127 ~ th.true_value(&m, 2, 9))
		#partial switch harm {
		case .Dark: testing.expect(t, c == {})
		case .Liar: testing.expect(t, c.step == 9 && c.held & 255 == v && c.program[0] == ~m.program[0])
		case .Hasty: testing.expect(t, c.step == 10 && c.held >> 8 & 255 == v)
		case .Late: testing.expect(t, c.step == 8 && c.held & 255 == u64(127 ~ th.true_value(&m, 2, 8)))
		}
	}
}

@(test)
meteor_hits_every_sheet :: proc(t: ^testing.T) {
	line := th.start_line(4, 3)
	defer delete(line)
	m := th.make_machine({healer = .Great, harm = .Liar, side = 12, seed = 9}, th.multiply_program(2), line, 12)
	defer th.free_machine(&m)
	th.meteor(&m, 5)
	for x in 0 ..< m.places do testing.expect_value(t, th.wrong_cells(&m, x), 25)
	testing.expect_value(t, th.wrong_programs(&m), 25 * m.places)
}

// The judge must be able to say no: a machine that heals nothing fails under failures, one overwhelmed fails, one within its
// limit passes, and a reader who asks one cell does worse than one who asks nine.
@(test)
judge_says_yes_and_no :: proc(t: ^testing.T) {
	c := calm(.Alone, 12, 1)
	c.harm, c.p = .Liar, 655
	o := th.run_trial(c)
	defer delete(o.answer)
	testing.expect(t, !o.right || o.first_wrong > 0)
	c = calm(.Great, 16, 1)
	c.harm, c.p, c.wire = .Liar, 9000, 9000
	delete(o.answer)
	o = th.run_trial(c)
	testing.expect(t, !o.right && o.first_wrong > 0)
	c.p, c.wire = 1311, 1311
	delete(o.answer)
	o = th.run_trial(c)
	testing.expect(t, o.right && o.first_wrong == 0 && o.answer == "6561")
	testing.expect(t, o.reads[0] < o.reads[1] && o.reads[0] > 500 && o.reads[2] == 1000)
}

// A program that is damaged heals: every cell copy, from a start with one in five spoiled.
@(test)
spoiled_programs_heal :: proc(t: ^testing.T) {
	c := calm(.Great, 16, 3)
	c.harm, c.spoiled = .Liar, 13107
	o := th.run_trial(c)
	defer delete(o.answer)
	testing.expect(t, o.right && o.broken == 0 && o.wrong == 0)
}

@(test)
chance_is_fair :: proc(t: ^testing.T) {
	r := th.Rng{8}
	n := u64(0)
	for _ in 0 ..< 20000 do n += bits.count_ones(th.chance(&r, 6554))
	testing.expect(t, n > 126000 && n < 130000)
	testing.expect_value(t, th.chance(&r, 0), 0)
}

// The line has two ends: what the last place sends does not come round to the first.
@(test)
line_is_no_ring :: proc(t: ^testing.T) {
	p := th.multiply_program(2)
	line := [3]u8{th.BLANK, 4, th.BLANK | 3 << 4}
	next: [3]u8
	th.perfect_step(&p, line[:], next[:])
	testing.expect_value(t, next, [3]u8{th.BLANK, 4, th.BLANK})
}
