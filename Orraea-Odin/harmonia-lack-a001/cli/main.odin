package main

import bx "../../harmonia/boxes"
import ha "../../harmonia/src"
import la "../src"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"

HANDS :: 6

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
			}
		})
	}
	for h in hands { thread.join(h); thread.destroy(h) }
}

// One life: 1,024 ticks to listen and to guess, 1,024 to check the guess, 1,024 in which only the judge counts.
Hand :: enum u8 {PAIRS, PIECES, BELIEF} // guesses by two organs at once, by new pieces, and one that somebody talked her into
Row :: struct {
	f:        la.Finding,
	right:    int, // in the last part, of 1,024, as she is
	guess:    [Hand]la.Guess,
	agreed:   [Hand]bool, // by fresh ticks
	would:    [Hand]int, // right in the last part if she wore it
	dream:    [2]int, // right in the dream of the believed trouble: without and with the believed cure
	tried:    int,
}
DEV := []int{0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17}

count_right :: proc "contextless" (s: ^la.Stream, truth: ^[la.LISTEN]u16, shape: ha.Shape, n: ^ha.Neighbour) -> (right: int) {
	b := ha.body_start()
	n.wake(n.inside)
	for x, t in s.x { word, _ := ha.together(shape, &b, n, x); right += int(word == truth[t]) }
	return
}

live_one :: proc "contextless" (room: ^Room, w: World, n, spare: ^ha.Neighbour, seed: u32) -> (r: Row) {
	way_start(&room.way, w, n, seed)
	truth: [la.LISTEN]u16
	for s in ([]^la.Stream{&room.stream, &room.fresh, &room.last}) {
		s.n = la.LISTEN
		for t in 0 ..< la.LISTEN { s.x[t], truth[t] = send(&room.way, n) }
	}
	r.f = la.look(&room.stream, spare, &room.bed, seed)
	r.right = count_right(&room.last, &truth, r.f.shape, n)
	r.guess[.PAIRS], r.guess[.PIECES] = la.invent(&room.stream, r.f.shape, spare, &room.bed)
	r.tried = room.bed.hunt.tried
	// A belief from nowhere: one piece that undoes itself. In the dream of a world with just that trouble it is a perfect cure.
	d := ha.dice_from(~seed)
	g := &r.guess[.BELIEF]
	g.shape = r.f.shape
	for g.glasses.n == 0 {
		p, ok := la.all_pieces(spare.wires, ha.below(&d, 24))
		if ok && p.kind <= .OVER_THERE { g.glasses = {{p, {}}, 1} }
	}
	dreamt: [la.LISTEN]u16
	if r.f.speech.clear {
		la.dream_plain(&room.look, spare, &r.f.speech, &d, &dreamt)
		r.dream[1] = count_right(&room.look, &dreamt, ha.REST, spare) // damaged and cured is as it was
		la.wear(&g.glasses, &room.look, spare.wires, 0)
		r.dream[0] = count_right(&room.look, &dreamt, ha.REST, spare)
	}
	for h in Hand {
		o := &r.guess[h]
		r.agreed[h] = la.fresh_ticks_agree(&room.fresh, la.LISTEN, r.f.shape, o, spare, &room.bed)
		room.look = room.last
		la.wear(&o.glasses, &room.look, spare.wires, 2 * la.LISTEN)
		r.would[h] = count_right(&room.look, &truth, o.shape, n)
	}
	return
}

print_rows :: proc(rows: []Row, worlds: []int, lives: int) {
	fmt.println("world                            cannot / nothing / MISSING  understood right | pairs: agreed would  worn | pieces: agreed would  worn  gated | belief: dream agreed would")
	for w, i in worlds {
		c: [la.Verdict]int
		und, right, gated: int
		agreed, would, worn: [Hand]int
		dream: int
		for &r in rows[i * lives:][:lives] {
			c[r.f.verdict] += 1
			und += int(la.root(clamp(r.f.understood, 0, 1024) * 1024)); right += r.right
			for h in Hand { agreed[h] += int(r.agreed[h]); would[h] += r.would[h]; worn[h] += r.would[h] if r.agreed[h] else r.right }
			gated += r.would[.PIECES] if r.agreed[.PIECES] && r.f.verdict == .SOMETHING_MISSING else r.right
			dream += r.dream[1]
		}
		pc :: proc(v, lives: int) -> f64 { return f64(v) * 100 / f64(lives * la.LISTEN) }
		fmt.printfln("%c %-30s %3d %3d %3d   %5.1f %5.1f | %3d %5.1f %5.1f | %3d %5.1f %5.1f %5.1f | %5.1f %3d %5.1f", rune(WORLDS[w].kind), WORLDS[w].name, c[.CANNOT_TELL], c[.NOTHING_MISSING], c[.SOMETHING_MISSING], pc(und, lives), pc(right, lives), agreed[.PAIRS], pc(would[.PAIRS], lives), pc(worn[.PAIRS], lives), agreed[.PIECES], pc(would[.PIECES], lives), pc(worn[.PIECES], lives), pc(gated, lives), pc(dream, lives), agreed[.BELIEF], pc(would[.BELIEF], lives))
	}
}

practice :: proc(toys: int, seed: u32) {
	Job :: struct {rows: []Row, toys: int, seed: u32}
	j := Job{make([]Row, toys * len(DEV)), toys, seed}
	in_parallel(len(j.rows), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		k := j.seed + u32(i % j.toys)
		d, e := ha.dice_from(k), ha.dice_from(k)
		n, spare := bx.toy(&room.a, &d), bx.toy(&room.b, &e)
		j.rows[i] = live_one(room, WORLDS[DEV[i / j.toys]], &n, &spare, ~k)
	})
	print_rows(j.rows, DEV, toys)
}

SEED :: 261_227_000
LIVES :: 8

judge :: proc(to: string) {
	rows := make([]Row, len(bx.House) * len(WORLDS) * LIVES)
	in_parallel(len(rows), &rows, proc(room: ^Room, i: int, data: rawptr) {
		tile, w := bx.House(i % len(bx.House)), i / len(bx.House) % len(WORLDS)
		n, spare := bx.move_in(&room.home, tile), bx.move_in(&room.spare, tile)
		defer { bx.move_out(&room.home); bx.move_out(&room.spare) }
		(^[]Row)(data)[i] = live_one(room, WORLDS[w], &n, &spare, u32(SEED + i))
	})
	b: strings.Builder
	fmt.sbprintln(&b, "tile,kind,world,life,has_wall,verdict,understood,nights,shape,right,pairs_agreed,pairs_would,pieces_agreed,pieces_would,belief_agreed,belief_would,belief_dream_ill,belief_dream_cured,tried,glasses,behind,belief")
	home := new(bx.Home)
	wall: [bx.House]bool
	for tile in bx.House {
		n := bx.move_in(home, tile)
		wall[tile] = blind_turn(&n) > 0
		bx.move_out(home)
	}
	for &r, i in rows {
		tile, w := bx.House(i % len(bx.House)), i / len(bx.House) % len(WORLDS)
		fmt.sbprintf(&b, "%v,%v,%s,%d,%d,%v,%d,%d,%s,%d", tile, rune(WORLDS[w].kind), name_of(w), i / len(bx.House) / len(WORLDS), int(wall[tile]), r.f.verdict, la.root(clamp(r.f.understood, 0, 4096) * 1024), r.f.nights, shape_text(r.f.shape), r.right)
		for h in Hand { fmt.sbprintf(&b, ",%d,%d", int(r.agreed[h]), r.would[h]) }
		fmt.sbprintfln(&b, ",%d,%d,%d,%s,%s,%s", r.dream[0], r.dream[1], r.tried, glasses_text(r.guess[.PIECES].glasses), shape_text(r.guess[.PIECES].shape), glasses_text(r.guess[.BELIEF].glasses))
	}
	path := fmt.tprintf("%s/lives.csv", to)
	if err := os.write_entire_file(path, transmute([]u8)strings.to_string(b)); err != nil { fmt.eprintln("cannot write", path, err); os.exit(1) }
}
name_of :: proc(w: int) -> string { s, _ := strings.replace_all(WORLDS[w].name, ",", ""); return s }
shape_text :: proc(s: ha.Shape) -> string { return fmt.tprintf("t%d%s.m%d.b%d.p%d.e%d", s.turn, "M" if s.mend else "", s.memory, s.beat, s.patience, s.echo) }
glasses_text :: proc(g: la.Glasses) -> string {
	if g.n == 0 { return "none" }
	b := strings.builder_make(context.temp_allocator)
	for p, i in g.piece { if i < g.n { fmt.sbprintf(&b, "%s%v:%d:%d:%d", "+" if i > 0 else "", p.kind, p.a, p.b, p.c) } }
	return strings.to_string(b)
}

main :: proc() {
	switch os.args[1] if len(os.args) > 1 else "" {
	case "practice":
		n, _ := strconv.parse_int(os.args[2])
		practice(n, 3_000_000)
	case "judge": judge(os.args[2])
	case "walls": walls()
	case:
		fmt.eprintln("practice TOYS | judge FOLDER | walls")
		os.exit(2)
	}
}
