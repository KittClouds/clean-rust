package nemesis

import "core:math/bits"
import "core:simd"
import "core:sync"

// The rivals: straight-line programs on signed 8-bit numbers. Every lane keeps one register r, starting at zero. On each
// tick the program computes the next r from r and the lane's input x, and the lane with the strictly largest r is the
// answer. Eight bits are the point: a program is a function of (r, x) with a few thousand possible inputs, so two programs
// can be compared on all of them and nothing has to be sampled.

Op :: enum u8 {
	ADD, // saturating
	SUB, // saturating
	XOR,
	MIN,
	MAX,
	SAR1, // arithmetic shifts right
	SAR2,
	SAR3,
	SAR4,
}

MAX_STEPS :: 4

// Operand names: r, x, eight constants, then the results of earlier steps.
CONSTANTS := [8]i8{0, 1, 2, 4, 8, 16, 32, 64}
R :: 0
X :: 1
LEAVES :: 10

Step :: struct {
	op:   Op,
	a, b: u8,
}

Program :: struct {
	steps: [MAX_STEPS]Step,
	n:     int,
}

// Twelve bits a step, first step highest, the length above them all: shorter programs have smaller codes.
encode :: proc "contextless" (p: Program) -> (code: u64) {
	code = u64(p.n)
	for i in 0 ..< MAX_STEPS {
		s := p.steps[i] if i < p.n else {}
		code = code << 12 | u64(s.op) << 8 | u64(s.a) << 4 | u64(s.b)
	}
	return
}

decode :: proc "contextless" (code: u64) -> (p: Program, ok: bool) {
	n := code >> (12 * MAX_STEPS)
	if n < 1 || n > MAX_STEPS { return {}, false }
	p.n = int(n)
	for i in 0 ..< MAX_STEPS {
		w := code >> uint(12 * (MAX_STEPS - 1 - i)) & 0xFFF
		if i >= p.n {
			if w != 0 { return {}, false }
			continue
		}
		op, a, b := w >> 8, u8(w >> 4 & 15), u8(w & 15)
		if op > u64(max(Op)) || int(a) >= LEAVES + i || int(b) >= LEAVES + i { return {}, false }
		if Op(op) >= .SAR1 && b != 0 { return {}, false }
		p.steps[i] = {Op(op), a, b}
	}
	return p, true
}

Row :: #simd[32]i8

apply :: #force_inline proc "contextless" (op: Op, a, b: Row) -> Row {
	switch op {
	case .ADD:
		return simd.saturating_add(a, b)
	case .SUB:
		return simd.saturating_sub(a, b)
	case .XOR:
		return a ~ b
	case .MIN:
		return simd.min(a, b)
	case .MAX:
		return simd.max(a, b)
	case .SAR1:
		return sar(a, 1)
	case .SAR2:
		return sar(a, 2)
	case .SAR3:
		return sar(a, 3)
	case .SAR4:
		return sar(a, 4)
	}
	return a
}

// There is no byte shift in the processor: shift the unsigned bytes and put the sign back.
@(private)
sar :: #force_inline proc "contextless" (a: Row, $S: uint) -> Row {
	SIGN :: (#simd[32]u8)(0x80 >> S)
	u := simd.shr(transmute(#simd[32]u8)a, (#simd[32]u8)(S))
	return transmute(Row)((u ~ SIGN) - SIGN)
}

apply_one :: proc "contextless" (op: Op, a, b: i8) -> i8 { return simd.extract(apply(op, Row(a), Row(b)), 0) }

// ---- complete tables ----

MAX_INPUTS :: 17
MAX_ROWS :: MAX_INPUTS * 8
Table :: [MAX_ROWS]Row // for each input all 256 values of r, from -128

// What a lane may see on one tick.
Domain :: struct {
	inputs: [MAX_INPUTS]i8,
	n:      int,
}

leaf_table :: proc "contextless" (t: ^Table, d: ^Domain, leaf: int) {
	bytes := cast(^[MAX_ROWS * 32]i8)t
	for i in 0 ..< d.n {
		for v in 0 ..< 256 {
			bytes[i * 256 + v] = i8(v - 128) if leaf == R else d.inputs[i] if leaf == X else CONSTANTS[(leaf - 2) & 7]
		}
	}
}

@(private)
combine :: #force_inline proc "contextless" (op: Op, out, a, b: ^Table, rows: int) {
	#partial switch op {
	case .ADD:
		for i in 0 ..< rows { out[i] = apply(.ADD, a[i], b[i]) }
	case .SUB:
		for i in 0 ..< rows { out[i] = apply(.SUB, a[i], b[i]) }
	case .XOR:
		for i in 0 ..< rows { out[i] = apply(.XOR, a[i], b[i]) }
	case .MIN:
		for i in 0 ..< rows { out[i] = apply(.MIN, a[i], b[i]) }
	case .MAX:
		for i in 0 ..< rows { out[i] = apply(.MAX, a[i], b[i]) }
	case .SAR1:
		for i in 0 ..< rows { out[i] = apply(.SAR1, a[i], a[i]) }
	case .SAR2:
		for i in 0 ..< rows { out[i] = apply(.SAR2, a[i], a[i]) }
	case .SAR3:
		for i in 0 ..< rows { out[i] = apply(.SAR3, a[i], a[i]) }
	case .SAR4:
		for i in 0 ..< rows { out[i] = apply(.SAR4, a[i], a[i]) }
	}
}

// 64 bits over the whole table, never zero.
fingerprint :: proc "contextless" (t: ^Table, rows: int) -> u64 {
	w := cast(^[MAX_ROWS][4]u64)t
	h1, h2 := u64(0x9E37_79B9_7F4A_7C15), u64(0xD6E8_FEB8_6659_FD93)
	for i in 0 ..< rows {
		a, b := bits.mul_u64(w[i][0] ~ h1, w[i][1] ~ 0xA076_1D64_78BD_642F)
		c, d := bits.mul_u64(w[i][2] ~ h2, w[i][3] ~ 0xE703_7ED1_A0B4_28DB)
		h1, h2 = a ~ b ~ h2, c ~ d + h1
	}
	return mix(h1, h2) | 1
}

// ---- the census: every program up to a length, one representative for each function ----

Slot :: struct {
	print, code: u64,
}

// Open addressing; the length is a power of two. Many threads may add at once: what the table holds in the end does not
// depend on their order, because every function keeps its smallest code.
census_add :: proc "contextless" (slots: []Slot, print, code: u64) -> bool {
	mask := u64(len(slots) - 1)
	at := print >> 20 & mask
	for _ in 0 ..< len(slots) {
		s := &slots[at]
		held := sync.atomic_load_explicit(&s.print, .Relaxed)
		if held == 0 {
			was, ok := sync.atomic_compare_exchange_strong(&s.print, 0, print)
			held = print if ok else was
		}
		if held == print {
			old := sync.atomic_load_explicit(&s.code, .Relaxed)
			for old == 0 || code < old {
				was, ok := sync.atomic_compare_exchange_strong(&s.code, old, code)
				if ok { break }
				old = was
			}
			return true
		}
		at = (at + 1) & mask
	}
	return false
}

census_find :: proc "contextless" (slots: []Slot, print: u64) -> u64 {
	mask := u64(len(slots) - 1)
	for at := print >> 20 & mask; slots[at].print != 0; at = (at + 1) & mask {
		if slots[at].print == print { return slots[at].code }
	}
	return 0
}

Work :: struct {
	value: [LEAVES + MAX_STEPS]Table,
	print: [LEAVES + MAX_STEPS]u64,
	d:     Domain,
	p:     Program,
	slots: []Slot,
	tried: u64,
	full:  bool,
}

work_start :: proc "contextless" (w: ^Work, d: Domain, slots: []Slot) {
	w.d, w.slots = d, slots
	for leaf in 0 ..< LEAVES {
		leaf_table(&w.value[leaf], &w.d, leaf)
		w.print[leaf] = fingerprint(&w.value[leaf], d.n * 8)
	}
}

// The first two steps name a unit of work, so that threads can share a census.
UNITS_PER_STEP :: 9 * 16 * 16

// Walks every program of exactly n steps whose first step has this number. Left out, because a shorter or an equal
// program covers them: steps that repeat a value at hand, results nobody uses, and the second order of two steps that do
// not depend on each other or of two operands that may be swapped.
census_unit :: proc "contextless" (w: ^Work, n: int, first: int) {
	w.p.n = n
	step := Step{Op(first >> 8), u8(first >> 4 & 15), u8(first & 15)}
	if !step_allowed(step, LEAVES) { return }
	walk(w, 0, step, 0)
}

@(private)
step_allowed :: proc "contextless" (s: Step, values: int) -> bool {
	if int(s.a) >= values || int(s.b) >= values { return false }
	switch s.op {
	case .ADD:
		return s.a <= s.b
	case .XOR, .MIN, .MAX:
		return s.a < s.b
	case .SUB:
		return s.a != s.b
	case .SAR1, .SAR2, .SAR3, .SAR4:
		return s.b == 0
	}
	return false
}

@(private)
walk :: proc "contextless" (w: ^Work, i: int, s: Step, unused: u32) {
	at := LEAVES + i
	w.p.steps[i] = s
	uses := u32(1) << s.a
	if s.op < .SAR1 { uses |= 1 << s.b }
	rows := w.d.n * 8
	left := w.p.n - 1 - i // steps to come
	open := unused &~ uses
	if int(bits.count_ones(open)) > left { return } // each later step can join at most one more loose result
	combine(s.op, &w.value[at], &w.value[s.a], &w.value[s.b], rows)
	print := fingerprint(&w.value[at], rows)
	for p in w.print[:at] { if p == print { return } }
	if left == 0 {
		w.tried += 1
		if !census_add(w.slots, print, encode(w.p)) { w.full = true }
		return
	}
	w.print[at] = print
	open |= 1 << uint(at)
	for op in Op {
		for a in u8(0) ..= u8(at) {
			for b in u8(0) ..= u8(at) {
				next := Step{op, a, b}
				if op >= .SAR1 && b != 0 { break }
				if !step_allowed(next, at + 1) { continue }
				if int(a) != at && int(b) != at { // independent of this one: only in rising order
					if left == 1 { continue } // this result would stay loose
					if step_number(next) <= step_number(s) { continue }
				}
				walk(w, i + 1, next, open)
			}
		}
	}
}

@(private)
step_number :: #force_inline proc "contextless" (s: Step) -> int { return int(s.op) << 8 | int(s.a) << 4 | int(s.b) }

mix :: proc "contextless" (h, word: u64) -> u64 {
	z := (h ~ word) * 0x9E37_79B9_7F4A_7C15
	z = (z ~ (z >> 32)) * 0xD6E8_FEB8_6659_FD93
	return bits.rotate_left64(z ~ (z >> 29), 23) + 0x632B_E59B_D9B4_E019
}

// ---- from functions to machines ----

// Only the states that can be reached from zero matter, and of those only their order, because the answer is whichever
// lane is largest. So the reachable states are renamed by rank; programs that then have the same table always give the
// same answers. Returns 64 bits over that table and the number of states.
machine_print :: proc "contextless" (t: ^Table, d: ^Domain) -> (print: u64, states: int) {
	table := cast(^[MAX_INPUTS][256]i8)t
	seen: [256]bool
	queue: [256]u8 = ---
	seen[128], queue[0], states = true, 128, 1
	for at := 0; at < states; at += 1 {
		for i in 0 ..< d.n {
			to := u8(int(table[i][queue[at]]) + 128)
			if !seen[to] {
				seen[to] = true
				queue[states & 255] = to
				states += 1
			}
		}
	}
	rank: [256]u8 = ---
	n := u8(0)
	for s, v in seen {
		rank[v] = n
		n += u8(s)
	}
	h := mix(u64(states), u64(rank[128]))
	word, filled := u64(0), 0
	for s, v in seen {
		if !s { continue }
		for i in 0 ..< d.n {
			word = word << 8 | u64(rank[u8(int(table[i][v]) + 128)])
			filled += 1
			if filled & 7 == 0 { h = mix(h, word) }
		}
	}
	return mix(h, word) | 1, states
}

// Table of a whole program; the work must have been started for its domain.
program_table :: proc "contextless" (w: ^Work, p: Program) -> ^Table {
	for i in 0 ..< p.n { combine(p.steps[i].op, &w.value[LEAVES + i], &w.value[p.steps[i].a], &w.value[p.steps[i].b], w.d.n * 8) }
	return &w.value[LEAVES + p.n - 1]
}
