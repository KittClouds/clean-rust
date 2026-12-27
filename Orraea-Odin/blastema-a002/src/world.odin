package blastema

import nm "../../nemesis/src"
import "core:math/bits"

LANES :: nm.LANES
SIDE :: 32 // lives that run side by side
LIFE :: 1536 // ticks

Prey :: enum u8 {
	SIGNS, // Nemesis' PARITY: a hidden key behind sixteen noisy signs; a lane sees half the size of its correlation, 0 to 8
	TARGETS, // Nemesis' ONE_HOT: one lane is named on each tick, sometimes a wrong one; 8 there and 0 elsewhere
}

// Where a cell has to live: what it hunts, how often it is lied to (percent), and how many ticks a key stays: always
// exactly that many if there is a beat, else any number from 1 to twice as many less one, all equally likely.
Habitat :: struct {
	prey:         Prey,
	noise, dwell: u8,
	beat:         bool,
}

// One long life through several habitats. A cell sees x and nothing else; mask, key and home are for judges and rivals.
Life :: struct {
	x:    [LIFE][LANES]i8,
	mask: [LIFE]u16,
	key:  [LIFE]u8,
	home: [LIFE]u8, // number of the habitat
	pace: [LIFE]u8, // ticks a key stays there; only the cell that is told may hear it
}

see :: proc "contextless" (mask: u16, prey: Prey) -> (x: [LANES]i8) {
	for &v, i in x {
		if prey == .TARGETS {
			v = i8(mask >> uint(i) & 1) << 3
		} else {
			v = abs(8 - i8(bits.count_ones(mask ~ nm.walsh16(u8(i)))))
		}
	}
	return
}

// Habitats change every 256 to 768 ticks, always to another one of the list, and the cell is not told.
live :: proc "contextless" (l: ^Life, seed: u64, hs: []Habitat) {
	luck := nm.Rng{seed}
	n := u32(len(hs))
	stretch :: proc "contextless" (luck: ^nm.Rng) -> int { return 256 + int(nm.below(luck, 513)) }
	at := nm.below(&luck, n)
	key := u8(nm.below(&luck, 15)) + 1 // never 0, as in QST
	stay := int(nm.below(&luck, u32(hs[at].dwell))) + 1
	left := stretch(&luck)
	for t in 0 ..< LIFE {
		if left == 0 {
			if n > 1 { at = (at + 1 + nm.below(&luck, n - 1)) % n }
			left, stay = stretch(&luck), min(stay, int(hs[at].dwell))
		}
		h := hs[at]
		if stay == 0 {
			k := u8(nm.below(&luck, 14)) + 1
			key = k + u8(k >= key)
			stay = int(h.dwell) if h.beat else 1 + int(nm.below(&luck, 2 * u32(h.dwell) - 1))
		}
		left -= 1
		stay -= 1
		mask: u16
		if h.prey == .TARGETS {
			lane := key
			if nm.chance(&luck, u32(h.noise)) { lane = (key + 1 + u8(nm.below(&luck, 15))) & 15 }
			mask = 1 << lane
		} else {
			mask = nm.walsh16(key)
			for i in uint(0) ..< LANES { if nm.chance(&luck, u32(h.noise)) { mask ~= 1 << i } }
		}
		l.x[t], l.mask[t], l.key[t], l.home[t], l.pace[t] = see(mask, h.prey), mask, key, u8(at), h.dwell
	}
}
