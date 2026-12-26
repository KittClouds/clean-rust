package main

import cold "../cold"
import ks "../src"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"

GATES :: 7
THREADS :: 8

GATE_NAMES := [GATES]string {
	"KS-G0 determinism and memory", "KS-G1 every hole there is", "KS-G2 nothing smaller will do", "KS-G3 the pictures grow and heal", "KS-G4 wrong cells",
	"KS-G5 in any order", "KS-G6 blueprints and snapshot",
}

SEED :: u64(0x6B1D_7500) // the designs were found with other numbers

Report :: struct {
	checks, failures: [GATES]int,
	first:            [GATES]string,
	facts:            strings.Builder,
	count:            int,
	quick:            bool,
}

check :: proc(r: ^Report, g: int, ok: bool, what: string) {
	r.checks[g] += 1
	if ok { return }
	r.failures[g] += 1
	if r.first[g] == "" { r.first[g] = what }
}

fact :: proc(r: ^Report, name: string, values: ..i64) {
	fmt.sbprintf(&r.facts, "%s\n  \"%s\": [", "," if r.count != 0 else "", name)
	for v, i in values { fmt.sbprintf(&r.facts, ", %d" if i != 0 else "%d", v) }
	strings.write_string(&r.facts, "]")
	r.count += 1
}

run_gates :: proc(dir: string, track: ^mem.Tracking_Allocator, quick: bool) -> int {
	r := Report{quick = quick}
	strings.builder_init(&r.facts)
	defer strings.builder_destroy(&r.facts)
	gate_0(&r, track)
	gate_1(&r)
	gate_2(&r)
	gate_3(&r)
	gate_4(&r)
	gate_5(&r)
	gate_6(&r)

	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	strings.write_string(&b, "{\n \"gates\": [")
	bad, total := 0, 0
	for name, g in GATE_NAMES {
		fmt.sbprintf(&b, "%s\n  {{\"gate\": \"%s\", \"checks\": %d, \"failures\": %d, \"first_failure\": %q}}", "," if g != 0 else "", name, r.checks[g], r.failures[g], r.first[g])
		if r.failures[g] != 0 { fmt.printfln("%s: %d of %d checks failed, first: %s", name, r.failures[g], r.checks[g], r.first[g]) }
		bad += int(r.failures[g] != 0 || r.checks[g] == 0)
		total += r.checks[g]
	}
	fmt.sbprintf(&b, "\n ],\n \"facts\": {{%s\n }},\n \"designs\": [", strings.to_string(r.facts))
	for f, i in ks.FOUND {
		fmt.sbprintf(&b, "%s\n  {{\"name\": \"%s\", \"states\": [%d, %d, %d], \"hole\": %d, \"wrong\": %d, \"seed\": [%d, %d], \"rows\": \"%s\"}}", "," if i != 0 else "", f.name, f.states[0], f.states[1], f.states[2], f.hole, f.wrong, f.x, f.y, strings.join(f.rows, "/", context.temp_allocator))
	}
	strings.write_string(&b, "\n ]\n}\n")
	if os.write_entire_file(fmt.tprintf("%s/kintsugi_run_raw.json", dir), b.buf[:]) != nil { return 2 }
	fmt.printfln("GATES_FAILED=%d CHECKS=%d FACTS=%d", bad, total, r.count)
	return 0 if bad == 0 else 1
}

// Runs f on every job, a few at a time; the jobs are independent, so the order does not show.
in_parallel :: proc(jobs: []$J, f: proc(j: ^J)) {
	Shared :: struct {
		jobs: []J,
		f:    proc(j: ^J),
		next: int,
	}
	s := Shared{jobs, f, 0}
	threads: [THREADS]^thread.Thread
	for &t in threads {
		t = thread.create_and_start_with_poly_data(&s, proc(s: ^Shared) {
			for {
				i := sync.atomic_add(&s.next, 1)
				if i >= len(s.jobs) { return }
				s.f(&s.jobs[i])
			}
		})
	}
	for t in threads {
		thread.join(t)
		thread.destroy(t)
	}
}

Job :: struct {
	d:                  ^ks.Design, // shared, read only
	from, to, a, b:     int,
	tried, bad, sum:    int,
	most:               int,
	ends:               [ks.End]int,
	holes:              ^Holes,
}

run :: proc(j: ^Job, w: ^ks.World, rule: ks.Rule) -> ks.End {
	end, took := ks.heal(&j.d.atlas, &j.d.picture, w, rule, 300)
	j.tried += 1
	j.ends[end] += 1
	j.bad += int(end != .WHOLE)
	if end == .WHOLE { j.most = max(j.most, took); j.sum += took }
	return end
}

add_up :: proc(jobs: []Job) -> (all: Job) {
	for j in jobs {
		all.tried += j.tried
		all.bad += j.bad
		all.sum += j.sum
		all.most = max(all.most, j.most)
		for n, e in j.ends { all.ends[e] += n }
	}
	return
}

numbered :: proc(d: ^ks.Design, rows: []string, states: int) {
	ks.draw(d, rows, {states, 0, 0}, 0)
	for p, n in d.places[:d.count] { d.picture.cells[p] = u8(n % states + 1) }
	ks.map_out(&d.atlas, &d.picture)
}

gate_0 :: proc(r: ^Report, track: ^mem.Tracking_Allocator) {
	d, e := new(ks.Design), new(ks.Design)
	defer { free(d); free(e) }
	before := len(track.allocation_map)
	used: [2]int
	for x, i in ([2]^ks.Design{d, e}) {
		ks.draw(x, ks.CUP_FRAMED, {3, 2, 2}, 1)
		found: bool
		found, used[i] = ks.hunt(x, {hole = 4, seed = true}, 1, 3000)
		check(r, 0, found, "the hunt finds nothing")
	}
	check(r, 0, used[0] == used[1] && mem.compare_ptrs(d, e, size_of(ks.Design)) == 0, "the same numbers give another design")
	check(r, 0, len(track.allocation_map) == before, "the cells allocate")
	fact(r, "hunt.cup7", i64(used[0]))
}

// All ways to lose cells of a picture of at most 25 cells. A hole is a set of cells that are left, one bit each. Every one
// is laid out and its cells take one step; that must lead to more of the picture, and the rest is looked up.
Holes :: struct {
	cells:  int,
	place:  [25]int, // in the world
	want:   [25]u8,
	near:   [64]int, // empty places around the picture
	nears:  int,
	arrows: ^ks.Arrows, // instead of the certain rule
	next:   []u32,
}

one_step :: proc(j: ^Job) {
	h := j.holes
	w: ks.World
	for mask in j.from ..< j.to {
		for p, b in h.place[:h.cells] { w[p] = h.want[b] if mask >> uint(b) & 1 != 0 else 0 }
		cell :: proc(j: ^Job, w: ^ks.World, p: int) -> u8 {
			around: [8]u8
			for step, d in ks.NEAR { around[d] = w[p + step] }
			if j.holes.arrows == nil { return ks.next(&j.d.atlas, j.d.picture.states, .FILL, 0, around) }
			v, clash := ks.follow(j.holes.arrows, around)
			j.bad += int(clash)
			return v
		}
		now := mask
		for p, b in h.place[:h.cells] {
			if mask >> uint(b) & 1 != 0 { continue }
			v := cell(j, &w, p)
			if v == h.want[b] { now |= 1 << uint(b) } else { j.bad += int(v != 0) }
		}
		for p in h.near[:h.nears] { j.bad += int(cell(j, &w, p) != 0) }
		h.next[mask] = u32(now)
	}
}

// Steps until whole for every hole, 255 for never; and how many holes of each size heal.
every_hole :: proc(r: ^Report, d: ^ks.Design, arrows: ^ks.Arrows, name: string) -> (steps: []u8) {
	h := new(Holes)
	defer free(h)
	CELLS := d.count
	ALL := 1 << uint(CELLS)
	check(r, 1, CELLS <= 25, "too many cells to try every hole")
	h.cells = CELLS
	h.next = make([]u32, ALL)
	defer delete(h.next)
	h.arrows = arrows
	for p, b in d.places[:CELLS] {
		h.place[b] = ks.spot(int(p) % ks.WIDE - 1, int(p) / ks.WIDE - 1)
		h.want[b] = d.picture.cells[p]
		check(r, 1, h.want[b] != 0, "a cell that is not in the picture")
	}
	for y in -1 ..= d.picture.h {
		for x in -1 ..= d.picture.w { if d.picture.cells[ks.at(x, y)] == 0 { h.near[h.nears] = ks.spot(x, y); h.nears += 1 } }
	}
	PARTS :: 64
	jobs: [PARTS]Job
	for &j, i in jobs { j = {d = d, holes = h, from = ALL / PARTS * i, to = ALL / PARTS * (i + 1)} }
	in_parallel(jobs[:], one_step)
	check(r, 1, add_up(jobs[:]).bad == 0, fmt.tprintf("%s: a cell became something wrong", name))

	steps = make([]u8, ALL)
	healed, by_size, choose: [26]i64
	choose[0] = 1
	for _ in 0 ..< CELLS { for k := 25; k > 0; k -= 1 { choose[k] += choose[k - 1] } }
	longest, uneven := 0, 0
	for mask := ALL - 1; mask >= 0; mask -= 1 {
		to := int(h.next[mask])
		steps[mask] = 0 if mask == ALL - 1 else 255 if to == mask || steps[to] == 255 else steps[to] + 1
		missing := CELLS - count_ones(mask)
		by_size[missing] += 1
		if steps[mask] == 255 { continue }
		healed[missing] += 1
		longest = max(longest, int(steps[mask]))
		for b in uint(0) ..< uint(CELLS) { uneven += int(steps[mask | 1 << b] == 255) } // more cells left never hurts
	}
	check(r, 1, uneven == 0, fmt.tprintf("%s: a smaller hole is worse than a larger one", name))
	check(r, 1, by_size == choose, fmt.tprintf("%s: not every hole was tried once", name))
	safe := 0
	for safe < CELLS && healed[safe + 1] == by_size[safe + 1] { safe += 1 }
	total := i64(0)
	for n in healed { total += n }
	fact(r, fmt.tprintf("holes.%s", name), total - 1, i64(ALL - 2), i64(longest), i64(safe)) // healed, all but none and everything lost, steps, any so many cells may go
	fact(r, fmt.tprintf("holes.%s.by_size", name), ..healed[:CELLS + 1])
	return
}

count_ones :: proc(v: int) -> (n: int) { for x := v; x != 0; x &= x - 1 { n += 1 }; return }

gate_1 :: proc(r: ^Report) {
	d := new(ks.Design)
	defer free(d)
	numbered(d, ks.SQUARE, 25)
	turns: [ks.SIDE * ks.SIDE]u8
	n, found := ks.tour(&d.picture, 1, &turns)
	check(r, 1, found && n == 25, "no round trip through the square")
	ring: ks.Arrows
	place := ks.at(0, 0)
	for t in turns[:n] { ks.point(&ring, &d.picture, place, int(t)); place += ks.AROUND[t] }
	fact(r, "arrows.square25", i64(ring.count))
	if r.quick { return }
	for i in 0 ..< 2 {
		steps := every_hole(r, d, nil if i == 0 else &ring, "square25" if i == 0 else "square25.arrows")
		never := 0
		for s in steps { never += int(s == 255) }
		check(r, 1, never == 1 && steps[0] == 255, "a hole in the square with 25 states does not heal")
		delete(steps)
	}
	ks.load(d, ks.FOUND[0])
	steps := every_hole(r, d, nil, "cup4")
	defer delete(steps)
	// The table against cells that are left alone until they rest.
	rng := SEED
	for _ in 0 ..< 3000 {
		mask := ks.rand(&rng, len(steps) - 1) + 1
		w: ks.World
		for p, b in d.places[:d.count] { if mask >> uint(b) & 1 != 0 { w[ks.spot(int(p) % ks.WIDE - 1, int(p) / ks.WIDE - 1)] = d.picture.cells[p] } }
		end, took := ks.heal(&d.atlas, &d.picture, &w, .FIT, 300)
		check(r, 1, (end == .WHOLE) == (steps[mask] != 255) && (end != .WHOLE || took == int(steps[mask])), "the table of holes is wrong")
	}
}

gate_2 :: proc(r: ^Report) {
	d := new(ks.Design)
	defer free(d)
	// Nine cells with fewer than nine states, every way to give them out: some lone survivor always fails.
	NINE := []string{"###", "###", "###"}
	ks.draw(d, NINE, {9, 0, 0}, 0)
	tried, kept := 0, 0
	give_out :: proc(d: ^ks.Design, n, used, limit, block: int, tried, kept: ^int) {
		if n == d.count {
			d.picture.states = used
			tried^ += 1
			kept^ += int(ks.debt(d, {block = block}, 0) == 0)
			return
		}
		for s in 1 ..= min(used + 1, limit) { d.picture.cells[d.places[n]] = u8(s); give_out(d, n + 1, max(used, s), limit, block, tried, kept) }
	}
	give_out(d, 0, 0, 8, 1, &tried, &kept)
	check(r, 2, tried == 21146 && kept == 0, "nine cells heal from any one of them with fewer than nine states")
	fact(r, "fewer.square3.block1.states8", i64(tried), i64(kept))
	numbered(d, NINE, 9)
	check(r, 2, ks.debt(d, {block = 1}, 0) == 0, "nine states are not enough for nine cells")
	// Two by two survivors: how few states, all ways tried for the small ones.
	tried, kept = 0, 0
	ks.draw(d, NINE, {1, 0, 0}, 0)
	give_out(d, 0, 0, 1, 2, &tried, &kept)
	check(r, 2, tried == 1 && kept == 0, "one state for nine cells and any two by two")
	fact(r, "fewer.square3.block2.states1", i64(tried), i64(kept))
	tried, kept = 0, 0
	ks.draw(d, {"####", "####", "####", "####"}, {2, 0, 0}, 0)
	give_out(d, 0, 0, 2, 2, &tried, &kept)
	check(r, 2, tried == 1 << 15 && kept == 0, "two states for sixteen cells and any two by two")
	fact(r, "fewer.square4.block2.states2", i64(tried), i64(kept))
	rows: [10]string
	for &row in rows { row = "##########" }
	for states, i in ([?]int{2, 3, 4, 4, 5, 6}) {
		side := i + 3
		for &row in rows { row = row[:side] }
		ks.draw(d, rows[:side], {states, 0, 0}, 1)
		found, used := ks.hunt(d, {block = 2}, 0, 20000)
		check(r, 2, found, "no design for any two by two")
		fact(r, fmt.tprintf("block2.square%d", side), i64(states), i64(used))
		for &row in rows { row = "##########" }
	}
	// Arrows with four neighbours on nine cells: nine never do, ten can. All choices out of twenty-four.
	numbered(d, NINE, 9)
	from, to: [24]uint
	n := 0
	for p, i in d.places[:9] {
		for dir := 0; dir < 8; dir += 2 {
			q := int(p) + ks.AROUND[dir]
			if d.picture.cells[q] != 0 { from[n], to[n] = uint(i), uint(d.picture.cells[q] - 1); n += 1 }
		}
	}
	for want in 9 ..= 10 {
		choices, good := 0, 0
		for set := u64(1) << uint(want) - 1; set < 1 << 24; {
			choices += 1
			out: [9]u16
			for x := set; x != 0; x &= x - 1 { a := count_ones(int(x & -x) - 1); out[from[a]] |= 1 << to[a] }
			all := true
			for i in uint(0) ..< 9 {
				seen, last := u16(1) << i, u16(0)
				for seen != last { last = seen; for k in uint(0) ..< 9 { if last >> k & 1 != 0 { seen |= out[k] } } }
				if seen != 0x1FF { all = false; break }
			}
			good += int(all)
			low := set & -set
			up := set + low
			set = ((up ~ set) >> 2) / low | up
		}
		check(r, 2, (good > 0) == (want == 10), "the number of arrows is not what the chess board says")
		fact(r, fmt.tprintf("arrows.square3.four_neighbours.%d", want), i64(choices), i64(good))
	}
}

gate_3 :: proc(r: ^Report) {
	d := new(ks.Design)
	defer free(d)
	for f in ks.FOUND {
		ks.load(d, f)
		p := &d.picture
		j := Job{d = d}
		w: ks.World
		w[ks.spot(f.x, f.y)] = p.cells[d.seed]
		check(r, 3, run(&j, &w, .FIT) == .WHOLE, fmt.tprintf("%s does not grow from its seed", f.name))
		growth := j.most
		// The largest square hole that always heals; the promise is at least kept.
		side := 0
		for n in 1 ..< min(p.w, p.h) {
			j = {d = d}
			for y in 0 ..= p.h - n { for x in 0 ..= p.w - n { ks.lay_out(p, &w); ks.smear(&w, x, y, n, p.states, 0); run(&j, &w, .FIT) } }
			if n <= f.hole { check(r, 3, j.bad == 0, fmt.tprintf("%s has a square hole that does not heal", f.name)) }
			if j.bad != 0 { break }
			side = n
		}
		fact(r, fmt.tprintf("grows.%s", f.name), i64(p.states), i64(d.count), i64(growth), i64(side)) // states, cells, steps from the seed, largest square hole
		// Every shape of hole inside three by three, everywhere.
		j = {d = d}
		for y in 0 ..= p.h - 3 {
			for x in 0 ..= p.w - 3 {
				for shape in 1 ..< 512 {
					ks.lay_out(p, &w)
					for b in 0 ..< 9 { if shape >> uint(b) & 1 != 0 { w[ks.spot(x + b % 3, y + b / 3)] = 0 } }
					run(&j, &w, .FIT)
				}
			}
			if r.quick { break }
		}
		check(r, 3, j.bad == 0 && j.tried > 0, fmt.tprintf("%s has a small hole that does not heal", f.name))
		// Cells lost at random.
		jobs: [9]Job
		for &k, i in jobs { k = {d = d, a = 10 * (i + 1), b = 100 if r.quick else 2000} }
		in_parallel(jobs[:], proc(j: ^Job) {
			rng := SEED + u64(j.a)
			for _ in 0 ..< j.b {
				w: ks.World
				ks.lay_out(&j.d.picture, &w)
				for p in j.d.places[:j.d.count] { if ks.rand(&rng, 100) < j.a { w[ks.spot(int(p) % ks.WIDE - 1, int(p) / ks.WIDE - 1)] = 0 } }
				run(j, &w, .FIT)
			}
		})
		healed: [9]i64
		for k, i in jobs { healed[i] = i64(k.tried - k.bad); check(r, 3, k.ends[.RESTLESS] == 0 && k.ends[.SPILLED] == 0, "missing cells alone led out of the picture") }
		fact(r, fmt.tprintf("lost_at_random.%s", f.name), ..healed[:])
	}
}

// Every square patch of side `b` that lies in the picture and off the frame (a = 0), or that touches the frame or the empty
// places right next to the picture (a = 1), with every content. Patches from..to by number.
patches :: proc(j: ^Job) {
	p := &j.d.picture
	contents := 1
	for _ in 0 ..< j.b * j.b { contents *= p.states + 1 }
	n := 0
	for y in -1 ..= p.h + 1 - j.b {
		for x in -1 ..= p.w + 1 - j.b {
			if ks.shown(j.d, x, y, j.b) == (j.a == 1) { continue }
			n += 1
			if (n - 1) % THREADS != j.from { continue }
			for code in 0 ..< contents { w: ks.World; ks.lay_out(p, &w); ks.smear(&w, x, y, j.b, p.states, code); run(j, &w, .FIT) }
		}
	}
}

gate_4 :: proc(r: ^Report) {
	d := new(ks.Design)
	defer free(d)
	jobs: [THREADS]Job
	for f in ks.FOUND {
		ks.load(d, f)
		for size in 1 ..= 2 {
			for beyond in 0 ..= 1 {
				if size == 2 && (r.quick || beyond == 1) { continue }
				for &j, i in jobs { j = {d = d, from = i, a = beyond, b = size} }
				in_parallel(jobs[:], patches)
				all := add_up(jobs[:])
				fact(r, fmt.tprintf("wrong%d.%s.%s", size, "inside" if beyond == 0 else "edge", f.name), i64(all.tried), i64(all.bad), i64(all.most)) // tried, not healed, steps
				if beyond == 0 && size <= f.wrong { check(r, 4, all.bad == 0 && all.tried > 0, fmt.tprintf("%s keeps a wrong patch", f.name)) }
			}
		}
		// Both at once, with no promise: a hole of four by four and one to six wrong cells anywhere in the picture.
		mixed: [6]Job
		for &j, i in mixed { j = {d = d, a = i + 1, b = 100 if r.quick else 2000} }
		in_parallel(mixed[:], proc(j: ^Job) {
			rng := SEED + 1000 + u64(j.a)
			p := &j.d.picture
			for _ in 0 ..< j.b {
				w: ks.World
				ks.lay_out(p, &w)
				x, y := ks.rand(&rng, p.w - 3), ks.rand(&rng, p.h - 3)
				ks.smear(&w, x, y, 4, p.states, 0)
				for k := 0; k < j.a; {
					q := int(j.d.places[ks.rand(&rng, j.d.count)])
					if int(j.d.kind[q]) == j.d.frame { continue }
					w[ks.spot(q % ks.WIDE - 1, q / ks.WIDE - 1)] = u8(ks.rand(&rng, p.states) + 1)
					k += 1
				}
				run(j, &w, .FIT)
			}
		})
		healed: [6]i64
		for j, i in mixed { healed[i] = i64(j.tried - j.bad) }
		fact(r, fmt.tprintf("hole_and_wrong.%s", f.name), ..healed[:])
		// A lone cell in the seed's state far outside is a seed: no rule that grows from a seed can tell the difference.
		if f.name == "bowl6" { continue } // two do not fit on the plane
		both, w: ks.World
		ks.lay_out(&d.picture, &both)
		AWAY :: 14 * ks.SPAN
		for y in 0 ..< d.picture.h { for x in 0 ..< d.picture.w { both[ks.spot(x, y) + AWAY] = d.picture.cells[ks.at(x, y)] } }
		ks.lay_out(&d.picture, &w)
		w[ks.spot(f.x, f.y) + AWAY] = d.picture.cells[d.seed]
		end, _ := ks.heal(&d.atlas, &d.picture, &w, .FIT, 300)
		check(r, 4, end == .STUCK && w == both, "a seed outside does not grow a second picture")
	}
	// With a state for every cell of picture and frame, one wrong cell never matters.
	rows := []string{"=======", "=#####=", "=#####=", "=#####=", "=#####=", "=#####=", "======="}
	ks.draw(d, rows, {25, 0, 24}, 0)
	next := [4]int{0, 1, 0, 26}
	for p in d.places[:d.count] { k := d.kind[p]; d.picture.cells[p] = u8(next[k]); next[k] += 1 }
	ks.map_out(&d.atlas, &d.picture)
	for &j, i in jobs { j = {d = d, from = i, a = 0, b = 1} }
	in_parallel(jobs[:], patches)
	all := add_up(jobs[:])
	check(r, 4, all.bad == 0 && all.tried == 25 * 50, "a framed square with 49 states keeps a wrong cell")
	fact(r, "wrong1.inside.square49", i64(all.tried), i64(all.bad), i64(all.most))
	numbered(d, ks.SQUARE, 25)
	for &j, i in jobs { j = {d = d, from = i, a = 0, b = 1} }
	in_parallel(jobs[:], patches)
	all = add_up(jobs[:])
	fact(r, "wrong1.inside.square25", i64(all.tried), i64(all.bad), i64(all.most)) // without a frame
}

// Cells that wake one at a time, in random order, until nobody wants to change.
one_by_one :: proc(d: ^ks.Design, w: ^ks.World, rule: ks.Rule, rng: ^u64) -> ks.End {
	order: [20 * 20 * 2]u16
	n := 0
	for y in -1 ..= d.picture.h { for x in -1 ..= d.picture.w { order[n] = u16(ks.spot(x, y)); n += 1 } }
	for _ in 0 ..< 300 {
		changed := false
		for i := n - 1; i > 0; i -= 1 { k := ks.rand(rng, i + 1); order[i], order[k] = order[k], order[i] }
		for p in order[:n] {
			around: [8]u8
			for step, dir in ks.NEAR { around[dir] = w[int(p) + step] }
			v := ks.next(&d.atlas, d.picture.states, rule, w[p], around)
			if v != w[p] { w[p] = v; changed = true }
		}
		if changed { continue }
		whole: ks.World
		ks.lay_out(&d.picture, &whole)
		return .WHOLE if w^ == whole else .STUCK
	}
	return .RESTLESS
}

gate_5 :: proc(r: ^Report) {
	d := new(ks.Design)
	defer free(d)
	rng := SEED + 5
	for f in ks.FOUND {
		ks.load(d, f)
		p := &d.picture
		for n in 0 ..< (60 if r.quick else 600) { // whatever is lost, the end is the same
			w: ks.World
			ks.lay_out(p, &w)
			lost := 10 + ks.rand(&rng, 85)
			for q in d.places[:d.count] { if ks.rand(&rng, 100) < lost { w[ks.spot(int(q) % ks.WIDE - 1, int(q) / ks.WIDE - 1)] = 0 } }
			if n % 10 == 0 { w = {}; w[ks.spot(f.x, f.y)] = p.cells[d.seed] }
			together := w
			end, _ := ks.heal(&d.atlas, p, &together, .FIT, 300)
			alone := one_by_one(d, &w, .FIT, &rng)
			check(r, 5, w == together && alone == end, "another order ends elsewhere")
		}
		if f.wrong == 0 { continue }
		tried, bad := i64(0), i64(0) // wrong cells: no promise
		for q in d.places[:d.count] {
			if int(d.kind[q]) == d.frame { continue }
			for v in 0 ..= p.states {
				for _ in 0 ..< 4 {
					w: ks.World
					ks.lay_out(p, &w)
					w[ks.spot(int(q) % ks.WIDE - 1, int(q) / ks.WIDE - 1)] = u8(v)
					tried += 1
					bad += i64(one_by_one(d, &w, .FIT, &rng) != .WHOLE)
				}
			}
		}
		fact(r, fmt.tprintf("one_by_one.wrong1.%s", f.name), tried, bad)
	}
}

gate_6 :: proc(r: ^Report) {
	d := new(ks.Design)
	defer free(d)
	all: [len(ks.FOUND)]ks.Blueprint
	chain := cold.start()
	for f, i in ks.FOUND {
		ks.load(d, f)
		all[i] = ks.write_down(d, f.hole, f.wrong)
		check(r, 6, ks.seal(&all[i], &chain, d), fmt.tprintf("%s cannot be sealed", f.name))
	}
	image := make([]u8, cold.snapshot_bytes(len(all)))
	defer delete(image)
	check(r, 6, cold.encode(chain, all[:], image), "the snapshot cannot be written")
	back, fault := cold.decode(image, d)
	check(r, 6, fault == .NONE && back == chain, "the snapshot does not come back")
	all[0].receipt.root ~= 1
	check(r, 6, cold.encode(chain, all[:], image), "the snapshot cannot be written")
	_, fault = cold.decode(image, d)
	check(r, 6, fault == .CHAIN, "a wrong root is not noticed")
	all[0].receipt.root ~= 1
	sum := u64(0)
	cold.encode(chain, all[:], image)
	for b in image { sum = ks.mix(sum, u64(b)) }
	fact(r, "snapshot", i64(len(image)), i64(chain.root), i64(sum))
}

// Two small blueprints for the damage trials.
sample :: proc() -> []u8 {
	d := new(ks.Design)
	defer free(d)
	all: [2]ks.Blueprint
	chain := cold.start()
	for &b, i in all {
		ks.load(d, ks.FOUND[i])
		b = ks.write_down(d, ks.FOUND[i].hole, ks.FOUND[i].wrong)
		ks.seal(&b, &chain, d)
	}
	image := make([]u8, cold.snapshot_bytes(len(all)))
	cold.encode(chain, all[:], image)
	return image
}
