package main

import toys "../../harmonia/boxes"
import bx "../../harmonia-a002/boxes"
import hi "../../harmonia-invents-a001/src"
import ha "../../harmonia/src"
import hf "../src"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"

HANDS :: 8

House :: struct {old: toys.Home, new: bx.Home}
Room :: struct {
	bed:         hi.Bed, // hers alone, as in harmonia-invents-a001
	table:       hf.Table, // hers with her friends
	way:         Way,
	a, b:        toys.Toy,
	home, spare: House,
	allowed:     int, // questions
}

SHELF: [ha.WIRES + 1]^hi.Shelf
shelf_lock: sync.Mutex
shelf_for :: proc(wires: int) -> ^hi.Shelf {
	sync.guard(&shelf_lock)
	if SHELF[wires] == nil { SHELF[wires] = hi.make_shelf(wires) }
	return SHELF[wires]
}

in_parallel :: proc(n: int, data: rawptr, job: proc(room: ^Room, i: int, data: rawptr)) {
	Work :: struct {n, next: int, data: rawptr, job: proc(room: ^Room, i: int, data: rawptr)}
	work := Work{n, 0, data, job}
	hands: [HANDS]^thread.Thread
	for &h in hands {
		h = thread.create_and_start_with_poly_data(&work, proc(work: ^Work) {
			room := new(Room)
			defer free(room)
			room.allowed = hf.ALLOWED
			for {
				i := sync.atomic_add(&work.next, 1)
				if i >= work.n { return }
				work.job(room, i, work.data)
				free_all(context.temp_allocator)
			}
		})
	}
	for h in hands { thread.join(h); thread.destroy(h) }
}

// Every company she can keep, and two controls.
Way_To_Live :: enum u8 {
	INVENTS, // alone, exactly harmonia-invents-a001
	F, P, R, RF, RP, FP, RFP, // Recipes, Ferryman, Prismatic. R alone differs from INVENTS only in this package's own bookkeeping
	LESSON, // a control: Ferryman gets the answers of RFP and nothing else, no listening
	BY_CHANCE, // a control: all three, but the moments to ask about are drawn by lot
	MISHEARD, // all three, but one answer in eight is a wrong word
}
COMPANY := [Way_To_Live]hf.Company {
	.INVENTS = {}, .F = {.FERRYMAN}, .P = {.PRISMATIC}, .R = {.RECIPES}, .RF = {.RECIPES, .FERRYMAN}, .RP = {.RECIPES, .PRISMATIC},
	.FP = {.FERRYMAN, .PRISMATIC}, .RFP = {.RECIPES, .FERRYMAN, .PRISMATIC}, .BY_CHANCE = {.RECIPES, .FERRYMAN, .PRISMATIC}, .MISHEARD = {.RECIPES, .FERRYMAN, .PRISMATIC}, .LESSON = {},
}
Row :: struct {
	alone, organs, told: int, // right, of 1,024
	right:  [Way_To_Live]int,
	new:    [Way_To_Live]bool,
	asked:  [Way_To_Live]int,
	idea:   [Way_To_Live]hf.Idea,
	calls:  int, // how often Ferryman was called in RFP
}

Speaker :: struct {truth: ^[LISTEN]u16, dice: ha.Dice, words, wrong_one_in: int}
answer :: proc "contextless" (data: rawptr, at: int) -> u16 {
	s := (^Speaker)(data)
	word := s.truth[at]
	if s.wrong_one_in > 0 && ha.below(&s.dice, s.wrong_one_in) == 0 { word = u16((int(word) + 1 + ha.below(&s.dice, s.words - 1)) % s.words) }
	return word
}

count_right :: proc "contextless" (x: []u64, truth: []u16, shape: ha.Shape, n: ^ha.Neighbour) -> (right: int) {
	b := ha.body_start()
	n.wake(n.inside)
	for v, t in x { word, _ := ha.together(shape, &b, n, v); right += int(word == truth[t]) }
	return
}

// 1,024 ticks to listen, think and ask about; 1,024 fresh ones that decide; 1,024 in which only the judge counts.
live_one :: proc(room: ^Room, w: World, n, spare: ^ha.Neighbour, album: ^hi.Album, seed: u32, ways: bit_set[Way_To_Live]) -> (r: Row) {
	way_start(&room.way, w, n, seed)
	stretch, plain: [3][LISTEN]u64
	truth: [3][LISTEN]u16
	for &s, k in stretch { for &x, t in s { x, plain[k][t], truth[k][t] = send(&room.way, n) } }
	z := &room.table
	for i in 0 ..< ha.RECORD { room.bed.record.x[i] = stretch[0][LISTEN - ha.RECORD + i] }
	organs, _ := ha.grow(spare, &room.bed.record)
	r.alone = count_right(stretch[2][:], truth[2][:], ha.REST, n)
	r.organs = count_right(stretch[2][:], truth[2][:], organs, n)
	s := shelf_for(n.wires)
	room.bed.world, room.bed.painted = stretch[0], false
	best := hi.invent(&room.bed, s, album, organs, spare)
	hf.meet(&z.bed, &stretch[0], spare)
	judge_it :: proc(room: ^Room, f: ^hf.Idea, x: ^[LISTEN]u64, truth: []u16, n: ^ha.Neighbour) -> int {
		room.bed.glass = x^
		hf.dress(f, room.bed.glass[:], 2 * LISTEN, n.wires)
		return count_right(room.bed.glass[:], truth, f.shape, n)
	}
	for who in Way_To_Live {
		r.right[who] = r.organs
		if who not_in ways { continue }
		switch who {
		case .INVENTS:
			mine := best
			r.new[who] = hi.world_agrees(&room.bed, &stretch[1], LISTEN, organs, &mine, spare)
			r.idea[who] = {glasses = mine.glasses, shape = mine.shape}
		case .LESSON:
			if z.asked == 0 { continue }
			hf.lesson(z, spare, &r.idea[who])
			r.new[who] = true
		case .F, .P, .R, .RF, .RP, .FP, .RFP, .BY_CHANCE, .MISHEARD:
			far_end := Speaker{&truth[0], ha.dice_from(seed ~ 0x0F0F_5A5A), n.words, 8 if who == .MISHEARD else 0}
			hf.think(z, COMPANY[who], &room.bed, &best, album, s, spare, ~seed)
			a := hf.decide(z, COMPANY[who], organs, &stretch[1], LISTEN, spare, {&far_end, answer, room.allowed, who == .BY_CHANCE})
			r.idea[who], r.new[who], r.asked[who] = a.idea, a.new, a.asked
			if who == .RFP { r.calls = z.desk.sorted }
		}
		if r.new[who] { r.right[who] = judge_it(room, &r.idea[who], &stretch[2], truth[2][:], n) }
	}
	for i in 0 ..< ha.RECORD { room.bed.record.x[i] = plain[0][LISTEN - ha.RECORD + i] }
	helped, _ := ha.grow(spare, &room.bed.record)
	r.told = count_right(plain[2][:], truth[2][:], helped, n)
	return
}
LISTEN :: hf.LISTEN

idea_text :: proc(f: ^hf.Idea) -> string {
	b := strings.builder_make(context.temp_allocator)
	for &r, i in f.glasses.recipe[:f.glasses.n] {
		if i > 0 { strings.write_byte(&b, ' ') }
		to: [hi.LONGEST]u8
		strings.write_string(&b, string(to[:hi.write(&r, to[:])]))
	}
	if f.sorted { strings.write_string(&b, " sorted" if f.glasses.n > 0 else "sorted") }
	return strings.to_string(b) if strings.builder_len(b) > 0 else "none"
}

NOTEBOOK :: #load("../../harmonia-invents-a001/receipts/notebook.txt", string) // what she wrote as a child, unchanged
read_notebook :: proc() -> (a: hi.Album) {
	text := NOTEBOOK
	for line in strings.split_lines_iterator(&text) {
		word := strings.fields(line, context.temp_allocator)
		if len(word) == 0 { break }
		ok: bool
		a.recipe[a.n], ok = hi.read(word[0])
		assert(ok, "the notebook cannot be read")
		a.n += 1
	}
	return
}

// Practice is on toys, and in these worlds only. The others she meets for the first time when she is judged.
PRACTICE := []string{"calm", "broken wires", "reversed", "leaking", "riffled", "by lot", "by lot, then leaking", "by lot, then rolling"}
practice :: proc(lives: int, seed: u32, ways: bit_set[Way_To_Live]) {
	Job :: struct {rows: []Row, lives: int, seed: u32, album: hi.Album, ways: bit_set[Way_To_Live]}
	j := Job{make([]Row, len(PRACTICE) * lives), lives, seed, read_notebook(), ways}
	in_parallel(len(j.rows), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		w: World
		for o in WORLDS { if o.name == PRACTICE[i / j.lives] { w = o } }
		k := j.seed + u32(i)
		d, e := ha.dice_from(k), ha.dice_from(k)
		n, spare := toys.toy(&room.a, &d), toys.toy(&room.b, &e)
		j.rows[i] = live_one(room, w, &n, &spare, &j.album, ~k, j.ways)
	})
	fmt.printf("%-24s  alone organs   told |", "")
	for h in ways { fmt.printf(" %10v", h) }
	fmt.println()
	pc :: proc(v, lives: int) -> f64 { return f64(v) * 100 / f64(lives * LISTEN) }
	line :: proc(name: string, rows: []Row, ways: bit_set[Way_To_Live]) {
		alone, organs, told: int
		right, asked: [Way_To_Live]int
		for &r in rows { alone += r.alone; organs += r.organs; told += r.told; for h in ways { right[h] += r.right[h]; asked[h] += r.asked[h] } }
		fmt.printf("%-24s  %5.1f  %5.1f  %5.1f |", name, pc(alone, len(rows)), pc(organs, len(rows)), pc(told, len(rows)))
		for h in ways { fmt.printf(" %10.1f", pc(right[h], len(rows))) }
		fmt.printfln("   asked RP %.2f FP %.2f RFP %.2f BY_CHANCE %.2f", f64(asked[.RP]) / f64(len(rows)), f64(asked[.FP]) / f64(len(rows)), f64(asked[.RFP]) / f64(len(rows)), f64(asked[.BY_CHANCE]) / f64(len(rows)))
	}
	for name, i in PRACTICE { line(name, j.rows[i * lives:][:lives], ways) }
	line("ALL", j.rows, ways)
}

main :: proc() {
	switch os.args[1] if len(os.args) > 1 else "" {
	case "practice":
		n, _ := strconv.parse_int(os.args[2])
		practice(n, 61_000_000, ~{} if len(os.args) == 3 else {.RFP})
	case "audition":
		n, _ := strconv.parse_int(os.args[2])
		audition(n, 62_000_000)
	case "judge": judge(os.args[2])
	case "curve": curve(os.args[2])
	case:
		fmt.eprintln("practice LIVES | audition LIVES | judge FILE | curve FILE")
		os.exit(2)
	}
}
