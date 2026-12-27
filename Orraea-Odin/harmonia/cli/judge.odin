package main

import bx "../boxes"
import ha "../src"
import "core:fmt"
import "core:os"
import "core:strings"

// The meeting with the house. Written before it, and run once with these numbers; every later run must give the same.
JUDGED := []ha.Weather {
	{"calm", 2, 30, 0, 0, false, 1},
	{"chatter", 10, 1, 0, 0, false, 1},
	{"rain", 30, 30, 0, 0, false, 1},
	{"short words in the rain", 20, 8, 0, 0, false, 1},
	{"gusts", 6, 30, 35, 0, false, 1},
	{"broken wires", 8, 30, 0, 6, false, 1},
	{"turned wires", 8, 30, 0, 0, true, 1},
	{"three voices", 20, 20, 0, 0, false, 3},
	{"rain on broken wires", 20, 30, 0, 4, false, 1},
	{"turned wires in the rain", 20, 30, 0, 0, true, 1},
	{"two voices in the gusts", 8, 20, 25, 0, false, 2},
	{"turned and broken wires", 8, 30, 0, 4, true, 1},
}
#assert(LIVES % 8 == 0)
LIVES :: 24
SEED :: 26_122_600 // of the judged lives

With :: enum u8 {ALONE, RANDOM, PRACTICE_BEST, HARMONIA, FLATTERER, TOLD}

Life_Row :: struct {
	hits:    [With]i32,
	shape:   [With]ha.Shape, // at the end of the life
	asked:   int, // of the spare copy, by Harmonia
	rested:  int, // of the times it felt anew, how often it chose rest
}

any_shape :: proc "contextless" (d: ^ha.Dice, wires: int) -> (s: ha.Shape) {
	s.memory, s.beat, s.patience, s.echo = u8(ha.below(d, ha.MEMORIES + 1)), u8(1 + ha.below(d, ha.BEATS)), u8(ha.below(d, ha.PATIENCES + 1)), u8(ha.below(d, ha.ECHOES + 1))
	s.mend = ha.below(d, 2) == 1
	if ha.below(d, 2) == 1 { s.turn = u8(ha.below(d, wires)) }
	return
}

FIXED :: (ha.MEMORIES + 1) * ha.BEATS * (ha.PATIENCES + 1) * 2 // all shapes without turned ears and echo
fixed_shape :: proc "contextless" (i: int) -> ha.Shape {
	return {mend = i & 1 == 1, patience = u8(i >> 1 & 3), beat = u8(1 + i >> 3 & 3), memory = u8(i >> 5)}
}
#assert(FIXED == 192 && ha.BEATS == 4 && ha.PATIENCES == 3)

live_fixed :: proc "contextless" (s: ha.Shape, n: ^ha.Neighbour, w: ha.Weather, seed: u32) -> (hits: i32) {
	n.wake(n.inside)
	sky := ha.sky_start(w, n, seed)
	b := ha.body_start()
	for _ in 0 ..< LIFE {
		x, truth := ha.blow(&sky, n)
		word, _ := ha.together(s, &b, n, x)
		hits += i32(word == truth)
	}
	return
}

live_grown :: proc "contextless" (h: ^ha.Harmonia, lead: ha.Lead, n, spare: ^ha.Neighbour, w: ha.Weather, seed: u32, row: ^Life_Row = nil) -> (hits: i32) {
	n.wake(n.inside)
	spare.asked = 0
	sky := ha.sky_start(w, n, seed)
	ha.harmonia_start(h, lead)
	for t in 0 ..< LIFE {
		x, truth := ha.blow(&sky, n)
		word := ha.live(h, n, spare, x, truth if lead == .TRUTH else ha.NOBODY)
		hits += i32(word == truth)
		if row != nil && t % ha.RECORD == 0 && t > 0 { row.rested += int(h.shape == ha.REST) }
	}
	return
}

seed_of :: proc "contextless" (tile, weather, life: int) -> u32 { return u32(SEED + (tile * 100 + weather) * 100 + life) }

Judge :: struct {
	rows: [bx.House][12][LIVES]Life_Row,
	best: ha.Shape,
	each: [FIXED][bx.House][12]i32, // every fixed shape on the first eight judged lives
}

practice_best :: proc() -> (best: ha.Shape) {
	total := new([FIXED]i64)
	defer free(total)
	in_parallel(FIXED, total, proc(room: ^Room, i: int, data: rawptr) {
		for w, j in WEATHERS { for k in 0 ..< TOYS {
			d := ha.dice_from(u32(9000 + k))
			n := bx.toy(&room.a, &d)
			(^[FIXED]i64)(data)[i] += i64(live_fixed(fixed_shape(i), &n, w, u32(k * len(WEATHERS) + j)))
		} }
	})
	top := 0
	for v, i in total { if v > total[top] { top = i } }
	return fixed_shape(top)
}

judge :: proc(to: string) {
	j := new(Judge)
	j.best = practice_best()
	in_parallel(len(bx.House) * 12 * (LIVES + 24), j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Judge)(data)
		tile, w, part := bx.House(i % len(bx.House)), i / len(bx.House) % 12, i / len(bx.House) / 12
		n, spare := bx.move_in(&room.home, tile), bx.move_in(&room.spare, tile)
		defer { bx.move_out(&room.home); bx.move_out(&room.spare) }
		if part >= LIVES { // eight fixed shapes on eight lives
			for s in (part - LIVES) * 8 ..< (part - LIVES) * 8 + 8 { for l in 0 ..< 8 {
				j.each[s][tile][w] += live_fixed(fixed_shape(s), &n, JUDGED[w], seed_of(int(tile), w, l))
			} }
			return
		}
		seed := seed_of(int(tile), w, part)
		row := &j.rows[tile][w][part]
		d := ha.dice_from(~seed)
		row.shape = {.ALONE = ha.REST, .RANDOM = any_shape(&d, n.wires), .PRACTICE_BEST = j.best, .HARMONIA = {}, .FLATTERER = {}, .TOLD = {}}
		for with in With {
			if with < .HARMONIA {
				row.hits[with] = live_fixed(row.shape[with], &n, JUDGED[w], seed)
			} else {
				row.hits[with] = live_grown(&room.ha, ha.Lead(int(with) - int(With.HARMONIA)), &n, &spare, JUDGED[w], seed, row if with == .HARMONIA else nil)
				row.shape[with] = room.ha.shape
				if with == .HARMONIA { row.asked = spare.asked }
			}
		}
	})
	b: strings.Builder
	fmt.sbprintln(&b, "tile,weather,life,alone,random,practice_best,harmonia,flatterer,told,asked,rested,random_shape,harmonia_shape,flatterer_shape,told_shape")
	for tile in bx.House { for w in 0 ..< 12 { for &r, l in j.rows[tile][w] {
		fmt.sbprintf(&b, "%v,%s,%d", tile, JUDGED[w].name, l)
		for h in r.hits { fmt.sbprintf(&b, ",%d", h) }
		fmt.sbprintf(&b, ",%d,%d", r.asked, r.rested)
		for with in ([?]With{.RANDOM, .HARMONIA, .FLATTERER, .TOLD}) { fmt.sbprintf(&b, ",%s", shape_text(r.shape[with])) }
		fmt.sbprintln(&b)
	} } }
	save(to, "lives.csv", strings.to_string(b))
	strings.builder_reset(&b)
	fmt.sbprintln(&b, "shape,tile,weather,hits_of_8_lives")
	for s in 0 ..< FIXED { for tile in bx.House { for w in 0 ..< 12 { fmt.sbprintfln(&b, "%s,%v,%s,%d", shape_text(fixed_shape(s)), tile, JUDGED[w].name, j.each[s][tile][w]) } } }
	save(to, "fixed.csv", strings.to_string(b))
	fmt.println("PRACTICE_BEST", shape_text(j.best))
}

// turn, mend, memory, beat, patience, echo
shape_text :: proc(s: ha.Shape) -> string { return fmt.tprintf("t%d%s.m%d.b%d.p%d.e%d", s.turn, "M" if s.mend else "", s.memory, s.beat, s.patience, s.echo) }

save :: proc(to, name, text: string) {
	path := fmt.tprintf("%s/%s", to, name)
	if err := os.write_entire_file(path, transmute([]u8)text); err != nil { fmt.eprintln("cannot write", path, err); os.exit(1) }
}
