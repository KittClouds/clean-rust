package dioscuri

import mi "../../mimesis/src"

// What a function did with all pokes of one level.
Print :: struct {
	tried:  bool,
	hash:   u64, // the smallest over all orders of the arguments, so the order in which they are written does not matter
	order:  int, // the first order that gives it
	second: u64,
	speaks: int, // pokes that speak against the best plain explanation: always the same answer, or an argument handed back
}

// The shape of the box: what must be alike before answers can be. Arguments in the order of the print.
shape_of :: proc "contextless" (f: ^Fn, level: int, order: [8]u8) -> (h: u64) {
	h = mi.fold(mi.fold(0x4449_4F53, u64(f.n)), u64(f.m) << 8 | u64(level))
	for c in 0 ..< f.n {
		for i in 0 ..< f.n {
			if int(order[i]) != c {continue}
			a := f.args[i]
			h = mi.fold(h, u64(a.cell) << 9 | (u64(a.signed) << 8 | u64(a.bits) if level == OWN else u64(a.bits == 1)))
		}
	}
	return
}

print_of :: proc "contextless" (f: ^Fn, level: int, rows: []Row) -> (p: Print) {
	p.tried = true
	p.hash = ~u64(0)
	for k in 0 ..< orders(f.n) {
		o := order_of(f.n, k)
		h := shape_of(f, level, o)
		for &row in rows {
			r: [8]u64
			answer(f, &row, level, o, &r)
			for v in r[:f.m] {h = mi.fold(h, v)}
		}
		if h < p.hash {p.hash, p.order = h, k}
	}
	// Has it anything to say? The answer that is hardest to explain away counts.
	straight := order_of(f.n, 0)
	common: [8]Common
	for &row in rows {
		r: [8]u64
		answer(f, &row, level, straight, &r)
		for v, c in r[:f.m] {vote(&common[c], v)}
	}
	against: [8][9]int
	for &row in rows {
		r: [8]u64
		answer(f, &row, level, straight, &r)
		for v, c in r[:f.m] {
			against[c][8] += int(v != common[c].held)
			for i in 0 ..< f.n {against[c][i] += int(v != cut(row[i], f.args[i], level))}
		}
	}
	for c in 0 ..< f.m {
		least := against[c][8]
		for i in 0 ..< f.n {least = min(least, against[c][i])}
		p.speaks = max(p.speaks, least)
	}
	return
}

// The second print, of the second round, with the arguments in the order of the first. With few input bits it is made of every input there is: then
// equal means equal.
second_of :: proc "contextless" (f: ^Fn, level, order: int, rows: []Row) -> (h: u64) {
	o := order_of(f.n, order)
	h = shape_of(f, level, o)
	few := few_bits(f) if level == OWN else 0
	for j in 0 ..< (1 << uint(few) if few > 0 else len(rows)) {
		row := every(f, o, u64(j)) if few > 0 else rows[j]
		r: [8]u64
		answer(f, &row, level, o, &r)
		for v in r[:f.m] {h = mi.fold(h, v)}
	}
	return
}

digest :: proc "contextless" (r: ^[8]u64, m: int) -> (h: u64) {
	if m == 1 {return r[0]}
	for v in r[:m] {h = mi.fold(h, v)}
	return
}

// The commonest answer, if it makes up more than half (Boyer and Moore).
Common :: struct {held: u64, lead: int}
vote :: proc "contextless" (c: ^Common, v: u64) {
	if c.lead == 0 {c.held = v}
	c.lead += 1 if c.held == v else -1
}

says_something :: proc "contextless" (f: ^Fn, row: ^Row, level: int, r: ^[8]u64, common: u64) -> bool {
	if digest(r, f.m) == common {return false}
	for v in r[:f.m] {
		mere := v <= 1
		for i in 0 ..< f.n {mere ||= v == cut(row[i], f.args[i], level)}
		if !mere {return true}
	}
	return f.m == 1 && f.outs[0] == 1 // yes or no has nothing more to say than 0 and 1
}
