package tests

import "core:testing"
import th "../src"

// Doubling and rule 110 on sheets without failures follow the plain values.
@(test)
perfect_machine_is_right :: proc(t: ^testing.T) {
	for program in th.Program do for h in th.Healer {
		start, last: [40]u8
		th.start_values(program, start[:], 3)
		o := th.run_machine({program = program, healer = h, places = 40, w = 9, h = 7, ticks = 120}, start[:], 1, last[:])
		testing.expect(t, o.right && o.first_wrong == 0 && o.failures == 0 && o.most_wrong == 0)
	}
}

@(test)
known_numbers :: proc(t: ^testing.T) {
	start, last: [40]u8
	start[0] = 1
	th.run_machine({program = .Double, healer = .Classic, places = 40, w = 8, h = 8, ticks = 100}, start[:], 100, last[:])
	want := "1267650600228229401496703205376" // 2^100
	for i in 0 ..< len(want) do testing.expect_value(t, last[i], want[len(want) - 1 - i] - '0')
	testing.expect_value(t, last[len(want)], 0)
}

@(test)
vote_counts_every_size :: proc(t: ^testing.T) {
	r := th.Rng{5}
	for h in th.Healer {
		v := th.healer(h)
		from, into: [10]u64
		for &x in from do x = th.next(&r) & 0x7FF
		th.vote_plane(v, 11, 0x7FF, from[:], into[:])
		for y in 0 ..< 10 do for x in 0 ..< 11 {
			n := 0
			ask := v.ask
			for a in ask[:v.n] do n += int(from[(y + a.dy) %% 10] >> uint((x + a.dx) %% 11) & 1)
			testing.expect_value(t, into[y] >> uint(x) & 1, 1 if 2 * n > v.n else 0)
		}
	}
}

@(test)
patterns_are_what_they_say :: proc(t: ^testing.T) {
	sizes := [th.Healer]int{.Alone = 1, .Cross = 5, .Block = 9, .Classic = 3, .Tee = 5, .Great = 31}
	for h in th.Healer {
		testing.expect_value(t, th.healer(h).n, sizes[h])
		testing.expect_value(t, th.is_eroder(th.healer(h)), h == .Classic || h == .Tee || h == .Great)
	}
	tee := th.healer(.Tee)
	testing.expect_value(t, tee.ask[0], th.Ask{-1, -1})
	testing.expect_value(t, tee.ask[4], th.Ask{0, 1})
}

// Toom's hole: a square of side s needs 2s - 1 ticks. Fair-looking votes leave it open for ever.
@(test)
holes_close :: proc(t: ^testing.T) {
	for s in 1 ..= 12 do testing.expect_value(t, th.hole_closes(th.healer(.Classic), 40, 40, s, 200), 2 * s - 1)
	testing.expect_value(t, th.hole_closes(th.healer(.Cross), 40, 40, 2, 2000), -1)
	testing.expect_value(t, th.hole_closes(th.healer(.Alone), 40, 40, 1, 2000), -1)
}

@(test)
shapes_of_the_window :: proc(t: ^testing.T) {
	for want, i in ([4][2]int{{3, 10}, {5, 21}, {7, 8}, {9, 1}}) {
		v := th.window_votes(want[0])
		defer delete(v)
		testing.expectf(t, len(v) == want[1], "row %d: %d", i, len(v))
	}
}

// Failures arrive as often as asked: 2^20 cells at each chance, within five standard deviations.
@(test)
chance_is_fair :: proc(t: ^testing.T) {
	r := th.Rng{9}
	for p in ([5]int{1, 655, 3277, 16384, 45000}) {
		n := 0
		for _ in 0 ..< 1 << 14 do n += int(th.popcount(th.chance(&r, u32(p))))
		off := n - p * 16
		testing.expectf(t, off * off <= 25 * 16 * p, "%d of 65536: %d", p, n)
	}
	testing.expect_value(t, th.chance(&r, 0), 0)
	testing.expect_value(t, th.chance(&r, 65536), ~u64(0))
}

// Three wrong answers cannot be outvoted; the healer must notice nothing when no cell fails, and die when half of them lie.
@(test)
half_liars_kill :: proc(t: ^testing.T) {
	for h in th.Healer {
		start, last: [30]u8
		start[0] = 1
		o := th.run_machine({program = .Double, healer = h, kind = .Liar, places = 30, w = 16, h = 16, ticks = 90, p = 5500, seed = 1}, start[:], 1, last[:])
		testing.expect(t, o.first_wrong > 0)
	}
}

// A liar is always wrong and a failure is counted once.
@(test)
liars_lie :: proc(t: ^testing.T) {
	for program in th.Program {
		s := th.make_sheaf(program, 10, 12, 6, th.healer(.Classic))
		defer th.free_sheaf(&s)
		truth: [10]u8
		failed: [60]u64
		th.start_values(program, truth[:], 2)
		th.fill(&s, truth[:])
		r := th.Rng{4}
		th.harm(&s, &r, .Liar, 9000, truth[:], failed[:])
		total := 0
		for x in 0 ..< 10 do for y in 0 ..< 6 {
			testing.expect_value(t, th.wrong_row(&s, x, y, truth[:]), failed[x * 6 + y])
			total += int(th.popcount(failed[x * 6 + y]))
		}
		testing.expect(t, total > 50)
	}
}

// The hole and the dead cells really are struck.
@(test)
holes_and_dead_cells_happen :: proc(t: ^testing.T) {
	start, last: [40]u8
	start[0] = 1
	c := th.Run{program = .Double, healer = .Classic, kind = .Liar, places = 40, w = 32, h = 32, ticks = 60, seed = 3}
	c.hole = 10
	o := th.run_machine(c, start[:], 1, last[:])
	testing.expect_value(t, o.most_wrong, 100)
	testing.expect(t, o.right)
	c.hole, c.dead = 0, 100
	o = th.run_machine(c, start[:], 1, last[:])
	testing.expect(t, o.failures > 60 * 40 * 8 && o.failures < 60 * 40 * 13)
}

// While cells fail, lopsided votes close a hole that the fair ones let grow until it has eaten the sheet.
@(test)
only_lopsided_votes_heal_under_fire :: proc(t: ^testing.T) {
	p := th.per_10000(100)
	testing.expect_value(t, th.hole_heals(th.healer(.Block), 2, 64, 16, 1500, p, 1), -1)
	testing.expect_value(t, th.hole_heals(th.healer(.Cross), 2, 64, 16, 1500, p, 1), -1)
	for h in ([3]th.Healer{.Classic, .Tee, .Great}) do testing.expect(t, th.hole_heals(th.healer(h), 2, 64, 16, 1500, p, 1) > 0)
	testing.expect_value(t, th.hole_heals(th.healer(.Classic), 1, 64, 16, 100, 0, 1), 31)
}

// The judge calls digits wrong that are too small and digits that are too large, at the first tick.
@(test)
judge_sees_both_sides :: proc(t: ^testing.T) {
	start, last: [6]u8
	start[0] = 4 // doubles to 8: dark cells read 0, lying cells read 15 - 8 = 7 and fifteens in the empty places
	c := th.Run{program = .Double, healer = .Tee, places = 6, w = 8, h = 8, ticks = 3, p = 10000}
	c.kind = .Dark
	o := th.run_machine(c, start[:], 1, last[:])
	testing.expect(t, o.first_wrong == 1 && !o.right && o.most_wrong == 64 && last[0] == 0)
	c.kind = .Liar
	o = th.run_machine(c, start[:], 1, last[:])
	testing.expect(t, o.first_wrong == 1 && last[0] == 7 && last[1] == 15)
}
