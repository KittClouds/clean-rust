// Runs the scaling study and writes its results as JSON. Usage: holotsugi-scale <out dir> [quick]
package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import sc "../src"

STUCK_BUDGET :: 2_000_000 // looks per size for the search cell by cell, a cross-check on sheets of up to 256 cells
ROW_BUDGET :: 100_000_000 // looks per size for the search row by row
SHRINKS :: 300

@(rodata)
VERDICT := [4]string{"none_below_d", "found_below_d", "undecided", "not_run"} // shrunk random losses per size

Code :: struct {
	w, h, n, k:            int,
	d, min_words, bound:   int,
	twins, threes, fours:  int,
	stuck:                 int, // 0 none below d, 1 found below d, 2 undecided, 3 not run
	looked:                int,
	stuck_cells:           [dynamic]i32, // a stuck loss below d, if found
	smallest:              int, // smallest stuck loss, row by row; d if none is smaller
	smallest_decided:      bool,
	smallest_from:         string, // which search found it
	row_looked:            int,
	smallest_cells:        sc.Set,
	shrunk:                int, // smallest stuck loss the shrinking found
	shrunk_cells:          sc.Set,
	weights:               sc.Weights,
	problems:              int,
}

workers := 14

main :: proc() {
	if len(os.args) < 2 { fmt.eprintln("usage: holotsugi-scale <out dir> [quick]"); os.exit(2) }
	dir := os.args[1]
	quick := len(os.args) > 2 && os.args[2] == "quick"
	workers = 4 if quick else 14 // the planted faults run three quick ones at a time
	os.make_directory(dir)
	start := time.now()
	failed := 0
	failed += sizes_table(dir)
	failed += codes_table(dir, quick)
	failed += curves(dir, quick)
	fmt.printfln("SCALE_FAILED=%d SECONDS=%.0f", failed, time.duration_seconds(time.since(start)))
	os.exit(0 if failed == 0 else 1)
}

check :: proc(ok: bool, what: string, args: ..any) -> int {
	if ok { return 0 }
	fmt.eprintf("FAIL ")
	fmt.eprintfln(what, ..args)
	return 1
}

write :: proc(dir, name: string, b: ^strings.Builder) {
	path := strings.concatenate({dir, "/", name})
	err := os.write_entire_file(path, transmute([]u8)strings.to_string(b^))
	assert(err == nil)
}

// ---- how many bits every size holds ----

sizes_table :: proc(dir: string) -> (failed: int) {
	b := strings.builder_make()
	fmt.sbprint(&b, "{\"free_bits\":[")
	alive, dead := 0, 0
	for w in 3 ..= 32 {
		fmt.sbprintf(&b, "%s[", "" if w == 3 else ",\n")
		for h in 2 ..= 32 {
			rows: [dynamic]u64
			sc.free_rows(w, h, &rows)
			k := len(rows)
			delete(rows)
			fmt.sbprintf(&b, "%s%d", "" if h == 2 else ",", k)
			if k <= 1 { dead += 1 } else { alive += 1 }
		}
		fmt.sbprint(&b, "]")
	}
	fmt.sbprintf(&b, "],\n\"widths\":[3,32],\"heights\":[2,32],\"at_most_one_bit\":%d,\"more\":%d}}\n", dead, alive)
	write(dir, "sizes.json", &b)
	fmt.printfln("sizes: %d of %d keep at most one bit", dead, dead + alive)
	return
}

// ---- distance, laws and the smallest stuck loss of every size with at least 3 free bits ----

Pool :: struct {
	codes: []Code,
	next:  int,
	quick: bool,
}

worker :: proc(p: ^Pool) {
	for {
		i := sync.atomic_add(&p.next, 1)
		if i >= len(p.codes) { return }
		study(&p.codes[i], p.quick)
	}
}

study :: proc(c: ^Code, quick: bool) {
	g := sc.make_grid(c.w, c.h)
	defer sc.free_grid(&g)
	c.n, c.k, c.bound = g.n, g.k, sc.griesmer(g.n, g.k)
	for &s in g.basis {
		b := sc.broken(&g, &s)
		c.problems += check(sc.count(&b, g.words) == 0, "%dx%d: a basis sheet breaks the law", c.w, c.h)
	}
	if c.k <= 21 { sc.weigh_part(&g, 0, u64(1) << uint(g.k), &c.weights) }
	summarise(c)
	if c.n <= 512 || c.k >= 8 {
		s := sc.short_laws(&g, false)
		c.twins, c.threes, c.fours = s.twins, s.threes, s.fours
		delete(s.list)
	} else {
		c.twins, c.threes, c.fours = -1, -1, -1
	}
	L := sc.t_laws(&g)
	defer sc.free_laws(&L)
	if c.n <= 256 {
		r, looked, cells := sc.smallest_stuck(&g, &L, c.d - 1, STUCK_BUDGET / (10 if quick else 1))
		c.stuck, c.looked, c.stuck_cells = r, looked, cells
	} else {
		c.stuck = 3
	}
	size, rows, decided, row_looked := sc.smallest_by_rows(c.w, c.h, c.d - 1, ROW_BUDGET / (100 if quick else 1))
	c.smallest, c.smallest_decided, c.row_looked = min(size, c.d), decided, row_looked
	c.smallest_from = "rows" if size < c.d else "distance"
	if size < c.d {
		for y in 0 ..< c.h { for x in 0 ..< c.w { if rows[y] >> uint(x) & 1 != 0 { sc.put(&c.smallest_cells, i32(x + c.w * y)) } } }
		c.problems += check(sc.count(&c.smallest_cells, g.words) == size && sc.is_stuck(&L, &c.smallest_cells), "%dx%d: the stuck loss of rows is not stuck", c.w, c.h)
	}
	if c.stuck == 1 {
		dfs: sc.Set
		for x in c.stuck_cells { sc.put(&dfs, x) }
		c.problems += check(sc.count(&dfs, g.words) == len(c.stuck_cells) && len(c.stuck_cells) < c.d && sc.is_stuck(&L, &dfs), "%dx%d: the stuck loss of cells is not stuck", c.w, c.h)
		c.problems += check(!decided || size <= len(c.stuck_cells), "%dx%d: rows missed a stuck loss of %d", c.w, c.h, len(c.stuck_cells))
	}
	if c.stuck == 0 { c.problems += check(!decided || size >= c.d, "%dx%d: rows found %d, cells found none below %d", c.w, c.h, size, c.d) }
	p := sc.make_peeler(&L)
	defer sc.free_peeler(&p)
	rng := sc.Rng{u64(0x5CA1E) << 32 | u64(c.w) << 8 | u64(c.h)}
	c.shrunk, c.shrunk_cells = sc.shrink(&p, &g, &rng, SHRINKS / (10 if quick else 1))
	if c.shrunk <= c.n { c.problems += check(sc.is_stuck(&L, &c.shrunk_cells), "%dx%d: a shrunk loss is not stuck", c.w, c.h) }
	// Where the row search ran out of budget, the other two may have found a smaller stuck loss: the smallest found counts.
	if !decided {
		if c.stuck == 1 && len(c.stuck_cells) < c.smallest {
			c.smallest, c.smallest_cells, c.smallest_from = len(c.stuck_cells), {}, "cells"
			for x in c.stuck_cells { sc.put(&c.smallest_cells, x) }
		}
		if c.shrunk < c.smallest { c.smallest, c.smallest_cells, c.smallest_from = c.shrunk, c.shrunk_cells, "shrinking" }
	}
}

summarise :: proc(c: ^Code) {
	c.d = 0
	for n, wt in c.weights {
		if wt > 0 && n > 0 { c.d, c.min_words = wt, int(n); break }
	}
}

Big :: struct {
	g:        ^sc.Grid,
	lo, hi:   u64,
	out:      sc.Weights,
}

weigh_threads :: proc(c: ^Code) {
	g := sc.make_grid(c.w, c.h)
	defer sc.free_grid(&g)
	parts := make([]Big, 16)
	defer delete(parts)
	all := u64(1) << uint(g.k)
	threads: [16]^thread.Thread
	for &part, i in parts {
		part = {g = &g, lo = all * u64(i) / 16, hi = all * u64(i + 1) / 16}
		threads[i] = thread.create_and_start_with_poly_data(&part, proc(b: ^Big) { sc.weigh_part(b.g, b.lo, b.hi, &b.out) })
	}
	for t in threads { thread.join(t); thread.destroy(t) }
	for part in parts { for n, i in part.out { c.weights[i] += n } }
}

codes_table :: proc(dir: string, quick: bool) -> (failed: int) {
	list := make([dynamic]Code)
	for w in 3 ..= 32 {
		for h in 2 ..= 32 {
			rows: [dynamic]u64
			sc.free_rows(w, h, &rows)
			k := len(rows)
			delete(rows)
			if k < 3 || quick && w * h > 260 { continue }
			append(&list, Code{w = w, h = h, k = k})
		}
	}
	t0 := time.now()
	for &c in list { if c.k > 21 { weigh_threads(&c) } }
	fmt.printfln("large distances: %.1f s", time.duration_seconds(time.since(t0)))
	pool := Pool{codes = list[:], quick = quick}
	threads := make([]^thread.Thread, workers)
	defer delete(threads)
	for &t in threads { t = thread.create_and_start_with_poly_data(&pool, worker) }
	for t in threads { thread.join(t); thread.destroy(t) }
	fmt.printfln("codes: %d sizes, %.1f s", len(list), time.duration_seconds(time.since(t0)))

	b := strings.builder_make()
	fmt.sbprint(&b, "{\"codes\":[")
	open, below, below_proved, equal := 0, 0, 0, 0
	for &c, i in list {
		failed += check(c.d > 0 && c.d <= c.bound, "%dx%d: distance %d, bound %d", c.w, c.h, c.d, c.bound)
		failed += c.problems
		failed += check(!c.smallest_decided || c.shrunk >= c.smallest, "%dx%d: shrinking found %d below the smallest %d", c.w, c.h, c.shrunk, c.smallest)
		if c.smallest < c.d { if c.smallest_decided { below_proved += 1 } else { below += 1 } } else if c.smallest_decided { equal += 1 } else { open += 1 }
		fmt.sbprintf(&b, "%s{{\"w\":%d,\"h\":%d,\"n\":%d,\"k\":%d,\"d\":%d,\"min_words\":%d,\"griesmer\":%d,\"twins\":%d,\"threes\":%d,\"fours\":%d,",
			"" if i == 0 else ",\n", c.w, c.h, c.n, c.k, c.d, c.min_words, c.bound, c.twins, c.threes, c.fours)
		fmt.sbprintf(&b, "\"smallest_stuck\":%d,\"decided\":%v,\"found_by\":\"%s\",\"row_looks\":%d,\"smallest_cells\":[", c.smallest, c.smallest_decided, c.smallest_from, c.row_looked)
		first := true
		for x in 0 ..< c.n {
			if c.smallest < c.d && sc.has(&c.smallest_cells, i32(x)) { fmt.sbprintf(&b, "%s%d", "" if first else ",", x); first = false }
		}
		fmt.sbprintf(&b, "],\"cell_search\":\"%s\",\"cell_looks\":%d,\"cell_found\":%v,\"shrunk\":%d,\"shrunk_cells\":[",
			VERDICT[c.stuck], c.looked, c.stuck_cells[:], c.shrunk)
		first = true
		for x in 0 ..< c.n {
			if c.shrunk <= c.n && sc.has(&c.shrunk_cells, i32(x)) { fmt.sbprintf(&b, "%s%d", "" if first else ",", x); first = false }
		}
		fmt.sbprint(&b, "],\"weights\":[")
		first = true
		for n, wt in c.weights {
			if n == 0 { continue }
			fmt.sbprintf(&b, "%s[%d,%d]", "" if first else ",", wt, n)
			first = false
		}
		fmt.sbprint(&b, "]}")
	}
	fmt.sbprint(&b, "]}\n")
	write(dir, "codes.json", &b)
	fmt.printfln("smallest stuck loss = distance, proved: %d; below the distance, proved smallest: %d; below, found: %d; open: %d", equal, below_proved, below, open)
	return
}
