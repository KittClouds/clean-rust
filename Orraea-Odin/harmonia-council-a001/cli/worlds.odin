package main

import ha "../../harmonia/src"

// Worlds for harmonia-council-a001:
//   - 7 core worlds matching harmonia-friends-a001 semantics (calm, leaking, by lot,
//     by lot then leaking, by lot then checkered, mirrored every other tick, a foreign tongue)
//   - 2 new council stress worlds targeting Phantomwing RM(2) and Blastema+CBWA:
//       * quadratic crosstalk:  x[i] ^= (x[i-1] & x[i-2])   (degree-2 Boolean crosstalk!)
//       * switch calm->leak->lot: non-stationary mid-life channel shift!

Harm :: enum u8 {
	NONE,
	LEAK,
	BY_LOT,
	CHECKERED,
	MIRROR,
	FOREIGN,
	QUAD_CROSS, // non-linear RM(2) Boolean crosstalk: y[i] = x[i] ^ (x[i-1] & x[i-2])
}

Kind :: enum u8 {
	WELL,
	SHORT,
	LOT,
	LOT_AND_RULE,
	BEYOND,
	NONLIN,      // degree-2 Boolean harm (Phantomwing target)
	SWITCHING,   // non-stationary mid-life shift (Blastema + CBWA target)
}

World :: struct {
	name:      string,
	kind:      Kind,
	weather:   ha.Weather,
	harm:      [2]Harm,
	switching: bool,
}

WORLDS := []World{
	{"calm", .WELL, {"", 4, 20, 0, 0, false, 1}, {}, false},
	{"leaking", .SHORT, {"", 4, 20, 0, 0, false, 1}, {.LEAK, .NONE}, false},
	{"by lot", .LOT, {"", 6, 20, 0, 0, false, 1}, {.BY_LOT, .NONE}, false},
	{"by lot then leaking", .LOT_AND_RULE, {"", 4, 20, 0, 0, false, 1}, {.BY_LOT, .LEAK}, false},
	{"by lot then checkered", .LOT_AND_RULE, {"", 4, 20, 0, 0, false, 1}, {.BY_LOT, .CHECKERED}, false},
	{"mirrored every other tick", .BEYOND, {"", 6, 20, 0, 0, false, 1}, {.MIRROR, .NONE}, false},
	{"a foreign tongue", .BEYOND, {"", 6, 20, 0, 0, false, 1}, {.FOREIGN, .NONE}, false},
	{"quadratic crosstalk", .NONLIN, {"", 4, 20, 0, 0, false, 1}, {.QUAD_CROSS, .NONE}, false},
	{"switch calm-leak-lot", .SWITCHING, {"", 4, 20, 0, 0, false, 1}, {}, true},
}

Way :: struct {
	sky:     ha.Sky,
	world:   World,
	lot:     [ha.WIRES]u8,
	strange: [256]u64,
	t:       int,
}

way_start :: proc "contextless" (v: ^Way, w: World, n: ^ha.Neighbour, seed: u32) {
	v^ = {world = w, sky = ha.sky_start(w.weather, n, seed)}
	d := ha.dice_from(seed ~ 0x5A5A_0F0F)
	for i in 0 ..< n.wires { v.lot[i] = u8(i) }
	for i := n.wires - 1; i > 0; i -= 1 {
		j := ha.below(&d, i + 1)
		v.lot[i], v.lot[j] = v.lot[j], v.lot[i]
	}
	for &f in v.strange {
		f = (u64(ha.roll(&d)) << 32 | u64(ha.roll(&d))) & ha.low_wires(n.wires)
	}
}

hurt :: proc "contextless" (h: Harm, v: ^Way, n: ^ha.Neighbour, x: u64, truth: u16) -> (y: u64) {
	w := n.wires
	all := ha.low_wires(w)
	switch h {
	case .NONE: y = x
	case .LEAK: y = (x ~ x << 1) & all
	case .BY_LOT:
		for i in 0 ..< w { y |= (x >> uint(v.lot[i]) & 1) << uint(i) }
	case .CHECKERED:
		y = (x ~ (0xAAAA_AAAA_AAAA_AAAA if v.t & 1 == 0 else 0x5555_5555_5555_5555)) & all
	case .MIRROR:
		if v.t & 1 == 0 { return x }
		for i in 0 ..< w { y |= (x >> uint(i) & 1) << uint(w - 1 - i) }
	case .FOREIGN:
		y = x ~ n.say(n.inside, truth) ~ v.strange[truth]
	case .QUAD_CROSS:
		// Non-linear degree-2 Boolean crosstalk: y[i] = x[i] ^ (x[i-1] & x[i-2]) (cyclic!)
		// Note: uses original x, so exact inverse is identical form when bits are undamaged,
		// or RM(2) over (x[i-1], x[i-2], x[i-3]) learned from data!
		if w < 3 { return x }
		y = x
		for i in 0 ..< w {
			a := (x >> uint((i + w - 1) % w)) & 1
			b := (x >> uint((i + w - 2) % w)) & 1
			y ~= (a & b) << uint(i)
		}
		y &= all
	}
	return
}

// For SWITCHING world across 3 * LISTEN ticks:
//   [0 .. LISTEN):            calm (NONE)
//   [LISTEN .. 2*LISTEN):     leaking (LEAK)
//   [2*LISTEN .. 3*LISTEN):   by lot (BY_LOT)
send :: proc "contextless" (v: ^Way, n: ^ha.Neighbour, listen: int) -> (x, plain: u64, truth: u16) {
	plain, truth = ha.blow(&v.sky, n)
	x = plain
	if v.world.switching {
		if v.t >= 2 * listen {
			x = hurt(.BY_LOT, v, n, x, truth)
		} else if v.t >= listen {
			x = hurt(.LEAK, v, n, x, truth)
		}
	} else {
		for h in v.world.harm { x = hurt(h, v, n, x, truth) }
	}
	v.t += 1
	return
}
