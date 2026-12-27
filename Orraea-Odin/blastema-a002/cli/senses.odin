package main

import bl "../src"
import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:strings"

still_life :: proc(seed: u64, h: bl.Habitat, n: int) -> []bl.Life {
	return make_lives(n, seed << 16 | u64(h.prey) << 24 | u64(h.noise) << 8 | u64(h.dwell), {h})
}

// The third feeling in the first Blastema, which has no use for it: its mean and spread in 256ths, quick and slow to forget,
// for each kind of it.
hear :: proc(r: Round, from, to: string) -> int {
	first, ok := genome_file(from, "first")
	if !ok { return 1 }
	b: strings.Builder
	fmt.sbprintln(&b, "third,slow,prey,noise,stay,mean,spread,taste,trust")
	for third in ([?]bl.Third{.STRANGER, .FAKE, .MOVED}) { for slow in ([?]uint{3, 6}) {
		g := first
		g.third, g.news_slow = third, slow
		for prey in bl.Prey { for noise in ([?]u8{0, 10, 25, 35}) { for stay in ([?]u8{10, 50, 200}) {
			lives := still_life(r.seeds + HEAR, {prey, noise, stay, r.beat}, 32)
			defer delete(lives)
			sum, squares, taste, trust, n := 0, 0, 0, 0, 0
			for &l in lives {
				t := bl.tissue_start()
				for &x, i in l.x {
					bl.tissue_step(&g, &t, &x)
					if i < 256 { continue }
					sum += int(t.news)
					squares += int(t.news) * int(t.news)
					taste += int(t.taste)
					trust += int(t.trust)
					n += 1
				}
			}
			mean := f64(sum) / f64(n)
			fmt.sbprintfln(&b, "%v,%d,%v,%d,%d,%.1f,%.1f,%.1f,%.1f", third, slow, prey, noise, stay, mean, sqrt(f64(squares) / f64(n) - mean * mean), f64(taste) / f64(n), f64(trust) / f64(n))
		} } }
	} }
	_ = os.write_entire_file(fmt.tprintf("%s/hear.csv", to), transmute([]u8)strings.to_string(b))

	// How much of the pace stays unexplained once taste and trust are known, without and with each third feeling: the share of
	// the variance of its logarithm that is left inside groups of equal steps. The feeling is cut into four equal shares.
	strings.builder_reset(&b)
	fmt.sbprintln(&b, "third,slow,unexplained_percent")
	hs := training_habitats(r)
	lives := make_lives(256, r.seeds + BLIND, hs)
	defer delete(lives)
	n := len(lives) * bl.LIFE
	mood, news, order, pace := make([]int, n), make([]i32, n), make([]i32, n), make([]f64, n)
	for third in ([?]bl.Third{.NONE, .FAKE, .STRANGER, .MOVED}) { for slow in ([?]uint{3, 6}) {
		g := first
		g.third, g.news_slow = third, slow
		for &l, k in lives {
			t := bl.tissue_start()
			for &x, i in l.x {
				bl.tissue_step(&g, &t, &x)
				at := k * bl.LIFE + i
				mood[at] = (bl.step_of(g.taste[:], t.taste) * 8 + bl.step_of(g.trust[:], t.trust)) * 4
				news[at], pace[at] = t.news, math.log2(f64(l.pace[i]))
			}
		}
		copy(order, news)
		slice.sort(order)
		count, sum, squares: [256]f64
		all, all_squares := 0.0, 0.0
		for p, i in pace {
			at := mood[i]
			if third != .NONE { for k in 1 ..= 3 { at += int(news[i] > order[n * k / 4]) } }
			count[at] += 1
			sum[at] += p
			squares[at] += p * p
			all += p
			all_squares += p * p
		}
		left := 0.0
		for c, i in count { if c > 0 { left += squares[i] - sum[i] * sum[i] / c } }
		fmt.sbprintfln(&b, "%v,%d,%.1f", third, slow, 100 * left / (all_squares - all * all / f64(n)))
	} }
	fmt.print(strings.to_string(b))
	return 0 if os.write_entire_file(fmt.tprintf("%s/blind.csv", to), transmute([]u8)strings.to_string(b)) == nil else 1
}

// Does a cell feel the pace or has it learned a beat? One world at a time, with a beat and without, 32 lives each. A cell that
// counts is good at one pace and not at its neighbours.
beat :: proc(r: Round, from, to: string) -> int {
	b: strings.Builder
	fmt.sbprintln(&b, "prey,noise,beat,stay,cell,right_percent")
	for prey in bl.Prey { for noise in ([?]u8{0, 10, 30}) { for beat in ([?]bool{true, false}) { for stay in ([?]u8{6, 7, 8, 9, 10, 11, 12, 13, 14, 16, 20, 25, 40, 100}) {
		lives := make_lives(32, (r.seeds + BEAT) << 16 | u64(prey) << 24 | u64(noise) << 8 | u64(stay), {{prey, noise, stay, beat}})
		defer delete(lives)
		herds := make_herds(lives)
		defer delete(herds)
		for name in ([?]string{"stem", "dancer", "stemmoved", "stemtold"}) {
			g, ok := genome_file(from, name)
			if !ok { return 1 }
			fmt.sbprintfln(&b, "%v,%d,%v,%d,%s,%.2f", prey, noise, beat, stay, name, pct(hits(&g, herds), len(herds)))
		}
	} } } }
	return 0 if os.write_entire_file(to, transmute([]u8)strings.to_string(b)) == nil else 1
}

// Looks inside the stem cells, in worlds that never change their noise or pace: how often the quick program is on, how many
// answers are right, and how well each program would do there alone. Quick is the program that needs less time to find a
// moved key at 25% noise.
senses :: proc(r: Round, from, to: string) -> int {
	CELLS := [?]string{"first", "stem", "stemnews", "stemfake", "stemmoved", "stemtold", "leanstem", "leanmoved"}
	b: strings.Builder
	fmt.sbprintln(&b, "cell,prey,noise,stay,quick_on_percent,changes_per_100_ticks,right_percent,quick_alone,patient_alone")
	for name in CELLS {
		if !os.exists(fmt.tprintf("%s/%s.txt", from, name)) { continue }
		g, ok := genome_file(from, name)
		if !ok || g.n != 2 { return 1 }
		alone: [2]bl.Genome
		wait: [2]f64
		for &a, k in alone {
			a = {n = 1, slow = 5}
			a.jobs[0] = g.jobs[k]
			wait[k] = ticks_to_find(&a, r)
		}
		quick := int(wait[1] < wait[0])
		fmt.printfln("%s: a moved key is found after %.2f ticks by the quick program, %.2f by the patient one", name, wait[quick], wait[1 - quick])
		for prey in bl.Prey { for noise in ([?]u8{0, 10, 25, 35}) { for stay in ([?]u8{10, 25, 50, 100, 200}) {
			lives := still_life(r.seeds + SENSES, {prey, noise, stay, r.beat}, 64)
			defer delete(lives)
			herds := make_herds(lives)
			defer delete(herds)
			on, moves := 0, 0
			for &l in lives {
				t := bl.tissue_start()
				for &x, i in l.x {
					was := t.job
					bl.tissue_step(&g, &t, &x, l.pace[i])
					on += int(int(t.job) == quick)
					moves += int(i > 0 && was != t.job)
				}
			}
			n := f64(len(lives) * bl.LIFE)
			fmt.sbprintfln(&b, "%s,%v,%d,%d,%.1f,%.1f,%.2f,%.2f,%.2f", name, prey, noise, stay, 100 * f64(on) / n, 100 * f64(moves) / n, pct(hits(&g, herds), len(herds)), pct(hits(&alone[quick], herds), len(herds)), pct(hits(&alone[1 - quick], herds), len(herds)))
		} } }
	}
	return 0 if os.write_entire_file(to, transmute([]u8)strings.to_string(b)) == nil else 1
}

// Ticks from a move of the key to the first right answer; a key that is never found counts as its whole stay.
ticks_to_find :: proc(g: ^bl.Genome, r: Round) -> f64 {
	lives := still_life(r.seeds + SENSES, {.SIGNS, 25, 50, r.beat}, 64)
	defer delete(lives)
	waits, moves := 0, 0
	for &l in lives {
		t := bl.tissue_start()
		since := -1
		for &x, i in l.x {
			if i > 0 && l.key[i] != l.key[i - 1] {
				if since >= 0 { waits += since }
				moves += 1
				since = 0
			}
			a, sole := bl.tissue_step(g, &t, &x)
			if since < 0 { continue }
			if sole && a == l.key[i] { waits += since; since = -1 } else { since += 1 }
		}
	}
	return f64(waits) / f64(moves)
}
