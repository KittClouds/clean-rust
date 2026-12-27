package main

import ha "../../harmonia/src"
import mi "../src"
import "core:fmt"
import "core:os"
import "core:strings"

// Does a remedy from a dream help the real neighbour? Each time a dream asks for another shape than she felt, both shapes hear the
// next real ticks, and the judge counts. She is not told. Dream truth on one side, transfer on the other.
AFTER :: 128
Dreamt :: struct {
	tick, dream, real: int, // gains: in the dream in thousandths, on the next real ticks in right answers
	worn: bool,
}
Nights :: struct {
	list: [2][32]Dreamt, // honest, ill
	n:    [2]int,
}

transfer :: proc(to: string, lives: int, first := u32(SEED + 2_000_000)) {
	COUNT := TILES * len(TALES) * lives
	nights := make([]Nights, COUNT)
	Job :: struct {nights: []Nights, lives: int, first: u32}
	job := Job{nights, lives, first}
	in_parallel(COUNT, &job, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		life, tale, tile := i % j.lives, i / j.lives % len(TALES), i / j.lives / len(TALES)
		n, spare := enter(&room.home, tile), enter(&room.spare, tile)
		defer { leave(&room.home, tile); leave(&room.spare, tile) }
		x: [LIFE]u64
		truth: [LIFE]u16
		sky := ha.sky_start(TALES[tale].skies[0], &n, j.first + u32((tile * 100 + tale) * 100 + life))
		for t in 0 ..< LIFE {
			if t == TALES[tale].turns[0] { ha.sky_turns(&sky, TALES[tale].skies[1], &n) }
			if t == TALES[tale].turns[1] { ha.sky_turns(&sky, TALES[tale].skies[0], &n) }
			x[t], truth[t] = ha.blow(&sky, &n)
		}
		for ill in 0 ..< 2 {
			out := &j.nights[i]
			m := WHOLE
			m.ill = ill == 1
			n.wake(n.inside)
			mi.start(&room.new, m)
			for t in 0 ..< LIFE - AFTER {
				felt := room.new.felt
				mi.live(&room.new, &n, &spare, x[t])
				w := room.new.news
				if room.new.felt == felt || w.felt == w.dreamt { continue }
				right: [2]int
				for s, k in ([2]ha.Shape{w.felt, w.dreamt}) {
					b := ha.body_start()
					spare.wake(spare.inside)
					for at in max(0, t - 512) ..< t + AFTER {
						word, _ := ha.together(s, &b, &spare, x[at])
						if at >= t { right[k] += int(word == truth[at]) }
					}
				}
				out.list[ill][out.n[ill]] = {t, int((w.after - w.before) * 1000 / w.of), right[1] - right[0], room.new.shape == w.dreamt}
				out.n[ill] += 1
			}
		}
	})
	b: strings.Builder
	fmt.sbprintln(&b, "tile,met,sky,life,ill,tick,dream_gain,real_gain,worn")
	for &o, i in nights { for ill in 0 ..< 2 { for d in o.list[ill][:o.n[ill]] {
		tile := i / lives / len(TALES)
		fmt.sbprintfln(&b, "%s,%d,%s,%d,%d,%d,%d,%d,%d", tile_name(tile), int(tile < KNOWN), TALES[i / lives % len(TALES)].name, i % lives, ill, d.tick, d.dream, d.real, int(d.worn))
	} } }
	if err := os.write_entire_file(to, transmute([]u8)strings.to_string(b)); err != nil { fmt.eprintln("cannot write", to, err); os.exit(1) }
}
