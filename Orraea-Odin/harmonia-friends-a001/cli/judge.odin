package main

import bx "../../harmonia-a002/boxes"
import toys "../../harmonia/boxes"
import ha "../../harmonia/src"
import hi "../../harmonia-invents-a001/src"
import "core:fmt"
import "core:os"
import "core:strings"

SEED :: 71_000_000
LIVES :: 4
OLD :: len(toys.House)
TILES :: OLD + len(bx.Tile) // those the first Harmonia met, and those the second met

move_in :: proc(h: ^House, tile: int) -> ha.Neighbour {
	return toys.move_in(&h.old, toys.House(tile)) if tile < OLD else bx.move_in(&h.new, bx.Tile(tile - OLD))
}
move_out :: proc(h: ^House, tile: int) { if tile < OLD { toys.move_out(&h.old) } }
tile_name :: proc(tile: int) -> string { return fmt.tprint(toys.House(tile)) if tile < OLD else fmt.tprint(bx.Tile(tile - OLD)) }

// How many of 256 words, hurt but without any weather, are again words of this neighbour? Where they are, listening cannot help.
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

Life :: struct {using row: Row, still: int}

judge :: proc(to: string, lives: int, seed: u32) {
	Job :: struct {rows: []Life, lives: int, seed: u32, album: hi.Album}
	j := Job{make([]Life, TILES * len(WORLDS) * lives), lives, seed, read_notebook()}
	in_parallel(len(j.rows), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		tile, w := i % TILES, WORLDS[i / TILES % len(WORLDS)]
		n, spare := move_in(&room.home, tile), move_in(&room.spare, tile)
		defer { move_out(&room.home, tile); move_out(&room.spare, tile) }
		j.rows[i] = {live_one(room, w, &n, &spare, &j.album, j.seed + u32(i), ~{}), still_words(w, &n, j.seed + u32(i))}
	})
	if to == "" { return }
	b: strings.Builder
	fmt.sbprint(&b, "tile,met,kind,world,life,still_words,alone,organs,told,calls")
	for h in Way_To_Live { fmt.sbprintf(&b, ",%v,%v_new,%v_asked,%v_says,%v_was,%v_is,%v_idea", h, h, h, h, h, h, h) }
	fmt.sbprintln(&b)
	for &r, i in j.rows {
		tile, w := i % TILES, WORLDS[i / TILES % len(WORLDS)]
		name, _ := strings.replace_all(w.name, ",", "", context.temp_allocator)
		fmt.sbprintf(&b, "%s,%d,%v,%s,%d,%d,%d,%d,%d,%d", tile_name(tile), int(tile < OLD), w.kind, name, i / TILES / len(WORLDS), r.still, r.alone, r.organs, r.told, r.calls)
		for h in Way_To_Live {
			f := &r.idea[h]
			fmt.sbprintf(&b, ",%d,%d,%d,%v,%d,%d,%s", r.right[h], int(r.new[h]), r.asked[h], r.says[h], f.was, f.is, idea_text(f))
		}
		fmt.sbprintln(&b)
	}
	if err := os.write_entire_file(to, transmute([]u8)strings.to_string(b)); err != nil { fmt.eprintln("cannot write", to, err); os.exit(1) }
}
