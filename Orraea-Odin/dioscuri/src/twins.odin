package dioscuri

// Functions with the same types meet at OWN, others at the largest level that both can take and came through alive. -1: nowhere.
meet_at :: proc "contextless" (f, g: ^Fn) -> int {
	if f.n != g.n || f.m != g.m {return -1}
	both := f.safe & g.safe
	if both >> uint(OWN) & 1 == 1 && same_types(f, g) {return OWN}
	for level := OWN - 1; level >= 0; level -= 1 {
		if both >> uint(level) & 1 == 1 {return level}
	}
	return -1
}

// The same types in some order.
same_types :: proc "contextless" (f, g: ^Fn) -> bool {
	used := 0
	outer: for a in f.args[:f.n] {
		for b, i in g.args[:g.n] {
			if used >> uint(i) & 1 == 0 && a == b {
				used |= 1 << uint(i)
				continue outer
			}
		}
		return false
	}
	return true
}

ENOUGH :: 64 // pokes at which there must be something to tell

// Two functions side by side on fresh pokes, each with its arguments in its own order. Returns how often they differ and the first such poke.
duel :: proc "contextless" (f, g: ^Fn, level, order_f, order_g: int, rows: []Row) -> (differ: int, first: Row) {
	of, og := order_of(f.n, order_f), order_of(g.n, order_g)
	for &row in rows {
		a, b: [8]u64
		answer(f, &row, level, of, &a)
		answer(g, &row, level, og, &b)
		if a != b {
			if differ == 0 {first = row}
			differ += 1
		}
	}
	return
}

// How much two functions agree, counted where one of them has something to say or they differ.
Near :: struct {told, agree, differ: int}
near_of :: proc "contextless" (a, b: []u64, says_a, says_b: []bool) -> (n: Near) {
	for v, i in a {
		same := v == b[i]
		n.differ += int(!same)
		if says_a[i] || says_b[i] || !same {
			n.told += 1
			n.agree += int(same)
		}
		if i == 255 && 2 * n.agree < n.told {return} // hopeless
	}
	return
}
