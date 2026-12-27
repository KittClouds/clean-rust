package main

import toys "../../harmonia/boxes"
import bx "../../harmonia-a002/boxes"
import hi "../../harmonia-invents-a001/src"
import tr "../../harmonia-trio-a001/src"
import ha "../../harmonia/src"
import hs "../../harmonia-sure-a001/src"
import hw "../../harmonia-why-a001/src"
import hb "../src"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"

HANDS :: #config(HANDS, 8)
LISTEN :: tr.LISTEN

House :: struct {old: toys.Home, new: bx.Home}
Room :: struct {
	bed:         hi.Bed,
	table:       tr.Table,
	why, why_awake: hw.Mind,
	awake, mind: hb.Mind,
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
	SURE_16, // harmonia-sure-a001 itself, 16 questions
	WHY, // harmonia-why-a001 itself, with both friends
	BACK, // keeps her own idea while friends try
	BACK_8, // the same with 8 questions
	NO_WAY_BACK, // forgets her own idea when Tick-Tock comes
	ALONE, // nobody may be called
	MUDDLED, // a control: she sees the signs, but calls the other friend
	MISHEARD, // one answer in eight is a wrong word
}
BOTH :: hw.Friends{.BEAT, .PICTURES}
WAYS := [Way_To_Live]hw.Friends{.SURE_16 = {}, .WHY = BOTH, .BACK = BOTH, .BACK_8 = BOTH, .NO_WAY_BACK = BOTH, .ALONE = {}, .MUDDLED = BOTH, .MISHEARD = BOTH}
Row :: struct {
	organs, told: int, // right, of 1,024
	wires, words: int,
	right, asked: [Way_To_Live]int,
	needs:  [Way_To_Live]hw.Friends,
	who: [Way_To_Live]hb.Who,
	reason: [Way_To_Live]hw.Reason,
	called: [Way_To_Live]hw.Friends,
	idea:   [Way_To_Live]tr.Idea,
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
	// nothing of an earlier life stays on the table
	for v in ([]^hi.View{&room.bed.view[0], &room.bed.view[1], &room.table.blind.view[0], &room.table.blind.view[1], &room.why_awake.bed.view[0], &room.why_awake.bed.view[1], &room.why_awake.z.blind.view[0], &room.why_awake.z.blind.view[1]}) { delete(v.row) }
	mem.zero_item(&room.bed); mem.zero_item(&room.table); mem.zero_item(&room.why); mem.zero_item(&room.why_awake)
	hb.forget_all(&room.awake); hb.forget_all(&room.mind)
	way_start(&room.way, w, n, seed)
	stretch, plain: [3][LISTEN]u64
	truth: [3][LISTEN]u16
	for &s, k in stretch { for &x, t in s { x, plain[k][t], truth[k][t] = send(&room.way, n) } }
	z := &room.table
	for i in 0 ..< ha.RECORD { room.bed.record.x[i] = stretch[0][LISTEN - ha.RECORD + i] }
	organs, _ := ha.grow(spare, &room.bed.record)
	r.wires, r.words = n.wires, n.words
	r.organs = count_right(stretch[2][:], truth[2][:], organs, n)
	s := shelf_for(n.wires)
	room.bed.world, room.bed.painted = stretch[0], false
	best := hi.invent(&room.bed, s, album, organs, spare)
	tr.meet(&z.bed, &stretch[0], spare)
	COMPANY :: tr.Company{.RECIPES, .FERRYMAN, .PRISMATIC}
	if .WHY in ways { hw.wake_up(&room.why_awake, &stretch[0], s, album, spare, ~seed) }
	hb.wake_up(&room.awake, &stretch[0], s, album, spare, ~seed)
	for who in Way_To_Live {
		r.right[who] = r.organs
		if who not_in ways { continue }
		far_end := Speaker{&truth[0], ha.dice_from(seed ~ 0x0F0F_5A5A), n.words, 8 if who == .MISHEARD else 0}
		ask := tr.Asking{&far_end, answer, 8 if who == .BACK_8 else hw.MOST, false}
		x := stretch[2]
		switch who {
		case .SURE_16:
			tr.think(z, COMPANY, &room.bed, &best, album, s, spare, ~seed)
			a := hs.decide(z, organs, &stretch[1], LISTEN, spare, ask, hs.UNTIL_SURE)
			r.idea[who], r.asked[who] = a.idea, a.asked
			if a.new { r.who[who] = .OWN; tr.dress(&r.idea[who], x[:], 2 * LISTEN, n.wires); r.right[who] = count_right(x[:], truth[2][:], r.idea[who].shape, n) }
		case .WHY:
			room.why = room.why_awake
			a := hw.live(&room.why, &stretch[1], LISTEN, s, album, spare, ~seed, ask, WAYS[who])
			r.idea[who], r.asked[who], r.reason[who], r.called[who], r.needs[who] = a.idea, a.asked, a.reason, a.called, a.needs
			if a.new { r.who[who] = .NAMES if a.by_picture else .GUEST if room.why.beat.on else .OWN; hw.wear(&room.why, &a, x[:], 2 * LISTEN, spare); r.right[who] = count_right(x[:], truth[2][:], a.idea.shape, n) }
		case .BACK ..= .MISHEARD:
			hb.copy_mind(&room.mind, &room.awake)
			room.mind.muddled, room.mind.no_way_back = who == .MUDDLED, who == .NO_WAY_BACK
			a := hb.live(&room.mind, &stretch[1], LISTEN, s, album, spare, ~seed, ask, WAYS[who])
			r.idea[who], r.asked[who], r.reason[who], r.called[who], r.needs[who], r.who[who] = a.idea, a.asked, a.reason, a.called, a.needs, a.who
			hb.wear(&room.mind, &a, x[:], 2 * LISTEN, spare)
			r.right[who] = count_right(x[:], truth[2][:], a.idea.shape, n)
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

// Practice is on toys, in all the worlds. Every other toy has few words.
toy :: proc(t: ^toys.Toy, seed: u32, few: bool) -> (n: ha.Neighbour) {
	d := ha.dice_from(seed)
	n = toys.toy(t, &d)
	for few && (n.words > 16 || n.words < 4 || n.wires < 6) { n = toys.toy(t, &d) }
	return
}
practice :: proc(lives: int, seed: u32, ways: bit_set[Way_To_Live], tell: bool) {
	Job :: struct {rows: []Row, lives: int, seed: u32, album: hi.Album, ways: bit_set[Way_To_Live]}
	j := Job{make([]Row, len(WORLDS) * lives), lives, seed, read_notebook(), ways}
	in_parallel(len(j.rows), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		w := WORLDS[i / j.lives]
		k := j.seed + u32(i)
		n, spare := toy(&room.a, k, i & 1 == 1), toy(&room.b, k, i & 1 == 1)
		j.rows[i] = live_one(room, w, &n, &spare, &j.album, ~k, j.ways)
	})
	if tell { for &r, i in j.rows {
		n := toy(new(toys.Toy), seed + u32(i), i & 1 == 1); t := (^toys.Toy)(n.inside)
		fmt.printf("%-26s w%d/%d k%d org %d told %d |", WORLDS[i / lives].name, n.wires, n.words, t.kind, r.organs, r.told)
		for h in ways { fmt.printf(" %v %d %v %s%s %d %s;", h, r.right[h], r.reason[h], "B" if .BEAT in r.called[h] else "", "P" if .PICTURES in r.called[h] else "", r.asked[h], "names" if r.who[h] == .NAMES else idea_text(&r.idea[h])) }
		fmt.println()
	} }
	line :: proc(name: string, rows: []Row, ways: bit_set[Way_To_Live], odd: int) {
		organs, told, n: int
		right, asked: [Way_To_Live]int
		for &r, i in rows {
			if odd >= 0 && i & 1 != odd { continue }
			n += 1; organs += r.organs; told += r.told
			for h in ways { right[h] += r.right[h]; asked[h] += r.asked[h] }
		}
		pc :: proc(v, lives: int) -> f64 { return f64(v) * 100 / f64(lives * LISTEN) }
		fmt.printf("%-26s %5d %5.1f %5.1f |", name, n, pc(organs, n), pc(told, n))
		for h in ways { fmt.printf(" %5.1f (%5.2f)", pc(right[h], n), f64(asked[h]) / f64(n)) }
		fmt.println()
	}
	fmt.printf("%-26s lives organ  told |", "right % (questions)")
	for h in ways { fmt.printf(" %13v", h) }
	fmt.println()
	for w, i in WORLDS { line(w.name, j.rows[i * lives:][:lives], ways, -1) }
	line("any toys", j.rows, ways, 0)
	line("toys with few words", j.rows, ways, 1)
	line("ALL", j.rows, ways, -1)
}

some_ways :: proc(arg: int) -> bit_set[Way_To_Live] {
	switch os.args[arg] if len(os.args) > arg else "" {
	case "back": return {.BACK}
	case "four": return {.SURE_16, .WHY, .BACK, .BACK_8}
	}
	return ~{}
}
main :: proc() {
	switch os.args[1] if len(os.args) > 1 else "" {
	case "practice":
		n, _ := strconv.parse_int(os.args[2])
		seed := 67_500_000
		if len(os.args) > 3 { seed, _ = strconv.parse_int(os.args[3]) }
		practice(n, u32(seed), some_ways(4), len(os.args) > 4)
	case "houses": // practice in the real houses, with dice of its own: houses OUT.csv LIVES SEED [back|four]
		n, _ := strconv.parse_int(os.args[3])
		seed, _ := strconv.parse_int(os.args[4])
		judge(os.args[2], seed, n, some_ways(5))
	case "judge": judge(os.args[2])
	case:
		fmt.eprintln("judge OUT.csv | practice LIVES [SEED [back|four|all]] | houses OUT.csv LIVES SEED [back|four|all]")
		os.exit(2)
	}
}
