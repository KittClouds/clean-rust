package main

import ha "../../harmonia/src"

// What goes wrong between a speaker and a neighbour. Written down and fingerprinted before her building blocks were chosen.
Harm :: enum u8 {
	NONE,
	// what she may meet as a child, on toys
	PAIRS, // wires swapped in pairs
	REVERSED, // plugged in from the other end
	LEAK, // every wire leaks into the next
	RUNNING, // every wire counts along with all before it
	THIRD, // on every third tick everything is turned over
	// strangers, met only when she is judged
	RIFFLE, // the two halves pushed into each other like cards, or pulled apart
	ROLL, // the plug moves on one place every tick
	STEPS, // wire i sits at place 3 i, or the other way round
	FOURS, // every four wires in reverse
	ODD_BACK, // the odd wires from the other end, the even ones as they were
	FAR_LEAK, // every wire leaks into the next but one
	CHECKERED, // turned over where place and tick together are odd
	MIRROR, // on every other tick plugged in from the other end
	ADDS_UP, // every wire counts along with its own past
	PAIR_SUM, // every odd wire carries the sum with the one before
	BY_LOT, // plugged in without any rule
	FOREIGN, // the speaker uses words that the neighbour does not have
	WALL, // plugged in so that every word is again a proper word, if the neighbour has such a place
}

Kind :: enum u8 {PLAIN, KNOWN, NEW, TWO_KNOWN, KNOWN_AND_NEW, NO_RULE}
World :: struct {
	name:    string,
	kind:    Kind,
	weather: ha.Weather,
	harm:    [2]Harm, // one after the other
}

WORLDS := []World {
	{"calm", .PLAIN, {"", 4, 20, 0, 0, false, 1}, {}},
	{"rain", .PLAIN, {"", 25, 20, 0, 0, false, 1}, {}},
	{"gusts", .PLAIN, {"", 6, 20, 30, 0, false, 1}, {}},
	{"broken wires", .PLAIN, {"", 6, 20, 0, 4, false, 1}, {}},
	{"three voices", .PLAIN, {"", 12, 16, 0, 0, false, 3}, {}},
	{"a new word every tick", .PLAIN, {"", 6, 1, 0, 0, false, 1}, {}},
	{"swapped in pairs", .KNOWN, {"", 6, 20, 0, 0, false, 1}, {.PAIRS, .NONE}},
	{"reversed", .KNOWN, {"", 6, 20, 0, 0, false, 1}, {.REVERSED, .NONE}},
	{"leaking", .KNOWN, {"", 4, 20, 0, 0, false, 1}, {.LEAK, .NONE}},
	{"running count", .KNOWN, {"", 4, 20, 0, 0, false, 1}, {.RUNNING, .NONE}},
	{"every third tick turned over", .KNOWN, {"", 6, 20, 0, 0, false, 1}, {.THIRD, .NONE}},
	{"riffled", .NEW, {"", 6, 20, 0, 0, false, 1}, {.RIFFLE, .NONE}},
	{"rolling plug", .NEW, {"", 6, 20, 0, 0, false, 1}, {.ROLL, .NONE}},
	{"in steps", .NEW, {"", 6, 20, 0, 0, false, 1}, {.STEPS, .NONE}},
	{"fours reversed", .NEW, {"", 6, 20, 0, 0, false, 1}, {.FOURS, .NONE}},
	{"odd wires from the other end", .NEW, {"", 6, 20, 0, 0, false, 1}, {.ODD_BACK, .NONE}},
	{"leaking far", .NEW, {"", 4, 20, 0, 0, false, 1}, {.FAR_LEAK, .NONE}},
	{"checkered", .NEW, {"", 6, 20, 0, 0, false, 1}, {.CHECKERED, .NONE}},
	{"mirrored every other tick", .NEW, {"", 6, 20, 0, 0, false, 1}, {.MIRROR, .NONE}},
	{"adding up in time", .NEW, {"", 4, 20, 0, 0, false, 1}, {.ADDS_UP, .NONE}},
	{"pair sums", .NEW, {"", 4, 20, 0, 0, false, 1}, {.PAIR_SUM, .NONE}},
	{"leaking, then reversed", .TWO_KNOWN, {"", 4, 20, 0, 0, false, 1}, {.LEAK, .REVERSED}},
	{"pairs, then running count", .TWO_KNOWN, {"", 4, 20, 0, 0, false, 1}, {.PAIRS, .RUNNING}},
	{"reversed, then every third tick", .TWO_KNOWN, {"", 6, 20, 0, 0, false, 1}, {.REVERSED, .THIRD}},
	{"rolling, then leaking", .KNOWN_AND_NEW, {"", 4, 20, 0, 0, false, 1}, {.ROLL, .LEAK}},
	{"reversed, then checkered", .KNOWN_AND_NEW, {"", 6, 20, 0, 0, false, 1}, {.REVERSED, .CHECKERED}},
	{"by lot", .NO_RULE, {"", 6, 20, 0, 0, false, 1}, {.BY_LOT, .NONE}},
	{"a foreign tongue", .NO_RULE, {"", 6, 20, 0, 0, false, 1}, {.FOREIGN, .NONE}},
	{"proper words, wrong ones", .NO_RULE, {"", 6, 20, 0, 0, false, 1}, {.WALL, .NONE}},
}

Way :: struct { // from a speaker to the neighbour
	sky:       ha.Sky,
	world:     World,
	third:     int,
	other_way: bool, // riffled or pulled apart, by lot
	lot:       [ha.WIRES]u8,
	wall:      int,
	strange:   [256]u64,
	sum:       u64,
	t:         int,
}

way_start :: proc "contextless" (v: ^Way, w: World, n: ^ha.Neighbour, seed: u32) {
	v^ = {world = w, sky = ha.sky_start(w.weather, n, seed)}
	d := ha.dice_from(seed ~ 0x5A5A_0F0F)
	v.third, v.other_way = ha.below(&d, 3), ha.below(&d, 2) == 1
	for i in 0 ..< n.wires { v.lot[i] = u8(i) }
	for i := n.wires - 1; i > 0; i -= 1 { j := ha.below(&d, i + 1); v.lot[i], v.lot[j] = v.lot[j], v.lot[i] }
	for &f in v.strange { f = (u64(ha.roll(&d)) << 32 | u64(ha.roll(&d))) & ha.low_wires(n.wires) }
	if w.harm[0] == .WALL { v.wall = blind_turn(n) }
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

// Where wire i comes from. Always a rule that uses every place once.
place :: proc "contextless" (h: Harm, v: ^Way, i, w: int) -> int {
	#partial switch h {
	case .PAIRS: return i ~ 1 if i ~ 1 < w else i
	case .REVERSED: return w - 1 - i
	case .RIFFLE: return i / 2 if i & 1 == 0 else (w + 1) / 2 + i / 2
	case .STEPS:
		by := 3
		for w % by == 0 { by += 2 } // 3, 5 and 7 are enough up to 64 wires
		return i * by % w
	case .FOURS: return i ~ 3 if i | 3 < w else i
	case .ODD_BACK: return w - w % 2 - i if i & 1 == 1 else i
	case .BY_LOT: return int(v.lot[i])
	}
	return i
}

hurt :: proc "contextless" (h: Harm, v: ^Way, n: ^ha.Neighbour, x: u64, truth: u16) -> (y: u64) {
	w := n.wires
	all := ha.low_wires(w)
	switch h {
	case .NONE: y = x
	case .PAIRS, .REVERSED, .RIFFLE, .STEPS, .FOURS, .ODD_BACK, .BY_LOT:
		for i in 0 ..< w {
			p := place(h, v, i, w)
			if v.other_way { y |= x >> uint(i) & 1 << uint(p) } else { y |= x >> uint(p) & 1 << uint(i) }
		}
	case .LEAK: y = (x ~ x << 1) & all
	case .FAR_LEAK: y = (x ~ x << 2) & all
	case .RUNNING:
		c := u64(0)
		for i in 0 ..< w { c ~= x >> uint(i) & 1; y |= c << uint(i) }
	case .THIRD: y = ~x & all if v.t % 3 == v.third else x
	case .ROLL: y = ha.turn_back(x, v.t % w, w)
	case .CHECKERED: y = (x ~ (0xAAAA_AAAA_AAAA_AAAA if v.t & 1 == 0 else 0x5555_5555_5555_5555)) & all
	case .MIRROR:
		if v.t & 1 == 0 { return x }
		for i in 0 ..< w { y |= x >> uint(i) & 1 << uint(w - 1 - i) }
	case .ADDS_UP: v.sum ~= x; y = v.sum
	case .PAIR_SUM: y = x ~ (x << 1 & 0xAAAA_AAAA_AAAA_AAAA & all)
	case .FOREIGN: y = x ~ n.say(n.inside, truth) ~ v.strange[truth]
	case .WALL: y = ha.turn_back(x, v.wall, w)
	}
	return
}

// `plain` is what would have arrived without the harm. Only the judge sees it.
send :: proc "contextless" (v: ^Way, n: ^ha.Neighbour) -> (x, plain: u64, truth: u16) {
	plain, truth = ha.blow(&v.sky, n)
	x = plain
	for h in v.world.harm { x = hurt(h, v, n, x, truth) }
	v.t += 1
	return
}
