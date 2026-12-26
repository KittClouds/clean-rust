package dyadic

import "core:math/bits"
import "core:slice"

// ---- a list of laws, and for every cell the laws it is in ----

Laws :: struct {
	law:    []Law,
	start:  []i32, // the laws of cell c are member[start[c]:start[c+1]]
	member: []i32,
	most:   int, // laws of the busiest cell
}

make_laws :: proc(n: int, list: []Law) -> (L: Laws) {
	L.law = slice.clone(list)
	L.start = make([]i32, n + 1)
	for law in list { for c in law { if c >= 0 { L.start[c + 1] += 1 } } }
	for c in 0 ..< n {
		L.most = max(L.most, int(L.start[c + 1]))
		L.start[c + 1] += L.start[c]
	}
	L.member = make([]i32, L.start[n])
	fill := make([]i32, n)
	defer delete(fill)
	for law, i in list {
		for c in law {
			if c >= 0 { L.member[L.start[c] + fill[c]] = i32(i); fill[c] += 1 }
		}
	}
	return
}

free_laws :: proc(L: ^Laws) {
	delete(L.law)
	delete(L.start)
	delete(L.member)
}

laws_of :: proc(w, h: int, shapes: []Shape) -> Laws {
	list := shape_laws(w, h, shapes)
	defer delete(list)
	return make_laws(w * h, list)
}

// How many laws a set of lit cells breaks.
broken_count :: proc "contextless" (L: ^Laws, s: ^Set) -> (n: int) {
	for law in L.law {
		v := false
		for c in law { if c >= 0 { v ~= has(s, c) } }
		if v { n += 1 }
	}
	return
}

// Every set of two, three or four cells on which all legal sheets are even: their signatures add up to nothing.
// (Copied from holotsugi-scale; used for the line "every short law" in the curves.)
short_laws :: proc(g: ^Grid) -> (list: [dynamic]Law) {
	Pair :: struct { key: u64, a, b: i32 }
	pairs := make([dynamic]Pair, 0, g.n * (g.n - 1) / 2)
	defer delete(pairs)
	for a in 0 ..< g.n {
		for b in a + 1 ..< g.n {
			append(&pairs, Pair{g.sig[a] ~ g.sig[b], i32(a), i32(b)})
			if g.sig[a] == g.sig[b] { append(&list, Law{i32(a), i32(b), -1, -1}) }
		}
	}
	by_sig := make(map[u64][dynamic]i32)
	defer {
		for _, v in by_sig { delete(v) }
		delete(by_sig)
	}
	for c in 0 ..< g.n {
		if g.sig[c] not_in by_sig { by_sig[g.sig[c]] = make([dynamic]i32) }
		append(&by_sig[g.sig[c]], i32(c))
	}
	for p in pairs {
		if p.key == 0 { continue }
		if cells, ok := by_sig[p.key]; ok {
			for c in cells { if c > p.b { append(&list, Law{p.a, p.b, c, -1}) } }
		}
	}
	slice.sort_by(pairs[:], proc(x, y: Pair) -> bool { return x.key < y.key || x.key == y.key && (x.a < y.a || x.a == y.a && x.b < y.b) })
	for i := 0; i < len(pairs); {
		j := i
		for j < len(pairs) && pairs[j].key == pairs[i].key { j += 1 }
		for u in i ..< j {
			for v in u + 1 ..< j {
				p, q := pairs[u], pairs[v]
				if p.a == q.a || p.a == q.b || p.b == q.a || p.b == q.b { continue }
				if p.b < q.a || q.b < p.a { append(&list, Law{p.a, p.b, q.a, q.b}) }
			}
		}
		i = j
	}
	return
}

// ---- regrowth ----

Peeler :: struct {
	L:       ^Laws,
	unknown: []u8,
	queue:   [dynamic]i32,
}

make_peeler :: proc(L: ^Laws) -> (p: Peeler) {
	p.L = L
	p.unknown = make([]u8, len(L.law))
	return
}

free_peeler :: proc(p: ^Peeler) {
	delete(p.unknown)
	delete(p.queue)
}

// Lost cells come back from every law whose other cells are known, as long as one does. Returns what stays lost.
peel :: proc(p: ^Peeler, s: ^Set, lost: Set) -> (left: Set) {
	left = lost
	clear(&p.queue)
	for law, i in p.L.law {
		u := u8(0)
		for c in law { if c >= 0 && has(&left, c) { u += 1 } }
		p.unknown[i] = u
		if u == 1 { append(&p.queue, i32(i)) }
	}
	for len(p.queue) > 0 {
		i := pop(&p.queue)
		if p.unknown[i] != 1 { continue }
		miss, v := i32(-1), false
		for c in p.L.law[i] {
			if c < 0 { continue }
			if has(&left, c) { miss = c } else { v ~= has(s, c) }
		}
		if v { put(s, miss) } else { take(s, miss) }
		take(&left, miss)
		for j in p.L.member[p.L.start[miss]:p.L.start[miss + 1]] {
			p.unknown[j] -= 1
			if p.unknown[j] == 1 { append(&p.queue, j) }
		}
	}
	return
}

// Whether the known cells fix the sheet at all: their signatures must span all k bits.
recoverable :: proc "contextless" (g: ^Grid, lost: ^Set) -> bool {
	piv: [64]u64
	rank := 0
	for c in 0 ..< g.n {
		if has(lost, i32(c)) { continue }
		v := g.sig[c]
		for v != 0 {
			b := 63 - bits.count_leading_zeros(v)
			if piv[b] == 0 { piv[b] = v; rank += 1; break }
			v ~= piv[b]
		}
		if rank == g.k { return true }
	}
	return rank == g.k
}

// ---- wrong cells, the old way ----

// The middles of the broken Ts (the T law only).
broken_t :: proc "contextless" (g: ^Grid, s: ^Set) -> (b: Set) {
	for y in 0 ..< g.h {
		for x in 0 ..< g.w {
			v := has(s, i32((x - 1) %% g.w + g.w * y)) ~ has(s, i32(x + g.w * y)) ~ has(s, i32((x + 1) %% g.w + g.w * y)) ~ has(s, i32(x + g.w * ((y + 1) %% g.h)))
			if v { put(&b, i32(x + g.w * y)) }
		}
	}
	return
}

// The doubt of holotsugi (T law only, T laws listed in cell order): the cells in the most broken Ts forget and regrow; if the
// sheet is not sound then, those in fewer. The yardstick from holotsugi-scale.
doubt :: proc(p: ^Peeler, g: ^Grid, sheet: Set) -> (mended: Set, sound: bool) {
	s := sheet
	b := broken_t(g, &s)
	if count(&b, g.words) == 0 { return s, true }
	for level in ([3]int{4, 3, 2}) {
		lost: Set
		any := false
		for c in 0 ..< g.n {
			x, y := c % g.w, c / g.w
			n := 0
			for m in ([4]int{(x - 1) %% g.w + g.w * y, c, (x + 1) %% g.w + g.w * y, x + g.w * ((y - 1) %% g.h)}) {
				if has(&b, i32(m)) { n += 1 }
			}
			if n >= level { put(&lost, i32(c)); any = true }
		}
		if !any { continue }
		w := s
		left := peel(p, &w, lost)
		if count(&left, g.words) == 0 {
			b2 := broken_t(g, &w)
			if count(&b2, g.words) == 0 { return w, true }
		}
	}
	return s, false
}

// Reading the hologram way: the nearest of all 2^k sheets. Only for small k.
recognise :: proc "contextless" (g: ^Grid, s: ^Set) -> (value: u64, clear: bool) {
	w := s^
	best := count(&w, g.words)
	value, clear = 0, true
	gray := u64(0)
	for i in u64(1) ..< u64(1) << uint(g.k) {
		b := bits.count_trailing_zeros(i)
		gray ~= u64(1) << b
		for x in 0 ..< g.words { w[x] ~= g.basis[b][x] }
		n := count(&w, g.words)
		if n < best { best, value, clear = n, gray, true } else if n == best { clear = false }
	}
	return
}

// ---- distance: all 2^k sheets, in Gray order ----

Weights :: struct {
	of:       [64 * MAX_WORDS + 1]u64, // sheets of each weight
	lightest: int, // weight of the lightest sheet that is not empty
	value:    u64, // its bits
}

weigh_part :: proc "contextless" (basis: []Set, words: int, lo, hi: u64, out: ^Weights) {
	s: Set
	gray := lo ~ lo >> 1
	for b in 0 ..< len(basis) { if gray >> uint(b) & 1 != 0 { for x in 0 ..< words { s[x] ~= basis[b][x] } } }
	i := lo
	out.lightest = 64 * MAX_WORDS + 1
	for {
		n := count(&s, words)
		out.of[n] += 1
		if n > 0 && n < out.lightest { out.lightest, out.value = n, gray }
		i += 1
		if i >= hi { break }
		b := bits.count_trailing_zeros(i)
		gray ~= u64(1) << b
		for x in 0 ..< words { s[x] ~= basis[b][x] }
	}
}

// The largest distance any code of n cells and k free bits can have (Griesmer): the sum of ceil(d / 2^i), i < k, is at most n.
griesmer :: proc "contextless" (n, k: int) -> int {
	need :: proc "contextless" (d, k: int) -> (sum: int) {
		for i in 0 ..< k { sum += (d + (1 << uint(i)) - 1) >> uint(i) }
		return
	}
	d := 1
	for need(d + 1, k) <= n { d += 1 }
	return d
}

// ---- the smallest loss that cannot regrow, cell by cell ----

// A set of lost cells is stuck when no law misses exactly one of them. Every legal sheet's lit cells form one, so the smallest
// stuck loss is at most the distance. This search looks for one with at most `limit` cells that contains cell 0 (every law
// list here is the same at every cell, so that loses nothing). Copied from holotsugi-scale.
Stuck :: struct {
	L:              ^Laws,
	cnt:            []u8,
	in_s, banned:   []bool,
	size, alone:    int,
	limit:          int,
	looked, budget: int,
	path, found:    [dynamic]i32,
}

stuck_add :: #force_inline proc(st: ^Stuck, c: i32) {
	st.in_s[c] = true
	st.size += 1
	append(&st.path, c)
	for j in st.L.member[st.L.start[c]:st.L.start[c + 1]] {
		st.cnt[j] += 1
		if st.cnt[j] == 1 { st.alone += 1 } else if st.cnt[j] == 2 { st.alone -= 1 }
	}
}

stuck_remove :: #force_inline proc(st: ^Stuck, c: i32) {
	st.in_s[c] = false
	st.size -= 1
	pop(&st.path)
	for j in st.L.member[st.L.start[c]:st.L.start[c + 1]] {
		if st.cnt[j] == 1 { st.alone -= 1 } else if st.cnt[j] == 2 { st.alone += 1 }
		st.cnt[j] -= 1
	}
}

// 0: none, 1: found, 2: out of budget.
stuck_search :: proc(st: ^Stuck) -> int {
	st.looked += 1
	if st.looked > st.budget { return 2 }
	if st.alone == 0 {
		clear(&st.found)
		append(&st.found, ..st.path[:])
		return 1
	}
	if st.size + (st.alone + st.L.most - 1) / st.L.most > st.limit { return 0 } // a cell rescues at most `most` laws
	best, room := -1, 5
	for law, i in st.L.law {
		if st.cnt[i] != 1 { continue }
		n := 0
		for c in law { if c >= 0 && !st.in_s[c] && !st.banned[c] { n += 1 } }
		if n < room { best, room = i, n }
		if n == 0 { return 0 }
	}
	result := 0
	banned_here: [4]i32
	nb := 0
	for c in st.L.law[best] {
		if c < 0 || st.in_s[c] || st.banned[c] { continue }
		stuck_add(st, c)
		r := stuck_search(st)
		stuck_remove(st, c)
		if r != 0 { result = r; break }
		st.banned[c] = true
		banned_here[nb] = c
		nb += 1
	}
	for i in 0 ..< nb { st.banned[banned_here[i]] = false }
	return result
}

smallest_stuck :: proc(n: int, L: ^Laws, limit, budget: int) -> (result: int, looked: int, cells: [dynamic]i32) {
	st := Stuck{L = L, limit = limit, budget = budget}
	st.cnt = make([]u8, len(L.law))
	st.in_s = make([]bool, n)
	st.banned = make([]bool, n)
	defer { delete(st.cnt); delete(st.in_s); delete(st.banned); delete(st.path) }
	stuck_add(&st, 0)
	result = stuck_search(&st)
	return result, st.looked, st.found
}

is_stuck :: proc "contextless" (L: ^Laws, s: ^Set) -> bool {
	for law in L.law {
		n := 0
		for c in law { if c >= 0 && has(s, c) { n += 1 } }
		if n == 1 { return false }
	}
	return true
}

// Shrinking random stuck losses: lose cells at random, keep what does not regrow, then give back one cell after another as
// long as something still stays stuck. Also the smallest such loss that could still be known (a failure of the laws, not of
// the information).
shrink :: proc(p: ^Peeler, g: ^Grid, r: ^Rng, trials: int) -> (best: int, example: Set, best_known: int, known: Set) {
	best, best_known = g.n + 1, g.n + 1
	order := make([dynamic]i32)
	defer delete(order)
	zero: Set
	for _ in 0 ..< trials {
		lost: Set
		share := 25 + below(r, 60)
		for c in 0 ..< g.n { if below(r, 100) < share { put(&lost, i32(c)) } }
		w := zero
		left := peel(p, &w, lost)
		if count(&left, g.words) == 0 { continue }
		clear(&order)
		for c in 0 ..< g.n { if has(&left, i32(c)) { append(&order, i32(c)) } }
		for i := len(order) - 1; i > 0; i -= 1 {
			j := below(r, i + 1)
			order[i], order[j] = order[j], order[i]
		}
		for c in order {
			if !has(&left, c) { continue }
			try := left
			take(&try, c)
			w = zero
			rest := peel(p, &w, try)
			if count(&rest, g.words) > 0 { left = rest }
		}
		n := count(&left, g.words)
		if n < best { best, example = n, left }
		if n < best_known && recoverable(g, &left) { best_known, known = n, left }
	}
	return
}
