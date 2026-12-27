package blastema

import nm "../../nemesis/src"
import "core:simd"

// A job is a straight-line program in Nemesis' language on signed 8-bit numbers: the next r of a lane from its r and its
// input x. Operands: r, x, eight constants, the two moods, then the results of earlier steps.
TASTE :: 10
TRUST :: 11
LEAVES :: 12
MAX_STEPS :: 12
MAX_JOBS :: 4
CUTS :: 7 // so there are eight steps of each mood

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
	fate:         [CUTS + 1][CUTS + 1]u8, // which job at which moods
	blank:        bool, // forget r when the job changes
}

// Sixteen lanes of one tissue. The moods and the job are common to all lanes, r is not.
Tissue :: struct {
	r:           [LANES]i8,
	taste:       i32, // how much all lanes see together, in 256ths: 8 in a clean world, more the more the world lies
	trust:       i32, // how much the world confirms the last answer, in 256ths: 0 to 8
	job, answer: u8,
}

tissue_start :: proc "contextless" () -> Tissue { return {taste = 12 * 256, trust = 5 * 256, job = 255} }

step_of :: #force_inline proc "contextless" (cuts: ^[CUTS]i32, v: i32) -> (n: int) {
	for c in cuts { n += int(v >= c) }
	return
}

// The moods as a program may read them.
taste_byte :: #force_inline proc "contextless" (v: i32) -> i8 { return i8(clamp((v - 2048) >> 6, 0, 127)) }
trust_byte :: #force_inline proc "contextless" (v: i32) -> i8 { return i8(clamp(v >> 4, 0, 127)) }

// One tick: feel, take the job for these moods, work, answer. Nothing here knows the key or the habitat. The answer is the
// first lane with the largest r; `sole` is false if it shares that place, which counts as wrong, as in Nemesis.
tissue_step :: proc "contextless" (g: ^Genome, t: ^Tissue, x: ^[LANES]i8) -> (answer: u8, sole: bool) {
	sum := i32(0)
	for v in x { sum += i32(v) }
	t.taste += (sum * 256 - t.taste) >> g.slow
	t.trust += (i32(x[t.answer]) * 256 - t.trust) >> g.slow
	job := g.fate[step_of(&g.taste, t.taste)][step_of(&g.trust, t.trust)] & (MAX_JOBS - 1)
	if g.blank && job != t.job { t.r = 0 }
	t.job = job
	top := i8(-128)
	for &r, i in t.r {
		r = job_step(&g.jobs[job], r, x[i], taste_byte(t.taste), trust_byte(t.trust))
		if r > top { answer, top, sole = u8(i), r, true } else if r == top { sole = false }
	}
	if top == -128 { answer, sole = 0, false }
	t.answer = answer
	return
}

job_step :: proc "contextless" (j: ^Job, r, x, taste, trust: i8) -> i8 {
	v: [LEAVES + MAX_STEPS]i8
	v[nm.R], v[nm.X], v[TASTE], v[TRUST] = r, x, taste, trust
	for c, i in nm.CONSTANTS { v[2 + i] = c }
	for i in 0 ..< j.n {
		s := j.steps[i]
		v[LEAVES + i] = nm.apply_one(s.op, v[s.a], v[s.b])
	}
	return v[LEAVES + j.n - 1]
}

genome_valid :: proc "contextless" (g: ^Genome) -> bool {
	if g.n < 1 || g.n > MAX_JOBS || g.slow < 1 || g.slow > 12 { return false }
	for &j in g.jobs[:g.n] {
		if j.n < 1 || j.n > MAX_STEPS { return false }
		for i in 0 ..< j.n { s := j.steps[i]; if s.op > max(nm.Op) || int(s.a) >= LEAVES + i || int(s.b) >= LEAVES + i { return false } }
	}
	for row in g.fate { for f in row { if int(f) >= g.n { return false } } }
	for i in 1 ..< CUTS { if g.taste[i] < g.taste[i - 1] || g.trust[i] < g.trust[i - 1] { return false } }
	return true
}

// ---- 32 lives at once ----

Row :: nm.Row
Wide :: #simd[SIDE]i32

Herd :: struct {
	x:   [LIFE][LANES]Row,
	key: [LIFE]Row,
}

herd_put :: proc "contextless" (h: ^Herd, e: int, l: ^Life) {
	x := cast(^[LIFE][LANES][SIDE]i8)&h.x
	key := cast(^[LIFE][SIDE]i8)&h.key
	for t in 0 ..< LIFE {
		for v, i in l.x[t] { x[t][i][e] = v }
		key[t][e] = i8(l.key[t])
	}
}

// The same cell as `tissue_step`, 32 lives side by side; the tests hold the two to equal answers. Hits, and for each life
// if `each` is given; -1 as soon as more than `spare` answers are wrong.
herd_run :: proc "contextless" (g: ^Genome, h: ^Herd, each: ^[SIDE]i32 = nil, spare := max(int)) -> (hits: int) {
	v: [LEAVES + MAX_STEPS][LANES]Row = ---
	for c, i in nm.CONSTANTS { v[2 + i] = Row(c) }
	v[TASTE], v[TRUST] = Row(0), Row(0)
	r: [LANES]Row
	seen_by_answer: Row
	answer := Row(0)
	taste, trust := Wide(12 * 256), Wide(5 * 256)
	mood := g.n > 1
	for &j in g.jobs[:g.n] { for s in ([MAX_STEPS]nm.Step)(j.steps) { mood ||= s.a == TASTE || s.a == TRUST || s.b == TASTE || s.b == TRUST } }
	job, was: [SIDE]u8
	was = 255
	for t in 0 ..< LIFE {
		x := &h.x[t]
		if mood {
			sum: #simd[SIDE]u8
			seen_by_answer = 0
			for row, l in x {
				sum += transmute(#simd[SIDE]u8)row
				seen_by_answer |= row & transmute(Row)simd.lanes_eq(answer, Row(i8(l)))
			}
			slow := (#simd[SIDE]u32)(u32(g.slow))
			taste += simd.shr(Wide(sum) * Wide(256) - taste, slow)
			trust += simd.shr(Wide(seen_by_answer) * Wide(256) - trust, slow)
			a, b: #simd[SIDE]i32
			for c in g.taste { a -= transmute(Wide)simd.lanes_ge(taste, Wide(c)) }
			for c in g.trust { b -= transmute(Wide)simd.lanes_ge(trust, Wide(c)) }
			at := simd.to_array(a * Wide(CUTS + 1) + b)
			table := cast(^[(CUTS + 1) * (CUTS + 1)]u8)&g.fate
			for &f, e in job { f = table[at[e]] }
			v[TASTE] = Row(simd.clamp(simd.shr(taste - Wide(2048), (#simd[SIDE]u32)(6)), Wide(0), Wide(127)))
			v[TRUST] = Row(simd.clamp(simd.shr(trust, (#simd[SIDE]u32)(4)), Wide(0), Wide(127)))
		}
		jobs := transmute(Row)job
		if g.blank {
			same := transmute(Row)simd.lanes_eq(jobs, transmute(Row)was)
			for &q in r { q &= same }
			was = job
		}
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
		hit := sole & transmute(Row)simd.lanes_eq(answer, h.key[t])
		hits -= int(simd.reduce_add_pairs(Wide(hit)))
		if each != nil { for q, e in simd.to_array(hit) { each[e] -= i32(q) } }
		if (t + 1) * SIDE - hits > spare { return -1 }
	}
	return
}
