package main

import toys "../../harmonia/boxes"
import bx "../../harmonia-a002/boxes"
import hi "../../harmonia-invents-a001/src"
import tr "../../harmonia-trio-a001/src"
import ha "../../harmonia/src"
import hs "../src"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"

HANDS :: 8
LISTEN :: tr.LISTEN

House :: struct {old: toys.Home, new: bx.Home}
Room :: struct {
	bed:         hi.Bed,
	table:       tr.Table,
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
			room.allowed = tr.ALLOWED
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

Way_To_Live :: enum u8 {
	TRIO, // harmonia-trio-a001 itself, its own code
	NO_HABIT, // this package's code with nothing new switched on: must equal TRIO, life by life
	NO_TRY_ON, NO_GO_ON, NO_DARE, // the new habit without one of its three parts
	SURE, // the new habit
	SPEND, // a control: always all questions
	PEEK, // a control that breaks the rules: tries on in the world that decides
	BY_CHANCE, // the new habit, all moments by lot
	MISHEARD, // the new habit, one answer in eight is a wrong word
}
HABIT := [Way_To_Live]hs.Habits {
	.TRIO = {}, .NO_HABIT = {}, .NO_TRY_ON = {.GO_ON, .DARE}, .NO_GO_ON = {.TRY_ON, .DARE}, .NO_DARE = {.TRY_ON, .GO_ON}, .SURE = hs.UNTIL_SURE,
	.SPEND = {.SPEND, .GO_ON, .DARE}, .PEEK = hs.UNTIL_SURE + {.PEEK}, .BY_CHANCE = hs.UNTIL_SURE, .MISHEARD = hs.UNTIL_SURE,
}
Row :: struct {
	organs, told: int, // right, of 1,024
	right, asked, tried: [Way_To_Live]int,
	new:  [Way_To_Live]bool,
	says: [Way_To_Live]tr.Says,
	idea: [Way_To_Live]tr.Idea,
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

// As in harmonia-trio-a001: 1,024 ticks to listen, think and ask about; 1,024 fresh ones that decide; 1,024 in which only the judge counts.
live_one :: proc(room: ^Room, w: World, n, spare: ^ha.Neighbour, album: ^hi.Album, seed: u32, ways: bit_set[Way_To_Live]) -> (r: Row) {
	way_start(&room.way, w, n, seed)
	stretch, plain: [3][LISTEN]u64
	truth: [3][LISTEN]u16
	for &s, k in stretch { for &x, t in s { x, plain[k][t], truth[k][t] = send(&room.way, n) } }
	z := &room.table
	for i in 0 ..< ha.RECORD { room.bed.record.x[i] = stretch[0][LISTEN - ha.RECORD + i] }
	organs, _ := ha.grow(spare, &room.bed.record)
	r.organs = count_right(stretch[2][:], truth[2][:], organs, n)
	s := shelf_for(n.wires)
	room.bed.world, room.bed.painted = stretch[0], false
	best := hi.invent(&room.bed, s, album, organs, spare)
	tr.meet(&z.bed, &stretch[0], spare)
	COMPANY :: tr.Company{.RECIPES, .FERRYMAN, .PRISMATIC}
	for who in Way_To_Live {
		r.right[who] = r.organs
		if who not_in ways { continue }
		far_end := Speaker{&truth[0], ha.dice_from(seed ~ 0x0F0F_5A5A), n.words, 8 if who == .MISHEARD else 0}
		ask := tr.Asking{&far_end, answer, room.allowed, who == .BY_CHANCE}
		tr.think(z, COMPANY, &room.bed, &best, album, s, spare, ~seed)
		if who == .TRIO {
			a := tr.decide(z, COMPANY, organs, &stretch[1], LISTEN, spare, ask)
			r.idea[who], r.new[who], r.asked[who], r.says[who] = a.idea, a.new, a.asked, a.says
		} else {
			a := hs.decide(z, organs, &stretch[1], LISTEN, spare, ask, HABIT[who])
			r.idea[who], r.new[who], r.asked[who], r.says[who], r.tried[who] = a.idea, a.new, a.asked, a.says, a.tried
		}
		if r.new[who] {
			room.bed.glass = stretch[2]
			tr.dress(&r.idea[who], room.bed.glass[:], 2 * LISTEN, n.wires)
			r.right[who] = count_right(room.bed.glass[:], truth[2][:], r.idea[who].shape, n)
		}
	}
	for i in 0 ..< ha.RECORD { room.bed.record.x[i] = plain[0][LISTEN - ha.RECORD + i] }
	helped, _ := ha.grow(spare, &room.bed.record)
	r.told = count_right(plain[2][:], truth[2][:], helped, n)
	return
}

idea_text :: proc(f: ^tr.Idea) -> string {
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

// Practice is on toys, in the worlds in which the trio practised. Every other toy is a strict one: it falls silent when only a few wires
// are wrong, as good error-correcting tiles do. The trio had practised with few of these.
PRACTICE := []string{"calm", "broken wires", "reversed", "leaking", "riffled", "by lot", "by lot, then leaking", "by lot, then rolling"}
toy :: proc(t: ^toys.Toy, seed: u32, strict: bool) -> (n: ha.Neighbour) {
	d := ha.dice_from(seed)
	n = toys.toy(t, &d)
	if !strict { return }
	for n.words < 64 || n.wires < 32 { n = toys.toy(t, &d) }
	t.kind, t.reach = 2, 1 + ha.below(&d, n.wires / 8)
	return
}
practice :: proc(lives: int, seed: u32, ways: bit_set[Way_To_Live]) {
	Job :: struct {rows: []Row, lives: int, seed: u32, album: hi.Album, ways: bit_set[Way_To_Live]}
	j := Job{make([]Row, len(PRACTICE) * lives), lives, seed, read_notebook(), ways}
	in_parallel(len(j.rows), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		w: World
		for o in WORLDS { if o.name == PRACTICE[i / j.lives] { w = o } }
		k := j.seed + u32(i)
		n, spare := toy(&room.a, k, i & 1 == 1), toy(&room.b, k, i & 1 == 1)
		j.rows[i] = live_one(room, w, &n, &spare, &j.album, ~k, j.ways)
	})
	line :: proc(name: string, rows: []Row, ways: bit_set[Way_To_Live], odd: int) {
		organs, told, n: int
		right, asked: [Way_To_Live]int
		for &r, i in rows {
			if odd >= 0 && i & 1 != odd { continue }
			n += 1; organs += r.organs; told += r.told
			for h in ways { right[h] += r.right[h]; asked[h] += r.asked[h] }
		}
		pc :: proc(v, lives: int) -> f64 { return f64(v) * 100 / f64(lives * LISTEN) }
		fmt.printf("%-24s %5d %5.1f %5.1f |", name, n, pc(organs, n), pc(told, n))
		for h in ways { fmt.printf(" %5.1f (%4.2f)", pc(right[h], n), f64(asked[h]) / f64(n)) }
		fmt.println()
	}
	for &r, i in j.rows { if .TRIO in ways && .NO_HABIT in ways && (r.right[.TRIO] != r.right[.NO_HABIT] || r.asked[.TRIO] != r.asked[.NO_HABIT]) { fmt.println("NOT AS THE TRIO", i) } }
	fmt.printf("%-24s lives organ  told |", "right % (questions)")
	for h in ways { fmt.printf(" %12v", h) }
	fmt.println()
	for name, i in PRACTICE { line(name, j.rows[i * lives:][:lives], ways, -1) }
	line("easy toys", j.rows, ways, 0)
	line("strict toys", j.rows, ways, 1)
	line("ALL", j.rows, ways, -1)
}

main :: proc() {
	switch os.args[1] if len(os.args) > 1 else "" {
	case "practice":
		n, _ := strconv.parse_int(os.args[2])
		practice(n, 65_000_000, ~{})
	case "judge": judge(os.args[2])
	case "shy": shy(os.args[2])
	case:
		fmt.eprintln("practice LIVES | judge FILE | shy FILE")
		os.exit(2)
	}
}
