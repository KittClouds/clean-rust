package main

import bx "../../harmonia-a002/boxes"
import hi "../../harmonia-invents-a001/src"
import toys "../../harmonia/boxes"
import ha "../../harmonia/src"
import hw "../../harmonia-why-a001/src"
import "core:fmt"
import "core:os"
import "core:strings"

SEED :: 93_000_000
LIVES :: 4
OLD :: len(toys.House)
TILES :: OLD + len(bx.Tile)

move_in :: proc(h: ^House, tile: int) -> ha.Neighbour {
	return toys.move_in(&h.old, toys.House(tile)) if tile < OLD else bx.move_in(&h.new, bx.Tile(tile - OLD))
}
move_out :: proc(h: ^House, tile: int) { if tile < OLD { toys.move_out(&h.old) } }
tile_name :: proc(tile: int) -> string { return fmt.tprint(toys.House(tile)) if tile < OLD else fmt.tprint(bx.Tile(tile - OLD)) }
plain_name :: proc(w: World) -> string { s, _ := strings.replace_all(w.name, ",", "", context.temp_allocator); return s }

judge :: proc(to: string, seed := SEED, lives := LIVES, ways := ~bit_set[Way_To_Live]{}) {
	Job :: struct {life: []Row, album: hi.Album, seed: int, ways: bit_set[Way_To_Live]}
	j := Job{make([]Row, TILES * len(WORLDS) * lives), read_notebook(), seed, ways}
	in_parallel(len(j.life), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		tile, w := i % TILES, WORLDS[i / TILES % len(WORLDS)]
		n, spare := move_in(&room.home, tile), move_in(&room.spare, tile)
		defer { move_out(&room.home, tile); move_out(&room.spare, tile) }
		j.life[i] = live_one(room, w, &n, &spare, &j.album, u32(j.seed + i), j.ways)
	})
	b: strings.Builder
	fmt.sbprint(&b, "tile,wires,words,kind,world,life,organs,told")
	for h in Way_To_Live { fmt.sbprintf(&b, ",%v,%v_who,%v_asked,%v_why,%v_needs,%v_called,%v_wears", h, h, h, h, h, h, h) }
	fmt.sbprintln(&b)
	for &r, i in j.life {
		w := WORLDS[i / TILES % len(WORLDS)]
		fmt.sbprintf(&b, "%s,%d,%d,%v,%s,%d,%d,%d", tile_name(i % TILES), r.wires, r.words, w.kind, plain_name(w), i / TILES / len(WORLDS), r.organs, r.told)
		for h in Way_To_Live { fmt.sbprintf(&b, ",%d,%v,%d,%v,%s,%s,%s", r.right[h], r.who[h], r.asked[h], r.reason[h], friends_text(r.needs[h]), friends_text(r.called[h]), "names" if r.who[h] == .NAMES else idea_text(&r.idea[h])) }
		fmt.sbprintln(&b)
	}
	if err := os.write_entire_file(to, transmute([]u8)strings.to_string(b)); err != nil { fmt.eprintln("cannot write", to, err); os.exit(1) }
}
friends_text :: proc(f: hw.Friends) -> string { return "BEAT+PICTURES" if f == {.BEAT, .PICTURES} else "BEAT" if f == {.BEAT} else "PICTURES" if f == {.PICTURES} else "-" }
