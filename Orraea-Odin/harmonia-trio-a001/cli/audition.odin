package main

import px "../../glasswing-phoenix-a001/src"
import toys "../../harmonia/boxes"
import ha "../../harmonia/src"
import "core:fmt"
import "core:math/bits"

// The audition: Glasswing Phoenix V3 as her friend instead. It learns by example what the wires mean. It takes 24 wires in and 20 out, so only
// toys with at most 20 wires take part. It gets the answers one after the other, each a moment and the word that was said, and then has
// to say the neighbour's wires itself. The nearest word counts.
LESSONS := [?]int{8, 64, 256, 512, 1024}

taught :: proc(wing, still: ^px.PHX_WingV3, x: ^[3][LISTEN]u64, truth: ^[3][LISTEN]u16, n: ^ha.Neighbour, lessons: int) -> (right: int) {
	px.phx_w3_reset(wing, true, true, true, true, true, true, false) // as in its own cli
	for k in 0 ..< lessons {
		t := k * 397 % LISTEN // mixed up: a word stays for some twenty ticks, and the same lesson again and again looks to it like a new world
		_ = px.phx_w3_step(wing, u32(x[0][t]), 0, u32(n.say(n.inside, truth[0][t])))
	}
	for v, t in x[2] {
		still^ = wing^ // it must not learn while it is judged
		said := u64(px.phx_w3_step(still, u32(v), 0, 0).word)
		least, word := 99, u16(0)
		for w in 0 ..< n.words { if off := int(bits.count_ones(n.say(n.inside, u16(w)) ~ said)); off < least { least, word = off, u16(w) } }
		right += int(word == truth[2][t])
	}
	return
}

audition :: proc(lives: int, seed: u32) {
	WHERE := []string{"calm", "reversed", "leaking", "by lot", "by lot, then leaking"}
	Life :: struct {wing: [len(LESSONS)]int, row: Row}
	Job :: struct {life: []Life, seed: u32, lives: int, names: []string}
	j := Job{make([]Life, len(WHERE) * lives), seed, lives, WHERE}
	in_parallel(len(j.life), &j, proc(room: ^Room, i: int, data: rawptr) {
		j := (^Job)(data)
		w: World
		for o in WORLDS { if o.name == j.names[i / j.lives] { w = o } }
		k := j.seed + u32(i) * 1000
		n, spare: ha.Neighbour
		for { // the first toy small enough
			d, e := ha.dice_from(k), ha.dice_from(k)
			n, spare = toys.toy(&room.a, &d), toys.toy(&room.b, &e)
			if n.wires <= 20 { break }
			k += 1
		}
		a := read_notebook()
		j.life[i].row = live_one(room, w, &n, &spare, &a, ~k, {.INVENTS, .RFP})
		way_start(&room.way, w, &n, ~k)
		x: [3][LISTEN]u64
		truth: [3][LISTEN]u16
		for &s, p in x { for &v, t in s { v, _, truth[p][t] = send(&room.way, &n) } }
		wing, still := new(px.PHX_WingV3), new(px.PHX_WingV3)
		defer { free(wing); free(still) }
		for m, l in LESSONS { j.life[i].wing[l] = taught(wing, still, &x, &truth, &n, m) }
	})
	fmt.println("percent right, toys with at most 20 wires; Glasswing Phoenix V3 after so many answers")
	fmt.printf("%-24s  alone  invents  three together (asked)    told |", "")
	for m in LESSONS { fmt.printf(" %6d", m) }
	fmt.println()
	for name, w in WHERE {
		sum: [5]int
		wing: [len(LESSONS)]int
		for &l in j.life[w * lives:][:lives] {
			for v, p in ([5]int{l.row.alone, l.row.right[.INVENTS], l.row.right[.RFP], l.row.asked[.RFP], l.row.told}) { sum[p] += v }
			for v, p in l.wing { wing[p] += v }
		}
		pc := 100 / f64(lives * LISTEN)
		fmt.printf("%-24s  %5.1f  %7.1f  %14.1f  (%5.2f)  %6.1f |", name, f64(sum[0]) * pc, f64(sum[1]) * pc, f64(sum[2]) * pc, f64(sum[3]) / f64(lives), f64(sum[4]) * pc)
		for v in wing { fmt.printf(" %6.1f", f64(v) * pc) }
		fmt.println()
	}
}
