package dioscuri

import mi "../../mimesis/src"
import "core:math/bits"

// One of our functions as a box for Mimesis: the numbers side by side on at most 64 wires, in the order that the print chose.
Inside :: struct {
	f:     ^Fn,
	level: int,
	at:    [8]int, // which column
	order: [8]u8,
	wide:  [8]u8, // wires of each answer; those above only repeat the sign or are dark, so 8 wires of a count are the same as 64
	sign:  u64,
}

// The largest level at which the function fits into 64 wires, or -1.
box_level :: proc "contextless" (f: ^Fn) -> int {
	outs := 0
	for b in f.outs[:f.m] {outs += int(b)}
	if outs > 64 {return -1}
	wires :: proc "contextless" (f: ^Fn, level: int) -> (n: int) {
		for a in f.args[:f.n] {n += 1 if a.bits == 1 else int(a.bits if level == OWN else LEVELS[level].bits)}
		return
	}
	for level := OWN; level >= 0; level -= 1 {
		if f.safe >> uint(level) & 1 == 1 && wires(f, level) <= 64 {return level}
	}
	return -1
}

box_of :: proc "contextless" (f: ^Fn, level, order: int, seen: [2][]Row, in_: ^Inside) -> (b: mi.Box) {
	in_^ = {f = f, level = level, order = order_of(f.n, order)}
	for c in 0 ..< f.n { // columns lie side by side
		for i in 0 ..< f.n {
			if int(in_.order[i]) != c {continue}
			in_.at[c] = b.ins
			a := f.args[i]
			b.ins += 1 if a.bits == 1 else int(a.bits if level == OWN else LEVELS[level].bits)
		}
	}
	for rows in seen {
		for &row in rows {
			r: [8]u64
			answer(f, &row, level, in_.order, &r)
			for v, c in r[:f.m] {
				if i64(v) < 0 {in_.sign |= 1 << uint(c)}
				in_.wide[c] = max(in_.wide[c], u8(64 - bits.count_leading_zeros(v ~ u64(i64(v) >> 63))))
			}
		}
	}
	// A number of 64 bits without a sign looks like one with a sign: the same wires either way.
	for c in 0 ..< f.m {
		if in_.sign >> uint(c) & 1 == 1 {in_.wide[c] += 1}
		in_.wide[c] = max(in_.wide[c], 1)
		if in_.wide[c] == 64 {in_.sign &~= 1 << uint(c)} // all 64 wires are there anyway
		b.outs += int(in_.wide[c])
	}
	b.inside = in_
	b.wake = proc "contextless" (p: rawptr) {}
	b.step = proc "contextless" (p: rawptr, x: u64) -> (y: u64) {
		q := (^Inside)(p)
		row: Row
		for c in 0 ..< q.f.n {row[c] = x >> uint(q.at[c])}
		r: [8]u64
		answer(q.f, &row, q.level, q.order, &r)
		at := uint(0)
		for w, i in q.wide[:q.f.m] {
			y |= (r[i] & mi.low_bits(int(w))) << at
			at += uint(w)
		}
		return
	}
	return
}
