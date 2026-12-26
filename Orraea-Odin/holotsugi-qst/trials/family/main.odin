// The code holds 280 laws of four cells. How many of them does a cell need to hear? Tuned and judged as in trials/rivals.
package family

import "core:fmt"
import "core:math/bits"
import "core:os"
import "core:strconv"
import "core:thread"

TICKS :: 200
LEVELS :: 10
DWELLS := [3]int{20, 50, 200}

next :: proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E37_79B9_7F4A_7C15
	z := s^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}
below :: proc "contextless" (s: ^u64, n: int) -> int { return int(u128(next(s)) * u128(n) >> 64) }
right :: #force_inline proc "contextless" (w: u32) -> u32 { return (w << 1) &~ 0x01010101 | (w >> 7) & 0x01010101 }
left :: #force_inline proc "contextless" (w: u32) -> u32 { return (w >> 1) &~ 0x80808080 | (w << 7) & 0x80808080 }
broken :: #force_inline proc "contextless" (w: u32) -> u32 { return right(w) ~ w ~ left(w) ~ bits.rotate_left32(w, -8) }
pop :: #force_inline proc "contextless" (w: u32) -> int { return int(bits.count_ones(w)) }

WORDS: [256]u32

Stream :: struct { noise: []u32, key: []u8 }
learn, judge: [3][LEVELS]Stream

draw :: proc(seed: u64, episodes, dwell: int, stream: ^[LEVELS]Stream) { // the same draws as trials/learn
	s := seed
	for &st, l in stream {
		st.noise = make([]u32, episodes * TICKS)
		st.key = make([]u8, episodes * TICKS)
		key := u8(0)
		for i in 0..<episodes * TICKS {
			for k in 0..<32 { if u32(u128(next(&s)) * 100 >> 64) < u32(5 * l) { st.noise[i] |= 1 << uint(k) } }
			if i % dwell == 0 { key ~= u8(1 + below(&s, 255)) }
			st.key[i] = key
		}
	}
}

nearest :: proc "contextless" (s: u32, not := -1) -> (best, at: int) { // at < 0 on a tie
	best, at = 99, -1
	for w, i in WORDS {
		if i == not { continue }
		n := pop(w ~ s)
		if n < best { best, at = n, i } else if n == best { at = -1 - i }
	}
	return
}

// Shapes by their cells (x, y); FULL_TURN of them look the same after half or a quarter of a turn of the sheet.
SHAPES := [12][4][2]int{
	{{-1, 0}, {0, 0}, {1, 0}, {0, 1}}, // the T
	{{-3, 0}, {-2, 1}, {-1, 1}, {0, 0}},
	{{-3, 0}, {-1, 2}, {0, 0}, {0, 1}},
	{{-3, 0}, {-3, 1}, {-2, 2}, {0, 0}},
	{{-3, 1}, {0, 0}, {0, 3}, {3, 1}},
	{{-4, 0}, {-2, 0}, {-2, 2}, {0, 0}},
	{{-3, 1}, {-2, 3}, {0, 0}, {3, 2}},
	{{-4, 2}, {-2, 0}, {0, 0}, {2, 2}},
	{{-4, 1}, {-4, 2}, {0, 0}, {0, 3}},
	{{-4, 2}, {-2, 1}, {0, 0}, {2, 3}},
	{{-4, 2}, {-2, 3}, {0, 0}, {2, 1}},
	{{-4, 0}, {-4, 2}, {0, 0}, {0, 2}},
}
PLACES := [12]int{4, 4, 4, 4, 4, 4, 4, 2, 2, 1, 1, 1} // how many of its cells see different laws

shift :: #force_inline proc "contextless" (w: u32, x, y: int) -> u32 { // cell (a, b) gets cell (a + x, b + y)
	n := uint(x & 7)
	v := bits.rotate_left32(w, -8 * (y & 3))
	low := u32(0x01010101) * (1 << (8 - n) - 1)
	return v >> n & low | v << (8 - n) &~ low if n != 0 else v
}

count_broken :: proc "contextless" (w: u32, shapes: u32) -> (out: [32]u8) {
	sum: [6]u32
	for sh, k in SHAPES {
		if shapes >> uint(k) & 1 == 0 { continue }
		p := u32(0)
		for c in sh { p ~= shift(w, c.x, c.y) }
		for c, i in sh {
			if i >= PLACES[k] { break }
			carry := shift(p, -c.x, -c.y)
			for &b in sum { b, carry = b ~ carry, b & carry }
		}
	}
	for b, k in sum { for &v, i in out { v |= u8(b >> uint(i) & 1) << uint(k) } }
	return
}

Beat :: [2][36][2]i8 // differs, broken in the body: flip if broken in the sighting lies from..to

Job :: struct { plan: string, shapes: u32, seed, score, laws: int, beat: [4]Beat }

play :: proc(j: ^Job, sets: ^[3][LEVELS]Stream, hits: ^[3][LEVELS]int) -> (total: int) {
	for &set, di in sets { for st, l in set {
		body: u32
		n := 0
		for z, i in st.noise {
			s := z ~ WORDS[st.key[i]]
			if i % TICKS == 0 { body = s } else {
				q, p := count_broken(s, j.shapes), count_broken(body, j.shapes)
				for letter, k in j.plan {
					d, out := body ~ s, u32(0)
					for c in 0..<32 { r := j.beat[k][d >> uint(c) & 1][p[c]]; out |= u32(i8(q[c]) >= r[0] && i8(q[c]) <= r[1]) << uint(c) }
					if out == 0 { continue }
					if letter == 'b' { body ~= out; if k < len(j.plan) - 1 { p = count_broken(body, j.shapes) } } else { s ~= out; q = count_broken(s, j.shapes) }
				}
			}
			_, got := nearest(body)
			n += int(got == int(st.key[i]))
		}
		hits[di][l] = n
		total += n
	} }
	return
}

climb :: proc(j: ^Job) {
	h: [3][LEVELS]int
	for k in 0..<12 { if j.shapes >> uint(k) & 1 == 1 { j.laws += PLACES[k] } }
	m := j.laws
	first := true
	for c, k in j.plan {
		for p in 0..=m { j.beat[k][0][p], j.beat[k][1][p] = {36, i8(m)}, {36, i8(m)}; if c == 'b' && first { j.beat[k][1][p] = {0, i8(p)}; if p == m { j.beat[k][0][p] = {0, i8(m)} } } }
		if c == 'b' { first = false }
	}
	j.score = play(j, &learn, &h)
	s := u64(j.seed)
	for step in ([5]i8{i8(max(1, m / 6)), i8(max(1, m / 12)), 1, 1, 1}) {
		before := j.score
		for _ in 0..<len(j.plan) * 4 * (m + 1) {
			x := &j.beat[below(&s, len(j.plan))][below(&s, 2)][below(&s, m + 1)]
			e := below(&s, 2)
			for sign in ([2]i8{step, -step}) { for {
				was := x[e]
				v := was + sign
				if e == 0 && was == 36 { v = i8(m) if sign < 0 else 36 }
				if v < 0 || v > i8(m) || v == was { break }
				x[e] = v
				n := play(j, &learn, &h)
				if n <= j.score { x[e] = was; break }
				j.score = n
			} }
		}
		if step == 1 && j.score == before { break }
	}
}

main :: proc() {
	for &w, i in WORDS { w = u32(i); row := w; for k in 1..<4 { row = ((row << 1 | row >> 7) ~ row ~ (row >> 1 | row << 7)) & 255; w |= row << uint(8 * k) } }
	EP, _ := strconv.parse_int(os.args[1])
	for d, i in DWELLS { draw(u64(d) << 32 | 1, EP, d, &learn[i]); draw(u64(d) << 32 | 2, 30, d, &judge[i]) }
	args := os.args[2:]
	jobs := make([]Job, len(args) / 2)
	ts := make([]^thread.Thread, len(jobs))
	for &j, i in jobs { j.plan = args[2 * i]; v, _ := strconv.parse_int(args[2 * i + 1], 16); j.shapes = u32(v); j.seed = i; ts[i] = thread.create_and_start_with_poly_data(&j, climb) }
	for t in ts { thread.join(t) }
	for &j in jobs {
		h: [3][LEVELS]int
		fmt.printfln("%s shapes %03x laws per cell %d: search %d judged %d of %d", j.plan, j.shapes, j.laws, j.score, play(&j, &judge, &h), 30 * 3 * LEVELS * TICKS)
		for r in h { fmt.println("   ", r) }
		if j.laws <= 35 { for k in 0..<len(j.plan) { for d in 0..<2 { fmt.print("    beat", k, "differs", d, ":"); for r in j.beat[k][d][:j.laws + 1] { if r[0] > r[1] { fmt.print(" -") } else { fmt.printf(" %d..%d", r[0], r[1]) } }; fmt.println() } } }
	}
}
