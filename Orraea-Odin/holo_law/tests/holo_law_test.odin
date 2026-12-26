package holo_law_test

import hl "../src"
import "../cold"
import "core:testing"

Rng :: struct {
	s: u64,
}
below :: proc(r: ^Rng, n: int) -> int {
	r.s += 1
	return int((hl.mix64(r.s * 0x9e3779b97f4a7c15) >> 32) * u64(n) >> 32)
}
between :: proc(r: ^Rng, lo, hi: int) -> int {return lo + below(r, hi - lo + 1)}
some_law :: proc(r: ^Rng, gram: u8) -> hl.Law_Atom {
	for {
		l := hl.Law_Atom{gram = gram, feat = u8(below(r, 2)), p = {i8(between(r, -17, 17)), i8(between(r, -17, 17)), i8(between(r, -65, 65)), i8(between(r, -65, 65))}}
		if gram == 0 {l.p[0] = i8(below(r, 2))}
		if gram == 1 {l.p[3] = 0}
		if gram == 2 {l.p[1] = i8(below(r, 2))}
		if hl.validate_law(l) {return l}
	}
}
c0 :: proc(feat: u8, a, th, m, b: i8) -> hl.Law_Atom {return {gram = 0, feat = feat, p = {a, th, m, b}}}
c1 :: proc(lo, hi, c: i8) -> hl.Law_Atom {return {gram = 1, p = {lo, hi, c, 0}}}
c2 :: proc(mask, par, m, b: i8) -> hl.Law_Atom {return {gram = 2, p = {mask, par, m, b}}}

@(test)
domains_end_where_they_should :: proc(t: ^testing.T) {
	good := [?]hl.Law_Atom{c0(0, 0, -16, 32, 64), c0(1, 1, 16, -32, -64), c0(0, 0, 0, 0, 1), c0(0, 0, 0, 1, 0), c1(-16, 16, 64), c1(15, 16, -64), c2(1, 0, 32, 64), c2(15, 1, -32, 0)}
	for l in good {testing.expect(t, hl.validate_law(l))}
	padded := c0(0, 0, 0, 1, 1)
	padded.pad[1] = 1
	bad := [?]hl.Law_Atom{
		c0(2, 0, 0, 1, 1), c0(0, 2, 0, 1, 1), c0(0, -1, 0, 1, 1), c0(0, 0, 17, 1, 1), c0(0, 0, -17, 1, 1), c0(0, 0, 0, 33, 1), c0(0, 0, 0, -33, 1), c0(0, 0, 0, 1, 65), c0(0, 0, 0, 1, -65), c0(0, 0, 0, 0, 0),
		c1(-17, 0, 1), c1(0, 17, 1), c1(3, 3, 1), c1(4, 3, 1), c1(0, 1, 0), c1(0, 1, 65), c1(0, 1, -65), {gram = 1, p = {0, 1, 1, 1}},
		c2(0, 0, 1, 1), c2(16, 0, 1, 1), c2(1, 2, 1, 1), c2(1, 0, 0, 0), {gram = 3, p = {1, 1, 1, 1}}, padded,
	}
	for l in bad {testing.expectf(t, !hl.validate_law(l), "%v", l)}
}

@(test)
laws_say_what_they_should :: proc(t: ^testing.T) {
	testing.expect_value(t, hl.eval_law(c0(0, 0, 2, 3, 1), 2, 9, 0), 7)
	testing.expect_value(t, hl.eval_law(c0(0, 0, 2, 3, 1), 1, 9, 0), 0)
	testing.expect_value(t, hl.eval_law(c0(1, 1, 2, 3, 1), 9, 1, 0), 4)
	testing.expect_value(t, hl.eval_law(c0(1, 1, 2, 3, 1), 1, 2, 0), 0)
	testing.expect_value(t, hl.eval_law(c1(-2, 3, 5), -2, 0, 0), 5)
	testing.expect_value(t, hl.eval_law(c1(-2, 3, 5), 3, 0, 0), 0)
	testing.expect_value(t, hl.eval_law(c2(5, 1, 2, 1), 3, 0, 4), 7)
	testing.expect_value(t, hl.eval_law(c2(5, 1, 2, 1), 3, 0, 5), 0)
	testing.expect_value(t, hl.eval_law(c2(5, 0, 2, 1), 3, 0, 2), 7)
}

// Over the whole range of valid laws, not only the small ones the gates draw.
@(test)
relations_form_a_group :: proc(t: ^testing.T) {
	r := Rng{1}
	for i in 0 ..< 6000 {
		g := u8(i % 3)
		a, b, c, d := some_law(&r, g), some_law(&r, g), some_law(&r, g), some_law(&r, g)
		ab, st := hl.extract_all_morphisms(a, b)
		testing.expect(t, st == .OK && ab[0] != ab[1])
		bc, _ := hl.extract_all_morphisms(b, c)
		cd, _ := hl.extract_all_morphisms(c, d)
		m, n, o := ab[below(&r, 2)], bc[below(&r, 2)], cd[below(&r, 2)]
		for one in ab {
			got, _ := hl.apply_morphism_checked(a, one)
			testing.expect(t, got == b)
			inv, _ := hl.invert_morphism_checked(one)
			got, _ = hl.apply_morphism_checked(b, inv)
			testing.expect(t, got == a)
			left, _ := hl.compose_morphism_checked(inv, one)
			testing.expect(t, left == {gram = g})
			packed, ok := hl.pack_morphism(one)
			testing.expect(t, ok && hl.unpack_morphism(packed) == one)
		}
		mn, _ := hl.compose_morphism_checked(m, n)
		no, _ := hl.compose_morphism_checked(n, o)
		one_way, _ := hl.compose_morphism_checked(mn, o)
		other, _ := hl.compose_morphism_checked(m, no)
		testing.expect(t, one_way == other)
		end, _ := hl.apply_morphism_checked(a, one_way)
		testing.expect(t, end == d)
		small, _ := hl.extract_compact_morphism(a, b)
		size :: proc(m: hl.Morph_Atom) -> i64 {return hl.abs64(i64(m.p[3])) + hl.abs64(i64(m.p[4]))}
		testing.expect(t, small == (ab[1] if size(ab[1]) < size(ab[0]) else ab[0]))
	}
}

@(test)
bad_relations_are_refused :: proc(t: ^testing.T) {
	law := c0(0, 0, 0, 2, 1)
	Case :: struct {
		m:    hl.Morph_Atom,
		want: hl.Status,
	}
	for c in ([?]Case{{{gram = 1}, .REFUSED_GRAMMAR_MISMATCH}, {{gram = 3}, .REFUSED_DOMAIN_INVALID}, {{flip = 2}, .REFUSED_DOMAIN_INVALID}, {{p = {2, 0, 0, 0, 0}}, .REFUSED_DOMAIN_INVALID}, {{p = {0, 2, 0, 0, 0}}, .REFUSED_DOMAIN_INVALID}, {{p = {0, 0, 17, 0, 0}}, .REFUSED_DOMAIN_INVALID}, {{p = {0, 0, 0, -2, -1}}, .REFUSED_DOMAIN_INVALID}, {{p = {0, 0, 0, 256, 0}}, .REFUSED_DOMAIN_INVALID}}) {
		_, st := hl.apply_morphism_checked(law, c.m)
		testing.expectf(t, st == c.want, "%v %v", c.m, st)
	}
	_, st := hl.apply_morphism_checked(c1(0, 0, 1), {gram = 1, p = {0, 0, 3, 0, 0}})
	testing.expect_value(t, st, hl.Status.REFUSED_DOMAIN_INVALID)
	_, st = hl.apply_morphism_checked(c1(0, 1, 1), {gram = 1, p = {0, 0, 0, 0, 1}})
	testing.expect_value(t, st, hl.Status.REFUSED_DOMAIN_INVALID)
	_, st = hl.compose_morphism_checked({}, {gram = 1})
	testing.expect_value(t, st, hl.Status.REFUSED_GRAMMAR_MISMATCH)
	far := hl.Morph_Atom{p = {0, 0, 0, 16384, 0}}
	_, st = hl.compose_morphism_checked(far, far)
	testing.expect_value(t, st, hl.Status.REFUSED_DOMAIN_INVALID)
	_, st = hl.invert_morphism_checked({p = {0, 0, 0, 16385, 0}})
	testing.expect_value(t, st, hl.Status.REFUSED_DOMAIN_INVALID)
	_, st = hl.extract_all_morphisms(law, c1(0, 1, 1))
	testing.expect_value(t, st, hl.Status.REFUSED_GRAMMAR_MISMATCH)
	_, st = hl.extract_compact_morphism(law, c1(1, 1, 1))
	testing.expect_value(t, st, hl.Status.REFUSED_DOMAIN_INVALID)
	_, packs := hl.pack_morphism({p = {0, 0, 200, 0, 0}})
	testing.expect(t, !packs)
}

@(test)
vectors :: proc(t: ^testing.T) {
	a, b, c := hl.hv_from_seed(1, 32), hl.hv_from_seed(2, 32), hl.hv_from_seed(3, 32)
	testing.expect(t, hl.hv_dot(&a, &a, 32) == 2048 && abs(hl.hv_dot(&a, &b, 32)) < 300)
	key := hl.hv_bind(&a, &b, 32)
	testing.expect(t, hl.hv_bind(&key, &b, 32) == a)
	turned := hl.hv_rot_words(&a, 1, 32)
	testing.expect(t, turned[1] == a[0] && turned[0] == a[31] && hl.hv_rot_words(&turned, -1, 32) == a)
	most := hl.hv_bundle_binarize({a, b, c}, 32, 9)
	tie := hl.hv_from_seed(9, 32)
	two := hl.hv_bundle_binarize({a, b}, 32, 9)
	for i in 0 ..< 32 {
		testing.expect(t, most[i] == (a[i] & b[i] | b[i] & c[i] | a[i] & c[i]))
		testing.expect(t, two[i] == (a[i] & b[i] | (a[i] ~ b[i]) & tie[i]))
	}
	for shape in ([?][2]int{{256, 16}, {2048, 5}, {2048, 64}, {2048, 0}, {4096, 16}}) {
		_, ok := hl.hologram_shape(shape[0], shape[1])
		testing.expect(t, !ok)
	}
}

// The snap thresholds, bit by bit: a relation is found with the last allowed flip and not with one more.
@(test)
snap_floor_is_exact :: proc(t: ^testing.T) {
	for shape in ([3][3]int{{512, 108, 36}, {1024, 152, 52}, {2048, 204, 72}}) {
		h, _ := hl.hologram_shape(shape[0], 4)
		nodes, morphs: [2]hl.Holo_Vec_Max
		for &v, i in nodes {v = hl.hv_from_seed(u64(10 + i), h.n_words)}
		for &v, i in morphs {v = hl.hv_from_seed(u64(20 + i), h.n_words)}
		testing.expect(t, hl.encode_banked_hologram(&h, {{0, 1, 0}}, nodes[:], morphs[:1]))
		clean := h.banks[3]
		for flips in ([2]int{(shape[0] - shape[1]) / 2, (shape[0] - shape[1]) / 2 + 1}) {
			h.banks[3] = clean
			for i in 0 ..< flips {h.banks[3][i >> 6] ~= 1 << uint(i & 63)}
			s := hl.recall_edge_exact_snap(&h, 0, 1, nodes[:], morphs[:1])
			testing.expect(t, s.dot == shape[0] - 2 * flips && s.ok == (s.dot >= shape[1]))
		}
		// A second candidate that differs from the first in few places: the lead is twice that many.
		for apart in ([2]int{shape[2] / 2 - 1, shape[2] / 2}) {
			h.banks[3] = clean
			morphs[1] = morphs[0]
			for i in 0 ..< apart {morphs[1][i >> 6] ~= 1 << uint(i & 63)}
			s := hl.recall_edge_exact_snap(&h, 0, 1, nodes[:], morphs[:])
			testing.expect(t, s.margin == 2 * apart && s.ok == (s.margin >= shape[2]) && s.index == (0 if s.ok else -1))
		}
	}
}

@(test)
separate_origins_are_counted_exactly :: proc(t: ^testing.T) {
	r := Rng{7}
	for _ in 0 ..< 3000 {
		masks: [9]u64
		n := below(&r, 10)
		for &m in masks[:n] {
			for _ in 0 ..< below(&r, 4) {m |= hl.bit(below(&r, 10))}
		}
		want := 0
		for set in 0 ..< 1 << uint(n) {
			used, size, fits := u64(0), 0, true
			for m, i in masks[:n] {
				if set >> uint(i) & 1 == 0 {continue}
				fits &&= m != 0 && m & used == 0
				used |= m
				size += 1
			}
			if fits {want = max(want, size)}
		}
		got, ok := hl.max_disjoint_root_count(masks[:n])
		testing.expect(t, ok && got == want)
	}
	many: [13]u64
	_, ok := hl.max_disjoint_root_count(many[:])
	testing.expect(t, !ok)
}

BASE := [8][4]i8{{0, -2, 2, 1}, {0, 0, 3, 4}, {0, 2, -2, 5}, {0, 1, 4, -3}, {0, -1, 1, 6}, {0, 3, -3, 2}, {1, 0, 2, -4}, {1, 2, -1, 3}}
law_no :: proc(i: int) -> hl.Law_Atom {return {gram = 0, p = BASE[i & 7]}}
// Relations by the list; bad ones lead to another law than the one that is there.
net_of :: proc(t: ^testing.T, n_nodes: int, edges: [][2]int, bad: [][2]int = nil) -> ^hl.Net {
	n := new(hl.Net)
	testing.expect(t, hl.net_init(n, 2048, 32, n_nodes, 100, 900))
	for e in edges {
		to := law_no(e[1])
		for b, i in bad {
			if b == e {to.p[3] += i8(9 + i)}
		}
		m, _ := hl.extract_compact_morphism(law_no(e[0]), to)
		testing.expect(t, hl.net_relate(n, e[0], e[1], m))
	}
	testing.expect(t, hl.net_encode(n))
	return n
}
lying :: proc(src, dst: int, add: i8) -> hl.Law_Atom {
	m, _ := hl.extract_compact_morphism(law_no(src), law_no(dst))
	inv, _ := hl.invert_morphism_checked(m)
	lie := law_no(dst)
	lie.p[3] += add
	l, _ := hl.apply_morphism_checked(lie, inv)
	return l
}

@(test)
nets_have_limits :: proc(t: ^testing.T) {
	n := new(hl.Net)
	defer free(n)
	testing.expect(t, !hl.net_init(n, 2048, 16, 65, 1, 2) && !hl.net_init(n, 2048, 16, 0, 1, 2) && !hl.net_init(n, 100, 16, 8, 1, 2))
	testing.expect(t, hl.net_init(n, 2048, 16, 64, 1, 2))
	testing.expect(t, !hl.net_relate(n, 0, 0, {}) && !hl.net_relate(n, 0, 64, {}) && !hl.net_relate(n, -1, 1, {}) && !hl.net_relate(n, 0, 1, {gram = 7}))
	testing.expect(t, hl.net_relate(n, 0, 1, {}) && !hl.net_relate(n, 0, 1, {p = {0, 0, 1, 0, 0}}))
	for i in 1 ..< 64 {testing.expect(t, hl.net_relate(n, i, 0, {}))}
	testing.expect(t, !hl.net_relate(n, 5, 6, {}) && n.n_edges == 64 && n.n_morphs == 1)
	testing.expect(t, !hl.encode_banked_hologram(&n.holo, {{0, 9, 0}}, n.nodes[:4], n.morphs[:1]) && !hl.encode_banked_hologram(&n.holo, {{0, 1, 1}}, n.nodes[:4], n.morphs[:1]))
}

@(test)
votes_are_weighed :: proc(t: ^testing.T) {
	n := net_of(t, 7, {{0, 6}, {1, 6}, {2, 6}, {3, 6}, {4, 6}})
	defer free(n)
	rec: [7]hl.Law_Record
	set :: proc(rec: []hl.Law_Record, i: int, roots: u64, add: i8) {rec[i] = {law = lying(i, 6, add), root_mask = roots, tier = .DERIVED, active = true}}
	ask :: proc(n: ^hl.Net, rec: []hl.Law_Record) -> hl.Verdict {return hl.resurrect_one_node_firewall(n, rec, 6)}
	set(rec[:], 0, 0b1, 0)
	testing.expect(t, ask(n, rec[:]).status == .CONTESTED_PLURALITY) // one voice
	set(rec[:], 1, 0b10, 0)
	v := ask(n, rec[:])
	testing.expect(t, v.status == .RESURRECTED_INDEP && v.tier == .INDEP_INTERNAL && v.root_mask == 0b11 && v.edge_mask == 0b11 && v.support == 2 && v.law == law_no(6))
	set(rec[:], 1, 0b11, 0) // shares an origin
	v = ask(n, rec[:])
	testing.expect(t, v.status == .RESURRECTED_DERIVED && v.tier == .DERIVED && v.accused == 0 && v.law == law_no(6))
	set(rec[:], 2, 0b100, 5) // and is contradicted
	v = ask(n, rec[:])
	testing.expect(t, v.status == .CONTESTED_SHARED_ROOT && v.accused == 0 && v.tier == .NONE && v.law == {})
	// Three against two by count, two against two by origin.
	set(rec[:], 1, 0b10, 0)
	set(rec[:], 3, 0b1, 0)
	set(rec[:], 4, 0b10000, 5)
	testing.expect(t, ask(n, rec[:]).status == .CONTESTED_SHARED_ROOT)
	rec[4].root_mask = 0b100 // now the dissenters are one origin too
	v = ask(n, rec[:])
	testing.expect(t, v.status == .RESURRECTED_UNMASKED && v.accused == 0b10100 && v.agree == 0b01011 && v.flags & hl.FLAG_LAW_OR_EDGE != 0)
	// Every two share an origin, though no origin is common to all three.
	ring := rec
	ring[0].root_mask, ring[1].root_mask, ring[3].root_mask = 0b011, 0b110, 0b101
	ring[2].active, ring[4].active = false, false
	v = ask(n, ring[:])
	testing.expect(t, v.status == .RESURRECTED_DERIVED && v.support == 1)
	rec[2].quarantined = true
	rec[4].tier = .NONE
	v = ask(n, rec[:])
	testing.expect(t, v.status == .RESURRECTED_INDEP && v.n_valid == 3)
	for &r in rec[:5] {r.root_mask |= 1 << 6}
	testing.expect(t, ask(n, rec[:]).status == .REFUSED_CIRCULAR)
	rec = {}
	testing.expect(t, ask(n, rec[:]).status == .ORPHAN_UNRECOVERABLE)
}

@(test)
too_many_votes_decide_nothing :: proc(t: ^testing.T) {
	edges: [13][2]int
	for &e, i in edges {e = {i, 13}}
	n := net_of(t, 14, edges[:])
	defer free(n)
	rec: [14]hl.Law_Record
	for i in 0 ..< 12 {rec[i] = hl.original(i, law_no(i))}
	testing.expect(t, hl.resurrect_one_node_firewall(n, rec[:], 13).support == 12)
	rec[12] = hl.original(12, law_no(12))
	v := hl.resurrect_one_node_firewall(n, rec[:], 13)
	testing.expect(t, v.status == .REFUSED_DOMAIN_INVALID && v.flags == hl.FLAG_TOO_MANY && v.tier == .NONE)
}

run :: proc(n: ^hl.Net, c: ^hl.Cascade, survivors: []hl.Law_Record) {
	hl.cascade_begin(c, survivors)
	hl.cascading_resurrect_firewall(n, c)
}

// 0 and 1 lie together about 5, and 6 was built on 5 before 0 and 1 were unmasked at 7.
@(test)
what_rests_on_liars_falls_with_them :: proc(t: ^testing.T) {
	n := net_of(t, 9, {{0, 5}, {1, 5}, {5, 6}, {0, 6}, {5, 8}, {6, 8}, {2, 7}, {3, 7}, {4, 7}, {8, 7}, {0, 7}, {1, 7}})
	defer free(n)
	c := new(hl.Cascade)
	defer free(c)
	rec: [9]hl.Law_Record
	for i in 0 ..< 5 {rec[i] = hl.original(i, law_no(i))}
	rec[0].law, rec[1].law = lying(0, 5, 4), lying(1, 5, 4)
	// In the first wave 7 is decided and accuses both. Nothing that rests on them is left at the end.
	run(n, c, rec[:])
	testing.expect(t, c.unmasked == 0b11 && c.records[7].law == law_no(7))
	for i in ([3]int{5, 6, 8}) {testing.expect(t, !hl.usable(c.records[i]))}
	testing.expect(t, hl.active_mask(c) == 0b10011100)
}

// The honest 2 is outvoted by 0 and 1 in the first wave; in a later one 0 and 1 are unmasked and 2 is heard again.
@(test)
an_honest_node_is_acquitted :: proc(t: ^testing.T) {
	edges := [][2]int{{0, 5}, {1, 5}, {2, 5}, {3, 6}, {4, 6}, {8, 6}, {0, 7}, {1, 7}, {6, 7}, {3, 7}, {4, 7}, {8, 7}}
	n := net_of(t, 9, edges)
	defer free(n)
	c := new(hl.Cascade)
	defer free(c)
	rec: [9]hl.Law_Record
	for i in ([?]int{0, 1, 2, 3, 4, 8}) {rec[i] = hl.original(i, law_no(i))}
	rec[0].law, rec[1].law = lying(0, 5, 4), lying(1, 5, 4)
	run(n, c, rec[:])
	testing.expect(t, c.unmasked == 0b11 && c.records[2].law == law_no(2) && hl.usable(c.records[2]))
	testing.expect(t, !hl.usable(c.records[5])) // only 2 is left to speak for it

	// Now the unmasking comes a wave later than the lie: 7 hears 3, 4 and 8 only through nodes still to be rebuilt.
	late := net_of(t, 16, {{0, 5}, {1, 5}, {2, 5}, {3, 9}, {4, 9}, {8, 10}, {11, 10}, {12, 13}, {14, 13}, {9, 7}, {10, 7}, {13, 7}, {0, 7}, {1, 7}, {5, 15}, {2, 15}})
	defer free(late)
	more: [16]hl.Law_Record
	for i in ([?]int{0, 1, 2, 3, 4, 8, 11, 12, 14}) {more[i] = hl.original(i, law_no(i))}
	more[0].law, more[1].law = rec[0].law, rec[1].law
	run(late, c, more[:])
	testing.expect(t, c.unmasked == 0b11 && c.acquitted == 0b100 && c.withdrawn == 1 << 5 && c.waves == 2)
	testing.expect(t, hl.usable(c.records[2]) && c.records[2].law == law_no(2) && !hl.usable(c.records[5]) && !hl.usable(c.records[0]))
	r := hl.cascade_receipt(&{}, late, c)
	testing.expect(t, r.status_u8 == .ORPHAN_UNRECOVERABLE && r.flags_u16 == hl.FLAG_WITHDRAWN && r.aux_u64 == 0b11)
}

// Two liars found out in the third wave. By then 5 and 8 rest on them, and 6 rests on 5 and 8 alone: nobody who speaks
// for 6 is accused, and it falls all the same.
@(test)
what_rests_on_the_fallen_falls :: proc(t: ^testing.T) {
	n := net_of(t, 19, {{0, 5}, {1, 5}, {0, 8}, {1, 8}, {5, 6}, {8, 6}, {2, 9}, {3, 9}, {4, 10}, {11, 10}, {12, 13}, {14, 13}, {9, 16}, {2, 16}, {10, 17}, {4, 17}, {13, 18}, {12, 18}, {16, 7}, {17, 7}, {18, 7}, {0, 7}, {1, 7}})
	defer free(n)
	c := new(hl.Cascade)
	defer free(c)
	rec: [19]hl.Law_Record
	for i in ([?]int{0, 1, 2, 3, 4, 11, 12, 14, 15}) {rec[i] = hl.original(i, law_no(i))}
	rec[0].law, rec[1].law = lying(0, 5, 4), lying(1, 5, 4)
	hl.cascade_begin(c, rec[:])
	hl.cascading_resurrect_firewall(n, c, 2)
	testing.expect(t, hl.usable(c.records[6]) && c.records[6].law != law_no(6) && c.unmasked == 0 && !c.settled)
	run(n, c, rec[:])
	testing.expect(t, c.unmasked == 0b11 && c.withdrawn == 0b1_0110_0000 && c.records[7].law == law_no(7) && c.waves == 3 && c.settled)
	for i in ([3]int{5, 6, 8}) {testing.expect(t, !hl.usable(c.records[i]))}
}

// Two bad relations agree on a wrong law for 5 before three rebuilt witnesses arrive. 0 and 1 are confirmed at 12, so
// nobody is accused, and the law is replaced.
@(test)
a_contradicted_law_is_replaced :: proc(t: ^testing.T) {
	n := new(hl.Net)
	defer free(n)
	testing.expect(t, hl.net_init(n, 2048, 32, 13, 100, 900))
	for e in ([?][2]int{{0, 5}, {1, 5}, {2, 6}, {3, 6}, {4, 7}, {8, 7}, {10, 9}, {11, 9}, {6, 5}, {7, 5}, {9, 5}, {0, 12}, {1, 12}, {2, 12}, {3, 12}}) {
		to := law_no(e[1])
		if e[1] == 5 && e[0] < 2 {to.p[3] += 9}
		m, _ := hl.extract_compact_morphism(law_no(e[0]), to)
		testing.expect(t, hl.net_relate(n, e[0], e[1], m))
	}
	testing.expect(t, hl.net_encode(n))
	c := new(hl.Cascade)
	defer free(c)
	rec: [13]hl.Law_Record
	for i in ([?]int{0, 1, 2, 3, 4, 8, 10, 11}) {rec[i] = hl.original(i, law_no(i))}
	hl.cascade_begin(c, rec[:])
	hl.cascading_resurrect_firewall(n, c, 1)
	testing.expect(t, c.records[5].law != law_no(5) && hl.usable(c.records[5]))
	run(n, c, rec[:])
	testing.expect(t, c.records[5].law == law_no(5) && c.unmasked == 0 && c.blamed_edges == 0b11 && c.settled && hl.active_mask(c) == 1 << 13 - 1)
}

// Without the poison the same wave rebuilds and cures; with one bad relation the witness stays in the clear.
@(test)
relation_or_witness :: proc(t: ^testing.T) {
	edges := [][2]int{{0, 3}, {1, 3}, {2, 3}, {0, 4}, {1, 4}, {2, 4}, {0, 1}, {2, 1}}
	n := net_of(t, 5, edges, {{1, 3}})
	defer free(n)
	c := new(hl.Cascade)
	defer free(c)
	rec: [5]hl.Law_Record
	for i in 0 ..< 3 {rec[i] = hl.original(i, law_no(i))}
	run(n, c, rec[:])
	testing.expect(t, c.unmasked == 0 && c.blamed_edges == 0b10 && hl.active_mask(c) == 0b11111 && c.waves == 1)
	// Bad at both ends: nobody confirms 1 any more, so 1 is accused. Then its very law comes back over 0 and 2, which
	// clears it and leaves only the relations to blame.
	both := net_of(t, 5, edges, {{1, 3}, {1, 4}})
	defer free(both)
	run(both, c, rec[:])
	testing.expect(t, c.unmasked == 0 && c.acquitted == 0b10 && c.cured == 0 && c.blamed_edges == 0b10010 && c.settled && c.records[1].law == law_no(1) && c.records[1].root_mask == 0b101 && c.waves == 2)
	// Two verdicts of equal weight against each other's witnesses: neither stands.
	stuck := net_of(t, 6, {{0, 4}, {1, 4}, {2, 4}, {2, 5}, {3, 5}, {0, 5}})
	defer free(stuck)
	pair: [6]hl.Law_Record
	for i in 0 ..< 4 {pair[i] = hl.original(i, law_no(i))}
	pair[0].law, pair[1].law = lying(0, 4, 4), lying(1, 4, 4)
	run(stuck, c, pair[:])
	testing.expect(t, c.unmasked == 0 && c.waves == 0 && !hl.usable(c.records[4]) && !hl.usable(c.records[5]))
}

@(test)
waves_stop_at_the_limit :: proc(t: ^testing.T) {
	n := net_of(t, 8, {{0, 2}, {1, 2}, {1, 3}, {2, 3}, {2, 4}, {3, 4}, {3, 5}, {4, 5}, {4, 6}, {5, 6}, {5, 7}, {6, 7}})
	defer free(n)
	c := new(hl.Cascade)
	defer free(c)
	rec: [8]hl.Law_Record
	for i in 0 ..< 2 {rec[i] = hl.original(i, law_no(i))}
	hl.cascade_begin(c, rec[:])
	hl.cascading_resurrect_firewall(n, c, 3)
	testing.expect(t, hl.cascade_receipt(&{}, n, c).flags_u16 == hl.FLAG_UNSETTLED)
	testing.expect(t, !c.settled && c.waves == 3 && hl.active_mask(c) == 0b11111 && c.burned == 6)
	run(n, c, rec[:])
	testing.expect(t, c.waves == 6 && hl.active_mask(c) == 0xff && c.records[7].tier == .DERIVED && c.records[7].edge_mask == 0b1111_1111_1111)
}

@(test)
probes_and_rivals :: proc(t: ^testing.T) {
	narrow := c1(3, 4, 5) // speaks at one place only, so other points at that place must do
	st, tier := hl.verify_external_probes_strict(narrow, {{3, 0, 0, 5}, {3, 1, 0, 5}}, nil)
	testing.expect(t, st == .OK && tier == .EXT_VERIFIED)
	st, _ = hl.verify_external_probes_strict(narrow, {{3, 0, 0, 5}, {3, 0, 0, 5}, {2, 0, 0, 0}}, nil)
	testing.expect_value(t, st, hl.Status.REFUSED_INACTIVE_PROBES)
	line := c2(1, 1, 2, 1)
	st, _ = hl.verify_external_probes_strict(line, {{3, 0, 1, 7}, {3, 0, 3, 7}}, nil)
	testing.expect_value(t, st, hl.Status.REFUSED_INACTIVE_PROBES)
	st, _ = hl.verify_external_probes_strict(line, {{3, 0, 1, 7}, {3, 0, 3, 7}, {4, 0, 3, 9}}, {line}) // itself is no rival
	testing.expect_value(t, st, hl.Status.OK)
	on_x1 := hl.Law_Atom{gram = 0, feat = 1, p = {0, 0, 2, 1}}
	st, _ = hl.verify_external_probes_strict(on_x1, {{1, 3, 0, 7}, {2, 3, 0, 7}}, nil)
	testing.expect_value(t, st, hl.Status.REFUSED_INACTIVE_PROBES)
	at, gap, none := hl.select_active_discriminating_probe(line, narrow, nil, {0})
	testing.expect(t, none == .REFUSED_VACUOUS_PROBES && gap == 0 && at == {})
	_, _, none = hl.select_active_discriminating_probe(line, c1(4, 3, 1), {0}, {0})
	testing.expect_value(t, none, hl.Status.REFUSED_DOMAIN_INVALID)
	// The largest gap lies where both laws speak, away from the borders and the middle of either axis.
	a, b := hl.Law_Atom{gram = 1, feat = 1, p = {5, 7, 9, 0}}, hl.Law_Atom{gram = 1, p = {2, 4, -9, 0}}
	dom := [17]i32{-8, -7, -6, -5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5, 6, 7, 8}
	at, gap, none = hl.select_active_discriminating_probe(a, b, dom[:], {0, 1})
	testing.expect(t, gap == 18 && at.x0 == 2 && at.x1 == 5 && none == .OK)
}

@(test)
analogies :: proc(t: ^testing.T) {
	r := hl.synthesize_analogy_firewall(c1(0, 2, 5), c1(0, 2, 60), c1(0, 2, 30), {{0, 0, 0, 35}, {1, 0, 0, 35}}) // 30 + 55 is no valid law
	testing.expect(t, r.status == .ANALOGY_CERTIFIED && r.n == 1 && r.laws[0].p[2] == 35)
	r = hl.synthesize_analogy_firewall(c1(0, 2, 5), c1(0, 2, 60), c1(0, 2, 30), nil)
	testing.expect(t, r.status == .REFUSED_VACUOUS_PROBES && r.n == 1 && r.tier == .NONE)
	r = hl.synthesize_analogy_firewall(c1(0, 2, 5), c1(0, 2, 7), c1(0, 2, 30), {{0, 0, 0, 99}})
	testing.expect(t, r.status == .REFUSED_CONTRADICTION && r.n == 0)
	r = hl.synthesize_analogy_firewall(c1(0, 2, 5), c1(0, 2, 7), c0(0, 0, 0, 1, 1), nil)
	testing.expect_value(t, r.status, hl.Status.REFUSED_GRAMMAR_MISMATCH)
	r = hl.synthesize_analogy_firewall(c1(0, 2, 5), c1(2, 2, 7), c1(0, 2, 5), nil)
	testing.expect_value(t, r.status, hl.Status.REFUSED_DOMAIN_INVALID)
	r = hl.synthesize_analogy_firewall(c1(0, 2, 5), c1(10, 12, 5), c1(10, 12, 5), nil) // would end at 22
	testing.expect_value(t, r.status, hl.Status.REFUSED_DOMAIN_INVALID)
}

@(test)
worlds :: proc(t: ^testing.T) {
	st, missing := hl.verify_cross_world_analogy(hl.AXIOM_INVERSE | hl.AXIOM_LEFT_UNIT, hl.AXIOM_LEFT_UNIT | hl.AXIOM_RIGHT_UNIT)
	testing.expect(t, st == .REFUSED_CROSS_WORLD && missing == hl.AXIOM_INVERSE)
	st, _ = hl.verify_cross_world_analogy(1 << 9, 1 << 9) // nobody knows what that axiom is
	testing.expect_value(t, st, hl.Status.REFUSED_CROSS_WORLD)
	st, _ = hl.verify_cross_world_analogy(0, hl.AXIOMS_ALL)
	testing.expect_value(t, st, hl.Status.REFUSED_CROSS_WORLD)
}

@(test)
storage :: proc(t: ^testing.T) {
	for c in ([3][8]int{{8, 2, 16, 16, 16, 4408, 336, 50}, {64, 8, 192, 32, 16, 5552, 2112, 386}, {512, 32, 1536, 64, 32, 17744, 15104, 3074}}) {
		s := hl.compute_storage_breakdown(c[0], c[1], c[2], c[3], c[4], 2048)
		testing.expect(t, s.holo_total == c[5] && s.exact_graph == c[6] && s.delta_code == c[7] && s.explicit_3x == 24 * c[0])
	}
}

@(test)
sealed_file :: proc(t: ^testing.T) {
	l := hl.Ledger{root = hl.CHAIN_SEED}
	records: [3]hl.Holo_Law_Receipt_64
	for &r, i in records {r = hl.probe_receipt(&l, law_no(i), .OK, .EXT_VERIFIED, i)}
	file, work: [cold.HEAD + 3 * cold.RECORD + cold.DIGEST]u8
	n := cold.encode(records[:], file[:])
	testing.expect(t, n == len(file) && cold.encode(records[:], file[:n - 1]) == 0 && cold.encode(nil, file[:]) == 0)
	back: [3]hl.Holo_Law_Receipt_64
	count, fault := cold.decode(file[:], back[:])
	testing.expect(t, count == 3 && fault == .NONE && back == records)
	_, fault = cold.decode(file[:], back[:2])
	testing.expect_value(t, fault, cold.Fault.SIZE)
	for i in 0 ..< len(file) {
		work = file
		work[i] ~= 1
		_, fault = cold.decode(work[:], back[:])
		testing.expect(t, fault != .NONE)
		cold.digest_of(work[:len(file) - cold.DIGEST], work[len(file) - cold.DIGEST:])
		_, fault = cold.decode(work[:], back[:])
		testing.expect(t, fault != .NONE || i >= len(file) - cold.DIGEST)
	}
	base := records[1]
	root := hl.chain_root(7, &base)
	words := transmute([8]u64)base
	for i in 0 ..< 8 {
		other := words
		other[i] ~= 1 << 40
		r := transmute(hl.Holo_Law_Receipt_64)other
		testing.expect(t, (hl.chain_root(7, &r) == root) == (i == 5))
	}
}
