package main

import nm "../../nemesis/src"
import bl "../src"
import "core:fmt"
import "core:strconv"
import "core:strings"

// The contenders. The first eight carry twelve steps of program at most, all jobs together; the lean ones may carry more,
// but run at most six on a tick.
Contender :: struct {
	name:  string,
	jobs:  int,
	climb: Kind,
	blank: bool,
}

CONTENDERS := [?]Contender {
	{"plain", 1, {12, 12, false, .BOTH}, false}, // one program for everything, as Nemesis has them
	{"moody", 1, {12, 12, true, .BOTH}, false}, // one program that reads the moods and never takes a job
	{"stem", 2, {12, 12, false, .BOTH}, false}, // two jobs, the moods only choose between them
	{"stem3", 3, {12, 12, false, .BOTH}, false},
	{"taster", 2, {12, 12, false, .TASTE}, false}, // a stem cell with one mood only
	{"truster", 2, {12, 12, false, .TRUST}, false},
	{"forgetful", 2, {12, 12, false, .BOTH}, true}, // a stem cell that starts its new job from nothing
	{"moodystem", 2, {12, 12, true, .BOTH}, false}, // both
	{"leanplain", 1, {6, 6, false, .BOTH}, false},
	{"leanmoody", 1, {6, 6, true, .BOTH}, false},
	{"leanstem", 2, {12, 6, false, .BOTH}, false},
	{"leanstem4", 4, {24, 6, false, .BOTH}, false},
}

kind_of :: proc(name: string) -> Contender {
	for c in CONTENDERS { if c.name == name { return c } }
	panic("no such contender")
}

// Nemesis' best all-rounder for the training habitats, and the best program for quick keys at a quarter of noise. Every
// contender starts as the all-rounder; a stem cell also carries the second one, switched off everywhere.
ALL_ROUNDER :: u64(1179164552179740)
QUICK :: u64(1179095832703004)

newborn :: proc(g: ^bl.Genome, c: Contender) {
	g^ = {n = c.jobs, slow = 5, blank = c.blank}
	g.jobs[0] = from_nemesis(ALL_ROUNDER)
	for i in 1 ..< c.jobs { g.jobs[i] = from_nemesis(QUICK) }
	g.taste = {2049, 3072, 4096, 5120, 5632, 6144, 6656}
	g.trust = {512, 768, 1024, 1280, 1536, 1792, 2032}
	if c.climb.feels == .TASTE { g.trust = max(i32) }
	if c.climb.feels == .TRUST { g.taste = max(i32) }
}

// Plain numbers: jobs, slow, blank; the steps of both moods; the table of fates; then each job.
genome_text :: proc(g: ^bl.Genome) -> string {
	b: strings.Builder
	strings.builder_init(&b, context.temp_allocator)
	fmt.sbprintfln(&b, "%d %d %d", g.n, g.slow, int(g.blank))
	for v in g.taste { fmt.sbprintf(&b, "%d ", v) }
	fmt.sbprintln(&b)
	for v in g.trust { fmt.sbprintf(&b, "%d ", v) }
	fmt.sbprintln(&b)
	for row in g.fate { for f in row { fmt.sbprintf(&b, "%d ", f) }; fmt.sbprintln(&b) }
	for &j in g.jobs[:g.n] {
		fmt.sbprintf(&b, "%d ", j.n)
		for s, i in j.steps { if i < j.n { fmt.sbprintf(&b, " %d %d %d", int(s.op), s.a, s.b) } }
		fmt.sbprintln(&b)
	}
	return strings.to_string(b)
}

genome_read :: proc(text: string) -> (g: bl.Genome, ok: bool) {
	words := strings.fields(text, context.temp_allocator)
	at := 0
	take :: proc(words: []string, at: ^int) -> int {
		if at^ >= len(words) { at^ += 1; return -1 }
		v, fine := strconv.parse_int(words[at^], 10)
		at^ += 1
		return v if fine else -1
	}
	g.n = take(words, &at)
	g.slow = uint(max(take(words, &at), 0))
	g.blank = take(words, &at) == 1
	if g.n < 1 || g.n > bl.MAX_JOBS { return {}, false }
	for &v in g.taste { v = i32(take(words, &at)) }
	for &v in g.trust { v = i32(take(words, &at)) }
	for &row in g.fate { for &f in row { f = u8(take(words, &at) & 255) } }
	for &j in g.jobs[:g.n] {
		j.n = take(words, &at)
		if j.n < 1 || j.n > bl.MAX_STEPS { return {}, false }
		for i in 0 ..< j.n {
			op, a, b := take(words, &at), take(words, &at), take(words, &at)
			if op < 0 || op > int(max(nm.Op)) || a < 0 || b < 0 { return {}, false }
			j.steps[i] = {nm.Op(op), u8(min(a, 255)), u8(min(b, 255))}
		}
	}
	return g, at == len(words) && bl.genome_valid(&g)
}
