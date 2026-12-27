// The neighbours. practice.odin: made-up ones from dice, to learn manners on. house.odin: tiles of this house.
package boxes

import ha "../src"
import "core:math/bits"

Toy :: struct {
	voice:  [256]u64,
	words:  int,
	kind:   int,
	pool:   [256]i32,
	last:   u16,
	answer: u16,
	reach:  int,
}

toy :: proc "contextless" (t: ^Toy, d: ^ha.Dice) -> (n: ha.Neighbour) {
	t^ = {}
	k := 1 + ha.below(d, 8)
	t.words = 1 << uint(k)
	n.wires = min(64, 2 * k + 2 + ha.below(d, 58))
	all := ha.low_wires(n.wires)
	switch ha.below(d, 3) {
	case 0: // words by lot
		for &v in t.voice[:t.words] { v = roll64(d) & all }
	case 1: // sums of k rows
		rows: [8]u64
		for &r, i in rows { r = roll64(d) & all &~ 0xFF | 1 << uint(i) }
		for &v, i in t.voice[:t.words] { for r, j in rows[:k] { if i >> uint(j) & 1 != 0 { v ~= r } } }
	case: // the bits of the word, again and again
		for &v, i in t.voice[:t.words] { for w in 0 ..< n.wires { v |= u64(i >> uint(w % k) & 1) << uint(w) } }
	}
	t.kind = ha.below(d, 4)
	t.reach = n.wires / 4
	n.words, n.inside = t.words, t
	n.wake = proc "contextless" (p: rawptr) {
		t := (^Toy)(p)
		t.pool, t.last, t.answer = {}, ha.NOBODY, ha.NOBODY
	}
	n.say = proc "contextless" (p: rawptr, word: u16) -> u64 { return (^Toy)(p).voice[word] }
	n.hear = proc "contextless" (p: rawptr, x: u64) -> (word: u16) {
		t := (^Toy)(p)
		least, top := max(int), min(i32)
		pooled: u16
		for v, i in t.voice[:t.words] {
			miss := int(bits.count_ones(v ~ x))
			if miss < least { least, word = miss, u16(i) }
			if t.kind == 1 {
				t.pool[i] += i32(-miss * 256) - t.pool[i] >> 2
				if t.pool[i] > top { top, pooled = t.pool[i], u16(i) }
			}
		}
		switch t.kind {
		case 1: return pooled // has a memory of its own
		case 2: if least > t.reach { return ha.NOBODY } // silent when in doubt
		case 3: // slow to change its mind
			if word == t.last { t.answer = word }
			t.last = word
			return t.answer
		}
		return
	}
	n.wake(n.inside)
	return
}

@(private)
roll64 :: proc "contextless" (d: ^ha.Dice) -> u64 {
	hi := u64(ha.roll(d))
	return hi << 32 | u64(ha.roll(d))
}
