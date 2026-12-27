package main

import bx "../../harmonia/boxes"
import ha "../../harmonia/src"
import la "../src"

// What goes wrong between a speaker and a neighbour beyond Harmonia's organs. Applied after the weather.
Harm :: enum u8 {
	NONE,
	LATE, // half of the wires arrive some ticks late
	PAIRS, // wires swapped in pairs
	REVERSED, // plugged in from the other end
	THIRD, // on every third tick everything is turned over
	LEAK, // every wire leaks into the next
	RIFFLE, // held back: the two halves are pushed into each other like cards
	RUNNING, // held back: every wire counts along with all before it
	ROLL, // held back: the plug moves on one place every tick
	FOREIGN, // the speaker uses words that the neighbour does not have
	WALL, // plugged in so that every word is again a proper word, if the neighbour has such a place
}

World :: struct {
	name:    string,
	kind:    u8, // a: nothing missing; b: nothing could help; c: a pattern outside her organs; d: two organs, only together
	weather: ha.Weather,
	harm:    Harm,
}

WORLDS := []World {
	{"calm", 'a', {"", 4, 20, 0, 0, false, 1}, .NONE},
	{"rain", 'a', {"", 25, 20, 0, 0, false, 1}, .NONE},
	{"heavy rain", 'a', {"", 34, 24, 0, 0, false, 1}, .NONE},
	{"gusts", 'a', {"", 6, 20, 30, 0, false, 1}, .NONE},
	{"broken wires", 'a', {"", 6, 20, 0, 4, false, 1}, .NONE},
	{"turned wires", 'a', {"", 6, 20, 0, 0, true, 1}, .NONE},
	{"three voices", 'a', {"", 12, 16, 0, 0, false, 3}, .NONE},
	{"a new word every tick", 'b', {"", 6, 1, 0, 0, false, 1}, .NONE},
	{"noise only", 'b', {"", 50, 20, 0, 0, false, 1}, .NONE},
	{"proper words, wrong ones", 'b', {"", 6, 20, 0, 0, false, 1}, .WALL},
	{"a foreign tongue", 'b', {"", 6, 20, 0, 0, false, 1}, .FOREIGN},
	{"turned in the rain", 'd', {"", 25, 20, 0, 0, true, 1}, .NONE},
	{"turned, three voices", 'd', {"", 12, 16, 0, 0, true, 3}, .NONE},
	{"half the wires late", 'c', {"", 6, 6, 0, 0, false, 1}, .LATE},
	{"wires swapped in pairs", 'c', {"", 6, 20, 0, 0, false, 1}, .PAIRS},
	{"wires reversed", 'c', {"", 6, 20, 0, 0, false, 1}, .REVERSED},
	{"every third tick turned over", 'c', {"", 6, 20, 0, 0, false, 1}, .THIRD},
	{"wires leak", 'c', {"", 4, 20, 0, 0, false, 1}, .LEAK},
	{"HELD riffled", 'c', {"", 6, 20, 0, 0, false, 1}, .RIFFLE},
	{"HELD running count", 'c', {"", 4, 20, 0, 0, false, 1}, .RUNNING},
	{"HELD rolling plug", 'c', {"", 6, 20, 0, 0, false, 1}, .ROLL},
}

Way :: struct { // from a speaker to the neighbour
	sky:     ha.Sky,
	world:   World,
	by:      int, // how late, which third, how far
	upper:   bool,
	past:    [8]u64,
	strange: [256]u64,
	t:       int,
}

way_start :: proc "contextless" (v: ^Way, w: World, n: ^ha.Neighbour, seed: u32) {
	v^ = {world = w, sky = ha.sky_start(w.weather, n, seed)}
	d := ha.dice_from(seed ~ 0x5A5A_0F0F)
	v.by, v.upper = 2 + ha.below(&d, 3), ha.below(&d, 2) == 1
	#partial switch w.harm {
	case .FOREIGN: for &f in v.strange { f = (u64(ha.roll(&d)) << 32 | u64(ha.roll(&d))) & ha.low_wires(n.wires) }
	case .WALL: v.by = blind_turn(n)
	}
}

// The smallest turn that makes every word of a neighbour another proper word; 0 if there is none.
blind_turn :: proc "contextless" (n: ^ha.Neighbour) -> int {
	next: for by in 1 ..< n.wires {
		moved := false
		for w in 0 ..< n.words {
			v := ha.turn_back(n.say(n.inside, u16(w)), by, n.wires)
			at := -1
			for o in 0 ..< n.words { if n.say(n.inside, u16(o)) == v { at = o; break } }
			if at < 0 { continue next }
			moved |= at != w
		}
		if moved { return by }
	}
	return 0
}

send :: proc "contextless" (v: ^Way, n: ^ha.Neighbour) -> (x: u64, truth: u16) {
	x, truth = ha.blow(&v.sky, n)
	w := n.wires
	all := ha.low_wires(w)
	bit :: #force_inline proc "contextless" (x: u64, i: int) -> u64 { return x >> uint(i) & 1 }
	y := x
	#partial switch v.world.harm {
	case .LATE:
		v.past[v.t & 7] = x
		half := (ha.low_wires(w / 2) << uint(w - w / 2) if v.upper else 0x5555_5555_5555_5555) & all
		old := v.past[(v.t - v.by) & 7] if v.t >= v.by else x
		y = x &~ half | old & half
	case .PAIRS:
		y = 0
		for i in 0 ..< w { y |= bit(x, i ~ 1 if i ~ 1 < w else i) << uint(i) }
	case .REVERSED:
		y = 0
		for i in 0 ..< w { y |= bit(x, w - 1 - i) << uint(i) }
	case .THIRD: if v.t % 3 == v.by - 2 { y = ~x & all }
	case .LEAK: y = (x ~ x << 1) & all
	case .RIFFLE:
		y = 0
		for i in 0 ..< w { y |= bit(x, i / 2 if i & 1 == 0 else (w + 1) / 2 + i / 2) << uint(i) }
	case .RUNNING:
		y = 0
		c := u64(0)
		for i in 0 ..< w { c ~= bit(x, i); y |= c << uint(i) }
	case .ROLL: y = ha.turn_back(x, v.t % w, w)
	case .FOREIGN: y = x ~ n.say(n.inside, truth) ~ v.strange[truth]
	case .WALL: y = ha.turn_back(x, v.by, w)
	}
	v.t += 1
	return y, truth
}

Room :: struct {
	bed:         la.Bed,
	stream, fresh, last: la.Stream,
	look:        la.Stream,
	way:         Way,
	a, b:        bx.Toy,
	home, spare: bx.Home,
}
