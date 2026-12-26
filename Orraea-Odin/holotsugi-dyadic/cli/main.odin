// Runs the holotsugi-dyadic study and writes its results as JSON. Usage: holotsugi-dyadic <out dir> [quick]
package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import dy "../src"

ROW_BUDGET :: 100_000_000 // looks per size and law for the row search
PROBE_BUDGET :: 10_000_000 // looks per probe for the proved floor, where the row search did not decide
CELL_BUDGET :: 2_000_000 // looks for the search cell by cell, a cross-check on sheets of up to 256 cells
SHRINKS :: 300

@(rodata)
VERDICT := [4]string{"none_below_d", "found_below_d", "undecided", "not_run"}

Code :: struct {
	w, h, n, k:          int,
	d, min_words, bound: int,
	lightest:            u64, // bits of a lightest sheet
	shapes, laws, most:  int, // strides, laws, laws of the busiest cell
	reach:               int,
	// the T law alone (holotsugi-scale's numbers, found again)
	t_smallest:          int,
	t_decided:           bool,
	t_looks:             int,
	t_cells:             dy.Set,
	t_left:              int, // cells of the T law's stuck loss that the doubling laws cannot regrow
	// the doubling laws
	smallest:            int,
	decided:             bool,
	floor:               int, // no stuck loss of this many cells or fewer, proved
	looks:               int,
	cells:               dy.Set,
	cell_search:         int, // 0 none below d, 1 found below d, 2 undecided, 3 not run
	cell_looks:          int,
	cell_found:          [dynamic]i32,
	shrunk, known:       int, // smallest stuck loss by shrinking; smallest one that could still be known
	shrunk_cells:        dy.Set,
	known_cells:         dy.Set,
	weights:             dy.Weights,
	problems:            int,
}

workers := 14

main :: proc() {
	if len(os.args) < 2 { fmt.eprintln("usage: holotsugi-dyadic <out dir> [quick]"); os.exit(2) }
	dir := os.args[1]
	quick := len(os.args) > 2 && os.args[2] == "quick"
	workers = 4 if quick else 14 // the planted faults run three quick ones at a time
	os.make_directory(dir)
	start := time.now()
	failed := 0
	failed += codes_table(dir, quick)
	failed += spans_table(dir, quick)
	failed += curves(dir, quick)
	fmt.printfln("DYADIC_FAILED=%d SECONDS=%.0f", failed, time.duration_seconds(time.since(start)))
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

set_list :: proc(b: ^strings.Builder, s: ^dy.Set, n: int) {
	fmt.sbprint(b, "[")
	first := true
	for x in 0 ..< n {
		if dy.has(s, i32(x)) { fmt.sbprintf(b, "%s%d", "" if first else ",", x); first = false }
	}
	fmt.sbprint(b, "]")
}

// ---- every size with at least 3 free bits ----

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
	g := dy.make_grid(c.w, c.h)
	defer dy.free_grid(&g)
	c.n, c.k, c.bound = g.n, g.k, dy.griesmer(g.n, g.k)
	if c.k <= 21 { dy.weigh_part(g.basis, g.words, 0, u64(1) << uint(g.k), &c.weights) }
	c.d, c.lightest = c.weights.lightest, c.weights.value
	for n, wt in c.weights.of { if n > 0 && wt > 0 { c.min_words = int(n); break } }
	light := dy.sow(&g, c.lightest)
	c.problems += check(dy.count(&light, g.words) == c.d, "%dx%d: the lightest sheet does not weigh %d", c.w, c.h, c.d)

	shapes := dy.doubling_shapes(c.w, c.h)
	defer delete(shapes)
	L := dy.laws_of(c.w, c.h, shapes[:])
	defer dy.free_laws(&L)
	c.shapes, c.laws, c.most, c.reach = len(shapes), len(L.law), L.most, dy.reach(c.w, c.h, L.law)
	for &s in g.basis { c.problems += check(dy.broken_count(&L, &s) == 0, "%dx%d: a basis sheet breaks a doubling law", c.w, c.h) }
	ts := dy.t_shape()
	defer delete(ts)
	T := dy.laws_of(c.w, c.h, ts[:])
	defer dy.free_laws(&T)
	budget := ROW_BUDGET / (100 if quick else 1)

	// The T law alone, as in holotsugi-scale.
	size, rows, decided, looked := dy.smallest_by_rows(c.w, c.h, ts[:], c.d - 1, budget)
	c.t_smallest, c.t_decided, c.t_looks = min(size, c.d), decided, looked
	p := dy.make_peeler(&L)
	defer dy.free_peeler(&p)
	if size < c.d {
		c.t_cells = dy.rows_to_set(c.w, c.h, rows)
		c.problems += check(dy.count(&c.t_cells, g.words) == size && dy.is_stuck(&T, &c.t_cells), "%dx%d: the T law's stuck loss is not stuck", c.w, c.h)
		zero: dy.Set
		left := dy.peel(&p, &zero, c.t_cells)
		c.t_left = dy.count(&left, g.words)
	}

	// The doubling laws.
	size, rows, decided, looked = dy.smallest_by_rows(c.w, c.h, shapes[:], c.d - 1, budget)
	c.smallest, c.decided, c.looks = min(size, c.d), decided, looked
	if size < c.d {
		c.cells = dy.rows_to_set(c.w, c.h, rows)
		c.problems += check(dy.count(&c.cells, g.words) == size && dy.is_stuck(&L, &c.cells), "%dx%d: the doubling stuck loss is not stuck", c.w, c.h)
	}
	if decided {
		c.floor = c.smallest - 1
	} else {
		floor, found, fs, frows, fl := dy.proved_floor(c.w, c.h, shapes[:], c.smallest, PROBE_BUDGET / (100 if quick else 1))
		c.floor, c.looks = floor, c.looks + fl
		if found && fs < c.smallest {
			c.smallest, c.cells = fs, dy.rows_to_set(c.w, c.h, frows)
			c.problems += check(dy.is_stuck(&L, &c.cells), "%dx%d: a probe's stuck loss is not stuck", c.w, c.h)
		}
	}
	c.problems += check(c.t_smallest <= c.d && c.smallest <= c.d, "%dx%d: a stuck loss above the distance", c.w, c.h)
	// Every loss stuck for the doubling laws is stuck for the T law, which is one of them.
	c.problems += check(!c.t_decided || c.smallest >= c.t_smallest, "%dx%d: more laws, smaller stuck loss (%d < %d)", c.w, c.h, c.smallest, c.t_smallest)

	if c.n <= 256 {
		r, cl, cells := dy.smallest_stuck(c.n, &L, c.d - 1, CELL_BUDGET / (10 if quick else 1))
		c.cell_search, c.cell_looks, c.cell_found = r, cl, cells
		if r == 1 {
			s: dy.Set
			for x in cells { dy.put(&s, x) }
			c.problems += check(dy.count(&s, g.words) == len(cells) && len(cells) < c.d && dy.is_stuck(&L, &s), "%dx%d: the stuck loss of cells is not stuck", c.w, c.h)
			c.problems += check(len(cells) > c.floor, "%dx%d: cells found %d, rows proved none up to %d", c.w, c.h, len(cells), c.floor)
		}
		if r == 0 { c.problems += check(!c.decided || c.smallest >= c.d, "%dx%d: rows found %d, cells none below %d", c.w, c.h, c.smallest, c.d) }
	} else {
		c.cell_search = 3
	}
	rng := dy.Rng{u64(0xD7AD1C) << 32 | u64(c.w) << 8 | u64(c.h)}
	c.shrunk, c.shrunk_cells, c.known, c.known_cells = dy.shrink(&p, &g, &rng, SHRINKS / (10 if quick else 1))
	if c.shrunk <= c.n {
		c.problems += check(dy.is_stuck(&L, &c.shrunk_cells) && c.shrunk > c.floor, "%dx%d: a shrunk loss is not stuck or beats the floor", c.w, c.h)
		if !c.decided && c.shrunk < c.smallest { c.smallest, c.cells = c.shrunk, c.shrunk_cells }
	}
	if c.known <= c.n { c.problems += check(dy.is_stuck(&L, &c.known_cells) && dy.recoverable(&g, &c.known_cells), "%dx%d: a knowable stuck loss is not one", c.w, c.h) }
	if c.decided && c.shrunk <= c.n { c.problems += check(c.shrunk >= c.smallest, "%dx%d: shrinking found %d below %d", c.w, c.h, c.shrunk, c.smallest) }
}

Big :: struct {
	basis:  []dy.Set,
	words:  int,
	lo, hi: u64,
	out:    dy.Weights,
}

// All 2^k sheets on 16 threads; for the sizes with more than 21 free bits.
weigh_threads :: proc(basis: []dy.Set, words: int) -> (total: dy.Weights) {
	parts := make([]Big, 16)
	defer delete(parts)
	all := u64(1) << uint(len(basis))
	threads: [16]^thread.Thread
	for &part, i in parts {
		part = {basis = basis, words = words, lo = all * u64(i) / 16, hi = all * u64(i + 1) / 16}
		threads[i] = thread.create_and_start_with_poly_data(&part, proc(b: ^Big) { dy.weigh_part(b.basis, b.words, b.lo, b.hi, &b.out) })
	}
	for t in threads { thread.join(t); thread.destroy(t) }
	total.lightest = 64 * dy.MAX_WORDS + 1
	for part in parts {
		for n, i in part.out.of { total.of[i] += n }
		if part.out.lightest < total.lightest || part.out.lightest == total.lightest && part.out.value < total.value {
			total.lightest, total.value = part.out.lightest, part.out.value
		}
	}
	return
}

codes_table :: proc(dir: string, quick: bool) -> (failed: int) {
	list := make([dynamic]Code)
	for w in 3 ..= 32 {
		for h in 2 ..= 32 {
			rows: [dynamic]u64
			dy.free_rows(w, h, &rows)
			k := len(rows)
			delete(rows)
			if k < 3 || quick && w * h > 260 { continue }
			append(&list, Code{w = w, h = h, k = k})
		}
	}
	t0 := time.now()
	for &c in list {
		if c.k <= 21 { continue }
		g := dy.make_grid(c.w, c.h)
		c.weights = weigh_threads(g.basis, g.words)
		dy.free_grid(&g)
	}
	fmt.printfln("large distances: %.1f s", time.duration_seconds(time.since(t0)))
	pool := Pool{codes = list[:], quick = quick}
	threads := make([]^thread.Thread, workers)
	defer delete(threads)
	for &t in threads { t = thread.create_and_start_with_poly_data(&pool, worker) }
	for t in threads { thread.join(t); thread.destroy(t) }
	fmt.printfln("codes: %d sizes, %.1f s", len(list), time.duration_seconds(time.since(t0)))

	b := strings.builder_make()
	fmt.sbprint(&b, "{\"codes\":[")
	t_equal, equal, open, raised := 0, 0, 0, 0
	for &c, i in list {
		failed += check(c.d > 0 && c.d <= c.bound, "%dx%d: distance %d, bound %d", c.w, c.h, c.d, c.bound)
		failed += c.problems
		if c.t_decided && c.t_smallest == c.d { t_equal += 1 }
		if c.decided && c.smallest == c.d { equal += 1 }
		if !c.decided { open += 1 }
		if c.t_smallest < c.d && c.floor >= c.t_smallest { raised += 1 }
		fmt.sbprintf(&b, "%s{{\"w\":%d,\"h\":%d,\"n\":%d,\"k\":%d,\"d\":%d,\"min_words\":%d,\"griesmer\":%d,\"lightest\":%d,",
			"" if i == 0 else ",\n", c.w, c.h, c.n, c.k, c.d, c.min_words, c.bound, c.lightest)
		fmt.sbprintf(&b, "\"strides\":%d,\"laws\":%d,\"laws_per_cell\":%d,\"reach\":%d,", c.shapes, c.laws, c.most, c.reach)
		fmt.sbprintf(&b, "\"t_smallest\":%d,\"t_decided\":%v,\"t_looks\":%d,\"t_left_by_doubling\":%d,\"t_cells\":", c.t_smallest, c.t_decided, c.t_looks, c.t_left)
		set_list(&b, &c.t_cells, c.n)
		fmt.sbprintf(&b, ",\"smallest\":%d,\"decided\":%v,\"floor\":%d,\"looks\":%d,\"cells\":", c.smallest, c.decided, c.floor, c.looks)
		set_list(&b, &c.cells, c.n)
		fmt.sbprintf(&b, ",\"cell_search\":\"%s\",\"cell_looks\":%d,\"cell_found\":%v,\"shrunk\":%d,\"shrunk_cells\":", VERDICT[c.cell_search], c.cell_looks, c.cell_found[:], c.shrunk)
		set_list(&b, &c.shrunk_cells, c.n)
		fmt.sbprintf(&b, ",\"known\":%d,\"known_cells\":", c.known)
		set_list(&b, &c.known_cells, c.n)
		fmt.sbprint(&b, ",\"weights\":[")
		first := true
		for n, wt in c.weights.of {
			if n == 0 { continue }
			fmt.sbprintf(&b, "%s[%d,%d]", "" if first else ",", wt, n)
			first = false
		}
		fmt.sbprint(&b, "]}")
	}
	fmt.sbprint(&b, "]}\n")
	write(dir, "codes.json", &b)
	fmt.printfln("stuck = distance, proved: T law %d, doubling laws %d of %d; doubling undecided %d; proved floor at or above the T law's stuck loss: %d",
		t_equal, equal, len(list), open, raised)
	return
}

// ---- two-span sheets ----

// The farthest two cells of one law lie apart, round the sheet: x and x+s, x-s and x+s, and 2 for the bar of reach 1.
span_reach :: proc(w, s: int) -> int {
	two := 2 * s % w
	return max(min(s, w - s), min(two, w - two), 2)
}

spans_table :: proc(dir: string, quick: bool) -> (failed: int) {
	b := strings.builder_make()
	fmt.sbprint(&b, "{\"spans\":[")
	first := true
	for w in ([3]int{8, 16, 32}) {
		if quick && w == 32 { continue }
		h := w / 2
		for s := 1; s < w / 2; s += 2 {
			basis, ok := dy.span_basis(w, h, s)
			failed += check(ok, "%dx%d span %d: a first row does not come back", w, h, s)
			wt := weigh_threads(basis, (w * h + 63) / 64)
			sheet: dy.Set
			for j in 0 ..< w { if wt.value >> uint(j) & 1 != 0 { for x in 0 ..< dy.MAX_WORDS { sheet[x] ~= basis[j][x] } } }
			failed += check(dy.count(&sheet, (w * h + 63) / 64) == wt.lightest, "%dx%d span %d: the lightest sheet", w, h, s)
			fmt.sbprintf(&b, "%s{{\"w\":%d,\"h\":%d,\"span\":%d,\"k\":%d,\"d\":%d,\"lightest_first_row\":%d,\"reach\":%d}",
				"" if first else ",\n", w, h, s, w, wt.lightest, wt.value, span_reach(w, s))
			first = false
			delete(basis)
		}
	}
	fmt.sbprint(&b, "]}\n")
	write(dir, "spans.json", &b)
	fmt.println("spans: done")
	return
}
