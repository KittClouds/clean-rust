package main

import bx "../../harmonia-a002/boxes"
import hi "../../harmonia-invents-a001/src"
import toys "../../harmonia/boxes"
import ha "../../harmonia/src"
import "core:fmt"
import "core:os"
import "core:strings"

SEED :: 85_000_000
LIVES :: 4
OLD :: len(toys.House)
TILES :: OLD + len(bx.Tile)

move_in :: proc(h: ^House, tile: int) -> ha.Neighbour {
	return toys.move_in(&h.old, toys.House(tile)) if tile < OLD else bx.move_in(&h.new, bx.Tile(tile - OLD))
}
move_out :: proc(h: ^House, tile: int) { if tile < OLD { toys.move_out(&h.old) } }
tile_name :: proc(tile: int) -> string { return fmt.tprint(toys.House(tile)) if tile < OLD else fmt.tprint(bx.Tile(tile - OLD)) }
plain_name :: proc(w: World) -> string { s, _ := strings.replace_all(w.name, ",", "", context.temp_allocator); return s }

JUDGED :: ~bit_set[Way_To_Live]{.NO_HABIT}
judge :: proc(to: string) {
	Job :: struct {life: []Row, album: hi.Album}
	j := Job{make([]Row, TILES * len(WORLDS) * LIVES), read_notebook()}
	in_parallel(len(j.life), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		tile, w := i % TILES, WORLDS[i / TILES % len(WORLDS)]
		n, spare := move_in(&room.home, tile), move_in(&room.spare, tile)
		defer { move_out(&room.home, tile); move_out(&room.spare, tile) }
		j.life[i] = live_one(room, w, &n, &spare, &j.album, u32(SEED + i), JUDGED)
	})
	b: strings.Builder
	fmt.sbprint(&b, "tile,kind,world,life,organs,told")
	for h in JUDGED { fmt.sbprintf(&b, ",%v,%v_new,%v_says,%v_asked,%v_tried,%v_idea", h, h, h, h, h, h) }
	fmt.sbprintln(&b)
	for &r, i in j.life {
		w := WORLDS[i / TILES % len(WORLDS)]
		fmt.sbprintf(&b, "%s,%v,%s,%d,%d,%d", tile_name(i % TILES), w.kind, plain_name(w), i / TILES / len(WORLDS), r.organs, r.told)
		for h in JUDGED { fmt.sbprintf(&b, ",%d,%d,%v,%d,%d,%s", r.right[h], int(r.new[h]), r.says[h], r.asked[h], r.tried[h], idea_text(&r.idea[h])) }
		fmt.sbprintln(&b)
	}
	if err := os.write_entire_file(to, transmute([]u8)strings.to_string(b)); err != nil { fmt.eprintln("cannot write", to, err); os.exit(1) }
}
