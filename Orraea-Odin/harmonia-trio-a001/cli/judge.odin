package main

import bx "../../harmonia-a002/boxes"
import hi "../../harmonia-invents-a001/src"
import toys "../../harmonia/boxes"
import ha "../../harmonia/src"
import "core:fmt"
import "core:os"
import "core:strings"

SEED :: 83_000_000
LIVES :: 4
OLD :: len(toys.House)
TILES :: OLD + len(bx.Tile)

move_in :: proc(h: ^House, tile: int) -> ha.Neighbour {
	return toys.move_in(&h.old, toys.House(tile)) if tile < OLD else bx.move_in(&h.new, bx.Tile(tile - OLD))
}
move_out :: proc(h: ^House, tile: int) { if tile < OLD { toys.move_out(&h.old) } }
tile_name :: proc(tile: int) -> string { return fmt.tprint(toys.House(tile)) if tile < OLD else fmt.tprint(bx.Tile(tile - OLD)) }

// How many of 256 words, hurt but without any weather, are again words of this neighbour?
still_words :: proc "contextless" (w: World, n: ^ha.Neighbour, seed: u32) -> (count: int) {
	v: Way
	way_start(&v, w, n, seed)
	for _ in 0 ..< 256 {
		word := u16(ha.below(&v.sky.dice, n.words))
		x := n.say(n.inside, word)
		for h in w.harm { x = hurt(h, &v, n, x, word) }
		v.t += 1
		for o in 0 ..< n.words { if n.say(n.inside, u16(o)) == x { count += 1; break } }
	}
	return
}
plain_name :: proc(w: World) -> string { s, _ := strings.replace_all(w.name, ",", "", context.temp_allocator); return s }
save :: proc(to: string, b: ^strings.Builder) {
	if err := os.write_entire_file(to, transmute([]u8)strings.to_string(b^)); err != nil { fmt.eprintln("cannot write", to, err); os.exit(1) }
}

Life :: struct {using row: Row, still: int}
judge :: proc(to: string) {
	Job :: struct {life: []Life, album: hi.Album}
	j := Job{make([]Life, TILES * len(WORLDS) * LIVES), read_notebook()}
	in_parallel(len(j.life), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		tile, w := i % TILES, WORLDS[i / TILES % len(WORLDS)]
		n, spare := move_in(&room.home, tile), move_in(&room.spare, tile)
		defer { move_out(&room.home, tile); move_out(&room.spare, tile) }
		seed := u32(SEED + i)
		j.life[i] = {live_one(room, w, &n, &spare, &j.album, seed, ~{}), still_words(w, &n, seed)}
	})
	b: strings.Builder
	fmt.sbprint(&b, "tile,kind,world,life,still_words,alone,organs,told,calls")
	for h in Way_To_Live { fmt.sbprintf(&b, ",%v,%v_new,%v_asked,%v_idea", h, h, h, h) }
	fmt.sbprintln(&b)
	for &r, i in j.life {
		w := WORLDS[i / TILES % len(WORLDS)]
		fmt.sbprintf(&b, "%s,%v,%s,%d,%d,%d,%d,%d,%d", tile_name(i % TILES), w.kind, plain_name(w), i / TILES / len(WORLDS), r.still, r.alone, r.organs, r.told, r.calls)
		for h in Way_To_Live { fmt.sbprintf(&b, ",%d,%d,%d,%s", r.right[h], int(r.new[h]), r.asked[h], idea_text(&r.idea[h])) }
		fmt.sbprintln(&b)
	}
	save(to, &b)
}

// How much does each further question bring? All three together, on other dice.
ALLOW := [?]int{0, 1, 2, 3, 4, 6, 8, 12, 16}
ASK_IN := []string{"calm", "reversed", "by lot", "by lot, then leaking"}
curve :: proc(to: string) {
	Point :: struct {right, asked, told: int}
	Job :: struct {at: [][len(ALLOW)]Point, album: hi.Album, name: []string}
	j := Job{make([][len(ALLOW)]Point, TILES * len(ASK_IN) * 2), read_notebook(), ASK_IN}
	in_parallel(len(j.at), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		tile := i % TILES
		w: World
		for o in WORLDS { if o.name == j.name[i / TILES % len(j.name)] { w = o } }
		for m, k in ALLOW {
			n, spare := move_in(&room.home, tile), move_in(&room.spare, tile)
			defer { move_out(&room.home, tile); move_out(&room.spare, tile) }
			room.allowed = m
			r := live_one(room, w, &n, &spare, &j.album, u32(SEED + 1_000_000 + i), {.RFP})
			j.at[i][k] = {r.right[.RFP], r.asked[.RFP], r.told}
		}
	})
	b: strings.Builder
	fmt.sbprintln(&b, "tile,world,life,allowed,asked,right,told")
	for &p, i in j.at { for m, k in ALLOW {
		w: World
		for o in WORLDS { if o.name == ASK_IN[i / TILES % len(ASK_IN)] { w = o } }
		fmt.sbprintfln(&b, "%s,%s,%d,%d,%d,%d,%d", tile_name(i % TILES), plain_name(w), i / TILES / len(ASK_IN), m, p[k].asked, p[k].right, p[k].told)
	} }
	save(to, &b)
}
