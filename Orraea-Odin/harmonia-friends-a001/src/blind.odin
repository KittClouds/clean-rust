package harmonia_friends

import hi "../../harmonia-invents-a001/src"
import "core:math/bits"

// Listening without knowing the plugs. In how many lamps two moments differ does not depend on which plug is where. So she can tell whether
// a recipe brings back words, before anybody has sorted the wires. This is what lets her work ahead of Ferryman.

BASES :: #config(BASES, 10)
Base :: struct {recipe: hi.Recipe, off: i32, far: [2]i32} // how far it is from sounding like words, plugs or no plugs
Blind :: struct {
	view:   [2]hi.View,
	base:   [BASES]Base,
	n:      int,
	looked: int,
}

blind_look :: proc(z: ^Blind, bed: ^Bed, s: ^hi.Shelf) {
	PAIRS :: hi.LOOKS * (hi.LOOKS - 1) / 2
	off: [65]i32 // how far a difference is from one that two words can have
	under: [65]i32 // in how many of all pairs of moments two words by lot differ in at most so many lamps
	{
		can: [65]bool
		sum: [65]int
		for a in bed.voice[:bed.voices] { for b in bed.voice[:bed.voices] { d := bits.count_ones(a ~ b); can[d] = true; sum[d] += 1 } }
		for d in 1 ..= 64 { sum[d] += sum[d - 1] }
		for d in 0 ..= 64 { under[d] = i32(sum[d] * PAIRS / (bed.voices * bed.voices)) }
		for &o, d in off { o = 64; for c, e in can { if c { o = min(o, i32(abs(d - e))) } } }
	}
	for side in 0 ..< 2 {
		x := &bed.world if side == 0 else &bed.crumpled
		now, before: [hi.LOOKS]u64
		for k in 0 ..< hi.LOOKS { now[k], before[k] = x[hi.moment(k)], x[hi.moment(k) - 1] }
		hi.light_up(&z.view[side], s, &now, &before)
	}
	z.n = 0
	plain := hi.PLAIN_GLASS
	next: for &m in s.made {
		if m.recipe == plain { continue } // she tries that anyway
		far: [2]i32 // in the world, in a crumpled world
		for side in 0 ..< 2 {
			y: [hi.LOOKS]u64
			for &v, k in y { v = hi.through(&z.view[side], s, &m, k) }
			sum := i32(0)
			count: [65]i32
			for a in 1 ..< hi.LOOKS { for b in 0 ..< a { count[bits.count_ones(y[a] ~ y[b])] += 1 } }
			// Two moments must differ by as much as two words can, and as often. Else a single lamp shown everywhere would look perfect.
			so_far := i32(0)
			for c, d in count { sum += c * off[d]; so_far += c; sum += abs(so_far - under[d]) }
			far[side] = sum
		}
		if far[0] * 5 > far[1] * 4 { continue } // no better than where nobody speaks
		here := far[0] * i32(128 + hi.SIMPLE * int(m.recipe.n)) / 128
		// Same distances in both worlds: the same but for the order of the wires, and that is Ferryman's. The shelf begins with the shortest.
		for b in z.base[:z.n] { if b.far == far { continue next } }
		at := z.n
		for at > 0 && z.base[at - 1].off > here { at -= 1 }
		if at >= BASES { continue }
		z.n = min(z.n + 1, BASES)
		for k := z.n - 1; k > at; k -= 1 { z.base[k] = z.base[k - 1] }
		z.base[at] = {m.recipe, here, far}
	}
	z.looked = len(s.made)
}
