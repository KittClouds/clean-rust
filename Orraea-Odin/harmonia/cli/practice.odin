package main

import bx "../boxes"
import ha "../src"
import "core:fmt"

WEATHERS := []ha.Weather {
	{"calm", 3, 24, 0, 0, false, 1},
	{"chatter", 10, 1, 0, 0, false, 1},
	{"rain", 30, 24, 0, 0, false, 1},
	{"gusts", 8, 24, 40, 0, false, 1},
	{"broken wires", 8, 24, 0, 5, false, 1},
	{"turned wires", 8, 24, 0, 0, true, 1},
	{"two or three voices", 20, 24, 0, 0, false, 2},
	{"rain on broken wires", 20, 24, 0, 5, false, 1},
	{"turned in the rain", 20, 24, 0, 0, true, 1},
	{"voices in the gusts", 8, 24, 25, 0, false, 3},
}
LIFE :: 2048
TOYS :: 48

Way :: enum {ALONE, HARMONIA, FLATTERER, TOLD}

Room :: struct {
	ha: ha.Harmonia,
	a, b: bx.Toy,
	home, spare: bx.Home,
}

hits: [10][TOYS][Way]i32
shapes: [10][TOYS][3]ha.Shape // the last one of each life
practice :: proc() {
	in_parallel(TOYS * len(WEATHERS), nil, proc(room: ^Room, job: int, data: rawptr) {
		w, k := job % len(WEATHERS), job / len(WEATHERS)
		for way in Way {
			d, e := ha.dice_from(u32(9000 + k)), ha.dice_from(u32(9000 + k))
			n, spare := bx.toy(&room.a, &d), bx.toy(&room.b, &e)
			sky := ha.sky_start(WEATHERS[w], &n, u32(job))
			ha.harmonia_start(&room.ha, ha.Lead(max(0, int(way) - 1)))
			for _ in 0 ..< LIFE {
				x, truth := ha.blow(&sky, &n)
				word: u16
				if way == .ALONE { word = n.hear(n.inside, x) } else { word = ha.live(&room.ha, &n, &spare, x, truth if way == .TOLD else ha.NOBODY) }
				hits[w][k][way] += i32(word == truth)
			}
			if way != .ALONE { shapes[w][k][int(way) - 1] = room.ha.shape }
		}
	})
	for w, i in WEATHERS {
		sum: [Way]int
		worse := 0
		for k in 0 ..< TOYS {
			for way in Way { sum[way] += int(hits[i][k][way]) }
			worse += int(hits[i][k][.HARMONIA] < hits[i][k][.ALONE] - LIFE / 100)
		}
		fmt.printf("%-22s", w.name)
		for way in Way { fmt.printf(" %6.2f", 100 * f64(sum[way]) / (LIFE * TOYS)) }
		fmt.printf("  worse %d  ", worse)
		for k in 0 ..< 5 { s := shapes[i][k][0]; fmt.printf(" t%d%s m%d b%d p%d e%d |", s.turn, "M" if s.mend else "-", s.memory, s.beat, s.patience, s.echo) }
		fmt.println()
	}
}
