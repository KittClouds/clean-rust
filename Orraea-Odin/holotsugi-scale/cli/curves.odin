package main

import "core:fmt"
import "core:strings"
import "core:sync"
import "core:thread"
import sc "../src"

// One big sheet against colonies of small ones with as many cells: the same random losses and wrong cells for all.

Creature :: struct {
	name:            string,
	w, h, copies:    int,
	// results
	cells, bits:     int,
	laws_all:        int, // short laws used by the second regrowth, or 0 if too many
	loss_steps:      [dynamic]int,
	healed, healed_all, possible: [dynamic]int,
	wrong_steps:     [dynamic]int,
	mended, recognised: [dynamic]int,
	recognise_trials: int,
	cases:           strings.Builder,
	problems:        int,
}

LOSS_TRIALS :: 2000
WRONG_TRIALS :: 2000
LOSS_CASES :: 2 // per step, for the Python check
WRONG_CASES :: 8

CREATURES := [?]Creature {
	{name = "one 8x4", w = 8, h = 4, copies = 1},
	{name = "one 8x8", w = 8, h = 8, copies = 1},
	{name = "two 8x4", w = 8, h = 4, copies = 2},
	{name = "one 16x8", w = 16, h = 8, copies = 1},
	{name = "two 8x8", w = 8, h = 8, copies = 2},
	{name = "four 8x4", w = 8, h = 4, copies = 4},
	{name = "one 16x16", w = 16, h = 16, copies = 1},
	{name = "two 16x8", w = 16, h = 8, copies = 2},
	{name = "two 8x16", w = 8, h = 16, copies = 2},
	{name = "eight 8x4", w = 8, h = 4, copies = 8},
	{name = "one 32x16", w = 32, h = 16, copies = 1},
	{name = "two 16x16", w = 16, h = 16, copies = 2},
	{name = "four 8x16", w = 8, h = 16, copies = 4},
	{name = "sixteen 8x4", w = 8, h = 4, copies = 16},
}

curves :: proc(dir: string, quick: bool) -> (failed: int) {
	Herd :: struct { next: int, quick: bool }
	herd := Herd{quick = quick}
	threads := make([]^thread.Thread, min(workers, len(CREATURES)))
	defer delete(threads)
	for &t in threads {
		t = thread.create_and_start_with_poly_data(&herd, proc(h: ^Herd) {
			for {
				i := sync.atomic_add(&h.next, 1)
				if i >= len(CREATURES) { return }
				if h.quick && CREATURES[i].w * CREATURES[i].h * CREATURES[i].copies > 256 { continue }
				live(&CREATURES[i], h.quick)
			}
		})
	}
	for t in threads { thread.join(t); thread.destroy(t) }
	b := strings.builder_make()
	cases := strings.builder_make()
	fmt.sbprint(&b, "{\"loss_trials\":2000,\"wrong_trials\":2000,\"creatures\":[")
	fmt.sbprint(&cases, "{\"creatures\":[")
	first := true
	for &c in CREATURES {
		if c.cells == 0 { continue }
		failed += c.problems
		fmt.sbprintf(&b, "%s{{\"name\":\"%s\",\"w\":%d,\"h\":%d,\"copies\":%d,\"cells\":%d,\"bits\":%d,\"short_laws\":%d,", "" if first else ",\n",
			c.name, c.w, c.h, c.copies, c.cells, c.bits, c.laws_all)
		fmt.sbprintf(&b, "\"lost\":%v,\"healed\":%v,\"healed_all_laws\":%v,\"possible\":%v,\"wrong\":%v,\"mended\":%v,\"recognised\":%v,\"recognise_trials\":%d}}",
			c.loss_steps[:], c.healed[:], c.healed_all[:], c.possible[:], c.wrong_steps[:], c.mended[:], c.recognised[:], c.recognise_trials)
		fmt.sbprintf(&cases, "%s{{\"name\":\"%s\",\"w\":%d,\"h\":%d,\"copies\":%d,%s}}", "" if first else ",\n", c.name, c.w, c.h, c.copies, strings.to_string(c.cases))
		first = false
	}
	fmt.sbprint(&b, "]}\n")
	fmt.sbprint(&cases, "]}\n")
	write(dir, "curves.json", &b)
	write(dir, "cases.json", &cases)
	fmt.printfln("curves: %d creatures", len(CREATURES))
	return
}

// Cells of the whole creature are numbered copy by copy.
spread :: proc(r: ^sc.Rng, order: []i32, n: int) {
	for i in 0 ..< n {
		j := i + sc.below(r, len(order) - i)
		order[i], order[j] = order[j], order[i]
	}
}

live :: proc(c: ^Creature, quick: bool) {
	g := sc.make_grid(c.w, c.h)
	defer sc.free_grid(&g)
	c.cells, c.bits = g.n * c.copies, g.k * c.copies
	T := sc.t_laws(&g)
	defer sc.free_laws(&T)
	pt := sc.make_peeler(&T)
	defer sc.free_peeler(&pt)
	short := sc.short_laws(&g, true)
	defer delete(short.list)
	use_all := len(short.list) <= 300_000
	A: sc.Laws
	pa: sc.Peeler
	if use_all {
		A = sc.make_laws(&g, short.list[:])
		pa = sc.make_peeler(&A)
		c.laws_all = len(short.list)
	}
	defer if use_all { sc.free_laws(&A); sc.free_peeler(&pa) }
	trials := LOSS_TRIALS / (10 if quick else 1)
	order := make([]i32, c.cells)
	defer delete(order)
	sheets := make([]sc.Set, c.copies)
	values := make([]u64, c.copies)
	defer { delete(sheets); delete(values) }
	rng := sc.Rng{0x4C4F_5353 << 32 | u64(c.w * 1000 + c.h * 10 + c.copies)}
	fmt.sbprint(&c.cases, "\"loss_cases\":[")
	case_n := 0
	for step := 0; step <= 32; step += 1 {
		lost_n := c.cells * step / 32
		append(&c.loss_steps, lost_n)
		healed, healed_all, possible := 0, 0, 0
		for trial in 0 ..< trials {
			for i in 0 ..< c.cells { order[i] = i32(i) }
			spread(&rng, order, lost_n)
			lost := make([]sc.Set, c.copies, context.temp_allocator)
			for i in 0 ..< lost_n { sc.put(&lost[int(order[i]) / g.n], order[i] %% i32(g.n)) }
			ok, ok_all, can := true, true, true
			for k in 0 ..< c.copies {
				values[k] = sc.next(&rng) & (u64(1) << uint(g.k) - 1)
				truth := sc.sow(&g, values[k])
				hurt := truth
				for x in 0 ..< g.words { hurt[x] ~= lost[k][x] & sc.next(&rng) } // lost cells hold rubbish
				w := hurt
				left := sc.peel(&pt, &g, &w, lost[k])
				if sc.count(&left, g.words) != 0 { ok = false } else if w != truth { ok = false; c.problems += check(false, "%s: regrowth gave a wrong sheet", c.name) }
				if use_all {
					w2 := hurt
					left2 := sc.peel(&pa, &g, &w2, lost[k])
					if sc.count(&left2, g.words) != 0 || w2 != truth { ok_all = false }
					c.problems += check(sc.count(&left2, g.words) != 0 || w2 == truth, "%s: regrowth with all laws gave a wrong sheet", c.name)
					c.problems += check(sc.count(&left2, g.words) <= sc.count(&left, g.words), "%s: more laws left more lost", c.name)
				}
				r := sc.recoverable(&g, &lost[k])
				if !r { can = false }
				c.problems += check(r || sc.count(&left, g.words) != 0, "%s: regrew what cannot be known", c.name)
			}
			if trial < LOSS_CASES && lost_n > 0 {
				fmt.sbprintf(&c.cases, "%s{{\"lost\":[", "" if case_n == 0 else ",")
				for i in 0 ..< lost_n { fmt.sbprintf(&c.cases, "%s%d", "" if i == 0 else ",", order[i]) }
				fmt.sbprintf(&c.cases, "],\"healed\":%v,\"possible\":%v}}", ok, can)
				case_n += 1
			}
			healed += int(ok)
			healed_all += int(ok_all && use_all)
			possible += int(can)
			free_all(context.temp_allocator)
		}
		append(&c.healed, healed)
		append(&c.healed_all, healed_all)
		append(&c.possible, possible)
		c.problems += check(healed <= possible, "%s: healed more than possible", c.name)
	}
	fmt.sbprint(&c.cases, "],\"wrong_cases\":[")
	case_n = 0
	small := g.k <= 16
	c.recognise_trials = (200 if g.k > 8 else WRONG_TRIALS) / (10 if quick else 1) if small else 0
	trials = WRONG_TRIALS / (10 if quick else 1)
	for step := 0; step <= 16; step += 1 {
		wrong_n := c.cells * step / 64
		append(&c.wrong_steps, wrong_n)
		mended, recognised := 0, 0
		for trial in 0 ..< trials {
			for i in 0 ..< c.cells { order[i] = i32(i) }
			spread(&rng, order, wrong_n)
			ok, rec := true, true
			hurt := make([]sc.Set, c.copies, context.temp_allocator)
			truth := make([]sc.Set, c.copies, context.temp_allocator)
			for k in 0 ..< c.copies {
				values[k] = sc.next(&rng) & (u64(1) << uint(g.k) - 1)
				truth[k] = sc.sow(&g, values[k])
				hurt[k] = truth[k]
			}
			for i in 0 ..< wrong_n { sc.flip(&hurt[int(order[i]) / g.n], order[i] %% i32(g.n)) }
			for k in 0 ..< c.copies {
				m, sound := sc.doubt(&pt, &g, hurt[k])
				if !sound || m != truth[k] { ok = false }
				if trial < c.recognise_trials {
					v, clear := sc.recognise(&g, &hurt[k])
					if !clear || v != values[k] { rec = false }
				}
			}
			if trial < WRONG_CASES && wrong_n > 0 {
				fmt.sbprintf(&c.cases, "%s{{\"values\":%v,\"wrong\":[", "" if case_n == 0 else ",", values[:])
				for i in 0 ..< wrong_n { fmt.sbprintf(&c.cases, "%s%d", "" if i == 0 else ",", order[i]) }
				fmt.sbprintf(&c.cases, "],\"mended\":%v}}", ok)
				case_n += 1
			}
			mended += int(ok)
			if trial < c.recognise_trials { recognised += int(rec) }
			free_all(context.temp_allocator)
		}
		append(&c.mended, mended)
		append(&c.recognised, recognised)
	}
	fmt.sbprint(&c.cases, "]")
}
