package main

import hl "../src"

c0 :: proc "contextless" (feat: u8, dir_lt, th, m, b: i8) -> hl.Law_Atom {return {gram = hl.GRAM_C0_HALFSPACE, feat = feat, p = {dir_lt, th, m, b}}}
c1 :: proc "contextless" (feat: u8, lo, hi, c: i8) -> hl.Law_Atom {return {gram = hl.GRAM_C1_INTERVAL, feat = feat, p = {lo, hi, c, 0}}}

LAWS8 := [8]hl.Law_Atom{c0(0, 0, -2, 2, 1), c0(0, 0, 0, 3, 4), c0(0, 0, 2, -2, 5), c0(0, 0, 1, 4, -3), c0(1, 0, -1, 1, 6), c0(1, 0, 3, -3, 2), c0(0, 1, 0, 2, -4), c0(1, 1, 2, -1, 3)}
DOM := [17]i32{-8, -7, -6, -5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5, 6, 7, 8}
CTX := [16]u8{0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15}

random_law :: proc(r: ^Py_Random, gram: u8) -> (l: hl.Law_Atom) {
	l = {gram = gram, feat = u8(py_between(r, 0, 1))}
	switch gram {
	case hl.GRAM_C0_HALFSPACE:
		l.p[0] = i8(py_between(r, 0, 1))
		l.p[1] = i8(py_between(r, -4, 4))
		l.p[2] = py_choice(r, {-4, -3, -2, -1, 1, 2, 3, 4})
		l.p[3] = i8(py_between(r, -6, 6))
	case hl.GRAM_C1_INTERVAL:
		l.p[0] = i8(py_between(r, -5, 1))
		l.p[1] = i8(py_between(r, int(l.p[0]) + 2, 6))
		l.p[2] = py_choice(r, {-9, -7, -5, -3, 3, 5, 7, 9})
	case:
		l.p[0] = i8(py_between(r, 1, 15))
		l.p[1] = i8(py_between(r, 0, 1))
		l.p[2] = py_choice(r, {-3, -2, -1, 1, 2, 3})
		l.p[3] = i8(py_between(r, -5, 5))
	}
	return
}
other_law :: proc(r: ^Py_Random, than: hl.Law_Atom) -> hl.Law_Atom {
	for {
		if l := random_law(r, than.gram); l != than {return l}
	}
}

relate :: proc(n: ^hl.Net, laws: []hl.Law_Atom, src, dst: int) -> bool {
	m, st := hl.extract_compact_morphism(laws[src], laws[dst])
	return st == .OK && hl.net_relate(n, src, dst, m)
}

flip_exact :: proc(words: []u64, n_flips: int, seed: u64) {
	r: Py_Random
	py_seed(&r, seed)
	places: [2048]int
	for &p, i in places {p = i}
	hit: [2048]int
	py_sample(&r, places[:len(words) * 64], hit[:n_flips])
	for h in hit[:n_flips] {words[h >> 6] ~= 1 << uint(h & 63)}
}
flip_banks :: proc(h: ^hl.Hologram, n_flips: int, seed: u64) {
	for b in 0 ..< h.n_banks {flip_exact(h.banks[b][:h.n_words], n_flips, seed + u64(b) * 131)}
}

fold :: proc(h: u64, words: []u64) -> u64 {
	d := h
	for w in words {d = hl.mix64(d ~ w)}
	return d
}
hologram_digest :: proc(h: ^hl.Hologram) -> (d: u64) {
	for b in 0 ..< h.n_banks {d = fold(d, h.banks[b][:h.n_words])}
	return
}
records_digest :: proc(records: []hl.Law_Record) -> (d: u64) {
	for r in records {
		on := r.active && !r.quarantined
		d = fold(d, {hl.pack_law(r.law), r.root_mask, r.edge_mask, u64(r.tier)} if on else {0, 0, 0, 0})
	}
	return
}

// Eight random laws, four of them erased, each erased one tied to three random survivors. The draws are those of the
// sealed trials in the reference script.
Trial :: struct {
	laws:              [8]hl.Law_Atom,
	survivors, burned: [4]int,
	edges:             [12][2]int,
}
draw_trial :: proc(r: ^Py_Random, gram: u8) -> (t: Trial) {
	for &l in t.laws {l = random_law(r, gram)}
	perm := [8]int{0, 1, 2, 3, 4, 5, 6, 7}
	py_shuffle(r, perm[:])
	copy(t.survivors[:], perm[:4])
	copy(t.burned[:], perm[4:])
	for b, i in t.burned {
		wits: [3]int
		py_sample(r, t.survivors[:], wits[:])
		for w, k in wits {t.edges[i * 3 + k] = {w, b}}
	}
	return
}
survivors_of :: proc(t: Trial, laws: [8]hl.Law_Atom) -> (s: [8]hl.Law_Record) {
	for id in t.survivors {s[id] = hl.original(id, laws[id])}
	return
}

// Any net of the fault trials: which laws are handed in, who may lie, and the relations.
Drawn :: struct {
	laws:      [16]hl.Law_Atom,
	n:         int,
	alive:     u64,
	liars:     [2]int,
	edges:     [42][2]int,
	n_edges:   int,
}
draw_small :: proc(r: ^Py_Random, gram: u8) -> (d: Drawn) {
	t := draw_trial(r, gram)
	copy(d.laws[:], t.laws[:])
	d.n, d.n_edges = 8, 12
	for s in t.survivors {d.alive |= hl.bit(s)}
	d.liars = {t.survivors[0], t.survivors[1]}
	copy(d.edges[:], t.edges[:])
	return
}
// Sixteen laws, ten of them erased, each tied to three earlier ones, so that most are rebuilt from rebuilt ones; two
// relations lead back to each of the six survivors.
draw_deep :: proc(r: ^Py_Random, gram: u8) -> (d: Drawn) {
	d.n, d.alive = 16, 0b111111
	for &l in d.laws {l = random_law(r, gram)}
	all: [16]int
	for &a, i in all {a = i}
	for t in 0 ..< 16 {
		target := (t + 6) % 16
		wits: [3]int
		some := wits[:3 if target >= 6 else 2]
		py_sample(r, all[:target] if target >= 6 else all[6:], some)
		for w in some {
			d.edges[d.n_edges] = {w, target}
			d.n_edges += 1
		}
	}
	py_sample(r, all[:6], d.liars[:])
	return
}
