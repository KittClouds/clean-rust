package main

import nm "../../nemesis/src"
import bl "../src"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

// The contenders. All carry twelve steps of program at most, all jobs together; the lean ones run at most six on a tick.
Contender :: struct {
	name:  string,
	jobs:  int,
	climb: Kind,
}

CONTENDERS := [?]Contender {
	{"plain", 1, {12, 12, false, .NONE}}, // one program, no feelings
	{"moody", 1, {12, 12, true, .NONE}}, // one program that reads taste and trust
	{"moodynews", 1, {12, 12, true, .STRANGER}},
	{"moodymoved", 1, {12, 12, true, .MOVED}},
	{"moodyfake", 1, {12, 12, true, .FAKE}},
	{"moodytold", 1, {12, 12, true, .TOLD}}, // a cheat
	{"stem", 2, {12, 12, false, .NONE}}, // two programs, taste and trust choose
	{"stemnews", 2, {12, 12, false, .STRANGER}}, // the same with the third feeling
	{"stemmoved", 2, {12, 12, false, .MOVED}}, // with another third feeling, chosen after that one
	{"stemfake", 2, {12, 12, false, .FAKE}}, // the same with one that hears nothing
	{"stemtold", 2, {12, 12, false, .TOLD}}, // a cheat: it is told how fast the key moves
	{"leanstem", 2, {12, 6, false, .NONE}},
	{"leannews", 2, {12, 6, false, .STRANGER}},
	{"leanmoved", 2, {12, 6, false, .MOVED}},
	{"leanfake", 2, {12, 6, false, .FAKE}},
}

kind_of :: proc(name: string) -> Contender {
	for c in CONTENDERS { if c.name == name { return c } }
	panic("no such contender")
}

// Nemesis' best all-rounder, as the first Blastema's hunt found it, and the best program for quick keys at a quarter of noise. Every
// contender starts as the all-rounder; a stem cell also carries the second one, switched off everywhere.
ALL_ROUNDER :: u64(1179164552179740)
QUICK :: u64(1179095832703004)

// Where the steps of the third feeling begin at birth. For the cell that is told the pace they lie at 20, 40 and 80 ticks.
news_steps :: proc(t: bl.Third) -> [bl.NEWS_CUTS]i32 {
	#partial switch t {
	case .TOLD:
		return {160, 320, 640}
	case .MOVED:
		return {120, 240, 570} // a move every 70, 35 and 14 ticks
	}
	return {40, 80, 140}
}

// Ticks to fade at birth, as a power of two.
news_slow :: proc(t: bl.Third) -> uint { return 6 if t == .MOVED else 3 }

newborn :: proc(g: ^bl.Genome, c: Contender) {
	g^ = {n = c.jobs, slow = 5, third = c.climb.third, news_slow = news_slow(c.climb.third)}
	g.jobs[0] = from_nemesis(ALL_ROUNDER)
	for i in 1 ..< c.jobs { g.jobs[i] = from_nemesis(QUICK) }
	g.taste = {2049, 3072, 4096, 5120, 5632, 6144, 6656}
	g.trust = {512, 768, 1024, 1280, 1536, 1792, 2032}
	g.news = news_steps(c.climb.third)
}

// Plain numbers: programs, slow, third feeling, its slow; the steps of the three feelings; the table, one line for
// each taste, in it four numbers for each trust; then each program.
genome_text :: proc(g: ^bl.Genome) -> string {
	b: strings.Builder
	strings.builder_init(&b, context.temp_allocator)
	fmt.sbprintfln(&b, "%d %d %d %d", g.n, g.slow, int(g.third), g.news_slow)
	for v in g.taste { fmt.sbprintf(&b, "%d ", v) }
	fmt.sbprintln(&b)
	for v in g.trust { fmt.sbprintf(&b, "%d ", v) }
	fmt.sbprintln(&b)
	for v in g.news { fmt.sbprintf(&b, "%d ", v) }
	fmt.sbprintln(&b)
	for plane in g.fate { for row in plane { for f in row { fmt.sbprintf(&b, "%d ", f) } }; fmt.sbprintln(&b) }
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
	third := take(words, &at)
	if third < 0 || third > int(max(bl.Third)) { return {}, false }
	g.third = bl.Third(third)
	g.news_slow = uint(max(take(words, &at), 0))
	if g.n < 1 || g.n > bl.MAX_JOBS { return {}, false }
	for &v in g.taste { v = i32(take(words, &at)) }
	for &v in g.trust { v = i32(take(words, &at)) }
	for &v in g.news { v = i32(take(words, &at)) }
	for &plane in g.fate { for &row in plane { for &f in row { f = u8(take(words, &at) & 255) } } }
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

genome_file :: proc(from, name: string) -> (g: bl.Genome, ok: bool) {
	text, err := os.read_entire_file(fmt.tprintf("%s/%s.txt", from, name), context.allocator)
	if err != nil { return {}, false }
	return genome_read(string(text))
}
