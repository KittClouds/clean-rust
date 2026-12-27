package main

import "core:fmt"
import g "../../bc-goldentimegel-a00/src"
import h "../src"

// Roads alone, without a gel: eight stations, each holds the hand of one friend. How long are all roads together?
maps :: proc(n: int, seed: u64) {
	fmt.println("map,alone,spread,homes,planner,way,least,turns,longer")
	d := Dice{seed}
	for m in 0 ..< n {
		z := g.size_of_sheet(6)
		st: [8]int
		for i := 0; i < 8; { q := below(&d, z.n); ok := true; for x in st[:i] { ok &&= g.apart(z, x, q) >= 12 }; if ok { st[i] = q; i += 1 } }
		w := h.Web{size = z}
		mp := Map{size = z, most = 16}
		wishes: [8]Wish
		for &a, i in w.at { a = i32(st[i]) if i < 8 else -1; mp.at[i] = a }
		for &a in w.site { a = i32(below(&d, z.n)) }
		for &t, i in w.thread { t.n, t.by[0], t.by[1] = 2, u8(i), u8((i + 1 + below(&d, 7)) & 7); wishes[i] = {i, int(t.by[1]), 1 << 20}; ask_for(&mp, wishes[i]) }
		alone := h.road_length(&w)
		s := w; s.spread = true
		for _ in 0 ..< 1000 { if !h.turn(&s) { break } }
		turns, longer := 0, 0
		for was := alone; turns < 1000 && h.turn(&w); turns += 1 { now := h.road_length(&w); longer += int(now > was); was = now }
		for _ in 0 ..< 60 { if !arrange(&mp, wishes[:]) { break } }
		way, least := 0, 0
		for t in w.thread { for k in 1 ..< t.n { way += h.apart(&w, int(t.by[k - 1]), int(t.by[k])) }; least += h.apart(&w, int(t.by[0]), int(t.by[t.n - 1])) }
		fmt.printf("%d,%d,%d,%d,%d,%d,%d,%d,%d\n", m, alone, h.road_length(&s), h.road_length(&w), road_length(&mp), way, least, turns, longer)
	}
}
