package harmonia_friends

import fm "../../ferryman/src"
import ha "../../harmonia/src"
import "core:math/bits"

// Ferryman's part. She says for every moment which word it could have been; he brings every wire to the place where it fits best, provably;
// then she listens again. That goes on until nothing changes. Where it starts matters, so it is done from many beginnings.

SAMPLE :: 256 // moments looked at, every fourth
ROWS :: SAMPLE / 64
CHAIN :: 10 // moments whose words are guessed together at the beginning
ROUNDS :: 12
PIN :: 24 // an answer weighs as much as so many moments
ORDERS :: 6

Answer :: struct {at: int, word: u16}
Sorted :: struct {
	order: [ha.WIRES]u8,
	loss:  int, // wires that do not fit, over all sampled moments
	word:  [SAMPLE]u16,
}
Desk :: struct {
	chain:  fm.Chain,
	x:      [SAMPLE]u64,
	column: [ha.WIRES][ROWS]u64,
	cost:   [ha.WIRES * ha.WIRES]i32,
	best:   [ORDERS]Sorted,
	n:      int,
	sorted: int, // how often Ferryman was called
}

@(private)
flip :: proc "contextless" (from: []u64, to: ^[ha.WIRES][ROWS]u64, wires: int) {
	to^ = {}
	for v, k in from { for i in 0 ..< wires { to[i][k / 64] |= (v >> uint(i) & 1) << uint(k % 64) } }
}

// A beginning. Which plug is where changes neither how many lamps are lit nor in how many two moments differ. So words can be guessed that go
// together before any plug is known.
@(private)
begin :: proc "contextless" (k: ^Desk, world: ^[LISTEN]u64, voice: []u64, pins: []Answer, d: ^ha.Dice, x: ^[2 * CHAIN]u64, w: ^[2 * CHAIN]u16) -> (n: int) {
	for p in pins[:min(len(pins), CHAIN)] { x[n], w[n] = world[p.at], p.word; n += 1 }
	for _ in 0 ..< CHAIN {
		x[n] = k.x[ha.below(d, SAMPLE)]
		least, ties := max(int), 0
		for v, c in voice {
			off := abs(int(bits.count_ones(v)) - int(bits.count_ones(x[n])))
			for p in 0 ..< n { off += abs(int(bits.count_ones(v ~ voice[w[p]])) - int(bits.count_ones(x[n] ~ x[p]))) }
			if off < least { least, ties = off, 0 }
			if off == least { ties += 1; if ha.below(d, ties) == 0 { w[n] = u16(c) } }
		}
		n += 1
	}
	return
}

// Ferryman, once. Row i is a place in the neighbour's ear, column j a wire that comes in.
@(private)
carry :: proc(k: ^Desk, wires: int, order: ^[ha.WIRES]u8) -> bool {
	s: fm.State
	if !fm.state_init(&s, wires) { return false }
	k.sorted += 1
	r := fm.op_lapjv(&k.chain, &s, k.cost[:wires * wires])
	if r.status != .OK_EXACT && r.status != .OK_EXACT_MULTIPLE_OPTIMA { return false }
	for i in 0 ..< wires { order[i] = s.row_assign[i] }
	return true
}

sort_plugs :: proc(k: ^Desk, world: ^[LISTEN]u64, voice: []u64, wires: int, pins: []Answer, beginnings: int, d: ^ha.Dice) {
	for &x, i in k.x { x = world[i * (LISTEN / SAMPLE) + 1] }
	flip(k.x[:], &k.column, wires)
	k.n = 0
	for _ in 0 ..< beginnings {
		z: Sorted
		x: [2 * CHAIN]u64
		w: [2 * CHAIN]u16
		n := begin(k, world, voice, pins, d, &x, &w)
		for i in 0 ..< wires { for j in 0 ..< wires {
			c := i32(0)
			for p in 0 ..< n { c += i32((voice[w[p]] >> uint(i) ~ x[p] >> uint(j)) & 1) * (PIN if p < len(pins) else 1) }
			k.cost[i * wires + j] = c
		} }
		if !carry(k, wires, &z.order) { continue }
		for _ in 0 ..< ROUNDS {
			want: [SAMPLE]u64
			z.loss = 0
			for v, t in k.x {
				y := u64(0)
				for i in 0 ..< wires { y |= v >> z.order[i] & 1 << uint(i) }
				least := u64(65)
				for o, c in voice { if off := bits.count_ones(y ~ o); off < least { least, z.word[t], want[t] = off, u16(c), o } }
				z.loss += int(least)
			}
			row: [ha.WIRES][ROWS]u64
			flip(want[:], &row, wires)
			for i in 0 ..< wires { for j in 0 ..< wires {
				c := i32(0)
				for r in 0 ..< ROWS { c += i32(bits.count_ones(row[i][r] ~ k.column[j][r])) }
				for p in pins { c += i32((voice[p.word] >> uint(i) ~ world[p.at] >> uint(j)) & 1) * PIN }
				k.cost[i * wires + j] = c
			} }
			next: [ha.WIRES]u8
			if !carry(k, wires, &next) || next == z.order { break }
			z.order = next
		}
		put(k, &z)
	}
}

// Keeps the best few that really hear something different.
@(private)
put :: proc "contextless" (k: ^Desk, z: ^Sorted) {
	for &o, i in k.best[:k.n] {
		same := 0
		for w, t in o.word { same += int(w == z.word[t]) }
		if same * 16 < SAMPLE * 15 { continue }
		if o.loss <= z.loss { return }
		for j in i ..< k.n - 1 { k.best[j] = k.best[j + 1] }
		k.n -= 1
		break
	}
	at := k.n
	for at > 0 && k.best[at - 1].loss > z.loss { at -= 1 }
	if at >= ORDERS { return }
	k.n = min(k.n + 1, ORDERS)
	for j := k.n - 1; j > at; j -= 1 { k.best[j] = k.best[j - 1] }
	k.best[at] = z^
}
