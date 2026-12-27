package main

import nm "../../nemesis/src"
import bl "../src"
import "core:fmt"
import "core:strings"

// In round one the keys moved to a beat and training knew five paces. A cell learned to count to ten. So in round two keys
// stay for irregular times, and the training worlds are drawn at random.
Round :: struct {
	number: int,
	seeds:  u64, // each use of lives adds its own number to this
	beat:   bool,
}
ROUNDS := [2]Round{{1, 40, true}, {2, 50, false}}
WORLDS, TRAIN, CHOICE, TOLD, FINAL, HOMES, SENSES, HEAR, BLIND, BEAT :: 0, 1, 2, 3, 4, 5, 6, 7, 8, 9

// Lives that no contender has met. In round one also other amounts of noise and other paces than in training.
final_habitats :: proc(r: Round) -> (hs: [64]bl.Habitat) {
	NOISE := [8]u8{2, 8, 13, 18, 23, 28, 33, 38} if r.number == 1 else [8]u8{1, 6, 11, 16, 22, 27, 32, 37}
	STAY := [4]u8{12, 30, 60, 120} if r.number == 1 else [4]u8{9, 18, 45, 130}
	for &h, i in hs { h = {bl.Prey(i / 32), NOISE[i / 4 % 8], STAY[i % 4], r.beat} }
	return
}

// Round one: as for the first Blastema, and in addition worlds that never lie. Round two: noise from 0 to 40%, a pace from 8
// to 200 ticks, each doubling of it about equally likely.
training_habitats :: proc(r: Round) -> []bl.Habitat {
	STAY := [5]u8{10, 25, 50, 100, 200}
	hs := make([]bl.Habitat, 90 if r.number == 1 else 512)
	luck := nm.Rng{seed_of(r.seeds + WORLDS, 0)}
	for &h, i in hs {
		if r.number == 1 {
			h = {bl.Prey(i / 45), u8(i / 5 % 9 * 5), STAY[i % 5], r.beat}
			continue
		}
		low := u32(8) << nm.below(&luck, 5)
		h = {bl.Prey(i & 1), u8(nm.below(&luck, 41)), u8(min(low + nm.below(&luck, low), 200)), r.beat}
	}
	return hs
}

FINAL_LIVES :: 4096

// Nemesis' best program for each of 24 single habitats; only the cheat may use them.
SPECIALISTS := [?]u64{1149067135222218, 1125908672610332, 1125985877729739, 1178969498235164, 1161503214076188, 1149004315472700, 1125969068818876, 1125983833817532, 1143781907083292, 1125983562412484, 1143716406473900, 1143722414813372, 1126389650666156, 1125983562478020, 1144943928713404, 1144808937140236, 1125986781053820, 1144047505420300, 1145771012894988}

Player :: struct {
	name: string,
	each: []i32, // by life
	sum:  int,
}

play_genome :: proc(name: string, g: ^bl.Genome, herds: []bl.Herd) -> (p: Player) {
	p = {name, make([]i32, len(herds) * bl.SIDE), 0}
	for &h, i in herds { p.sum += bl.herd_run(g, &h, cast(^[bl.SIDE]i32)&p.each[i * bl.SIDE]) }
	return
}

// The tiles that Nemesis was made for, one for each prey. They are told which prey it is and see only that one; each keeps
// what it knows meanwhile. No contender gets that much help.
play_tiles :: proc(name: string, signs, targets: nm.Target, lives: []bl.Life, hs: []bl.Habitat) -> (p: Player) {
	p = {name, make([]i32, len(lives)), 0}
	for &l, i in lives {
		tiles := [bl.Prey]nm.Tile{.SIGNS = nm.tile_start(signs), .TARGETS = nm.tile_start(targets)}
		for t in 0 ..< bl.LIFE { p.each[i] += i32(nm.tile_step(&tiles[hs[l.home[t]].prey], l.mask[t]) == l.key[t]) }
		p.sum += int(p.each[i])
	}
	return
}

// A cheat for scale: it is told the habitat on every tick and does the job that was best there on other lives.
play_told :: proc(name: string, jobs: []bl.Job, lives: []bl.Life, hs: []bl.Habitat, r: Round) -> (p: Player) {
	p = {name, make([]i32, len(lives)), 0}
	best := make([]int, len(hs))
	defer delete(best)
	for h, i in hs {
		other := make_herds(make_lives(32, (r.seeds + TOLD) << 8 | u64(i), {h}))
		defer delete(other)
		top := 0
		for j, k in jobs {
			g := bl.Genome{n = 1, slow = 5}
			g.jobs[0] = j
			if s := hits(&g, other); s > top { top, best[i] = s, k }
		}
	}
	for &l, i in lives {
		cell: [bl.LANES]i8
		for &x, t in l.x {
			j := &jobs[best[l.home[t]]]
			top, answer, sole := i8(-128), 0, false
			for &q, k in cell {
				q = bl.job_step(j, q, x[k], 0, 0, 0)
				if q > top { top, answer, sole = q, k, true } else if q == top { sole = false }
			}
			p.each[i] += i32(sole && answer == int(l.key[t]))
		}
		p.sum += int(p.each[i])
	}
	return
}

// The mean difference per life in ticks and its standard error.
versus :: proc(a, b: ^Player) -> string {
	n := f64(len(a.each))
	sum, squares := 0.0, 0.0
	for v, i in a.each { d := f64(v - b.each[i]); sum += d; squares += d * d }
	mean := sum / n
	se := sqrt((squares / n - mean * mean) / (n - 1))
	clear := "yes" if nm.clearly_better(a.each, b.each) else "no"
	return fmt.tprintf("%s,%s,%.3f,%.3f,%s", a.name, b.name, 100 * mean / bl.LIFE, 100 * se / bl.LIFE, clear)
}

// On the average over lives: steps of program that a lane runs on a tick, and changes of job in a hundred ticks.
habits :: proc(g: ^bl.Genome, lives: []bl.Life) -> (steps, changes: f64) {
	sum, moves := 0, 0
	for &l in lives {
		t := bl.tissue_start()
		for &x, i in l.x {
			was := t.job
			bl.tissue_step(g, &t, &x, l.pace[i])
			sum += g.jobs[t.job].n
			moves += int(i > 0 && t.job != was)
		}
	}
	n := f64(len(lives) * bl.LIFE)
	return f64(sum) / n, 100 * f64(moves) / n
}

sqrt :: proc(x: f64) -> f64 {
	r := max(x, 1)
	for _ in 0 ..< 64 { r = (r + x / r) / 2 }
	return r
}

csv :: proc(b: ^strings.Builder, p: ^Player) { fmt.sbprintfln(b, "%s,%d,%d,%.2f", p.name, p.sum, len(p.each) * bl.LIFE, 100 * f64(p.sum) / f64(len(p.each) * bl.LIFE)) }
