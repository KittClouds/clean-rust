package main

import bx "../../harmonia/boxes"
import ha "../../harmonia/src"
import un "../boxes"
import mi "../src"
import "core:fmt"
import "core:os"
import "core:strings"

// The judging. Written before it, and run once with these numbers; every later run must give the same.
Tale :: struct {
	name:  string,
	skies: [2]ha.Weather,
	turns: [2]int,
}
STEADY :: [2]int{LIFE, LIFE}
TALES := []Tale {
	{"calm", {0 = {"", 2, 30, 0, 0, false, 1}}, STEADY},
	{"chatter", {0 = {"", 10, 1, 0, 0, false, 1}}, STEADY},
	{"rain", {0 = {"", 30, 30, 0, 0, false, 1}}, STEADY},
	{"short words in the rain", {0 = {"", 20, 8, 0, 0, false, 1}}, STEADY},
	{"gusts", {0 = {"", 6, 30, 35, 0, false, 1}}, STEADY},
	{"broken wires", {0 = {"", 8, 30, 0, 6, false, 1}}, STEADY},
	{"turned wires", {0 = {"", 8, 30, 0, 0, true, 1}}, STEADY},
	{"three voices", {0 = {"", 20, 20, 0, 0, false, 3}}, STEADY},
	{"rain on broken wires", {0 = {"", 20, 30, 0, 4, false, 1}}, STEADY},
	{"turned wires in the rain", {0 = {"", 20, 30, 0, 0, true, 1}}, STEADY},
	{"two voices in the gusts", {0 = {"", 8, 20, 25, 0, false, 2}}, STEADY},
	{"turned and broken wires", {0 = {"", 8, 30, 0, 4, true, 1}}, STEADY},
	{"from calm into broken rain", {{"", 4, 30, 0, 0, false, 1}, {"", 18, 30, 0, 4, false, 1}}, {900, LIFE}},
	{"rain then a wrong plug then rain", {{"", 25, 30, 0, 0, false, 1}, {"", 8, 30, 0, 0, true, 1}}, {700, 1400}},
	{"a wrong plug put right", {{"", 10, 30, 0, 0, true, 1}, {"", 10, 30, 0, 0, false, 1}}, {1000, LIFE}},
}
#assert(LIFE == 2048)
LIVES :: 8
SEED :: 27_000_000 // of the judged lives
KNOWN :: len(bx.House)
TILES :: KNOWN + len(un.Tile)

Tile_Room :: struct {
	house: bx.Home,
	unmet: un.Home,
}
enter :: proc(r: ^Tile_Room, tile: int) -> ha.Neighbour { return bx.move_in(&r.house, bx.House(tile)) if tile < KNOWN else un.move_in(&r.unmet, un.Tile(tile - KNOWN)) }
leave :: proc(r: ^Tile_Room, tile: int) { if tile < KNOWN { bx.move_out(&r.house) } }
tile_name :: proc(tile: int) -> string { return fmt.tprint(bx.House(tile)) if tile < KNOWN else fmt.tprint(un.Tile(tile - KNOWN)) }

judged_ways :: proc(w: mi.Manners) -> [10]Way {
	sooner := w
	sooner.dreams, sooner.court, sooner.hunches, sooner.recall = 0, 0, 0, false
	album, hunch, free, whole := sooner, sooner, sooner, w
	album.recall = true
	hunch.hunches, hunch.proof = 1, 4
	free.dreams = w.dreams
	ill, ill_whole := free, whole
	ill.ill, ill_whole.ill = true, true
	return {
		{name = "alone", alone = true}, {name = "first", old = true}, {name = "sooner", manners = sooner}, {name = "album", manners = album},
		{name = "hunch", manners = hunch}, {name = "dreams", manners = free}, {name = "whole", manners = whole}, {name = "ill_dreams", manners = ill},
		{name = "ill_whole", manners = ill_whole}, {name = "told", manners = sooner, told = true},
	}
}

// After the judging the partner's question was added: is somebody speaking at all? A second judging with new dice.
joined_ways :: proc() -> [5]Way {
	joined := WHOLE
	joined.speech = 24
	hunch := joined
	hunch.hunches = 1
	return {{name = "alone", alone = true}, {name = "first", old = true}, {name = "whole", manners = WHOLE}, {name = "joined", manners = joined}, {name = "joined_hunch", manners = hunch}}
}

Judged :: struct {
	ways:  []Way,
	hits:  [][10]i32,
	asked: [][10]int,
	blind: []bool, // is the wrong plug of this life one that nobody can hear?
}

live_tale :: proc "contextless" (room: ^Room, way: ^Way, n, spare: ^ha.Neighbour, tale: ^Tale, seed: u32) -> (hits: i32) {
	n.wake(n.inside)
	spare.asked = 0
	sky := ha.sky_start(tale.skies[0], n, seed)
	if way.old { ha.harmonia_start(&room.old) } else { mi.start(&room.new, way.manners, way.told) }
	for t in 0 ..< LIFE {
		if t == tale.turns[0] { ha.sky_turns(&sky, tale.skies[1], n) }
		if t == tale.turns[1] { ha.sky_turns(&sky, tale.skies[0], n) }
		x, truth := ha.blow(&sky, n)
		word: u16
		switch {
		case way.alone: word = n.hear(n.inside, x)
		case way.old: word = ha.live(&room.old, n, spare, x)
		case: word = mi.live(&room.new, n, spare, x, truth if way.told else ha.NOBODY)
		}
		hits += i32(word == truth)
	}
	return
}

judge :: proc(to: string, ways: []Way, lives: int, first := u32(SEED)) {
	COUNT := TILES * len(TALES) * lives
	j := Judged{ways, make([][10]i32, COUNT), make([][10]int, COUNT), make([]bool, COUNT)}
	Job :: struct {using j: ^Judged, lives: int, first: u32}
	job := Job{&j, lives, first}
	in_parallel(COUNT, &job, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		life, tale, tile := i % j.lives, i / j.lives % len(TALES), i / j.lives / len(TALES)
		n, spare := enter(&room.home, tile), enter(&room.spare, tile)
		defer { leave(&room.home, tile); leave(&room.spare, tile) }
		seed := j.first + u32((tile * 100 + tale) * 100 + life)
		for &w, k in j.ways {
			j.hits[i][k] = live_tale(room, &w, &n, &spare, &TALES[tale], seed)
			j.asked[i][k] = spare.asked
		}
		if TALES[tale].skies[0].turned {
			sky := ha.sky_start(TALES[tale].skies[0], &n, seed)
			j.blind[i] = blind(&n, sky.turn)
		}
	})
	b: strings.Builder
	fmt.sbprint(&b, "tile,met,sky,life,blind")
	for w in j.ways { fmt.sbprintf(&b, ",%s", w.name) }
	for w in j.ways[1:] { fmt.sbprintf(&b, ",asked_%s", w.name) }
	fmt.sbprintln(&b)
	for &h, i in j.hits {
		tile := i / lives / len(TALES)
		fmt.sbprintf(&b, "%s,%d,%s,%d,%d", tile_name(tile), int(tile < KNOWN), TALES[i / lives % len(TALES)].name, i % lives, int(j.blind[i]))
		for v in h[:len(j.ways)] { fmt.sbprintf(&b, ",%d", v) }
		for v in j.asked[i][1:len(j.ways)] { fmt.sbprintf(&b, ",%d", v) }
		fmt.sbprintln(&b)
	}
	if err := os.write_entire_file(to, transmute([]u8)strings.to_string(b)); err != nil { fmt.eprintln("cannot write", to, err); os.exit(1) }
}
