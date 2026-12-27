package main

import bl "../src"
import "core:fmt"
import "core:os"
import "core:strings"

SEED_SENSES :: 26

// Looks inside a stem cell: in worlds that never change their noise or pace, which job is on, what the moods say, how well
// each job would do there alone, and how long each takes to find a key that has just moved.
senses :: proc(from, to: string) -> int {
	read :: proc(from, name: string) -> (g: bl.Genome, ok: bool) {
		text := os.read_entire_file(fmt.tprintf("%s/%s.txt", from, name), context.allocator) or_else nil
		return genome_read(string(text))
	}
	g, ok := read(from, "stem")
	plain, fine := read(from, "plain")
	moody, good := read(from, "moody")
	if !ok || !fine || !good || g.n != 2 { return 1 }
	b: strings.Builder
	fmt.sbprintln(&b, "prey,noise,stay,taste,trust,job1_on_percent,changes_per_100_ticks,right_percent,plain_right,moody_right,job0_alone,job1_alone,job0_ticks_to_find,job1_ticks_to_find")
	alone: [2]bl.Genome
	for k in 0 ..< 2 { alone[k] = {n = 1, slow = 5}; alone[k].jobs[0] = g.jobs[k] }
	for prey in bl.Prey { for noise in ([?]u8{0, 10, 25, 35}) { for stay in ([?]u8{10, 25, 50, 100, 200}) {
		lives := make_lives(64, SEED_SENSES << 16 | u64(prey) << 24 | u64(noise) << 8 | u64(stay), {{prey, noise, stay}})
		defer delete(lives)
		taste, trust, on, moves, right := 0, 0, 0, 0, 0
		solo, found, waits: [2]int
		for &l in lives {
			t := bl.tissue_start()
			own: [2]bl.Tissue
			since: [2]int = -1
			for &o in own { o = bl.tissue_start() }
			for &x, i in l.x {
				was := t.job
				a, sole := bl.tissue_step(&g, &t, &x)
				taste += int(t.taste)
				trust += int(t.trust)
				on += int(t.job == 1)
				moves += int(i > 0 && was != t.job)
				right += int(sole && a == l.key[i])
				for k in 0 ..< 2 {
					if i > 0 && l.key[i] != l.key[i - 1] {
						if since[k] >= 0 { waits[k] += since[k]; found[k] += 1 } // never found: counts as the whole stay
						since[k] = 0
					}
					c, only := bl.tissue_step(&alone[k], &own[k], &x)
					hit := only && c == l.key[i]
					solo[k] += int(hit)
					if since[k] >= 0 { if hit { waits[k] += since[k]; found[k] += 1; since[k] = -1 } else { since[k] += 1 } }
				}
			}
		}
		n := f64(len(lives) * bl.LIFE)
		herds := make_herds(lives)
		defer delete(herds)
		fmt.sbprintfln(&b, "%v,%d,%d,%.2f,%.2f,%.1f,%.1f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f", prey, noise, stay, f64(taste) / n / 256, f64(trust) / n / 256, 100 * f64(on) / n, 100 * f64(moves) / n, 100 * f64(right) / n, pct(hits(&plain, herds), len(herds)), pct(hits(&moody, herds), len(herds)), 100 * f64(solo[0]) / n, 100 * f64(solo[1]) / n, f64(waits[0]) / f64(max(found[0], 1)), f64(waits[1]) / f64(max(found[1], 1)))
	} } }
	fmt.print(strings.to_string(b))
	return 0 if os.write_entire_file(to, transmute([]u8)strings.to_string(b)) == nil else 1
}
