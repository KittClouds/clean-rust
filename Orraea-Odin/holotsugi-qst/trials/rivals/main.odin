// Tunes the rivals on the streams on which the cell rule was found, and shows them on others.
package rivals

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

Kind :: enum { LATEST, COPIES_LATEST, CELLS, COPIES, V3, PACKED, BEATS, COPY_BEATS }

Cells :: struct { m: int, table: [800]i8 } // m strengths per cell; table[strength, differs, body broken, sighting broken] = new strength, negative = flipped

Setup :: struct {
	kind:          Kind,
	cells:         Cells,
	scale, window: int,
	plan:          string, // one letter a beat: b changes the body, s mends the sighting
	flip:          [8][50]bool, // for each beat: differs * 25 + body broken * 5 + sighting broken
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

NEED := [65]int{2, 3, 3, 3, 4, 4, 4, 5, 5, 5, 5, 6, 6, 6, 6, 7, 7, 7, 7, 8, 8, 8, 9, 9, 9, 10, 10, 10, 11, 11, 12, 12, 12, 13, 14, 14, 15, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 26, 28, 30, 32, 35, 38, 42, 46, 52, 59, 64, 64, 64, 64, 64, 64, 64, 64}

counts :: #force_inline proc "contextless" (w: u32) -> (n: [32]u8) {
	p := broken(w)
	for q in ([4]u32{p, bits.rotate_left32(p, 8), left(p), right(p)}) { for &v, i in n { v += u8(q >> uint(i) & 1) } }
	return
}

copies_counts :: #force_inline proc "contextless" (w: u32) -> (n: [32]u8) { // how many of the other three copies differ from this one
	for r in 1..<4 { q := w ~ bits.rotate_left32(w, r * 8); for &v, i in n { v += u8(q >> uint(i) & 1) } }
	return
}

majority :: proc "contextless" (w: u32) -> int {
	out := 0
	for i in 0..<uint(8) {
		n := pop(w >> i & 0x01010101)
		if n == 2 { return -1 }
		if n > 2 { out |= 1 << i }
	}
	return out
}

play :: proc(u: ^Setup, sets: ^[3][LEVELS]Stream, hits: ^[3][LEVELS]int) -> (total: int) {
	for &set, di in sets {
		for st, l in set {
			body: u32
			strength: [32]i8
			e: [256]int
			ans, ch, ev, level, seen: int
			n := 0
			for z, i in st.noise {
				key := int(st.key[i])
				fresh := i % TICKS == 0
				copies := u.kind == .COPY_BEATS || u.kind == .COPIES || u.kind == .COPIES_LATEST
				s := z ~ (u32(key) * 0x01010101 if copies else WORDS[key])
				got := -1
				switch u.kind {
				case .LATEST: _, got = nearest(s)
				case .COPIES_LATEST: got = majority(s)
				case .CELLS, .COPIES:
					if fresh { body = s; strength = 0 } else {
						p := copies_counts(body) if copies else counts(body)
						q := copies_counts(s) if copies else counts(s)
						d := body ~ s
						for c in 0..<32 {
							to := u.cells.table[((int(strength[c]) * 2 + int(d >> uint(c) & 1)) * 5 + int(p[c])) * 5 + int(q[c])]
							if to < 0 { body ~= 1 << uint(c); to = -1 - to }
							strength[c] = to
						}
					}
					if copies { got = majority(body) } else { _, got = nearest(body) }
				case .BEATS, .COPY_BEATS:
					if fresh { body = s } else {
						q := copies_counts(s) if copies else counts(s)
						p := copies_counts(body) if copies else counts(body)
						for letter, k in u.plan {
							d, out := body ~ s, u32(0)
							for c in 0..<32 { out |= u32(u.flip[k][(int(d >> uint(c) & 1) * 5 + int(p[c])) * 5 + int(q[c])]) << uint(c) }
							if out == 0 { continue }
							if letter == 'b' { body ~= out; p = copies_counts(body) if copies else counts(body) } else { s ~= out; q = copies_counts(s) if copies else counts(s) }
						}
					}
					if copies { got = majority(body) } else { _, got = nearest(body) }
				case .V3:
					if fresh { _, at := nearest(s); ans = max(at, -1 - at); e = 0; level = 9830; seen = 1; got = ans; break }
					own := pop(WORDS[ans] ~ s)
					w := u.window
					if seen < u.window { seen += 1; w = min(seen + 3, u.window) }
					level += (own * 2048 - level) / w
					top, at := 0, 0
					for &v, k in e { v = max(0, v + 2 * (own - pop(WORDS[k] ~ s))); if v > top { top, at = v, k } }
					need := NEED[clamp(level >> 9, 0, 64)] * u.scale >> 2
					if top > need {
						over := top - need
						for &v in e { v = max(0, v - over) }
						e[ans] = max(0, need - over)
						ans = at
						e[ans] = 0
					}
					got = ans
				case .PACKED: // answer, challenger, evidence, level: one byte each
					if fresh { _, at := nearest(s); ans = max(at, -1 - at); ch, ev, level = ans, 0, 38; got = ans; break }
					own := pop(WORDS[ans] ~ s)
					level += (own * 8 - level) / u.window // 256 = all wrong
					d, at := nearest(s)
					at = max(at, -1 - at)
					ev = max(0, ev + 2 * (own - pop(WORDS[ch] ~ s))) if ch != ans else 0
					if 2 * (own - d) > ev { ev, ch = 2 * (own - d), at }
					need := NEED[clamp(level >> 1, 0, 64)] * u.scale >> 2
					if ev > need { ev = max(0, 2 * need - ev); ans, ch = ch, ans }
					got = ans
				}
				n += int(got == key)
			}
			hits[di][l] = n
			total += n
		}
	}
	return
}

Job :: struct { u: Setup, seed, score: int }

climb_beats :: proc(j: ^Job) {
	h: [3][LEVELS]int
	main_beat := -1
	for c, k in j.u.plan { if c == 'b' && main_beat < 0 { main_beat = k } }
	for d in 0..<2 { for p in 0..<5 { for q in 0..<5 { j.u.flip[main_beat][(d * 5 + p) * 5 + q] = d == 1 && q <= 1 if j.u.kind == .COPY_BEATS else d == 1 && (q == 0 || p >= 2 && q <= p) || d == 0 && p == 4 } } }
	j.score = play(&j.u, &learn, &h)
	s := u64(j.seed)
	order: [400]int
	for &o, i in order { o = i }
	size := len(j.u.plan) * 50
	for _ in 0..<6 {
		before := j.score
		for i := size - 1; i > 0; i -= 1 { k := below(&s, i + 1); order[i], order[k] = order[k], order[i] }
		for i in order[:size] {
			x := &j.u.flip[i / 50][i % 50]
			x^ = !x^
			n := play(&j.u, &learn, &h)
			if n > j.score { j.score = n } else { x^ = !x^ }
		}
		if j.score == before { break }
	}
}

climb :: proc(j: ^Job) {
	h: [3][LEVELS]int
	m := j.u.cells.m
	copies := j.u.kind == .COPIES
	for k in 0..<m { for d in 0..<2 { for p in 0..<5 { for q in 0..<5 {
		flip := d == 1 && (q == 0 || p >= 2 && q <= p) || d == 0 && p == 4
		if copies { flip = d == 1 && q <= 1 }
		v := i8(k)
		if flip { v = -1 if k == 0 else i8(k - 1) } else if d == 0 && q <= 1 { v = i8(min(k + 1, m - 1)) }
		j.u.cells.table[((k * 2 + d) * 5 + p) * 5 + q] = v
	} } } }
	j.score = play(&j.u, &learn, &h)
	s := u64(j.seed)
	order: [800]int
	for &o, i in order { o = i }
	size := m * 50
	for _ in 0..<5 {
		before := j.score
		for i := size - 1; i > 0; i -= 1 { k := below(&s, i + 1); order[i], order[k] = order[k], order[i] }
		for i in order[:size] {
			for step in ([2]i8{-1, 1}) {
				for {
					was := j.u.cells.table[i]
					v := was + step
					if v < i8(-m) || v >= i8(m) { break }
					j.u.cells.table[i] = v
					n := play(&j.u, &learn, &h)
					if n <= j.score { j.u.cells.table[i] = was; break }
					j.score = n
				}
			}
		}
		if j.score == before { break }
	}
}

show :: proc(name: string, u: ^Setup, score: int) {
	h: [3][LEVELS]int
	t := play(u, &judge, &h)
	fmt.println(name, "scale", u.scale, "window", u.window, "search", score, "judged", t, "of", 30 * 3 * LEVELS * TICKS)
	for r in h { fmt.println("   ", r) }
}

main :: proc() {
	for &w, i in WORDS { w = u32(i); row := w; for k in 1..<4 { row = ((row << 1 | row >> 7) ~ row ~ (row >> 1 | row << 7)) & 255; w |= row << uint(8 * k) } }
	EP, _ := strconv.parse_int(os.args[1])
	for d, i in DWELLS { draw(u64(d) << 32 | 1, EP, d, &learn[i]); draw(u64(d) << 32 | 2, 30, d, &judge[i]) }
	if len(os.args) > 2 {
		plans := os.args[2:]
		jobs := make([]Job, len(plans))
		ts := make([]^thread.Thread, len(plans))
		for &j, i in jobs {
			j.seed = i
			j.u.plan = plans[i]
			j.u.kind = .BEATS
			if plans[i][0] == 'c' { j.u.kind = .COPY_BEATS; j.u.plan = plans[i][1:] }
			ts[i] = thread.create_and_start_with_poly_data(&j, climb_beats)
		}
		for t in ts { thread.join(t) }
		for &j, i in jobs {
			show(plans[i], &j.u, j.score)
			for f in j.u.flip[:len(j.u.plan)] { v := u64(0); for x, k in f { v |= u64(x) << uint(k) }; fmt.printf("%013x ", v) }
			fmt.println()
		}
		return
	}
	h: [3][LEVELS]int
	for k in ([2]Kind{.LATEST, .COPIES_LATEST}) { u := Setup{kind = k}; show(fmt.tprint(k), &u, play(&u, &learn, &h)) }
	for k in ([2]Kind{.V3, .PACKED}) {
		best: Setup; score := -1
		plain := Setup{kind = k, scale = 4, window = 24 if k == .V3 else 8}
		show(fmt.tprint(k, "constants of V3"), &plain, play(&plain, &learn, &h))
		for scale in ([7]int{3, 4, 5, 6, 7, 8, 10}) { for w in ([4]int{4, 8, 16, 24}) {
			u := Setup{kind = k, scale = scale, window = w}
			n := play(&u, &learn, &h)
			if n > score { best, score = u, n }
		} }
		show(fmt.tprint(k), &best, score)
	}
	jobs: [6]Job
	strengths := [6]int{1, 2, 1, 2, 4, 8}
	ts: [6]^thread.Thread
	for &j, i in jobs {
		j.seed = i
		j.u.kind = .COPIES if i < 2 else .CELLS
		j.u.cells.m = strengths[i]
		ts[i] = thread.create_and_start_with_poly_data(&j, climb)
	}
	for t in ts { thread.join(t) }
	for &j in jobs { show(fmt.tprint(j.u.kind, "strengths", j.u.cells.m), &j.u, j.score); fmt.println("   ", j.u.cells.table[:j.u.cells.m * 50]) }
}
