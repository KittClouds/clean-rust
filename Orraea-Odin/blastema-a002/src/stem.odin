package blastema

import nm "../../nemesis/src"
import "core:simd"

// A job is a straight-line program in Nemesis' language on signed 8-bit numbers: the next r of a lane from its r and its
// input x. Operands: r, x, eight constants, the three feelings, then the results of earlier steps.
TASTE :: 10
TRUST :: 11
NEWS :: 12
LEAVES :: 13
MAX_STEPS :: 12
MAX_JOBS :: 4
CUTS :: 7 // so there are eight steps of taste and of trust
NEWS_CUTS :: 3 // and four of news

// What the third feeling listens to.
Third :: enum u8 {
	NONE,
	STRANGER, // the lane that was loudest on the last tick, apart from the answer
	FAKE, // always the lane five places after the answer: the same machinery, nothing to hear
	TOLD, // a cheat, for scale: the ticks a key stays in this world
	MOVED, // its own answers: how often they have gone to a new lane and stayed there
}
HOLD :: 4 // ticks a new answer must hold to count as a move
MOVE :: 32 * 256 // what one move adds to the feeling, before it fades

Job :: struct {
	steps: [MAX_STEPS]nm.Step,
	n:     int,
}

// What a cell carries from birth. All jobs are there all the time; one of them is switched on.
Genome :: struct {
	jobs:         [MAX_JOBS]Job,
	n:            int,
	slow:         uint, // a mood forgets one part in 2^slow on each tick
	taste, trust: [CUTS]i32, // where the steps of the moods begin, rising
	third:        Third,
	news_slow:    uint,
	news:         [NEWS_CUTS]i32,
	fate:         [CUTS + 1][CUTS + 1][NEWS_CUTS + 1]u8, // which job at which feelings
}

// Sixteen lanes of one tissue. The moods and the job are common to all lanes, r is not.
Tissue :: struct {
	r:           [LANES]i8,
	taste:       i32, // how much all lanes see together, in 256ths: 8 in a clean world, more the more the world lies
	trust:       i32, // how much the world confirms the last answer, in 256ths: 0 to 8
	news:        i32, // the third feeling, in 256ths
	job, answer: u8,
	stranger:    u8,
	home, guest: u8, // the lane the answers live in, and the one that may become it
	held:        u8, // ticks in a row that the guest has been the answer
}

tissue_start :: proc "contextless" () -> Tissue { return {taste = 12 * 256, trust = 5 * 256, job = 255} }

step_of :: #force_inline proc "contextless" (cuts: []i32, v: i32) -> (n: int) {
	for c in cuts { n += int(v >= c) }
	return
}

// The moods as a program may read them.
taste_byte :: #force_inline proc "contextless" (v: i32) -> i8 { return i8(clamp((v - 2048) >> 6, 0, 127)) }
news_byte :: trust_byte
trust_byte :: #force_inline proc "contextless" (v: i32) -> i8 { return i8(clamp(v >> 4, 0, 127)) }

// One tick: feel, take the job for these moods, work, answer. Nothing here knows the key or the habitat. The answer is the
// first lane with the largest r; `sole` is false if it shares that place, which counts as wrong, as in Nemesis.
tissue_step :: proc "contextless" (g: ^Genome, t: ^Tissue, x: ^[LANES]i8, pace: u8 = 0) -> (answer: u8, sole: bool) {
	sum := i32(0)
	for v in x { sum += i32(v) }
	t.taste += (sum * 256 - t.taste) >> g.slow
	t.trust += (i32(x[t.answer]) * 256 - t.trust) >> g.slow
	switch g.third {
	case .NONE, .MOVED:
	case .STRANGER, .FAKE:
		t.news += (max(0, i32(x[t.stranger]) - i32(x[t.answer])) * 256 - t.news) >> g.news_slow
	case .TOLD:
		t.news = i32(pace) * 8
	}
	job := g.fate[step_of(g.taste[:], t.taste)][step_of(g.trust[:], t.trust)][step_of(g.news[:], t.news)] & (MAX_JOBS - 1)
	t.job = job
	top := i8(-128)
	for &r, i in t.r {
		r = job_step(&g.jobs[job], r, x[i], taste_byte(t.taste), trust_byte(t.trust), news_byte(t.news))
		if r > top { answer, top, sole = u8(i), r, true } else if r == top { sole = false }
	}
	if top == -128 { answer, sole = 0, false }
	t.answer = answer
	#partial switch g.third {
	case .STRANGER:
		loud := i8(-1)
		for v, i in x { if u8(i) != answer && v > loud { loud, t.stranger = v, u8(i) } }
	case .FAKE:
		t.stranger = (answer + 5) & (LANES - 1)
	case .MOVED:
		if answer == t.home {
			t.held = 0
		} else if answer == t.guest {
			t.held += 1
		} else {
			t.guest, t.held = answer, 1
		}
		moved := t.held == HOLD
		if moved { t.home, t.held = answer, 0 }
		t.news += (i32(moved) * MOVE - t.news) >> g.news_slow
	}
	return
}

job_step :: proc "contextless" (j: ^Job, r, x, taste, trust, news: i8) -> i8 {
	v: [LEAVES + MAX_STEPS]i8
	v[nm.R], v[nm.X], v[TASTE], v[TRUST], v[NEWS] = r, x, taste, trust, news
	for c, i in nm.CONSTANTS { v[2 + i] = c }
	for i in 0 ..< j.n {
		s := j.steps[i]
		v[LEAVES + i] = nm.apply_one(s.op, v[s.a], v[s.b])
	}
	return v[LEAVES + j.n - 1]
}

genome_valid :: proc "contextless" (g: ^Genome) -> bool {
	if g.n < 1 || g.n > MAX_JOBS || g.slow < 1 || g.slow > 12 || g.third > max(Third) || g.news_slow < 1 || g.news_slow > 12 { return false }
	for &j in g.jobs[:g.n] {
		if j.n < 1 || j.n > MAX_STEPS { return false }
		for i in 0 ..< j.n { s := j.steps[i]; if s.op > max(nm.Op) || int(s.a) >= LEAVES + i || int(s.b) >= LEAVES + i { return false } }
	}
	for plane in g.fate { for row in plane { for f in row { if int(f) >= g.n { return false } } } }
	for i in 1 ..< CUTS { if g.taste[i] < g.taste[i - 1] || g.trust[i] < g.trust[i - 1] { return false } }
	for i in 1 ..< NEWS_CUTS { if g.news[i] < g.news[i - 1] { return false } }
	return true
}

// ---- 32 lives at once ----

Row :: nm.Row
Wide :: #simd[SIDE]i32

Herd :: struct {
	x:    [LIFE][LANES]Row,
	key:  [LIFE]Row,
	pace: [LIFE]#simd[SIDE]u8,
}

herd_put :: proc "contextless" (h: ^Herd, e: int, l: ^Life) {
	x := cast(^[LIFE][LANES][SIDE]i8)&h.x
	key := cast(^[LIFE][SIDE]i8)&h.key
	pace := cast(^[LIFE][SIDE]u8)&h.pace
	for t in 0 ..< LIFE {
		for v, i in l.x[t] { x[t][i][e] = v }
		key[t][e] = i8(l.key[t])
		pace[t][e] = l.pace[t]
	}
}

// The same cell as `tissue_step`, 32 lives side by side; the tests hold the two to equal answers. Hits, and for each life
// if `each` is given; -1 as soon as more than `spare` answers are wrong.
herd_run :: proc "contextless" (g: ^Genome, h: ^Herd, each: ^[SIDE]i32 = nil, spare := max(int)) -> (hits: int) {
	v: [LEAVES + MAX_STEPS][LANES]Row = ---
	for c, i in nm.CONSTANTS { v[2 + i] = Row(c) }
	v[TASTE], v[TRUST], v[NEWS] = Row(0), Row(0), Row(0)
	r: [LANES]Row
	seen_by_answer, seen_by_stranger, stranger: Row
	home, guest, held: Row
	answer := Row(0)
	taste, trust, news := Wide(12 * 256), Wide(5 * 256), Wide(0)
	mood := g.n > 1
	for &j in g.jobs[:g.n] { for s in ([MAX_STEPS]nm.Step)(j.steps) { mood ||= s.a >= TASTE && s.a <= NEWS || s.b >= TASTE && s.b <= NEWS } }
	job: [SIDE]u8
	for t in 0 ..< LIFE {
		x := &h.x[t]
		if mood {
			sum: #simd[SIDE]u8
			seen_by_answer, seen_by_stranger = 0, 0
			for row, l in x {
				sum += transmute(#simd[SIDE]u8)row
				seen_by_answer |= row & transmute(Row)simd.lanes_eq(answer, Row(i8(l)))
				seen_by_stranger |= row & transmute(Row)simd.lanes_eq(stranger, Row(i8(l)))
			}
			slow := (#simd[SIDE]u32)(u32(g.slow))
			taste += simd.shr(Wide(sum) * Wide(256) - taste, slow)
			trust += simd.shr(Wide(seen_by_answer) * Wide(256) - trust, slow)
			switch g.third {
			case .NONE, .MOVED:
			case .STRANGER, .FAKE:
				news += simd.shr(Wide(simd.max(seen_by_stranger - seen_by_answer, Row(0))) * Wide(256) - news, (#simd[SIDE]u32)(u32(g.news_slow)))
			case .TOLD:
				news = Wide(h.pace[t]) * Wide(8)
			}
			a, b, c3: Wide
			for c in g.news { c3 -= transmute(Wide)simd.lanes_ge(news, Wide(c)) }
			for c in g.taste { a -= transmute(Wide)simd.lanes_ge(taste, Wide(c)) }
			for c in g.trust { b -= transmute(Wide)simd.lanes_ge(trust, Wide(c)) }
			at := simd.to_array((a * Wide(CUTS + 1) + b) * Wide(NEWS_CUTS + 1) + c3)
			table := cast(^[(CUTS + 1) * (CUTS + 1) * (NEWS_CUTS + 1)]u8)&g.fate
			for &f, e in job { f = table[at[e]] }
			v[TASTE] = Row(simd.clamp(simd.shr(taste - Wide(2048), (#simd[SIDE]u32)(6)), Wide(0), Wide(127)))
			v[TRUST] = Row(simd.clamp(simd.shr(trust, (#simd[SIDE]u32)(4)), Wide(0), Wide(127)))
			v[NEWS] = Row(simd.clamp(simd.shr(news, (#simd[SIDE]u32)(4)), Wide(0), Wide(127)))
		}
		jobs := transmute(Row)job
		v[nm.R], v[nm.X] = r, x^
		for k in 0 ..< g.n {
			on := transmute(Row)simd.lanes_eq(jobs, Row(i8(k)))
			if simd.reduce_or(on) == 0 { continue }
			j := &g.jobs[k]
			for i in 0 ..< j.n {
				s := j.steps[i]
				o, a, c := &v[LEAVES + i], &v[s.a], &v[s.b]
				switch s.op {
				case .ADD: for &q, l in o { q = nm.apply(.ADD, a[l], c[l]) }
				case .SUB: for &q, l in o { q = nm.apply(.SUB, a[l], c[l]) }
				case .XOR: for &q, l in o { q = nm.apply(.XOR, a[l], c[l]) }
				case .MIN: for &q, l in o { q = nm.apply(.MIN, a[l], c[l]) }
				case .MAX: for &q, l in o { q = nm.apply(.MAX, a[l], c[l]) }
				case .SAR1: for &q, l in o { q = nm.apply(.SAR1, a[l], a[l]) }
				case .SAR2: for &q, l in o { q = nm.apply(.SAR2, a[l], a[l]) }
				case .SAR3: for &q, l in o { q = nm.apply(.SAR3, a[l], a[l]) }
				case .SAR4: for &q, l in o { q = nm.apply(.SAR4, a[l], a[l]) }
				}
			}
			for &q, l in r { q = (q &~ on) | (v[LEAVES + j.n - 1][l] & on) }
		}
		top, sole := Row(-128), Row(0)
		answer = Row(0)
		for q, l in r {
			more := transmute(Row)simd.lanes_gt(q, top)
			sole = (sole &~ transmute(Row)simd.lanes_eq(q, top)) | more
			answer = (answer &~ more) | (Row(i8(l)) & more)
			top = simd.max(top, q)
		}
		if mood && g.third == .FAKE { stranger = (answer + Row(5)) & Row(LANES - 1) }
		if mood && g.third == .MOVED {
			at_home := transmute(Row)simd.lanes_eq(answer, home)
			same := transmute(Row)simd.lanes_eq(answer, guest)
			held = ((held & same) + Row(1)) &~ at_home
			guest = (guest & at_home) | (answer &~ at_home)
			moved := transmute(Row)simd.lanes_eq(held, Row(HOLD))
			home = (home &~ moved) | (answer & moved)
			held &~= moved
			news += simd.shr((Wide(moved) & Wide(MOVE)) - news, (#simd[SIDE]u32)(u32(g.news_slow)))
		}
		if mood && g.third == .STRANGER {
			loud := Row(-1)
			for row, l in x {
				more := transmute(Row)simd.lanes_gt(row, loud) &~ transmute(Row)simd.lanes_eq(answer, Row(i8(l)))
				stranger = (stranger &~ more) | (Row(i8(l)) & more)
				loud = (loud &~ more) | (row & more)
			}
		}
		hit := sole & transmute(Row)simd.lanes_eq(answer, h.key[t])
		hits -= int(simd.reduce_add_pairs(Wide(hit)))
		if each != nil { for q, e in simd.to_array(hit) { each[e] -= i32(q) } }
		if (t + 1) * SIDE - hits > spare { return -1 }
	}
	return
}
