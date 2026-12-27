package main

import ha "../../harmonia/src"

// What goes wrong between a speaker and a neighbour. The harms are those of harmonia-invents-a001 (cli/worlds.odin there, a program and so
// not to be imported) with one new one, SOME. Which of them she meets here was written down and fingerprinted before her friends were wired up.
Harm :: enum u8 {
	NONE,
	PAIRS, // wires swapped in pairs
	REVERSED, // plugged in from the other end
	LEAK, // every wire leaks into the next
	RUNNING, // every wire counts along with all before it
	RIFFLE, // the two halves pushed into each other like cards, or pulled apart
	ROLL, // the plug moves on one place every tick
	STEPS, // wire i sits at place 3 i, or the other way round
	ODD_BACK, // the odd wires from the other end, the even ones as they were
	CHECKERED, // turned over where place and tick together are odd
	MIRROR, // on every other tick plugged in from the other end
	ADDS_UP, // every wire counts along with its own past
	SOME, // five plugs changed places, by lot
	BY_LOT, // plugged in without any rule
	FOREIGN, // the speaker uses words that the neighbour does not have
}

// WELL: nothing she could mend. SHORT: a rule she can say. LONG: a rule too long for her. LOT: no rule. LOT_AND_RULE: both, the lot first.
// BEYOND: not to be mended by any of the three.
Kind :: enum u8 {WELL, SHORT, LONG, LOT, LOT_AND_RULE, BEYOND}
World :: struct {
	name:    string,
	kind:    Kind,
	weather: ha.Weather,
	harm:    [2]Harm, // one after the other
}

WORLDS := []World {
	{"calm", .WELL, {"", 4, 20, 0, 0, false, 1}, {}},
	{"rain", .WELL, {"", 25, 20, 0, 0, false, 1}, {}},
	{"broken wires", .WELL, {"", 6, 20, 0, 4, false, 1}, {}},
	{"swapped in pairs", .SHORT, {"", 6, 20, 0, 0, false, 1}, {.PAIRS, .NONE}},
	{"reversed", .SHORT, {"", 6, 20, 0, 0, false, 1}, {.REVERSED, .NONE}},
	{"leaking", .SHORT, {"", 4, 20, 0, 0, false, 1}, {.LEAK, .NONE}},
	{"rolling plug", .SHORT, {"", 6, 20, 0, 0, false, 1}, {.ROLL, .NONE}},
	{"riffled", .LONG, {"", 6, 20, 0, 0, false, 1}, {.RIFFLE, .NONE}},
	{"in steps", .LONG, {"", 6, 20, 0, 0, false, 1}, {.STEPS, .NONE}},
	{"odd wires from the other end", .LONG, {"", 6, 20, 0, 0, false, 1}, {.ODD_BACK, .NONE}},
	{"some plugs changed places", .LOT, {"", 6, 20, 0, 0, false, 1}, {.SOME, .NONE}},
	{"by lot", .LOT, {"", 6, 20, 0, 0, false, 1}, {.BY_LOT, .NONE}},
	{"by lot, then leaking", .LOT_AND_RULE, {"", 4, 20, 0, 0, false, 1}, {.BY_LOT, .LEAK}},
	{"by lot, then running count", .LOT_AND_RULE, {"", 4, 20, 0, 0, false, 1}, {.BY_LOT, .RUNNING}},
	{"by lot, then rolling", .LOT_AND_RULE, {"", 4, 20, 0, 0, false, 1}, {.BY_LOT, .ROLL}},
	{"by lot, then adding up in time", .LOT_AND_RULE, {"", 4, 20, 0, 0, false, 1}, {.BY_LOT, .ADDS_UP}},
	{"by lot, then checkered", .LOT_AND_RULE, {"", 4, 20, 0, 0, false, 1}, {.BY_LOT, .CHECKERED}},
	{"leaking, then by lot", .BEYOND, {"", 4, 20, 0, 0, false, 1}, {.LEAK, .BY_LOT}},
	{"mirrored every other tick", .BEYOND, {"", 6, 20, 0, 0, false, 1}, {.MIRROR, .NONE}},
	{"a foreign tongue", .BEYOND, {"", 6, 20, 0, 0, false, 1}, {.FOREIGN, .NONE}},
}

Way :: struct { // from a speaker to the neighbour
	sky:       ha.Sky,
	world:     World,
	other_way: bool, // riffled or pulled apart, by lot
	lot:       [ha.WIRES]u8,
	some:      [ha.WIRES]u8,
	strange:   [256]u64,
	sum:       u64,
	t:         int,
}

way_start :: proc "contextless" (v: ^Way, w: World, n: ^ha.Neighbour, seed: u32) {
	v^ = {world = w, sky = ha.sky_start(w.weather, n, seed)}
	d := ha.dice_from(seed ~ 0x5A5A_0F0F)
	v.other_way = ha.below(&d, 2) == 1
	for i in 0 ..< n.wires { v.lot[i] = u8(i) }
	for i := n.wires - 1; i > 0; i -= 1 { j := ha.below(&d, i + 1); v.lot[i], v.lot[j] = v.lot[j], v.lot[i] }
	for &f in v.strange { f = (u64(ha.roll(&d)) << 32 | u64(ha.roll(&d))) & ha.low_wires(n.wires) }
	for i in 0 ..< n.wires { v.some[i] = u8(i) }
	some := min(5, n.wires)
	for k in 0 ..< some { v.some[v.lot[k]] = v.lot[(k + 1) % some] } // five by lot, each moves to the place of the next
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
	case .ODD_BACK: return w - w % 2 - i if i & 1 == 1 else i
	case .SOME: return int(v.some[i])
	case .BY_LOT: return int(v.lot[i])
	}
	return i
}

hurt :: proc "contextless" (h: Harm, v: ^Way, n: ^ha.Neighbour, x: u64, truth: u16) -> (y: u64) {
	w := n.wires
	all := ha.low_wires(w)
	switch h {
	case .NONE: y = x
	case .PAIRS, .REVERSED, .RIFFLE, .STEPS, .ODD_BACK, .SOME, .BY_LOT:
		for i in 0 ..< w {
			p := place(h, v, i, w)
			if v.other_way { y |= x >> uint(i) & 1 << uint(p) } else { y |= x >> uint(p) & 1 << uint(i) }
		}
	case .LEAK: y = (x ~ x << 1) & all
	case .RUNNING:
		c := u64(0)
		for i in 0 ..< w { c ~= x >> uint(i) & 1; y |= c << uint(i) }
	case .ROLL: y = ha.turn_back(x, v.t % w, w)
	case .CHECKERED: y = (x ~ (0xAAAA_AAAA_AAAA_AAAA if v.t & 1 == 0 else 0x5555_5555_5555_5555)) & all
	case .MIRROR:
		if v.t & 1 == 0 { return x }
		for i in 0 ..< w { y |= x >> uint(i) & 1 << uint(w - 1 - i) }
	case .ADDS_UP: v.sum ~= x; y = v.sum
	case .FOREIGN: y = x ~ n.say(n.inside, truth) ~ v.strange[truth]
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
