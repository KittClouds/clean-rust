// Searches the cell rule. A cell of the body sees: is my sighting different from me, and for each of the four T shapes it belongs
// to, is it broken in the body and in the sighting. That makes 512 cases; the rule says for each whether to flip.
package learn

import "core:fmt"
import "core:math/bits"
import "core:os"
import "core:strconv"
import "core:thread"

TICKS :: 200
LEVELS :: 10

next :: proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E37_79B9_7F4A_7C15
	z := s^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

right :: #force_inline proc "contextless" (w: u32) -> u32 { return (w << 1) &~ 0x01010101 | (w >> 7) & 0x01010101 } // cell x gets x - 1
left :: #force_inline proc "contextless" (w: u32) -> u32 { return (w >> 1) &~ 0x80808080 | (w << 7) & 0x80808080 }

broken :: #force_inline proc "contextless" (w: u32) -> u32 { return right(w) ~ w ~ left(w) ~ bits.rotate_left32(w, -8) } // T with its middle here

word_of :: proc(byte: int) -> u32 {
	w := u32(byte)
	row := w
	for i in 1..<4 {
		row = ((row << 1 | row >> 7) ~ row ~ (row >> 1 | row << 7)) & 255
		w |= row << uint(8 * i)
	}
	return w
}

WORDS: [256]u32

read :: proc "contextless" (b: u32) -> int { // -1 on a tie
	best, at := 99, -1
	for w, i in WORDS {
		n := int(bits.count_ones(w ~ b))
		if n < best { best, at = n, i } else if n == best { at = -1 }
	}
	return at
}

Rule :: [512]bool

beat :: proc "contextless" (r: ^Rule, b, s: u32) -> (out: u32) {
	p, q := broken(b), broken(s)
	planes := [9]u32{p, bits.rotate_left32(p, 8), left(p), right(p), q, bits.rotate_left32(q, 8), left(q), right(q), b ~ s}
	idx: [32]u16
	for pl, k in planes { for &v, i in idx { v |= u16(pl >> uint(i) & 1) << uint(k) } }
	out = b
	for v, i in idx { out ~= u32(r[v]) << uint(i) }
	return
}

mirror :: proc(i: int) -> int { // left and right swapped
	return i &~ 0xCC | (i & 0x44) << 1 | (i & 0x88) >> 1
}

Stream :: struct { noise, delta: []u32 } // delta: how the true word changes before the tick

draw_streams :: proc(seed: u64, episodes, dwell: int, stream: ^[LEVELS]Stream) {
	s := seed
	for &st, l in stream {
		st.noise = make([]u32, episodes * TICKS)
		st.delta = make([]u32, episodes * TICKS)
		for i in 0..<episodes * TICKS {
			for k in 0..<32 { if u32(u128(next(&s)) * 100 >> 64) < u32(5 * l) { st.noise[i] |= 1 << uint(k) } }
			if i % dwell == 0 { st.delta[i] = WORDS[1 + int(u128(next(&s)) * 255 >> 64)] }
		}
	}
}

play :: proc(r: ^Rule, beats, rest: int, stream: ^[LEVELS]Stream, hits: ^[LEVELS]int) -> (total: int) {
	for st, l in stream {
		n := 0
		b := u32(0)
		for z, i in st.noise {
			if i % TICKS == 0 { b = z } else { b ~= st.delta[i] }
			for _ in 0..<beats { b = beat(r, b, z) }
			for _ in 0..<rest { b = beat(r, b, b) }
			n += int(read(b) == 0)
		}
		hits[l] = n
		total += n
	}
	return
}

// Which cases count as one. FULL keeps all 512 apart up to mirroring; COUNT only counts broken shapes in body and sighting;
// NEAR counts only the two shapes that lie within the eight neighbours.
Kind :: enum { FULL, COUNT, NEAR }
kind: Kind

class :: proc(i: int) -> int {
	p, q, d := i & 15, i >> 4 & 15, i >> 8
	switch kind {
	case .FULL: return min(i, mirror(i))
	case .COUNT: return d * 25 + bits.count_ones(p) * 5 + bits.count_ones(q)
	case .NEAR: return d * 25 + bits.count_ones(p & 3) * 5 + bits.count_ones(q & 3)
	}
	return 0
}

Job :: struct { beats, rest, seed: int, best: Rule, score: int }

DWELLS := [3]int{20, 50, 200}
sets: [3][LEVELS]Stream

total :: proc(j: ^Job, r: ^Rule) -> (n: int) {
	h: [LEVELS]int
	for &st in sets { n += play(r, j.beats, j.rest, &st, &h) }
	return
}

work :: proc(j: ^Job) {
	s := u64(j.seed)
	r: Rule
	for &x, i in r { x = i >> 8 & 1 == 1 && bits.count_ones(i >> 4 & 15) <= bits.count_ones(i & 15) }
	first: [512]int
	for &f in first { f = -1 }
	for i in 0..<512 { if first[class(i)] < 0 { first[class(i)] = i } }
	if j.seed > 1 { for i in 0..<512 { x := first[class(i)]; if x == i && next(&s) & 7 == 0 { v := !r[i]; for &y, k in r { if class(k) == class(i) { y = v } } } } }
	j.best, j.score = r, total(j, &r)
	order: [512]int
	for &o, i in order { o = i }
	for _ in 0..<8 {
		before := j.score
		for i := 511; i > 0; i -= 1 { k := int(u128(next(&s)) * u128(i + 1) >> 64); order[i], order[k] = order[k], order[i] }
		for i in order {
			if first[class(i)] != i { continue }
			r = j.best
			v := !r[i]
			for &x, k in r { if class(k) == class(i) { x = v } }
			n := total(j, &r)
			if n > j.score { j.best, j.score = r, n }
		}
		if j.score == before { break }
	}
}

main :: proc() {
	for &w, i in WORDS { w = word_of(i) }
	k, _ := strconv.parse_int(os.args[1])
	kind = Kind(k)
	EP, _ := strconv.parse_int(os.args[2])
	for d, i in DWELLS { draw_streams(u64(d) << 32 | 1, EP, d, &sets[i]) }
	jobs: [8]Job
	ts: [8]^thread.Thread
	for &j, i in jobs { j.beats, j.rest, j.seed = 1 + i & 1, i >> 1 & 1, 1 + i >> 2; ts[i] = thread.create_and_start_with_poly_data(&j, work) }
	for t in ts { thread.join(t) }
	for d, i in DWELLS { draw_streams(u64(d) << 32 | 2, 30, d, &sets[i]) }
	for &j in jobs {
		fmt.println(kind, "beats", j.beats, "rest", j.rest, "seed", j.seed, "search", j.score, "of", 3 * LEVELS * EP * TICKS)
		for &st, i in sets { h: [LEVELS]int; t := play(&j.best, j.beats, j.rest, &st, &h); fmt.println("  dwell", DWELLS[i], t, h) }
		if kind == .FULL { fmt.print("  "); for w in 0..<8 { v := u64(0); for i in 0..<64 { v |= u64(j.best[64 * w + i]) << uint(i) }; fmt.printf("%016x ", v) }; fmt.println() } else {
			for d in 0..<2 { fmt.print("  differs", d, "rows body broken 0..4, columns sighting broken 0..4: "); for p in 0..<5 { for q in 0..<5 { x := 0; for i in 0..<512 { if class(i) == d * 25 + p * 5 + q { x = 1 + int(j.best[i]) } }; fmt.print(x - 1 if x > 0 else 9) }; fmt.print(" ") }; fmt.println() }
		}
	}
}
