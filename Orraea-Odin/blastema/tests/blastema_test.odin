package tests

import nm "../../nemesis/src"
import bl "../src"
import "core:testing"

random_genome :: proc(luck: ^nm.Rng) -> (g: bl.Genome) {
	g.n = 1 + int(nm.below(luck, bl.MAX_JOBS))
	g.slow = 2 + uint(nm.below(luck, 6))
	g.blank = nm.chance(luck, 30)
	for &c, i in g.taste { c = i32(2049 + i * 700) + i32(nm.below(luck, 600)) }
	for &c, i in g.trust { c = i32(200 + i * 250) + i32(nm.below(luck, 200)) }
	for &row in g.fate { for &f in row { f = u8(nm.below(luck, u32(g.n))) } }
	for &j in g.jobs[:g.n] {
		j.n = 1 + int(nm.below(luck, bl.MAX_STEPS))
		for i in 0 ..< j.n { j.steps[i] = {nm.Op(nm.below(luck, 9)), u8(nm.below(luck, u32(bl.LEAVES + i))), u8(nm.below(luck, u32(bl.LEAVES + i)))} }
		// most random programs forget everything; let the last step hold on to r and x
		j.steps[j.n - 1] = {.ADD, nm.X, u8(bl.LEAVES + j.n - 2) if j.n > 1 else nm.R}
	}
	return
}

HOMES := [?]bl.Habitat{{.SIGNS, 5, 50}, {.TARGETS, 25, 20}, {.SIGNS, 30, 100}, {.TARGETS, 0, 10}}

@(test)
one_by_one_and_side_by_side_agree :: proc(t: ^testing.T) {
	lives := make([]bl.Life, bl.SIDE)
	defer delete(lives)
	h := new(bl.Herd)
	defer free(h)
	for &l, i in lives {
		bl.live(&l, u64(i) + 1000, HOMES[:])
		bl.herd_put(h, i, &l)
	}
	luck := nm.Rng{7}
	some, jobs_used := 0, 0
	for _ in 0 ..< 60 {
		g := random_genome(&luck)
		testing.expect(t, bl.genome_valid(&g))
		each: [bl.SIDE]i32
		sum := bl.herd_run(&g, h, &each)
		check := 0
		for &l, i in lives {
			tissue := bl.tissue_start()
			own := i32(0)
			used: u8
			for &x, k in l.x {
				a, sole := bl.tissue_step(&g, &tissue, &x)
				own += i32(sole && a == l.key[k])
				used |= 1 << tissue.job
			}
			jobs_used += int(used & (used - 1) != 0)
			testing.expect_value(t, each[i], own)
			check += int(own)
		}
		testing.expect_value(t, sum, check)
		wrong := bl.SIDE * bl.LIFE - sum
		testing.expect_value(t, bl.herd_run(&g, h, nil, wrong), sum)
		if wrong > 0 { testing.expect_value(t, bl.herd_run(&g, h, nil, wrong - 1), -1) }
		some += int(sum > bl.SIDE * bl.LIFE / 4)
	}
	testing.expect(t, some > 5, "some of these genomes do hunt")
	testing.expect(t, jobs_used > 300, "cells do change jobs")
}

@(test)
a_job_of_nemesis_scores_as_in_nemesis :: proc(t: ^testing.T) {
	// the same program on the same streams, once by Nemesis' own arena
	b := new([1]nm.Block)
	defer free(b)
	rng := nm.Rng{99}
	nm.fill(&b[0], &rng, .PARITY, 20, 50)
	code := u64(1179164552179740)
	p, _ := nm.decode(code)
	bench := new(nm.Bench)
	defer free(bench)
	nm.bench_start(bench)
	want := nm.play(bench, p, b[:], 0)
	g := bl.Genome{n = 1, slow = 5}
	g.jobs[0].n = p.n
	for i in 0 ..< p.n { s := p.steps[i]; g.jobs[0].steps[i] = {s.op, s.a + (s.a >= nm.LEAVES ? 2 : 0), s.b + (s.b >= nm.LEAVES ? 2 : 0)} }
	got := 0
	for e in 0 ..< nm.SIDE {
		tissue := bl.tissue_start()
		for k in 0 ..< nm.TICKS {
			x := bl.see(b[0].mask[k][e], .SIGNS)
			a, sole := bl.tissue_step(&g, &tissue, &x)
			got += int(sole && a == b[0].key[k][e])
		}
	}
	testing.expect_value(t, got, want)
}

@(test)
the_moods_say_what_they_should :: proc(t: ^testing.T) {
	g := bl.Genome{n = 1, slow = 4}
	g.jobs[0] = {n = 1}
	g.jobs[0].steps[0] = {.MAX, nm.X, nm.X} // answers with what it sees now
	l := new(bl.Life)
	defer free(l)
	last := i32(0)
	for noise in ([?]u8{0, 10, 20, 30, 40}) {
		bl.live(l, 5, {{.SIGNS, noise, 200}})
		tissue := bl.tissue_start()
		sum := i32(0)
		for &x, i in l.x { bl.tissue_step(&g, &tissue, &x); if i >= 512 { sum += tissue.taste } }
		mean := sum / (bl.LIFE - 512)
		if noise == 0 { testing.expect(t, abs(mean - 2048) < 32) }
		testing.expect(t, mean > last, "more lies taste stronger")
		last = mean
	}
}

@(test)
lives_keep_their_promises :: proc(t: ^testing.T) {
	l := new(bl.Life)
	defer free(l)
	homes := [?]bl.Habitat{{.SIGNS, 0, 30}, {.TARGETS, 0, 60}, {.SIGNS, 0, 90}}
	changes := 0
	for seed in u64(0) ..< 50 {
		bl.live(l, seed, homes[:])
		stay := 0
		for i in 0 ..< bl.LIFE {
			testing.expect(t, l.key[i] >= 1 && l.key[i] <= 15)
			testing.expect_value(t, l.x[i][l.key[i]], 8) // without lies the right lane sees all of it
			if i == 0 { continue }
			stay += 1
			if l.key[i] != l.key[i - 1] { testing.expect(t, stay <= 90); stay = 0 }
			changes += int(l.home[i] != l.home[i - 1])
		}
	}
	testing.expect(t, changes > 100 && changes < 300)
}

@(test)
bad_genomes_are_refused :: proc(t: ^testing.T) {
	luck := nm.Rng{3}
	good := random_genome(&luck)
	for good.n < 2 { good = random_genome(&luck) }
	testing.expect(t, bl.genome_valid(&good))
	g := good; g.n = 0; testing.expect(t, !bl.genome_valid(&g))
	g = good; g.n = bl.MAX_JOBS + 1; testing.expect(t, !bl.genome_valid(&g))
	g = good; g.jobs[1].n = 0; testing.expect(t, !bl.genome_valid(&g))
	g = good; g.jobs[0].steps[0].a = bl.LEAVES; testing.expect(t, !bl.genome_valid(&g))
	g = good; g.fate[3][4] = u8(g.n); testing.expect(t, !bl.genome_valid(&g))
	g = good; g.taste[3], g.taste[4] = g.taste[4], g.taste[3]; testing.expect(t, !bl.genome_valid(&g))
	g = good; g.slow = 0; testing.expect(t, !bl.genome_valid(&g))
}
