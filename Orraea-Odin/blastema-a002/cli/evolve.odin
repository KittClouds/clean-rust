package main

import nm "../../nemesis/src"
import bl "../src"
import "core:slice"
import "core:sync"
import "core:thread"

THREADS :: 4 // also the number of climbers

run_threads :: proc(s: ^$S, f: proc(s: ^S)) {
	ts: [THREADS]^thread.Thread
	for &t in ts { t = thread.create_and_start_with_poly_data(s, f, context) }
	for t in ts { thread.destroy(t) }
}

// `mix` starts with h ~ word, so a small seed beside a small number would give two parts the same lives. The seed goes
// into the upper half.
seed_of :: proc(seed: u64, i: int) -> u64 { return nm.mix(seed << 32, u64(i)) }

make_lives :: proc(n: int, seed: u64, hs: []bl.Habitat) -> []bl.Life {
	lives := make([]bl.Life, n)
	for &l, i in lives { bl.live(&l, seed_of(seed, i), hs) }
	return lives
}

make_herds :: proc(lives: []bl.Life) -> []bl.Herd {
	herds := make([]bl.Herd, len(lives) / bl.SIDE)
	for &l, i in lives { bl.herd_put(&herds[i / bl.SIDE], i % bl.SIDE, &l) }
	return herds
}

hits :: proc(g: ^bl.Genome, herds: []bl.Herd) -> (sum: int) {
	for &h in herds { sum += bl.herd_run(g, &h) }
	return
}

from_nemesis :: proc(code: u64) -> (j: bl.Job) {
	p, ok := nm.decode(code)
	assert(ok)
	j.n = p.n
	for s, i in p.steps {
		if i >= p.n { break }
		j.steps[i] = {s.op, s.a + (3 if s.a >= nm.LEAVES else 0), s.b + (3 if s.b >= nm.LEAVES else 0)}
	}
	return
}

// What the climbers may change, and how much room they have.
Kind :: struct {
	steps: int, // of all jobs together
	each:  int, // of one job, so also the most that runs on a tick
	moody: bool, // may the programs read the feelings
	third: bl.Third,
}

change :: proc(g: ^bl.Genome, luck: ^nm.Rng, k: Kind) {
	leaf :: proc(luck: ^nm.Rng, i: int, k: Kind) -> u8 {
		for { l := u8(nm.below(luck, u32(bl.LEAVES + i))); if l < bl.TASTE || l > bl.NEWS || (k.moody && (l != bl.NEWS || k.third != .NONE)) { return l } }
	}
	any_step :: proc(luck: ^nm.Rng, i: int, k: Kind) -> nm.Step { return {nm.Op(nm.below(luck, 9)), leaf(luck, i, k), leaf(luck, i, k)} }
	for {
		if g.n > 1 && nm.chance(luck, 35) {
			switch nm.below(luck, 4 if k.third == .NONE else 6) {
			case 0:
				f := u8(nm.below(luck, u32(g.n)))
				row := &g.fate[nm.below(luck, bl.CUTS + 1)][nm.below(luck, bl.CUTS + 1)]
				if k.third == .NONE || nm.chance(luck, 50) { row^ = f } else { row[nm.below(luck, bl.NEWS_CUTS + 1)] = f }
			case 1:
				cuts := &g.taste if nm.chance(luck, 50) else &g.trust
				cuts[nm.below(luck, bl.CUTS)] += i32(nm.below(luck, 513)) - 256
				slice.sort(cuts[:])
			case 2: g.slow = uint(clamp(int(g.slow) + int(nm.below(luck, 3)) - 1, 2, 8))
			case 3: // a whole patch of moods takes one job
				a, b := nm.below(luck, bl.CUTS + 1), nm.below(luck, bl.CUTS + 1)
				c, d := nm.below(luck, bl.CUTS + 1), nm.below(luck, bl.CUTS + 1)
				f := u8(nm.below(luck, u32(g.n)))
				low, high := u32(0), u32(bl.NEWS_CUTS)
				if k.third != .NONE && nm.chance(luck, 50) {
					low, high = nm.below(luck, bl.NEWS_CUTS + 1), nm.below(luck, bl.NEWS_CUTS + 1)
					if low > high { low, high = high, low }
				}
				for i in min(a, b) ..= max(a, b) { for j in min(c, d) ..= max(c, d) { for m in low ..= high { g.fate[i][j][m] = f } } }
			case 4:
				reach := i32(128 if k.third == .TOLD || k.third == .MOVED else 48)
				g.news[nm.below(luck, bl.NEWS_CUTS)] += i32(nm.below(luck, u32(2 * reach + 1))) - reach
				slice.sort(g.news[:])
			case 5: g.news_slow = uint(clamp(int(g.news_slow) + int(nm.below(luck, 3)) - 1, 1, 8))
			}
		} else if k.moody && nm.chance(luck, 5) {
			which := &g.slow if k.third == .NONE || nm.chance(luck, 50) else &g.news_slow
			which^ = uint(clamp(int(which^) + int(nm.below(luck, 3)) - 1, 1 if which == &g.news_slow else 2, 8))
		} else {
			j := &g.jobs[nm.below(luck, u32(g.n))]
			at := int(nm.below(luck, u32(j.n)))
			s := &j.steps[at]
			switch nm.below(luck, 6) {
			case 0: s.op = nm.Op(nm.below(luck, 9))
			case 1: s.a = leaf(luck, at, k)
			case 2: s.b = leaf(luck, at, k)
			case 3: s^ = any_step(luck, at, k)
			case 4: // a new step in the middle, read by the one behind it
				all := 0
				for q in g.jobs[:g.n] { all += q.n }
				if all >= k.steps || j.n >= k.each { break }
				for i := j.n; i > at; i -= 1 {
					j.steps[i] = j.steps[i - 1]
					if int(j.steps[i].a) >= bl.LEAVES + at { j.steps[i].a += 1 }
					if int(j.steps[i].b) >= bl.LEAVES + at { j.steps[i].b += 1 }
				}
				j.n += 1
				s^ = any_step(luck, at, k)
				if nm.chance(luck, 50) { j.steps[at + 1].a = u8(bl.LEAVES + at) } else { j.steps[at + 1].b = u8(bl.LEAVES + at) }
			case 5: // one step goes; who read it reads its first operand
				if j.n == 1 { break }
				instead := s.a
				for i in at + 1 ..< j.n {
					q := j.steps[i]
					for o in ([?]^u8{&q.a, &q.b}) { if int(o^) == bl.LEAVES + at { o^ = instead } else if int(o^) > bl.LEAVES + at { o^ -= 1 } }
					j.steps[i - 1] = q
				}
				j.n -= 1
				j.steps[j.n] = {}
			}
		}
		if nm.chance(luck, 50) { return }
	}
}

// Climbers with their own luck. A slightly worse genome is taken now and then, less and less often, and now and then a
// climber goes on from the best that any of them has found. Every contender gets this same climb with the same number of
// tries on the same lives.
climb :: proc(start: ^bl.Genome, herds: []bl.Herd, k: Kind, tries: int, seed: u64) -> (best: bl.Genome, top: int) {
	ROUNDS :: 40 // the climbers wait for each other after each, so the result does not depend on their speed
	Climber :: struct { now, best: bl.Genome, have, top: int, by: []int, luck: nm.Rng }
	Shared :: struct { herds: []bl.Herd, k: Kind, tries, round, next: int, climbers: [THREADS]Climber }
	s := new(Shared)
	defer free(s)
	s.herds, s.k, s.tries = herds, k, tries
	for &c, i in s.climbers {
		c.now, c.luck, c.by = start^, {seed_of(seed, i)}, make([]int, len(herds))
		for &h, n in herds { c.by[n] = bl.herd_run(start, &h); c.have += c.by[n] }
		c.best, c.top = c.now, c.have
	}
	for round in 0 ..< ROUNDS {
		s.round, s.next = round, 0
		run_threads(s, proc(s: ^Shared) {
			c := &s.climbers[sync.atomic_add(&s.next, 1)]
			by := make([]int, len(s.herds))
			defer delete(by)
			all := s.tries * ROUNDS
			for t in 0 ..< s.tries {
				try := c.now
				change(&try, &c.luck, s.k)
				give := len(s.herds) * bl.SIDE * bl.LIFE * (all - s.round * s.tries - t) / all / 400
				bar := c.have - int(nm.below(&c.luck, u32(give) + 1))
				h, was := 0, 0
				for &herd, n in s.herds {
					by[n] = bl.herd_run(&try, &herd)
					h += by[n]
					was += c.by[n]
					// hopeless after a part of the lives: far below what the present genome did on the same ones
					if was - h > give + bl.SIDE * bl.LIFE / 100 { h = -1; break }
				}
				if h < bar { continue }
				c.now, c.have = try, h
				copy(c.by, by)
				if h > c.top { c.best, c.top = try, h }
			}
		})
		first := 0
		for c, i in s.climbers { if c.top > s.climbers[first].top { first = i } }
		best, top = s.climbers[first].best, s.climbers[first].top
		for &c in s.climbers {
			if !nm.chance(&c.luck, 25) { continue }
			c.now, c.have = best, 0
			for &h, n in herds { c.by[n] = bl.herd_run(&best, &h); c.have += c.by[n] }
		}
	}
	for c in s.climbers { delete(c.by) }
	return
}
