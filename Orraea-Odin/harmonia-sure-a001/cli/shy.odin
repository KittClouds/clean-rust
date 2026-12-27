package main

import hi "../../harmonia-invents-a001/src"
import ha "../../harmonia/src"
import "core:fmt"
import "core:math/bits"
import "core:os"
import "core:strings"

// The shy box: 30 wires, words by lot, and silence as soon as more than `reach` wires are wrong. Made after the judging, to find out beside
// whom the habit pays. It counts in no result of the judging. The page has one of these boxes: 128 words, reach 2.
Shy :: struct {voice: [256]u64, words, reach: int}
shy_box :: proc(b: ^Shy, wires, words, reach: int) -> ha.Neighbour {
	d := ha.dice_from(2026)
	b.words, b.reach = words, reach
	for &v in b.voice[:words] { v = u64(ha.roll(&d)) & ha.low_wires(wires) }
	return {
		wires = wires, words = words, inside = b,
		wake = proc "contextless" (p: rawptr) {},
		say = proc "contextless" (p: rawptr, w: u16) -> u64 { return (^Shy)(p).voice[w] },
		hear = proc "contextless" (p: rawptr, x: u64) -> u16 {
			b := (^Shy)(p)
			word, least := ha.NOBODY, b.reach + 1
			for v, i in b.voice[:b.words] { if off := int(bits.count_ones(v ~ x)); off < least { word, least = u16(i), off } }
			return word
		},
	}
}
SHY_WIRES :: 30
SHY_WORDS :: [2]int{64, 128}
SHY_REACH :: 5 // 1 to 5
SHY_LIVES :: 4
shy :: proc(to: string) {
	BOXES :: 2 * SHY_REACH
	Job :: struct {life: []Row, album: hi.Album}
	j := Job{make([]Row, BOXES * len(WORLDS) * SHY_LIVES), read_notebook()}
	words := SHY_WORDS
	in_parallel(len(j.life), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		words := SHY_WORDS
		box := new(Shy)
		defer free(box)
		n := shy_box(box, SHY_WIRES, words[i % BOXES / SHY_REACH], i % BOXES % SHY_REACH + 1) // it remembers nothing, so it may be its own twin
		spare := n
		j.life[i] = live_one(room, WORLDS[i / BOXES % len(WORLDS)], &n, &spare, &j.album, u32(SEED + 2_000_000 + i), {.TRIO, .SURE})
	})
	b: strings.Builder
	fmt.sbprintln(&b, "words,reach,world,life,organs,told,TRIO,TRIO_new,TRIO_asked,TRIO_idea,SURE,SURE_new,SURE_asked,SURE_idea")
	for &r, i in j.life {
		fmt.sbprintf(&b, "%d,%d,%s,%d,%d,%d", words[i % BOXES / SHY_REACH], i % BOXES % SHY_REACH + 1, plain_name(WORLDS[i / BOXES % len(WORLDS)]), i / BOXES / len(WORLDS), r.organs, r.told)
		for h in ([2]Way_To_Live{.TRIO, .SURE}) { fmt.sbprintf(&b, ",%d,%d,%d,%s", r.right[h], int(r.new[h]), r.asked[h], idea_text(&r.idea[h])) }
		fmt.sbprintln(&b)
	}
	if err := os.write_entire_file(to, transmute([]u8)strings.to_string(b)); err != nil { fmt.eprintln("cannot write", to, err); os.exit(1) }
}
