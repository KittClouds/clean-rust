package main

import bx "../../harmonia-a002/boxes"
import toys "../../harmonia/boxes"
import la "../../harmonia-lack-a001/src"
import ha "../../harmonia/src"
import hi "../src"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"

HANDS :: 8

Room :: struct {
	bed:         hi.Bed,
	box:         la.Bed, // her sister's, with ready-made pieces
	way:         Way,
	a, b:        toys.Toy,
	home, spare: House,
}
House :: struct {old: toys.Home, new: bx.Home}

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

// 1,024 ticks to listen and to hunt, 1,024 fresh ones that decide, 1,024 in which only the judge counts.
Who :: enum u8 {
	BLOCKS, // only the small parts
	ALBUM, // the same, and what she made up as a child
	PAINTED, // a control: with the album, but she does not ask whether the picture is painted on the glass
}
Row :: struct {
	alone, organs, box, told: int, // right, of 1,024
	find:   [Who]hi.Find,
	agreed: [Who]bool,
	would:  [Who]int, // right if she wore it
	looked: [Who]int,
	asked:  [Who]int,
	boxed:  la.Glasses,
	box_agreed: bool,
}

count_right :: proc "contextless" (x: []u64, truth: []u16, shape: ha.Shape, n: ^ha.Neighbour) -> (right: int) {
	b := ha.body_start()
	n.wake(n.inside)
	for v, t in x { word, _ := ha.together(shape, &b, n, v); right += int(word == truth[t]) }
	return
}

live_one :: proc(room: ^Room, w: World, n, spare: ^ha.Neighbour, album: ^hi.Album, seed: u32, who: bit_set[Who]) -> (r: Row) {
	way_start(&room.way, w, n, seed)
	stretch, plain: [3][hi.LISTEN]u64
	truth: [hi.LISTEN]u16
	for &s, k in stretch { for &x, t in s { x, plain[k][t], truth[t] = send(&room.way, n) } }
	for i in 0 ..< ha.RECORD { room.bed.record.x[i] = stretch[0][hi.LISTEN - ha.RECORD + i] }
	organs, _ := ha.grow(spare, &room.bed.record)
	r.alone = count_right(stretch[2][:], truth[:], ha.REST, n)
	r.organs = count_right(stretch[2][:], truth[:], organs, n)
	s := shelf_for(n.wires)
	none: hi.Album
	for h in Who {
		if h not_in who { continue }
		spare.asked = 0
		room.bed.world = stretch[0]
		room.bed.painted = h == .PAINTED
		r.find[h] = hi.invent(&room.bed, s, &none if h == .BLOCKS else album, organs, spare)
		r.agreed[h] = hi.world_agrees(&room.bed, &stretch[1], hi.LISTEN, organs, &r.find[h], spare)
		r.looked[h], r.asked[h] = room.bed.looked, spare.asked
		room.bed.glass = stretch[2]
		hi.wear(&r.find[h].glasses, room.bed.glass[:], 2 * hi.LISTEN, n.wires)
		r.would[h] = count_right(room.bed.glass[:], truth[:], r.find[h].shape, n)
	}
	if who == {.BLOCKS} { return }
	// Her sister's box, by her sister's own rules.
	st := la.Stream{stretch[0], hi.LISTEN}
	_, guess := la.invent(&st, organs, spare, &room.box)
	st.x = stretch[1]
	r.boxed = guess.glasses
	r.box_agreed = la.fresh_ticks_agree(&st, hi.LISTEN, organs, &guess, spare, &room.box)
	st.x = stretch[2]
	if r.box_agreed { la.wear(&guess.glasses, &st, n.wires, 2 * hi.LISTEN); r.box = count_right(st.x[:], truth[:], guess.shape, n) } else { r.box = r.organs }
	// For scale: somebody takes the harm away, the weather stays.
	for i in 0 ..< ha.RECORD { room.bed.record.x[i] = plain[0][hi.LISTEN - ha.RECORD + i] }
	helped, _ := ha.grow(spare, &room.bed.record)
	r.told = count_right(plain[2][:], truth[:], helped, n)
	return
}
worn :: proc "contextless" (r: ^Row, h: Who) -> int { return r.would[h] if r.agreed[h] else r.organs }

glasses_text :: proc(g: ^hi.Glasses) -> string {
	if g.n == 0 { return "none" }
	b := strings.builder_make(context.temp_allocator)
	for &r, i in g.recipe[:g.n] {
		if i > 0 { strings.write_byte(&b, ' ') }
		to: [hi.LONGEST]u8
		strings.write_string(&b, string(to[:hi.write(&r, to[:])]))
	}
	return strings.to_string(b)
}

// Two troubles at once for practice only; none of them is judged.
PRACTICE := []World {
	{"pairs, then leaking", .TWO_KNOWN, {"", 4, 20, 0, 0, false, 1}, {.PAIRS, .LEAK}},
	{"running count, then reversed", .TWO_KNOWN, {"", 4, 20, 0, 0, false, 1}, {.RUNNING, .REVERSED}},
}
world_of :: proc "contextless" (i: int) -> World { return WORLDS[i] if i < len(WORLDS) else PRACTICE[i - len(WORLDS)] }

NOTEBOOK :: #load("../receipts/notebook.txt", string) // written by `childhood`
read_notebook :: proc(most: int) -> (a: hi.Album) {
	text := NOTEBOOK
	for line in strings.split_lines_iterator(&text) {
		word := strings.fields(line, context.temp_allocator)
		if len(word) == 0 || a.n == most { break }
		ok: bool
		a.recipe[a.n], ok = hi.read(word[0])
		assert(ok, "the notebook cannot be read")
		a.n += 1
	}
	return
}

Toys :: struct {rows: []Row, worlds: []int, lives: int, seed: u32, album: ^hi.Album, who: bit_set[Who]}
on_toys :: proc(worlds: []int, lives: int, seed: u32, album: ^hi.Album, who: bit_set[Who]) -> (j: Toys) {
	j = {make([]Row, len(worlds) * lives), worlds, lives, seed, album, who}
	in_parallel(len(j.rows), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Toys)(data)
		k := j.seed + u32(i)
		d, e := ha.dice_from(k), ha.dice_from(k)
		n, spare := toys.toy(&room.a, &d), toys.toy(&room.b, &e)
		j.rows[i] = live_one(room, world_of(j.worlds[i / j.lives]), &n, &spare, j.album, ~k, j.who)
	})
	return
}

show :: proc(j: ^Toys) {
	pc :: proc(v, lives: int) -> f64 { return f64(v) * 100 / f64(lives * hi.LISTEN) }
	for w, i in j.worlds {
		alone, organs, box, told: int
		agreed, would, on: [Who]int
		for &r in j.rows[i * j.lives:][:j.lives] {
			alone += r.alone; organs += r.organs; box += r.box; told += r.told
			for h in j.who { agreed[h] += int(r.agreed[h]); would[h] += r.would[h]; on[h] += worn(&r, h) }
		}
		fmt.printf("%-32s alone %5.1f organs %5.1f box %5.1f told %5.1f |", world_of(w).name, pc(alone, j.lives), pc(organs, j.lives), pc(box, j.lives), pc(told, j.lives))
		for h in j.who { fmt.printf(" %v: agreed %2d would %5.1f worn %5.1f |", h, agreed[h], pc(would[h], j.lives), pc(on[h], j.lives)) }
		fmt.println()
	}
}

main :: proc() {
	switch os.args[1] if len(os.args) > 1 else "" {
	case "practice":
		n, _ := strconv.parse_int(os.args[2])
		m, _ := strconv.parse_int(os.args[3])
		a := read_notebook(m)
		j := on_toys({0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 29, 30}, n, 43_000_000, &a, {.BLOCKS, .ALBUM})
		show(&j)
		sum: [Who]int
		organs := 0
		for &r in j.rows { organs += r.organs; for h in Who { sum[h] += worn(&r, h) } }
		all := f64(len(j.rows) * hi.LISTEN) / 100
		fmt.printfln("ALL organs %.2f blocks %.2f album %.2f", f64(organs) / all, f64(sum[.BLOCKS]) / all, f64(sum[.ALBUM]) / all)
	case "judge": judge(os.args[2], LIVES, SEED)
	case "how_long": // on other dice; nothing but the time is shown
		t := time.now()
		judge("", 1, 1_000)
		fmt.println(time.since(t))
	case "childhood":
		n, _ := strconv.parse_int(os.args[2])
		none: hi.Album
		j := on_toys({6, 7, 8, 9, 10}, n, 42_000_000, &none, {.BLOCKS})
		book: hi.Notebook
		for &r in j.rows { if r.agreed[.BLOCKS] { hi.note(&book, &r.find[.BLOCKS].glasses) } }
		a := hi.album_from(&book, 16)
		for &x in a.recipe[:a.n] {
			for &p in book.page { if p.recipe == x { fmt.println(glasses_text(&hi.Glasses{{x, {}}, 1}), p.lives) } }
		}
	case:
		fmt.eprintln("childhood LIVES | practice LIVES PAGES | judge FILE | how_long")
		os.exit(2)
	}
}
