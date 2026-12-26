package main

import nm "../src"
import "core:fmt"
import "core:mem"
import "core:slice"
import "core:sync"
import "core:thread"

THREADS :: 8
KEEP :: 64

// Everything the threads share. The slots serve twice: first for functions, then for machines.
Census :: struct {
	game:                  nm.Game,
	d:                     nm.Domain,
	slots:                 []nm.Slot,
	codes:                 []u64, // one program for each machine, shortest first
	tried, functions, new: [nm.MAX_STEPS + 1]int, // by length: programs walked, new functions, new machines
	largest:               int, // most states of a machine
}

@(private = "file")
Shared :: struct {
	c:      ^Census,
	n:      int,
	next:   int,
	source: []u64,
	tried:  u64,
	states: int,
	full:   bool,
	m:      sync.Mutex,
}

@(private = "file")
run_threads :: proc(s: ^$S, f: proc(s: ^S)) {
	ts: [THREADS]^thread.Thread
	for &t in ts { t = thread.create_and_start_with_poly_data(s, f, context) }
	for t in ts { thread.destroy(t) }
}

@(private = "file")
collect :: proc(c: ^Census) -> []u64 {
	count := 0
	for s in c.slots { count += int(s.print != 0) }
	codes := make([]u64, count)
	i := 0
	for s in c.slots {
		if s.print != 0 {
			codes[i] = s.code
			i += 1
		}
	}
	slice.sort(codes)
	return codes
}

length_of :: proc(code: u64) -> int { return int(code >> (12 * nm.MAX_STEPS)) }

take_census :: proc(game: nm.Game, steps: int) -> (c: Census) {
	c.game, c.d = game, nm.domain_of(game)
	c.slots = make([]nm.Slot, 1 << (24 if steps == 4 else 20))
	s := Shared{c = &c}
	for n in 1 ..= steps {
		s.n, s.next, s.tried = n, 0, 0
		run_threads(&s, proc(s: ^Shared) {
			w := new(nm.Work)
			defer free(w)
			nm.work_start(w, s.c.d, s.c.slots)
			for {
				u := sync.atomic_add(&s.next, 1)
				if u >= nm.UNITS_PER_STEP { break }
				nm.census_unit(w, s.n, u)
			}
			sync.lock(&s.m)
			s.tried += w.tried
			s.full ||= w.full
			sync.unlock(&s.m)
		})
		c.tried[n] = int(s.tried)
	}
	functions := collect(&c)
	defer delete(functions)
	for code in functions { c.functions[length_of(code)] += 1 }
	mem.zero_slice(c.slots)
	s.source, s.next = functions, 0
	run_threads(&s, proc(s: ^Shared) {
		CHUNK :: 1024
		w := new(nm.Work)
		defer free(w)
		nm.work_start(w, s.c.d, nil)
		states := 0
		for {
			u := sync.atomic_add(&s.next, CHUNK)
			if u >= len(s.source) { break }
			for code in s.source[u:min(u + CHUNK, len(s.source))] {
				p, _ := nm.decode(code)
				print, n := nm.machine_print(nm.program_table(w, p), &s.c.d)
				states = max(states, n)
				if !nm.census_add(s.c.slots, print, code) { sync.atomic_store(&s.full, true) }
			}
		}
		sync.lock(&s.m)
		s.states = max(s.states, states)
		sync.unlock(&s.m)
	})
	c.largest = s.states
	c.codes = collect(&c)
	for code in c.codes { c.new[length_of(code)] += 1 }
	if s.full { panic("the census ran out of room") }
	return
}

census_delete :: proc(c: ^Census) {
	delete(c.slots)
	delete(c.codes)
}

Scored :: struct {
	hits: int,
	code: u64,
}

better :: proc(a, b: Scored) -> bool { return a.hits > b.hits || (a.hits == b.hits && a.code < b.code) }

// The best KEEP of these programs, exactly: a program is dropped only once it can no longer reach the worst one kept.
best_of :: proc(codes: []u64, blocks: []nm.Block) -> (top: [KEEP]Scored) {
	Job :: struct {
		codes:  []u64,
		blocks: []nm.Block,
		next:   int,
		top:    [KEEP]Scored,
		m:      sync.Mutex,
	}
	insert :: proc(top: ^[KEEP]Scored, s: Scored) {
		if !better(s, top[KEEP - 1]) { return }
		i := KEEP - 1
		for ; i > 0 && better(s, top[i - 1]); i -= 1 { top[i] = top[i - 1] }
		top[i] = s
	}
	for &t in top { t = {0, max(u64)} }
	j := Job{codes = codes, blocks = blocks, top = top}
	run_threads(&j, proc(j: ^Job) {
		CHUNK :: 512
		b := new(nm.Bench)
		defer free(b)
		nm.bench_start(b)
		own: [KEEP]Scored
		for &t in own { t = {0, max(u64)} }
		for {
			u := sync.atomic_add(&j.next, CHUNK)
			if u >= len(j.codes) { break }
			for code in j.codes[u:min(u + CHUNK, len(j.codes))] {
				p, _ := nm.decode(code)
				hits := nm.play(b, p, j.blocks, max(own[KEEP - 1].hits, 1))
				if hits > 0 { insert(&own, {hits, code}) }
			}
			// Share the bar: what others keep also counts, but only their score, so the result stays exact.
			sync.lock(&j.m)
			for s in own { if s.hits > 0 { insert_once(&j.top, s) } }
			own = j.top
			sync.unlock(&j.m)
		}
		insert_once :: proc(top: ^[KEEP]Scored, s: Scored) {
			for t in top { if t.code == s.code { return } }
			if !better(s, top[KEEP - 1]) { return }
			i := KEEP - 1
			for ; i > 0 && better(s, top[i - 1]); i -= 1 { top[i] = top[i - 1] }
			top[i] = s
		}
	})
	return j.top
}

Size_Result :: struct {
	code:                   u64,
	search_hits, final_hits: int,
	clear:                  bool, // beats the target on the final streams by three standard errors
}

Hunt_Result :: struct {
	receipt:     nm.Nemesis_Receipt_64,
	by_size:     [nm.MAX_STEPS + 1]Size_Result, // the best of each length on the search streams, for information
	per_level:   [10][2]int, // champion and target on the final streams
	each_ticks:  int, // ticks per level there
}

part_blocks :: proc(q: nm.Request, part: nm.Part) -> []nm.Block {
	each := int(q.search) if part == .SEARCH else int(q.finals)
	blocks := make([]nm.Block, each * nm.levels_of(q))
	nm.fill_part(blocks, q, part)
	return blocks
}

hunt :: proc(c: ^Census, q: nm.Request, chain: ^nm.Chain) -> (out: Hunt_Result) {
	out.receipt = {request = q, verdict = .REFUSED}
	fight(c, q, &out)
	nm.seal(&out.receipt, chain)
	return
}

@(private = "file")
fight :: proc(c: ^Census, q: nm.Request, out: ^Hunt_Result) {
	r := &out.receipt
	if !nm.request_valid(q) || q.game != c.game { return }
	search, choice, final := part_blocks(q, .SEARCH), part_blocks(q, .CHOICE), part_blocks(q, .FINAL)
	defer delete(search)
	defer delete(choice)
	defer delete(final)
	b := new(nm.Bench)
	defer free(b)
	nm.bench_start(b)
	end := 0
	for code in c.codes { end += int(length_of(code) <= int(q.steps)) }
	codes := c.codes[:end]
	r.machines = u64(end)
	r.search_bar = u32(nm.play_target(q.target, search))
	top := best_of(codes, search)
	r.search_hits = u32(top[0].hits)
	if top[0].hits == 0 { return }
	theirs, ours := make([]i32, len(final) * nm.SIDE), make([]i32, len(final) * nm.SIDE)
	defer delete(theirs)
	defer delete(ours)
	r.final_bar = u32(nm.play_target(q.target, final, theirs))

	champion := Scored{-1, 0}
	for t in top {
		if t.hits == 0 { break }
		r.rivals += u8(t.hits >= int(r.search_bar))
		p, _ := nm.decode(t.code)
		s := Scored{nm.play(b, p, choice, 0), t.code}
		if better(s, champion) { champion = s }
	}
	r.champion = champion.code
	p, _ := nm.decode(champion.code)
	r.final_hits = u32(nm.play_each(b, p, final, ours))
	switch {
	case r.search_hits < r.search_bar:
		r.verdict = .UNDEFEATED
	case nm.clearly_better(ours, theirs):
		r.verdict = .DEFEATED
	case:
		r.verdict = .NOT_CONFIRMED
	}
	per := len(ours) / nm.levels_of(q)
	out.each_ticks = per * nm.TICKS
	for i in 0 ..< len(ours) {
		out.per_level[i / per][0] += int(ours[i])
		out.per_level[i / per][1] += int(theirs[i])
	}
	from := 0
	for n in 1 ..= int(q.steps) {
		to := from + c.new[n]
		best := top[0]
		if length_of(best.code) != n { best = best_of(codes[from:to], search)[0] }
		from = to
		if best.hits == 0 { continue }
		p, _ = nm.decode(best.code)
		slice.zero(ours)
		out.by_size[n] = {best.code, best.hits, nm.play_each(b, p, final, ours), nm.clearly_better(ours, theirs)}
	}
}

print_program :: proc(code: u64) -> string {
	NAMES := [14]string{"r", "x", "0", "1", "2", "4", "8", "16", "32", "64", "a", "b", "c", "d"}
	SIGNS := [nm.Op]string{.ADD = "+", .SUB = "-", .XOR = "^", .MIN = "min", .MAX = "max", .SAR1 = ">> 1", .SAR2 = ">> 2", .SAR3 = ">> 3", .SAR4 = ">> 4"}
	p, ok := nm.decode(code)
	if !ok { return "none" }
	text := ""
	for s, i in p.steps[:p.n] {
		name := "r" if i == p.n - 1 else NAMES[nm.LEAVES + i]
		if s.op >= .SAR1 {
			text = fmt.tprintf("%s%s = %s %s; ", text, name, NAMES[s.a], SIGNS[s.op])
		} else {
			text = fmt.tprintf("%s%s = %s %s %s; ", text, name, NAMES[s.a], SIGNS[s.op], NAMES[s.b])
		}
	}
	return text[:len(text) - 2]
}
