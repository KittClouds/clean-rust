// The pass marks of GATES.md.
package main

import old "../../labyrinthia/src"
import la "../src"
import "core:crypto/sha2"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"

LOOPS := [5]int{0, 20, 35, 60, 100}
NARROW :: 3
SMALL :: #config(SMALL, false) // only the three smaller sizes, for the planted faults

run_gates :: proc(dir: string, track: ^mem.Tracking_Allocator) -> int {
	r: Report
	strings.builder_init(&r.b)
	defer strings.builder_destroy(&r.b)
	fmt.sbprintf(&r.b, "{{\n \"seed\": %d", SEED)
	true_to_itself(&r, track)
	echoes(&r)
	currents(&r)
	sizes(&r)
	noise(&r)
	fmt.sbprintf(&r.b, ",\n \"checks\": %d,\n \"failed\": %d\n}}\n", r.checks, r.failed)
	text := strings.to_string(r.b)
	if os.write_entire_file(fmt.tprintf("%s/labyrinthia2_run_raw.json", dir), transmute([]u8)text) != nil {return 2}
	digest: [32]u8
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, transmute([]u8)text)
	sha2.final(&ctx, digest[:])
	fmt.printf("CHECKS=%d FAILED=%d RUN_SHA256=", r.checks, r.failed)
	for v in digest {fmt.printf("%02x", v)}
	fmt.println()
	return 0 if r.failed == 0 else 1
}

// LB-G1: the whole stays the whole, and every run can be undone, both within what rounding may do.
true_to_itself :: proc(r: ^Report, track: ^mem.Tracking_Allocator) {
	was := r.failed
	SIDE, TICKS :: 16, 1000
	room := room_make(SIDE * SIDE)
	defer room_delete(&room)
	before := track.total_allocation_count
	worst_whole, worst_back: i64
	for i in 0 ..< 60 {
		kind := Kind(i % 3)
		prepare(&room, SIDE, LOOPS[i % 5], 0, i, 2 + i % 3, kind)
		w := &room.w
		first := room.sum[:4 * SIDE * SIDE]
		for v, k in w.x {first[k] = i128(v)}
		mouth := w.mouth
		for t in 1 ..= TICKS {
			la.step(w)
			off := abs(la.whole(w) - la.ONE)
			worst_whole = max(worst_whole, off)
			check(r, off <= 3 * la.doubt(SIDE, t), "G1 whole")
		}
		for _ in 0 ..< TICKS {la.unstep(w)}
		far := i128(w.mouth - mouth) * i128(w.mouth - mouth)
		for v, k in w.x {far += (i128(v) - first[k]) * (i128(v) - first[k])}
		limit := i128(la.doubt(SIDE, 2 * TICKS))
		check(r, far <= limit * limit, "G1 back at the start")
		n: i64
		for i128(n) * i128(n) < far {n += 1 + n / 64}
		worst_back = max(worst_back, n)
	}
	check(r, track.total_allocation_count == before, "G1 heap")
	put(r, "g1.whole_off", worst_whole)
	put(r, "g1.back_off", worst_back)
	gate(r, "LB-G1", was, fmt.tprintf("60 waves for 1,000 ticks and back: the whole is off by at most %d and the start by about %d units of 2^-60, %d and %d allowed", worst_whole, worst_back, 3 * la.doubt(SIDE, TICKS), la.doubt(SIDE, 2 * TICKS)))
}

// LB-G2: an echo does what the formula says, run in full.
echoes :: proc(r: ^Report) {
	was := r.failed
	room := room_make(32 * 32)
	defer room_delete(&room)
	worst: i64
	for side, s in ([3]int{8, 16, 32}) {
		for i in 0 ..< 20 {
			door, _ := prepare(&room, side, LOOPS[i % 5], 1 + s, i, 2 + i % 3)
			ticks := 2 * side + 3 * i
			for _ in 0 ..< ticks {la.step(&room.w)}
			p := la.chance(&room.w, door)
			run := ticks
			for e in 1 ..= 6 {
				la.echo(&room.w, ticks)
				run += 2 * ticks + 2
				off := abs(la.chance(&room.w, door) - la.after_echoes(p, e))
				worst = max(worst, off)
				check(r, off <= i64(200 * e) * la.doubt(side, run), "G2 echo")
				if i < 5 && e == 3 {
					put(r, fmt.tprintf("g2.%d.%d", side, i), p)
					put(r, fmt.tprintf("g2.%d.%d.three", side, i), la.chance(&room.w, door))
				}
			}
		}
	}
	put(r, "g2.off", worst)
	gate(r, "LB-G2", was, fmt.tprintf("360 echoes run in full agree with the formula, off by at most %d units of 2^-60", worst))
}

// LB-G3: summed over time the wave is the current. In a maze with one way only it draws the way out.
currents :: proc(r: ^Report) {
	was := r.failed
	room := room_make(32 * 32)
	defer room_delete(&room)
	drawn: [3]int
	SUMS := [3]int{400, 2000, 12000}
	for side, s in ([3]int{8, 16, 32}) {
		n := side * side
		for i in 0 ..< 50 {
			door, _ := prepare(&room, side, 0, 4 + s, i, 2)
			sum := room.sum[:4 * n]
			for &v in sum {v = 0}
			for _ in 0 ..< SUMS[s] {
				la.step(&room.w)
				la.gather(&room.w, sum)
			}
			// The way: back from the door along the distances from the start.
			near, queue := room.near[:n], room.queue[:n]
			for &v in near {v = -1}
			near[0], queue[0] = 0, 0
			for first, last := 0, 1; first < last; first += 1 {
				for to in room.wire[4 * int(queue[first]):][:4] {
					if near[to >> 2] < 0 {
						near[to >> 2] = near[queue[first]] + 1
						queue[last] = i32(to >> 2)
						last += 1
					}
				}
			}
			on := room.entered[:n]
			for &v in on {v = false}
			on[0] = true
			for c := door; near[c] > 0; {
				on[c] = true
				for to in room.wire[4 * c:][:4] {
					if near[to >> 2] == near[c] - 1 {
						c = int(to >> 2)
						break
					}
				}
			}
			faint, bright := max(i128), i128(0) // the faintest cell on the way, the brightest beside it
			for c in 0 ..< n {
				b: i128
				for v in sum[4 * c:][:4] {b += (v >> 24) * (v >> 24)}
				if on[c] {faint = min(faint, b)} else {bright = max(bright, b)}
			}
			drawn[s] += int(faint > bright)
		}
		put(r, fmt.tprintf("g3.drawn.%d", side), drawn[s])
	}
	check(r, drawn[0] >= 48 && drawn[1] >= 45, "G3 the way out is drawn")
	for i in 0 ..< 6 { // for the checker, which works the currents out with fractions
		prepare(&room, 6, LOOPS[1 + i % 4], 7, i, 2)
		sum := room.sum[:4 * 36]
		for &v in sum {v = 0}
		for _ in 0 ..< 1 << 16 {
			la.step(&room.w)
			la.gather(&room.w, sum)
		}
		text: strings.Builder
		strings.builder_init(&text, context.temp_allocator)
		for v, k in sum {fmt.sbprintf(&text, "%s%d", ", " if k > 0 else "", i64(v >> 16))}
		put(r, fmt.tprintf("g3.current.%d", i), fmt.tprintf("[%s]", strings.to_string(text)))
	}
	gate(r, "LB-G3", was, fmt.tprintf("the wave summed over time draws the way out in %d of 50 mazes 8x8, %d of 50 mazes 16x16 and %d of 50 mazes 32x32", drawn[0], drawn[1], drawn[2]))
}

// LB-G4: how the price grows with the maze, for three waves and two on foot.
Size :: struct {
	side, ticks, practice, count: int,
	loops:                        []int,
	ladder:                       bool, // the two earlier waves too
}
Job :: struct {
	side, loops, group, ticks: int,
	kind:                      Kind,
	all:                       []i64,
	map_, chalk:               []u64,
}
sizes :: proc(r: ^Report) {
	was := r.failed
	SIZES := [6]Size {
		{8, 64, 100, 200, {0, 20, 35, 60, 100}, true},
		{16, 160, 100, 200, {0, 20, 35, 60, 100}, true},
		{32, 320, 100, 200, {0, 20, 35, 60, 100}, true},
		{64, 480, 60, 120, {20, 35, 60, 100}, false},
		{128, 800, 40, 80, {20, 35, 60, 100}, false},
		{256, 1400, 24, 40, {35, 60}, false},
	}
	for size, s in SIZES[:3 if SMALL else 6] {
		n := size.side * size.side
		for loops, k in size.loops {
			group := 100 + 20 * s + 2 * k
			map_, chalk := make([]u64, size.count), make([]u64, size.count)
			defer delete(map_)
			defer delete(chalk)
			prices: [Kind][]u64
			defer for v in prices {delete(v)}
			plans: [Kind]Plan
			for kind in Kind {
				if kind != .MOUTH && !size.ladder {continue}
				all := make([]i64, max(size.practice, size.count) * size.ticks)
				defer delete(all)
				run :: proc(data: rawptr, room: ^Room, i: int) {
					j := (^Job)(data)
					door, dice := prepare(room, j.side, j.loops, j.group, i, NARROW, j.kind)
					course(room, door, j.all[i * j.ticks:][:j.ticks])
					if j.map_ != nil {
						W, TIMES :: 1000, 4
						c := j.side * j.side
						for _ in 0 ..< TIMES {
							j.map_[i] += u64(la.map_maker(room.wire[:4 * c], room.entered[:c], room.near[:c], room.queue[:c], 0, door, &dice)) * W / TIMES
							j.chalk[i] += u64(old.chalk(room.wire[:4 * c], room.near[:c], 0, door, &dice)) * W / TIMES
						}
					}
				}
				job := Job{size.side, loops, group, size.ticks, kind, all, nil, nil}
				each(size.practice, size.side, &job, run)
				plan, practised := choose(all, size.ticks, size.practice, 0 if kind == .FIRST_TILE else 8)
				plans[kind] = plan
				if kind == .MOUTH {put(r, fmt.tprintf("g4.%d.%d.practice", size.side, loops), practised)}
				job.group += 1
				if kind == .MOUTH {job.map_, job.chalk = map_, chalk}
				each(size.count, size.side, &job, run)
				prices[kind] = make([]u64, size.count)
				for &v, i in prices[kind] {v = expected(plan, all[i * size.ticks:][:size.ticks])}
				if kind == .MOUTH {
					for i in 0 ..< min(8, size.count) {
						for t, q in plan {put(r, fmt.tprintf("g4.%d.%d.%d.try%d", size.side, loops, i, q), all[i * size.ticks + t.ticks - 1])}
						put(r, fmt.tprintf("g4.%d.%d.%d.price", size.side, loops, i), prices[kind][i])
					}
				}
			}
			wave := prices[.MOUTH]
			below_map := 0
			for v, i in wave {below_map += int(v < map_[i])}
			mean, m, c := average(wave), average(map_), average(chalk)
			best := u64(la.best_on_foot_twice(n)) * Milli / 2
			name := fmt.tprintf("g4.%d.%d", size.side, loops)
			for v, q in ([7]u64{mean, median(wave), m, median(map_), c, best, u64(below_map)}) {
				NAMES := [7]string{"mean", "median", "map", "map_median", "chalk", "best_on_foot", "below_map"}
				put(r, fmt.tprintf("%s.%s", name, NAMES[q]), v)
			}
			for t, q in plans[.MOUTH] {put(r, fmt.tprintf("%s.plan%d", name, q), fmt.tprintf("[%d, %d]", t.ticks, t.echoes))}
			fmt.printf("  %3dx%-3d loops %3d%%: wave %6d (median %6d) | map %6d, chalk %6d, no walker below %5d | wave below map in %d of %d | plan", size.side, size.side, loops, mean / Milli, median(wave) / Milli, m / Milli, c / Milli, best / Milli, below_map, size.count)
			for t in plans[.MOUTH] {fmt.printf(" %d+%d", t.ticks, t.echoes)}
			if size.ladder {
				a, b := median(prices[.FIRST_TILE]), median(prices[.FEELS])
				put(r, fmt.tprintf("%s.first_tile", name), a)
				put(r, fmt.tprintf("%s.feels", name), b)
				fmt.printf(" | medians before: first tile %d, feels and echoes %d", a / Milli, b / Milli)
				check(r, median(wave) < a, "G4 cheaper than the first tile")
			}
			fmt.println()
			if size.side >= 128 && loops >= 35 {check(r, mean < m && mean < c, "G4 cheaper than chalk and map from 128x128 on")}
			if size.side >= 128 && loops >= 60 || size.side == 256 {check(r, mean < best, "G4 cheaper than any walker")}
			if size.side <= 16 {check(r, mean > m, "G4 small mazes belong to the walkers")}
		}
	}
	gate(r, "LB-G4", was, "in big mazes with loops the wave beats every possible walker; in small ones and in those with one way only it loses")
}

// LB-G5: signs that turn over by chance during a whole run with echoes.
noise :: proc(r: ^Report) {
	was := r.failed
	Noisy :: struct {
		level:  int, // in ten-millionths per cell and tick
		found:  []i64,
		group:  int,
	}
	SIDE, TICKS, ECHOES, MAZES :: 32, 90, 3, 120
	last := la.ONE
	clean: i64
	for level in ([5]int{0, 100, 1_000, 10_000, 100_000}) {
		found := make([]i64, MAZES)
		defer delete(found)
		job := Noisy{level, found, 90}
		each(MAZES, SIDE, &job, proc(data: rawptr, room: ^Room, i: int) {
			j := (^Noisy)(data)
			door, dice := prepare(room, SIDE, 60, j.group, i, NARROW)
			disturb :: proc(w: ^la.Wave, dice: ^old.Dice, level: int) {
				for c in 0 ..< len(w.open) {
					if old.below(dice, 10_000_000) < level {la.turn_over(w, c)}
				}
			}
			w := &room.w
			for _ in 0 ..< TICKS {
				la.step(w)
				disturb(w, &dice, j.level)
			}
			for _ in 0 ..< ECHOES {
				la.turn_over(w, w.door)
				for _ in 0 ..< TICKS {
					la.unstep(w)
					disturb(w, &dice, j.level)
				}
				w.mouth = -w.mouth
				for _ in 0 ..< TICKS {
					la.step(w)
					disturb(w, &dice, j.level)
				}
			}
			j.found[i] = la.chance(w, door)
		})
		mean: i64
		for v in found {mean += v / MAZES}
		put(r, fmt.tprintf("g5.%d", level), mean)
		fmt.printfln("  32x32, 60%% loops, 90 ticks and 3 echoes, a sign turned with %d.%05d%% per cell and tick: found with %s", level / 100_000, level % 100_000, percent(mean))
		if level == 0 {clean = mean} else {check(r, mean < last, "G5 more noise, less found")}
		if level == 100_000 {check(r, mean * 10 < clean, "G5 the wave is gone")}
		last = mean
	}
	gate(r, "LB-G5", was, "the stronger wave is tender: one sign in a hundred per tick ends it")
}
