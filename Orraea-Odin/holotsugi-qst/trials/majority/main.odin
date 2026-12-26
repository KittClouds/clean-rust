// The rule without constants: a cell follows what it sees if that breaks no more laws than the body does here. Tried with every choice
// of shapes, and with cells that also remember how sure they are.
package majority

import "core:fmt"
import "core:math/bits"
import "core:os"
import "core:slice"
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


// A cell follows a sighting that differs if it breaks at most `slack` more laws than the body does here. With levels a cell also remembers
// how sure it is, and a cell without a broken law in the body is curious: it accepts up to `curious` broken ones. Every level counts for g laws, and a sighting that breaks at most `trust` laws moves it by one.
Job :: struct { shapes: u32, curious, slack, levels, g, trust, rests: int, table: bool, f: [36]i8, laws, score: int, heals: [7]int, tried: [7]int }

laws_of :: proc(shapes: u32) -> (n: int) { for k in 0..<12 { if shapes >> uint(k) & 1 == 1 { n += PLACES[k] } }; return }

step :: #force_inline proc "contextless" (j: ^Job, body: ^u32, sure: ^[32]u8, s: u32, q: ^[32]u8) {
	p := count_broken(body^, j.shapes)
	d, out := body^ ~ s, u32(0)
	for c in 0..<32 {
		differs := d >> uint(c) & 1 == 1
		if differs && int(q[c]) + j.g * int(sure[c]) <= (int(j.f[p[c]]) if j.table else j.curious if p[c] == 0 else int(p[c]) + j.slack) { out |= 1 << uint(c); continue }
		if j.levels > 1 && int(q[c]) <= j.trust { sure[c] = min(u8(j.levels - 1), sure[c] + 1) if !differs else max(sure[c], 1) - 1 }
	}
	body^ ~= out
	for _ in 0..<j.rests {
		p = count_broken(body^, j.shapes)
		for v, c in p { if 2 * int(v) > j.laws { body^ ~= 1 << uint(c) } }
	}
}

play :: proc(j: ^Job, sets: ^[3][LEVELS]Stream, hits: ^[3][LEVELS]int) -> (total: int) {
	for &set, di in sets { for st, l in set {
		body: u32
		sure: [32]u8
		n := 0
		for z, i in st.noise {
			s := z ~ WORDS[st.key[i]]
			q := count_broken(s, j.shapes)
			if i % TICKS == 0 { body, sure = s, 0 } else { step(j, &body, &sure, s, &q) }
			_, got := nearest(body)
			n += int(got == int(st.key[i]))
		}
		hits[di][l] = n
		total += n
	} }
	return
}

rest :: proc "contextless" (j: ^Job, start: u32) -> bool { // nothing to see: the body looks at itself
	w := start
	for _ in 0..<20 {
		if w == 0 { return true }
		p := count_broken(w, j.shapes)
		out := u32(0)
		for v, c in p { out |= u32(2 * int(v) > j.laws) << uint(c) }
		if out == 0 { return false }
		w ~= out
	}
	return false
}

heal :: proc(j: ^Job) {
	for n in 1..=5 { // every set of n wrong cells that includes cell 0; the sheet looks the same from every cell
		set := u32(1) << uint(n) - 1
		for {
			if set & 1 == 1 { j.tried[n] += 1; j.heals[n] += int(rest(j, set)) }
			low := set & -set
			up := u64(set) + u64(low)
			if up >> 32 != 0 { break }
			set = u32(up) | (set ~ u32(up)) >> 2 >> uint(bits.count_trailing_zeros(low))
		}
	}
}

climb :: proc(j: ^Job) {
	h: [3][LEVELS]int
	j.laws = laws_of(j.shapes)
	for &x, p in j.f { x = i8(p) }
	j.f[0] = i8(j.curious)
	j.table = true
	j.score = play(j, &learn, &h)
	for _ in 0..<6 {
		before := j.score
		for p in 0..=j.laws { for sign in ([2]i8{1, -1}) { for {
			was := j.f[p]
			j.f[p] += sign
			n := play(j, &learn, &h) if j.f[p] >= -1 && int(j.f[p]) <= j.laws + 12 else 0
			if n <= j.score { j.f[p] = was; break }
			j.score = n
		} } }
		if j.score == before { break }
	}
}

Pool :: struct { jobs: []Job, from, by: int, climb: bool }
run :: proc(p: ^Pool) {
	h: [3][LEVELS]int
	for i := p.from; i < len(p.jobs); i += p.by { if p.climb { climb(&p.jobs[i]); continue }; p.jobs[i].laws = laws_of(p.jobs[i].shapes); p.jobs[i].score = play(&p.jobs[i], &learn, &h) }
}
all :: proc(jobs: []Job, climbs := false) {
	pools: [8]Pool
	ts: [8]^thread.Thread
	for &p, i in pools { p = {jobs, i, 8, climbs}; ts[i] = thread.create_and_start_with_poly_data(&p, run) }
	for t in ts { thread.join(t) }
}
show :: proc(j: ^Job, name: string) {
	h: [3][LEVELS]int
	heal(j)
	fmt.printfln("%s shapes %03x laws %d curious %d slack %d levels %d g %d trust %d rests %d: search %d judged %d, heals %v of %v", name, j.shapes, j.laws, j.curious, j.slack, j.levels, j.g, j.trust, j.rests, j.score, play(j, &judge, &h), j.heals[1:6], j.tried[1:6])
	for r in h { fmt.println("   ", r) }
	if j.table { fmt.println("    f", j.f[:j.laws + 1]) }
}

main :: proc() {
	for &w, i in WORDS { w = u32(i); row := w; for k in 1..<4 { row = ((row << 1 | row >> 7) ~ row ~ (row >> 1 | row << 7)) & 255; w |= row << uint(8 * k) } }
	EP, _ := strconv.parse_int(os.args[1])
	for d, i in DWELLS { draw(u64(d) << 32 | 1, EP, d, &learn[i]); draw(u64(d) << 32 | 2, 30, d, &judge[i]) }
	jobs := make([dynamic]Job)
	for shapes in u32(1)..=4095 { m := laws_of(shapes); for c in 0..=m / 2 { if c % 2 == 0 || m < 14 { append(&jobs, Job{shapes = shapes, curious = c, levels = 1}) } } }
	all(jobs[:])
	for m in 1..=35 {
		best := -1
		for j, i in jobs { if j.laws == m && (best < 0 || j.score > jobs[best].score) { best = i } }
		if best >= 0 { fmt.printf("m=%d shapes %03x curious %d: %d; ", m, jobs[best].shapes, jobs[best].curious, jobs[best].score) }
	}
	fmt.println()
	for shapes in ([4]u32{1, 3, 0x7f, 0xfff}) {
		best := -1
		for j, i in jobs { if j.shapes == shapes && (best < 0 || j.score > jobs[best].score) { best = i } }
		show(&jobs[best], "curious")
	}
	slice.sort_by(jobs[:], proc(a, b: Job) -> bool { return a.score > b.score })
	pick := make([dynamic]Job)
	with_t := 0
	for j in jobs { if len(pick) < 40 || j.shapes & 1 == 1 && with_t < 16 { append(&pick, j); with_t += int(j.shapes & 1) } }
	all(pick[:], true)
	slice.sort_by(pick[:], proc(a, b: Job) -> bool { return a.score > b.score })
	for i in 0..<4 { show(&pick[i], "climbed") }
	n := 0
	for &j in pick { if j.shapes & 1 == 1 && n < 3 { show(&j, "climbed with T"); n += 1 } }
}
