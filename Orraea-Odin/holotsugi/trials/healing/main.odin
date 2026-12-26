// How well do neighbours heal the T sheet? Marks: a T is anchored at the middle of its bar.
package healing

import "core:fmt"
import "core:math/bits"
import "core:os"

E :: proc(w: u64) -> u64 { return (w >> 1) & 0x7F7F7F7F7F7F7F7F | (w << 7) & 0x8080808080808080 } // what the right neighbour holds
W :: proc(w: u64) -> u64 { return (w << 1) & 0xFEFEFEFEFEFEFEFE | (w >> 7) & 0x0101010101010101 }
S :: proc(w: u64) -> u64 { return bits.rotate_left64(w, -8) } // what the cell below holds
N :: proc(w: u64) -> u64 { return bits.rotate_left64(w, 8) }

next :: proc(s: ^u64) -> u64 {
	s^ += 0x9e37_79b9_7f4a_7c15
	z := s^
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

broken :: proc(w: u64) -> u64 { return w ~ E(w) ~ W(w) ~ S(w) }

counts :: proc(b: u64) -> (four, three, two: u64) { // how many of a cell's four Ts are broken: at least
	a, c, d := b ~ E(b), W(b) ~ N(b), b & E(b)
	e := W(b) & N(b)
	odd := a ~ c
	carry := a & c
	four = d & e
	pair := d | e | carry
	two = pair
	three = four | odd & (d | e)
	return
}

fix :: proc(start: u64, last_two: bool) -> u64 {
	w := start
	for _ in 0..<64 {
		b := broken(w)
		if b == 0 { return w }
		f, h, t := counts(b)
		if f != 0 { w ~= f } else if h != 0 { w ~= h } else if last_two && t != 0 { w ~= t } else { return w }
	}
	return w
}

fill :: proc(lost: u64) -> (left: u64, steps: int) {
	left = lost
	for {
		// a T with exactly one lost cell refills it
		c, r, l, s := left, E(left), W(left), S(left)
		once := (c ~ r ~ l ~ s) &~ ((c & r) | (l & s) | ((c ~ r) & (l ~ s)))
		n := left &~ (once | E(once) | W(once) | N(once))
		if n == left { return }
		left = n
		steps += 1
	}
}

near :: proc(lost: u64) -> (left: u64) { // only what a cell itself sees: the three above, or left, right and below
	left = lost
	for {
		up := N(left) | N(E(left)) | N(W(left))
		n := left & (up & (E(left) | W(left) | S(left)))
		if n == left { return }
		left = n
	}
}

// The smallest set of lost cells that never refills: every T has none or at least two of them.
stuck_search :: proc(set, barred: u64, size, limit: int, nodes: ^int) -> (found: u64) {
	nodes^ += 1
	c, r, l, d := set, E(set), W(set), S(set)
	once := (c ~ r ~ l ~ d) &~ ((c & r) | (l & d) | ((c ~ r) & (l ~ d)))
	if once == 0 { return set }
	if size + int(bits.count_ones(once) + 3) >> 2 > limit { return 0 }
	// the T with the fewest cells left to choose from
	best, room := u64(0), 9
	for x := once; x != 0; x &= x - 1 {
		a := x & -x
		free := (a | W(a) | E(a) | N(a)) &~ (set | barred)
		n := int(bits.count_ones(free))
		if n < room { best, room = free, n }
	}
	ban := barred
	for x := best; x != 0; x &= x - 1 {
		a := x & -x
		if got := stuck_search(set | a, ban, size + 1, limit, nodes); got != 0 { return got }
		ban |= a
	}
	return 0
}

// Cells in many broken Ts forget what they hold and are filled in again.
doubt :: proc(start: u64) -> u64 {
	for bar in 0..<3 {
		b := broken(start)
		if b == 0 { return start }
		f, h, t := counts(b)
		lost := f if bar == 0 else h if bar == 1 else t
		w := start &~ lost
		for lost != 0 {
			c, r, l, d := lost, E(lost), W(lost), S(lost)
			once := (c ~ r ~ l ~ d) &~ ((c & r) | (l & d) | ((c ~ r) & (l ~ d)))
			if once == 0 { break }
			odd := broken(w) & once // the lost cells hold 0 meanwhile
			say, know := odd | E(odd) | W(odd) | N(odd), once | E(once) | W(once) | N(once)
			w |= say & lost
			lost &~= know
		}
		if lost == 0 && broken(w) == 0 { return w }
	}
	return fix(start, true)
}

extra :: proc() {
	for limit in 4..=24 {
		nodes := 0
		got := stuck_search(1, 0, 1, limit, &nodes)
		fmt.println("smallest stuck set up to", limit, "found", bits.count_ones(got), "nodes", nodes)
		if got != 0 { fmt.printfln("%16x", got); break }
	}
}

doubts :: proc() {
	s := u64(5)
	for n in 1..=12 {
		a, b: int
		for _ in 0..<20000 {
			d: u64
			for int(bits.count_ones(d)) < n { d |= 1 << (next(&s) & 63) }
			a += int(doubt(d) == 0)
			b += int(fix(d, true) == 0)
		}
		fmt.println("wrong", n, "doubt", a, "pairs", b)
	}
}

// The cousin with 12 free bits: law 159, sheet closed with a twist of 4.
cousin :: proc() {
	at :: proc(x, y: int) -> uint { return uint((x + 4 * (y >> 3) + 64) & 7 + 8 * (y & 7)) }
	law: [64]u64
	for i in 0..<64 { for c in ([6][2]int{{0, 0}, {1, 0}, {2, 0}, {0, 1}, {1, 1}, {1, 2}}) { law[i] |= 1 << at(i & 7 + c[0], i >> 3 + c[1]) } }
	s := u64(6)
	for n in ([?]int{8, 12, 16, 20, 23, 28, 32, 36, 40, 44}) {
		ok := 0
		for _ in 0..<20000 {
			d: u64
			for int(bits.count_ones(d)) < n { d |= 1 << (next(&s) & 63) }
			for {
				was := d
				for l in law { if bits.count_ones(l & d) == 1 { d &~= l } }
				if d == was { break }
			}
			ok += int(d == 0)
		}
		fmt.println("cousin, lost", n, "refilled", ok)
	}
}

main :: proc() {
	if len(os.args) > 1 {
		switch os.args[1] {
		case "stuck": extra()
		case "doubt": doubts()
		case "cousin": cousin()
		}
		return
	}
	word: [256]u64
	for v in 0..<256 { r := u64(v); for y in 0..<8 { word[v] |= r << uint(8 * y); r = (r ~ r << 1 ~ r >> 7 ~ r >> 1 ~ r << 7) & 0xFF } }
	dist: [65]int
	for w in word { dist[bits.count_ones(w)] += 1; assert(broken(w) == 0) }
	fmt.print("weights:")
	for n, i in dist { if n > 0 { fmt.print("", i, "x", n) } }
	fmt.println()
	c := u64(0xABCD)
	for _ in 0..<1000 { w := next(&c); b := broken(w); f, h, t := counts(b); for i in 0..<64 { q := uint(i); n := int(b >> q & 1 + E(b) >> q & 1 + W(b) >> q & 1 + N(b) >> q & 1); assert((n >= 4) == (f >> q & 1 == 1) && (n >= 3) == (h >> q & 1 == 1) && (n >= 2) == (t >> q & 1 == 1)) } }
	for two in ([2]bool{false, true}) {
		fmt.println("wrong cells, use pairs:", two)
		n1, n2, n3, n4, t2, t3, t4: int
		n1 = int(fix(1, two) == 0)
		for p in 1..<uint(64) {
			t2 += 1; n2 += int(fix(1 | 1 << p, two) == 0)
			for q in p + 1..<64 {
				t3 += 1; n3 += int(fix(1 | 1 << p | 1 << q, two) == 0)
				for r in q + 1..<64 { t4 += 1; n4 += int(fix(1 | 1 << p | 1 << q | 1 << r, two) == 0) }
			}
		}
		fmt.println("  all:", n1, "/ 1", n2, "/", t2, n3, "/", t3, n4, "/", t4)
	}
	s := u64(5)
	pick :: proc(s: ^u64, n: int) -> (w: u64) { for int(bits.count_ones(w)) < n { w |= 1 << (next(s) & 63) }; return }
	fmt.println("lost  neighbours  with marks  possible at all | wrong: marks, pairs, resemblance   (of 20000)")
	for n in ([?]int{2, 4, 6, 8, 10, 11, 12, 14, 16, 18, 20, 24, 28, 32, 36, 40, 44, 48, 52, 56}) {
		a, b, k, x, y, z: int
		for _ in 0..<20000 {
			d := pick(&s, n)
			a += int(near(d) == 0)
			l, _ := fill(d)
			b += int(l == 0)
			ok := true
			for w in word[1:] { if w &~ d == 0 { ok = false; break } }
			k += int(ok)
			x += int(fix(d, false) == 0)
			y += int(fix(d, true) == 0)
			best := bits.count_ones(d)
			won := true
			for w in word[1:] { if bits.count_ones(d ~ w) <= best { won = false; break } }
			z += int(won)
		}
		fmt.printfln("%2d  %5d %5d %5d | %5d %5d %5d", n, a, b, k, x, y, z)
	}
	for h in 1..=8 { for wide in 1..=8 { hole: u64; for y in 0..<h { for x in 0..<wide { hole |= 1 << uint(8 * y + x) } }; l, st := fill(hole); fmt.print(st if l == 0 else -1, "" if wide < 8 else "\n") } }
}
