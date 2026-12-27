package harmonia

import "core:math/bits"

// The world between a speaker and a neighbour. A speaker says a word for a while, in the neighbour's own voice; then another.

Weather :: struct {
	name:   string,
	noise:  u32, // percent of wires that lie, by lot
	stay:   int, // a word stays from 1 to twice as many less one ticks, all equally likely
	gusts:  u32, // percent of the time in which nothing but noise arrives, in runs of 1 to 9 ticks
	broken: int, // of every 16 wires so many are broken for good: stuck dark, stuck lit or turned over
	turned: bool, // all wires plugged in so many places further on
	voices: int, // speakers who take turns
}

Dice :: struct {a, b, c, count: u32} // sfc32, as in mimesis, so that a web page can roll the same ones

roll :: proc "contextless" (d: ^Dice) -> u32 {
	x := d.a + d.b + d.count
	d.count += 1
	d.a = d.b ~ d.b >> 9
	d.b = d.c + d.c << 3
	d.c = bits.rotate_left32(d.c, 21) + x
	return x
}
dice_from :: proc "contextless" (seed: u32) -> Dice {
	stir :: proc "contextless" (x: u32) -> u32 {
		z := x + 0x9E37_79B9
		z = (z ~ z >> 16) * 0x85EB_CA6B
		z = (z ~ z >> 13) * 0xC2B2_AE35
		return z ~ z >> 16
	}
	d := Dice{stir(seed), stir(seed ~ 0x9E37_79B9), seed, 1}
	for _ in 0 ..< 15 { roll(&d) }
	return d
}
below :: #force_inline proc "contextless" (d: ^Dice, n: int) -> int { return int(u64(roll(d)) * u64(n) >> 32) }

Sky :: struct {
	w:                Weather,
	dice:             Dice,
	dark, lit, over:  u64, // broken wires, seen from the neighbour's side
	turn:             int,
	word:             [BEATS]u16,
	left:             [BEATS]int,
	gust, calm, slot: int,
}

sky_start :: proc "contextless" (w: Weather, n: ^Neighbour, seed: u32) -> (s: Sky) {
	s.w, s.dice = w, dice_from(seed)
	sky_turns(&s, w, n)
	return
}

// Another weather, the same speakers and dice.
sky_turns :: proc "contextless" (s: ^Sky, w: Weather, n: ^Neighbour) {
	s.w, s.dark, s.lit, s.over, s.turn, s.gust, s.calm, s.slot = w, 0, 0, 0, 0, 0, 0, 0
	for i := 0; i < w.broken * n.wires / 16; {
		at := u64(1) << uint(below(&s.dice, n.wires))
		if (s.dark | s.lit | s.over) & at != 0 { continue }
		switch below(&s.dice, 3) {
		case 0: s.dark |= at
		case 1: s.lit |= at
		case: s.over |= at
		}
		i += 1
	}
	if w.turned { s.turn = 1 + below(&s.dice, n.wires - 1) }
}

blow :: proc "contextless" (s: ^Sky, n: ^Neighbour) -> (x: u64, truth: u16) {
	d := &s.dice
	k := s.slot
	s.slot = k + 1 if k + 1 < s.w.voices else 0
	if s.left[k] <= 0 {
		s.left[k] = 1 + below(d, 2 * s.w.stay - 1)
		s.word[k] = u16((int(s.word[k]) + 1 + below(d, n.words - 1)) % n.words) // always another one
	}
	s.left[k] -= 1
	truth = s.word[k]
	x = n.say(n.inside, truth)
	noise := s.w.noise
	if s.w.gusts > 0 {
		if s.gust == 0 && s.calm == 0 {
			s.gust = 1 + below(d, 9)
			long := 10 * int(100 - s.w.gusts) / int(s.w.gusts) // twice the average calm, for an average gust of 5
			s.calm = below(d, long + 1)
		}
		if s.gust > 0 {
			s.gust -= 1
			noise = 50
		} else {
			s.calm -= 1
		}
	}
	lies := u64(0)
	for i in 0 ..< n.wires { lies |= u64(below(d, 100) < int(noise)) << uint(i) }
	x = ((x ~ lies ~ s.over) &~ s.dark | s.lit) & low_wires(n.wires)
	x = (x << uint(s.turn) | x >> uint(n.wires - s.turn)) & low_wires(n.wires) if s.turn > 0 else x
	return
}
