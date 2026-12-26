// Gates HL-G1 to HL-G9 and the memory part of HL-G0. Everything measured goes into the result file under a name, so
// that the checker can work it out again without this program.
package main

import hl "../src"
import "../cold"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"

Report :: struct {
	b:       strings.Builder,
	failed:  int,
	checks:  int,
	records: [cold.MAX_RECORDS]hl.Holo_Law_Receipt_64,
	n:       int,
	ledger:  hl.Ledger,
	net:     hl.Net,
	c:       hl.Cascade,
}

put :: proc(r: ^Report, name: string, v: int) {fmt.sbprintf(&r.b, ",\n  \"%s\": %d", name, v)}
put_u :: proc(r: ^Report, name: string, v: u64) {fmt.sbprintf(&r.b, ",\n  \"%s\": %d", name, v)}
check :: proc(r: ^Report, ok: bool, what: string) {
	r.checks += 1
	if !ok {
		r.failed += 1
		fmt.printfln("  FAILED %s", what)
	}
}
keep :: proc(r: ^Report, receipt: hl.Holo_Law_Receipt_64) {
	r.records[r.n] = receipt
	r.n += 1
}
gate :: proc(r: ^Report, name: string, was: int, text: string) {
	fmt.printfln("%s %s  %s", name, "PASS" if r.failed == was else "FAIL", text)
}

put_verdict :: proc(r: ^Report, name: string, v: hl.Verdict) {
	put(r, fmt.tprintf("%s.status", name), int(v.status))
	put(r, fmt.tprintf("%s.belnap", name), int(hl.belnap_of(v.status)))
	put(r, fmt.tprintf("%s.tier", name), int(v.tier))
	put_u(r, fmt.tprintf("%s.law", name), hl.pack_law(v.law))
	put_u(r, fmt.tprintf("%s.roots", name), v.root_mask)
	put_u(r, fmt.tprintf("%s.edges", name), v.edge_mask)
	put_u(r, fmt.tprintf("%s.accused", name), v.accused)
	put(r, fmt.tprintf("%s.valid", name), v.n_valid)
	keep(r, hl.verdict_receipt(&r.ledger, v))
}
put_cascade :: proc(r: ^Report, name: string) {
	c := &r.c
	put(r, fmt.tprintf("%s.waves", name), c.waves)
	put(r, fmt.tprintf("%s.settled", name), int(c.settled))
	put(r, fmt.tprintf("%s.burned", name), c.burned)
	put_u(r, fmt.tprintf("%s.unmasked", name), c.unmasked)
	put_u(r, fmt.tprintf("%s.cured", name), c.cured)
	put_u(r, fmt.tprintf("%s.acquitted", name), c.acquitted)
	put_u(r, fmt.tprintf("%s.withdrawn", name), c.withdrawn)
	put_u(r, fmt.tprintf("%s.blamed_edges", name), c.blamed_edges)
	put_u(r, fmt.tprintf("%s.active", name), hl.active_mask(c))
	put_u(r, fmt.tprintf("%s.records", name), records_digest(c.records[:r.net.n_nodes]))
	put_u(r, fmt.tprintf("%s.hologram", name), hologram_digest(&r.net.holo))
	keep(r, hl.cascade_receipt(&r.ledger, &r.net, c))
}
exact :: proc(c: ^hl.Cascade, laws: []hl.Law_Atom) -> (n: int) {
	for l, i in laws {n += int(hl.usable(c.records[i]) && c.records[i].law == l)}
	return
}

NODES :: u64(0xA300_0001)
new_net :: proc(r: ^Report, morph_seed: u64, n_nodes := 8) {check(r, hl.net_init(&r.net, 2048, 16, n_nodes, NODES, morph_seed), "net")}

run_g1 :: proc(r: ^Report) {
	was := r.failed
	new_net(r, 0xB300_0001)
	for i in 0 ..< 5 {check(r, hl.net_relate(&r.net, i, 5, {}), "relation")}
	check(r, hl.net_encode(&r.net), "encode")
	laws := [5]hl.Law_Atom{c0(0, 0, 0, 2, 1), c0(0, 0, 0, 2, 1), c0(0, 0, 0, 3, 5), c0(0, 0, 0, -4, 2), c0(0, 0, 0, 1, -7)}
	records: [8]hl.Law_Record
	for l, i in laws {records[i] = hl.original(i, l)}
	split := hl.resurrect_one_node_firewall(&r.net, records[:], 5)
	put_verdict(r, "g1.split", split)
	check(r, split.status == .CONTESTED_PLURALITY && split.tier == .NONE && split.accused == 0, "2-1-1-1 is no majority")
	records[2].law = laws[0]
	most := hl.resurrect_one_node_firewall(&r.net, records[:], 5)
	put_verdict(r, "g1.majority", most)
	check(r, most.status == .RESURRECTED_UNMASKED && most.tier == .INDEP_INTERNAL && most.accused == 0b11000 && most.law == laws[0], "3-1-1 is one")
	records[4].active = false
	records[2].law = laws[2]
	records[3].law = laws[2]
	tie := hl.resurrect_one_node_firewall(&r.net, records[:], 5)
	put_verdict(r, "g1.tie", tie)
	check(r, tie.status == .CONTESTED_TIE && tie.accused == 0, "2-2 is a tie")
	gate(r, "HL-G1", was, fmt.tprintf("2-1-1-1 %v, 3-1-1 %v accusing %b, 2-2 %v", split.status, most.status, most.accused, tie.status))
}

TRIPLE_EDGES := [18][2]int{{0, 3}, {1, 3}, {2, 3}, {0, 4}, {1, 4}, {2, 4}, {0, 5}, {1, 5}, {2, 5}, {0, 6}, {1, 6}, {2, 6}, {0, 7}, {1, 7}, {2, 7}, {0, 1}, {2, 1}, {3, 1}}
TRIPLE_SEEDS :: 200
triple_run :: proc(r: ^Report, clean: ^hl.Hologram, flips: int, seed: u64) {
	r.net.holo = clean^
	flip_banks(&r.net.holo, flips, seed)
	survivors: [8]hl.Law_Record
	for i in 0 ..< 3 {survivors[i] = hl.original(i, LAWS8[i])}
	survivors[1].law = c0(0, 0, 0, 3, 11) // poisoned: b is 11, not 4
	hl.cascade_begin(&r.c, survivors[:])
	hl.cascading_resurrect_firewall(&r.net, &r.c)
}

run_g2 :: proc(r: ^Report) {
	was := r.failed
	new_net(r, 0xC300_0001)
	for e in ([16][2]int{{0, 2}, {1, 2}, {0, 3}, {1, 3}, {0, 4}, {2, 4}, {3, 4}, {1, 5}, {2, 5}, {3, 5}, {2, 6}, {4, 6}, {5, 6}, {3, 7}, {4, 7}, {5, 7}}) {
		check(r, relate(&r.net, LAWS8[:], e[0], e[1]), "relation")
	}
	check(r, hl.net_encode(&r.net), "encode")
	survivors: [8]hl.Law_Record
	for i in 0 ..< 2 {survivors[i] = hl.original(i, LAWS8[i])}
	hl.cascade_begin(&r.c, survivors[:])
	hl.cascading_resurrect_firewall(&r.net, &r.c)
	put_cascade(r, "g2.burned75")
	c := &r.c
	check(r, exact(c, LAWS8[:]) == 8 && c.waves == 3 && c.burned == 6 && c.unmasked == 0, "6 of 8 burned, all back in 3 waves")
	for i in 2 ..< 8 {
		check(r, c.records[i].root_mask == 0b11, "roots of a rebuilt law")
		check(r, c.records[i].tier == (.INDEP_INTERNAL if i < 4 else .DERIVED), "tier of a rebuilt law")
	}

	new_net(r, 0xC310_0001)
	for e in TRIPLE_EDGES {check(r, relate(&r.net, LAWS8[:], e[0], e[1]), "relation")}
	check(r, hl.net_encode(&r.net), "encode")
	clean := r.net.holo
	triple_run(r, &clean, 717, 35)
	put_cascade(r, "g2.triple")
	check(r, exact(c, LAWS8[:]) == 8 && c.waves == 2 && c.burned == 5 && c.unmasked == 0b10 && c.cured == 0b10, "burned, poisoned and flipped, all back in 2 waves")
	waves := c.waves

	// The same with 200 other sets of flipped bits.
	all_back, laws_back, wrong, innocent, caught := 0, 0, 0, 0, 0
	for s in 0 ..< TRIPLE_SEEDS {
		triple_run(r, &clean, 717, 100_000 + u64(s) * 10_000)
		n := exact(c, LAWS8[:])
		laws_back += n
		all_back += int(n == 8)
		wrong += hl.ones(hl.active_mask(c)) - n
		innocent += int(c.unmasked &~ 0b10 != 0)
		caught += int(c.unmasked == 0b10)
	}
	put(r, "g2.triple_seeds.all_back", all_back)
	put(r, "g2.triple_seeds.laws_back", laws_back)
	put(r, "g2.triple_seeds.wrong_laws", wrong)
	put(r, "g2.triple_seeds.innocent_accused", innocent)
	put(r, "g2.triple_seeds.liar_caught", caught)
	check(r, innocent == 0, "nobody innocent accused under any flips")
	gate(r, "HL-G2", was, fmt.tprintf("75%% burned: 8/8 in 3 waves; triple: 8/8 in %d; other flips: all back %d/%d, laws %d/%d, wrong %d, liar caught %d", waves, all_back, TRIPLE_SEEDS, laws_back, 8 * TRIPLE_SEEDS, wrong, caught))
}

carried :: proc(r: ^Report, law: hl.Law_Atom, src, dst: int) -> hl.Law_Atom {
	m, _ := hl.extract_compact_morphism(LAWS8[src], LAWS8[dst])
	d, st := hl.apply_morphism_checked(law, m)
	check(r, st == .OK, "carried law is valid")
	return d
}
// The law at src that a sound relation carries to law at dst.
conjugate :: proc(r: ^Report, law: hl.Law_Atom, src, dst: int) -> hl.Law_Atom {
	m, _ := hl.extract_compact_morphism(LAWS8[src], LAWS8[dst])
	inv, _ := hl.invert_morphism_checked(m)
	d, st := hl.apply_morphism_checked(law, inv)
	check(r, st == .OK, "conjugated law is valid")
	return d
}

run_g3 :: proc(r: ^Report) {
	was := r.failed
	bad0 := c0(0, 0, -2, 2, 9)
	from2, from3 := carried(r, bad0, 0, 2), carried(r, bad0, 0, 3)

	new_net(r, 0xD300_0001)
	for s in ([3]int{2, 3, 1}) {check(r, relate(&r.net, LAWS8[:], s, 4), "relation")}
	check(r, hl.net_encode(&r.net), "encode")
	records: [8]hl.Law_Record
	records[1] = hl.original(1, LAWS8[1])
	records[2] = {law = from2, root_mask = 1, edge_mask = 1 << 10, tier = .DERIVED, active = true}
	records[3] = {law = from3, root_mask = 1, edge_mask = 1 << 11, tier = .DERIVED, active = true}
	shared := hl.resurrect_one_node_firewall(&r.net, records[:], 4)
	put_verdict(r, "g3.shared", shared)
	check(r, shared.status == .CONTESTED_SHARED_ROOT && shared.accused == 0, "two children of one liar do not outvote an original")
	records[1].active = false
	alone := hl.resurrect_one_node_firewall(&r.net, records[:], 4)
	put_verdict(r, "g3.single_root", alone)
	check(r, alone.status == .CONTESTED_SHARED_ROOT && alone.tier == .NONE, "nor certify anything among themselves")
	records[2].root_mask, records[3].root_mask = 0, 0
	nameless := hl.resurrect_one_node_firewall(&r.net, records[:], 4)
	put_verdict(r, "g3.no_origin", nameless)
	check(r, nameless.status == .ORPHAN_UNRECOVERABLE && nameless.flags == hl.FLAG_NO_ORIGIN, "witnesses that name no origin do not count")

	new_net(r, 0xE300_0001)
	for s in ([2]int{2, 3}) {check(r, relate(&r.net, LAWS8[:], s, 0), "relation")}
	check(r, hl.net_encode(&r.net), "encode")
	records = {}
	records[2] = {law = from2, root_mask = 0b100001, edge_mask = 1 << 20, tier = .DERIVED, active = true}
	records[3] = {law = from3, root_mask = 0b1000001, edge_mask = 1 << 21, tier = .DERIVED, active = true}
	circle := hl.resurrect_one_node_firewall(&r.net, records[:], 0)
	put_verdict(r, "g3.circular", circle)
	check(r, circle.status == .REFUSED_CIRCULAR && hl.belnap_of(circle.status) == .FALSE, "a law does not vouch for itself")

	new_net(r, 0xF300_0001)
	healthy: [8]hl.Law_Record
	for i in 0 ..< 3 {healthy[i] = hl.original(i, LAWS8[i])}
	to: [3]hl.Morph_Atom
	for d, i in ([3]hl.Law_Atom{LAWS8[3], c0(0, 0, 1, 4, 15), c0(0, 0, 1, -2, 7)}) {
		to[i], _ = hl.extract_compact_morphism(LAWS8[i], d)
		check(r, hl.net_relate(&r.net, i, 3, to[i]), "relation")
	}
	check(r, hl.net_encode(&r.net), "encode")
	edges := hl.resurrect_one_node_firewall(&r.net, healthy[:], 3)
	put_verdict(r, "g3.bad_edges", edges)
	check(r, hl.belnap_of(edges.status) == .CONTESTED && edges.accused == 0, "two bad relations accuse nobody")

	// Two of three lie: first by adding 8 to b, which the relation 2 -> 3 turns into the opposite sign; then in concert.
	new_net(r, 0xF310_0001)
	for s in 0 ..< 3 {check(r, relate(&r.net, LAWS8[:], s, 3), "relation")}
	check(r, hl.net_encode(&r.net), "encode")
	check(r, r.net.codebook[0].flip == 0 && r.net.codebook[2].flip == 1, "one of the two relations turns the sign")
	naive := healthy
	naive[0].law.p[3] += 8
	naive[2].law.p[3] += 8
	split := hl.resurrect_one_node_firewall(&r.net, naive[:], 3)
	put_verdict(r, "g3.naive_lie", split)
	check(r, hl.belnap_of(split.status) == .CONTESTED && split.accused == 0, "the plain lie falls apart")
	LIE := c0(0, 0, 1, 4, 11)
	concert := healthy
	concert[0].law, concert[2].law = conjugate(r, LIE, 0, 3), conjugate(r, LIE, 2, 3)
	fooled := hl.resurrect_one_node_firewall(&r.net, concert[:], 3)
	put_verdict(r, "g3.concerted_lie", fooled)
	check(r, fooled.law == LIE && fooled.accused == 0b10, "the vote alone believes a concerted majority and accuses the honest one")
	outside: [4]hl.Probe
	for x, i in ([4]i32{-2, 1, 4, 7}) {outside[i] = {x, 0, 0, hl.eval_law(LAWS8[3], x, 0, 0)}}
	st, tier := hl.verify_external_probes_strict(fooled.law, outside[:], nil)
	put(r, "g3.concerted_lie.probes", int(st))
	check(r, st == .REFUSED_CONTRADICTION, "observations from outside do not")
	keep(r, hl.probe_receipt(&r.ledger, fooled.law, st, tier, 4))
	st, _ = hl.verify_external_probes_strict(LAWS8[3], outside[:], {fooled.law})
	put(r, "g3.true_law.probes", int(st))
	check(r, st == .OK, "and they pass the true law")

	// A lie that is believed at first and taken back: 0 and 1 vouch for 5 together, 2, 3 and 4 outvote them at 6.
	new_net(r, 0xF320_0001, 7)
	for e in ([7][2]int{{0, 5}, {1, 5}, {0, 6}, {1, 6}, {2, 6}, {3, 6}, {4, 6}}) {check(r, relate(&r.net, LAWS8[:], e[0], e[1]), "relation")}
	check(r, hl.net_encode(&r.net), "encode")
	lie5 := c0(1, 0, 3, -3, 9)
	five: [7]hl.Law_Record
	for i in 0 ..< 5 {five[i] = hl.original(i, LAWS8[i])}
	five[0].law, five[1].law = conjugate(r, lie5, 0, 5), conjugate(r, lie5, 1, 5)
	hl.cascade_begin(&r.c, five[:])
	hl.cascading_resurrect_firewall(&r.net, &r.c)
	put_cascade(r, "g3.liars_vouch")
	check(r, r.c.unmasked == 0b11 && !hl.usable(r.c.records[5]) && r.c.records[6].law == LAWS8[6], "what two unmasked liars vouched for is not kept")
	alone5 := hl.resurrect_one_node_firewall(&r.net, five[:], 5)
	put_verdict(r, "g3.liars_vouch.alone", alone5)
	check(r, alone5.law == lie5, "though that vote alone was unanimous")

	// One bad relation between sound laws: 1 -> 3 is wrong, 0, 1 and 2 all agree at 4.
	new_net(r, 0xF330_0001, 5)
	for e in ([6][2]int{{0, 3}, {1, 3}, {2, 3}, {0, 4}, {1, 4}, {2, 4}}) {
		m := to[1]
		if e != {1, 3} {m, _ = hl.extract_compact_morphism(LAWS8[e[0]], LAWS8[e[1]])}
		check(r, hl.net_relate(&r.net, e[0], e[1], m), "relation")
	}
	check(r, hl.net_encode(&r.net), "encode")
	hl.cascade_begin(&r.c, healthy[:5])
	hl.cascading_resurrect_firewall(&r.net, &r.c)
	put_cascade(r, "g3.one_bad_edge")
	check(r, r.c.unmasked == 0 && r.c.blamed_edges == 0b10 && exact(&r.c, LAWS8[:5]) == 5, "the relation is blamed, not the witness")
	gate(r, "HL-G3", was, fmt.tprintf("shared %v, circular %v, bad edges %v, plain lie %v, concerted lie %v then %v", shared.status, circle.status, edges.status, split.status, fooled.status, hl.Status.REFUSED_CONTRADICTION))
}

run_g4 :: proc(r: ^Report) {
	was := r.failed
	law := c0(0, 0, 2, 3, 1)
	rival := c0(0, 0, 1, 3, 1) // differs at x0 = 1 only
	Case :: struct {
		name:   string,
		law:    hl.Law_Atom,
		probes: []hl.Probe,
		rivals: []hl.Law_Atom,
		want:   hl.Status,
	}
	cases := [?]Case{
		{"empty", law, nil, nil, .REFUSED_VACUOUS_PROBES},
		{"inactive", law, {{-5, 0, 0, 0}, {-3, 0, 0, 0}, {-1, 0, 0, 0}, {1, 0, 0, 0}}, nil, .REFUSED_INACTIVE_PROBES},
		{"one_place", law, {{2, 0, 0, 7}, {2, 1, 0, 7}, {2, 2, 0, 7}}, nil, .REFUSED_INACTIVE_PROBES},
		{"one_point_c1", c1(0, -2, 3, 5), {{0, 0, 0, 5}, {0, 0, 0, 5}}, nil, .REFUSED_INACTIVE_PROBES},
		{"rival_left", law, {{2, 0, 0, 7}, {3, 0, 0, 10}}, {rival}, .REFUSED_NON_DISCRIM},
		{"contradiction", law, {{2, 0, 0, 7}, {3, 0, 0, 11}}, nil, .REFUSED_CONTRADICTION},
		{"bad_law", c1(0, 3, 3, 5), {{2, 0, 0, 7}}, nil, .REFUSED_DOMAIN_INVALID},
		{"good", law, {{2, 0, 0, 7}, {3, 0, 0, 10}, {1, 0, 0, 0}}, {rival}, .OK},
	}
	for c in cases {
		st, tier := hl.verify_external_probes_strict(c.law, c.probes, c.rivals)
		put(r, fmt.tprintf("g4.%s", c.name), int(st))
		put(r, fmt.tprintf("g4.%s.tier", c.name), int(tier))
		check(r, st == c.want && (tier == .EXT_VERIFIED) == (st == .OK), c.name)
		keep(r, hl.probe_receipt(&r.ledger, c.law, st, tier, len(c.probes)))
	}
	gate(r, "HL-G4", was, "empty, inactive, one place, one point twice, rival left, contradiction and bad law refused")
}

run_g5 :: proc(r: ^Report) {
	was := r.failed
	Case :: struct {
		name: string,
		a, b: hl.Law_Atom,
		ctxs: []u8,
		gap:  i64,
	}
	cases := [?]Case{{"reflection", c1(0, -2, 3, 8), c1(0, -2, 3, -2), CTX[:1], 10}, {"same_on_domain", c0(0, 0, -8, 2, 1), c0(0, 0, -10, 2, 1), CTX[:], 0}, {"two_axes", c1(1, 1, 5, 9), c0(0, 0, 3, -1, -4), CTX[:], 21}}
	for c in cases {
		at, gap, st := hl.select_active_discriminating_probe(c.a, c.b, DOM[:], c.ctxs)
		put(r, fmt.tprintf("g5.%s.gap", c.name), int(gap))
		put(r, fmt.tprintf("g5.%s.status", c.name), int(st))
		for v, k in ([3]int{int(at.x0), int(at.x1), int(at.ctx)}) {put(r, fmt.tprintf("g5.%s.at%d", c.name, k), v)}
		check(r, gap == c.gap && (st == .OBS_EQUIVALENT) == (gap == 0), c.name)
		keep(r, hl.discrim_receipt(&r.ledger, c.a, c.b, at, gap, st))
	}
	// Random pairs of any grammars. The checker looks for the best point over the whole domain.
	rng: Py_Random
	py_seed(&rng, 5)
	digest, sum, equal := u64(0), 0, 0
	for _ in 0 ..< DISCRIM_PAIRS {
		a := random_law(&rng, u8(py_between(&rng, 0, 2)))
		b := random_law(&rng, u8(py_between(&rng, 0, 2)))
		at, gap, st := hl.select_active_discriminating_probe(a, b, DOM[:], CTX[:])
		digest = fold(digest, {u64(at.x0 + 8), u64(at.x1 + 8), u64(at.ctx), u64(gap)})
		sum += int(gap)
		equal += int(st == .OBS_EQUIVALENT)
	}
	put(r, "g5.pairs.gap_sum", sum)
	put(r, "g5.pairs.equivalent", equal)
	put_u(r, "g5.pairs.digest", digest)
	gate(r, "HL-G5", was, fmt.tprintf("gap 10 found, equal laws on the domain named, %d random pairs", DISCRIM_PAIRS))
}
DISCRIM_PAIRS :: 300

// Which axioms hold among the given things, tried on all pairs and triples of them. Inverses are looked for among them.
axioms_of :: proc($N: int, op: proc(a, b: int) -> int, unit: int) -> (mask: u16) {
	mask = hl.AXIOMS_ALL
	for a in 0 ..< N {
		if op(unit, a) != a {mask &~= hl.AXIOM_LEFT_UNIT}
		if op(a, unit) != a {mask &~= hl.AXIOM_RIGHT_UNIT}
		if op(a, a) != a {mask &~= hl.AXIOM_IDEMPOTENT}
		has_inverse := false
		for b in 0 ..< N {
			has_inverse ||= op(a, b) == unit && op(b, a) == unit
			if op(a, b) != op(b, a) {mask &~= hl.AXIOM_COMMUTATIVE}
			for c in 0 ..< N {
				if op(op(a, b), c) != op(a, op(b, c)) {mask &~= hl.AXIOM_ASSOCIATIVE}
			}
		}
		if !has_inverse {mask &~= hl.AXIOM_INVERSE}
	}
	return
}
// The six orders of three things, one after the other.
S3 := [6][3]int{{0, 1, 2}, {0, 2, 1}, {1, 0, 2}, {1, 2, 0}, {2, 0, 1}, {2, 1, 0}}
permute :: proc(a, b: int) -> int {
	c: [3]int
	for i in 0 ..< 3 {c[i] = S3[b][S3[a][i]]}
	for s, i in S3 {
		if s == c {return i}
	}
	return -1
}
// Lists of bits, written as a number: a leading 1, then the bits; less one, so that the empty list is 0.
join_lists :: proc(a, b: int) -> int {
	tail, bits := b + 1, uint(0)
	for tail >> bits > 1 {bits += 1}
	return ((a + 1) << bits | (tail & (1 << bits - 1))) - 1
}

IDENTITIES :: 3000
run_g6 :: proc(r: ^Report) {
	was := r.failed
	law := c0(0, 0, 2, 3, 1)
	_, crossed := hl.morphism_receipt(&r.ledger, law, {gram = 1, p = {0, 2, 3, 5, 0}})
	keep(r, crossed)
	_, emptied := hl.morphism_receipt(&r.ledger, c1(0, 0, 3, 5), {gram = 1, p = {0, 4, 0, 0, 0}})
	keep(r, emptied)
	put(r, "g6.cross_grammar", int(crossed.status_u8))
	put(r, "g6.interval_emptied", int(emptied.status_u8))
	check(r, crossed.status_u8 == .REFUSED_GRAMMAR_MISMATCH, "a relation of intervals does not move a half-space")
	check(r, emptied.status_u8 == .REFUSED_DOMAIN_INVALID, "an interval is not turned inside out")

	failures := 0
	digest: u64
	order_matters := 0
	for gram in 0 ..< 3 {
		rng: Py_Random
		py_seed(&rng, 606 + u64(gram))
		for _ in 0 ..< IDENTITIES {
			l: [3]hl.Law_Atom
			for &x in l {x = random_law(&rng, u8(gram))}
			ab, _ := hl.extract_all_morphisms(l[0], l[1])
			bc, _ := hl.extract_all_morphisms(l[1], l[2])
			m1, m2 := ab[py_between(&rng, 0, 1)], bc[py_between(&rng, 0, 1)]
			there, _ := hl.apply_morphism_checked(l[0], m1)
			inv, _ := hl.invert_morphism_checked(m1)
			back, _ := hl.apply_morphism_checked(there, inv)
			step, _ := hl.apply_morphism_checked(there, m2)
			m12, _ := hl.compose_morphism_checked(m1, m2)
			once, _ := hl.apply_morphism_checked(l[0], m12)
			none, _ := hl.compose_morphism_checked(m1, inv)
			m21, _ := hl.compose_morphism_checked(m2, m1)
			packed, fits := hl.pack_morphism(m1)
			ok := there == l[1] && back == l[0] && step == l[2] && once == l[2] && none == {gram = u8(gram)}
			ok &&= fits && hl.unpack_morphism(packed) == m1
			failures += int(!ok)
			order_matters += int(m21 != m12)
			for m in ([3]hl.Morph_Atom{m1, inv, m12}) {
				w := [6]u64{0 = u64(m.flip)}
				for p, k in m.p {w[k + 1] = u64(i64(p))}
				digest = fold(digest, w[:])
			}
		}
	}
	put(r, "g6.identity_failures", failures)
	put(r, "g6.order_matters", order_matters)
	put_u(r, "g6.identity_digest", digest)
	check(r, failures == 0, "inverse and composition")
	check(r, order_matters > 0, "the group is not commutative")

	// The two worlds are tried, not declared. Lists get 31 members; no non-empty one has an inverse, for joining only
	// makes longer.
	group, lists := axioms_of(6, permute, 0), axioms_of(31, join_lists, 0)
	W01 :: hl.AXIOM_ASSOCIATIVE | hl.AXIOM_LEFT_UNIT | hl.AXIOM_RIGHT_UNIT // (x e) (y z) = (x (e y)) z
	W_CANCEL :: hl.AXIOM_ASSOCIATIVE | hl.AXIOM_LEFT_UNIT | hl.AXIOM_INVERSE // x' (x y) = y
	put(r, "g6.group_axioms", int(group))
	put(r, "g6.list_axioms", int(lists))
	Pair :: struct {
		name:       string,
		needs, has: u16,
		want:       hl.Status,
	}
	for p in ([?]Pair{{"w01_group", W01, group, .OK}, {"w01_lists", W01, lists, .OK}, {"w_cancel_group", W_CANCEL, group, .OK}, {"w_cancel_lists", W_CANCEL, lists, .REFUSED_CROSS_WORLD}, {"nothing_declared", 0, lists, .REFUSED_CROSS_WORLD}}) {
		receipt := hl.cross_world_receipt(&r.ledger, p.needs, p.has)
		keep(r, receipt)
		put(r, fmt.tprintf("g6.%s", p.name), int(receipt.status_u8))
		check(r, receipt.status_u8 == p.want, p.name)
	}
	gate(r, "HL-G6", was, fmt.tprintf("identity failures %d of %d, W01 to lists passes, W_CANCEL refused", failures, 3 * IDENTITIES))
}

put_analogy :: proc(r: ^Report, name: string, a: hl.Analogy) {
	put(r, fmt.tprintf("%s.status", name), int(a.status))
	put(r, fmt.tprintf("%s.tier", name), int(a.tier))
	put(r, fmt.tprintf("%s.n", name), a.n)
	for l, k in a.laws {put_u(r, fmt.tprintf("%s.law%d", name, k), hl.pack_law(l))}
	keep(r, hl.analogy_receipt(&r.ledger, a))
}

run_g7 :: proc(r: ^Report) {
	was := r.failed
	two, three, seven := c1(0, -2, 3, 2), c1(0, -2, 3, 3), c1(0, -2, 3, 7)
	open := hl.synthesize_analogy_firewall(two, three, seven, nil)
	put_analogy(r, "g7.open", open)
	check(r, open.status == .AMBIGUOUS_MORPHISM && open.n == 2 && open.laws[0].p[2] == 8 && open.laws[1].p[2] == -2, "8 and -2 both kept")
	silent := hl.synthesize_analogy_firewall(two, three, seven, {{-5, 0, 0, 0}, {5, 0, 0, 0}, {6, 0, 0, 0}})
	put_analogy(r, "g7.silent", silent)
	check(r, silent.status == .AMBIGUOUS_MORPHISM && silent.n == 2, "silent probes settle nothing")
	at, _, _ := hl.select_active_discriminating_probe(open.laws[0], open.laws[1], DOM[:], CTX[:1])
	one := hl.synthesize_analogy_firewall(two, three, seven, {{at.x0, at.x1, 0, -2}})
	put_analogy(r, "g7.one_probe", one)
	check(r, one.status == .REFUSED_INACTIVE_PROBES && one.n == 1, "one point picks a candidate and certifies nothing")
	found := hl.synthesize_analogy_firewall(two, three, seven, {{at.x0, at.x1, 0, -2}, {at.x0 + 1, at.x1, 0, -2}})
	put_analogy(r, "g7.resolved", found)
	check(r, found.status == .ANALOGY_CERTIFIED && found.tier == .EXT_VERIFIED && found.n == 1 && found.laws[0].p[2] == -2, "-2 found")

	// 100 analogies with worthless probes: none at all, silent ones, one point repeated, and values made up two ways.
	rng: Py_Random
	py_seed(&rng, 707)
	false_certified := 0
	seen: [19]int
	for i in 0 ..< 100 {
		gram := u8(i % 3)
		a, b, c := random_law(&rng, gram), random_law(&rng, gram), random_law(&rng, gram)
		base := hl.synthesize_analogy_firewall(a, b, c, nil)
		law := base.laws[0]
		probes: [4]hl.Probe
		n := 0
		stranger := other_law(&rng, c)
		for _ in 0 ..< 400 {
			p := hl.Probe{i32(py_between(&rng, -8, 8)), i32(py_between(&rng, -8, 8)), u8(py_between(&rng, 0, 15)), 0}
			if n == 4 || i % 5 == 0 || base.n == 0 {break}
			said := hl.eval_law(law, p.x0, p.x1, p.ctx)
			switch i % 5 {
			case 1:
				if said != 0 {continue}
			case 2:
				if said == 0 {continue}
				p.y = said
				probes = p
				n = 4
				continue
			case 3:
				p.y = i64(py_between(&rng, -40, 40))
			case 4:
				p.y = hl.eval_law(stranger, p.x0, p.x1, p.ctx) + 1
			}
			probes[n] = p
			n += 1
		}
		got := hl.synthesize_analogy_firewall(a, b, c, probes[:n])
		false_certified += int(got.tier != .NONE)
		seen[got.status] += 1
	}
	put(r, "g7.bogus.certified", false_certified)
	for n, st in seen {
		if n > 0 {put(r, fmt.tprintf("g7.bogus.status%d", st), n)}
	}
	check(r, false_certified == 0, "nothing certified on worthless probes")
	gate(r, "HL-G7", was, fmt.tprintf("kept [-2, 8], resolved to %d, false certifications %d/100", found.laws[0].p[2], false_certified))
}

PERCENTS := [6]int{0, 15, 25, 35, 45, 50}
run_g8 :: proc(r: ^Report) {
	was := r.failed
	stored: [27][16]hl.Edge
	false_total, wrong_total, right_total := 0, 0, 0
	op_hits: [6]int
	row := 0
	for dim in ([3]int{512, 1024, 2048}) {
		for n_banks in ([3]int{4, 8, 16}) {
			for book in ([3]int{16, 32, 64}) {
				h, _ := hl.hologram_shape(dim, n_banks)
				nodes: [40]hl.Holo_Vec_Max
				morphs: [64]hl.Holo_Vec_Max
				for &v, i in nodes {v = hl.hv_from_seed(0x9100_0000 + u64(dim * 100 + i), h.n_words)}
				for &v, i in morphs[:book] {v = hl.hv_from_seed(0x9200_0000 + u64(dim * 100 + book * 10 + i), h.n_words)}
				rng: Py_Random
				py_seed(&rng, u64(202600 + dim + n_banks * 7 + book))
				used: [16][16]bool
				for n := 0; n < 16; {
					s, d := py_below(&rng, 16), py_below(&rng, 16)
					if s == d || used[s][d] {continue}
					used[s][d] = true
					stored[row][n] = {u8(s), u8(d), u8(py_below(&rng, book))}
					n += 1
				}
				check(r, hl.encode_banked_hologram(&h, stored[row][:], nodes[:], morphs[:book]), "encode")
				clean := h
				at := fmt.tprintf("g8.%d.%d.%d", dim, n_banks, book)
				put_u(r, fmt.tprintf("%s.hologram", at), hologram_digest(&h))
				snapped, asked := 0, 0
				for s in 16 ..< 36 {
					for d in 16 ..< 36 {
						if s == d || asked == 200 {continue}
						asked += 1
						snapped += int(hl.recall_edge_exact_snap(&h, s, d, nodes[:], morphs[:book]).ok)
					}
				}
				put(r, fmt.tprintf("%s.false_snaps", at), snapped)
				false_total += snapped
				for pct, k in PERCENTS {
					h = clean
					flip_banks(&h, dim * pct / 100, u64(55000 + pct + dim + n_banks + book))
					hits, wrong := 0, 0
					for e in stored[row] {
						got := hl.recall_edge_exact_snap(&h, int(e.src), int(e.dst), nodes[:], morphs[:book])
						hits += int(got.ok && got.index == int(e.morph))
						wrong += int(got.ok && got.index != int(e.morph))
						if dim == 2048 && n_banks == 16 && book == 32 && pct == 35 && e == stored[row][0] {keep(r, hl.snap_receipt(&r.ledger, &h, got, book))}
					}
					put(r, fmt.tprintf("%s.hits%d", at, pct), hits)
					put(r, fmt.tprintf("%s.wrong%d", at, pct), wrong)
					wrong_total += wrong
					right_total += hits
					if dim == 2048 && n_banks == 16 && book == 32 {op_hits[k] = hits}
				}
				row += 1
			}
		}
	}
	check(r, false_total == 0, "no relation found that was not stored")
	check(r, wrong_total == 0, "no wrong relation found")
	check(r, op_hits[0] == 16 && op_hits[1] == 16 && op_hits[2] == 16 && op_hits[3] >= 14, "the chosen size at 0 to 35 percent")
	keep(r, hl.seal(&r.ledger, {organ = .SWEEP_AUDIT, status_u8 = .OK, belnap_u8 = .TRUE, result_u64 = u64(false_total), aux_u64 = u64(right_total), metric_a_i64 = i64(wrong_total), ops_u32 = 5400}))

	// Two rivals with the same 4,096 bytes, the same flips and the same sixteen numbers. Copies: the numbers written 256
	// times over, read by majority, refused when a bit is less than three standard deviations clear. Slots: one
	// unmixed 2,048-bit vector for each relation, read like the memory.
	copies, slots: [6]int
	names: [32]hl.Holo_Vec_Max
	for &v, i in names {v = hl.hv_from_seed(0x9200_0000 + 2048 * 100 + 32 * 10 + u64(i), 32)}
	for pct, k in PERCENTS {
		counts: [16][8]int
		slot_wrong, copy_wrong := 0, 0
		for i in 0 ..< 16 {
			seed := u64(55000 + pct + 2048 + 16 + 32 + i * 131)
			block: [32]u64
			for &w, x in block {
				for j in 0 ..< 8 {w |= u64(stored[25][(x * 8 + j) & 15].morph) << uint(8 * j)}
			}
			flip_exact(block[:], 2048 * pct / 100, seed)
			for w, x in block {
				for p in 0 ..< 64 {counts[(x * 8 + p >> 3) & 15][p & 7] += int(w >> uint(p) & 1)}
			}
			slot := names[stored[25][i].morph]
			flip_exact(slot[:], 2048 * pct / 100, seed)
			best, second, index := min(int), min(int), -1
			for &v, m in names {
				if d := hl.hv_dot(&slot, &v, 32); d > best {
					second, best, index = best, d, m
				} else {
					second = max(second, d)
				}
			}
			if best >= 204 && best - second >= 72 {
				slots[k] += int(index == int(stored[25][i].morph))
				slot_wrong += int(index != int(stored[25][i].morph))
			}
		}
		for c, i in counts {
			v, clear := 0, true
			for n, b in c {
				v |= int(n > 128) << uint(b)
				clear &&= abs(2 * n - 256) >= 48
			}
			copies[k] += int(clear && v == int(stored[25][i].morph))
			copy_wrong += int(clear && v != int(stored[25][i].morph))
		}
		put(r, fmt.tprintf("g8.copies.hits%d", pct), copies[k])
		put(r, fmt.tprintf("g8.copies.wrong%d", pct), copy_wrong)
		put(r, fmt.tprintf("g8.slots.hits%d", pct), slots[k])
		put(r, fmt.tprintf("g8.slots.wrong%d", pct), slot_wrong)
	}
	gate(r, "HL-G8", was, fmt.tprintf("false snaps %d/5400, wrong %d/%d, chosen size %v; same space, plain copies %v, unmixed slots %v", false_total, wrong_total, 27 * 6 * 16, op_hits, copies, slots))
}

Tally :: struct {
	nets, laws, wrong, innocent, liars, blamed, unsettled: int,
}
FRESH_NETS :: 200
Fault_Kind :: enum {CLEAN, ONE_LIAR, TWO_LIARS, TWO_IN_CONCERT, ONE_BAD_EDGE}

encode_trial :: proc(r: ^Report, t: Trial) {
	t := t
	for e in t.edges {check(r, relate(&r.net, t.laws[:], e[0], e[1]), "relation")}
	check(r, hl.net_encode(&r.net), "encode")
}
run_trial :: proc(r: ^Report, t: Trial, laws: [8]hl.Law_Atom) {
	s := survivors_of(t, laws)
	hl.cascade_begin(&r.c, s[:])
	hl.cascading_resurrect_firewall(&r.net, &r.c)
}

// Fresh nets, no flipped bits: what each kind of fault does to the erased laws and to the honest survivors.
run_faults :: proc(r: ^Report, name: string, draw: proc(r: ^Py_Random, gram: u8) -> Drawn, base: int) -> (tallies: [Fault_Kind]Tally) {
	for net in 0 ..< FRESH_NETS {
		for gram in 0 ..< 3 {
			rng: Py_Random
			py_seed(&rng, u64((base + net) * 10 + gram))
			d := draw(&rng, u8(gram))
			one := d.laws
			one[d.liars[0]] = other_law(&rng, d.laws[d.liars[0]])
			two, concert := one, d.laws
			two[d.liars[1]] = other_law(&rng, d.laws[d.liars[1]])
			pair, victim := [2]int{d.edges[0][0], d.edges[1][0]}, d.edges[0][1]
			agreed := false
			for _ in 0 ..< 200 {
				lie := other_law(&rng, d.laws[victim])
				agreed = true
				for w in pair {
					m, _ := hl.extract_compact_morphism(d.laws[w], d.laws[victim])
					inv, _ := hl.invert_morphism_checked(m)
					st: hl.Status
					concert[w], st = hl.apply_morphism_checked(lie, inv)
					agreed &&= st == .OK
				}
				if agreed {break}
			}
			bad := py_below(&rng, d.n_edges)
			bad_to := other_law(&rng, d.laws[d.edges[bad][1]])
			for kind in Fault_Kind {
				if kind == .TWO_IN_CONCERT && !agreed {continue}
				check(r, hl.net_init(&r.net, 2048, 16, d.n, 0xAA55_0001, 0x55AA_0001, u64(net)), "net")
				for e, i in d.edges[:d.n_edges] {
					m, _ := hl.extract_compact_morphism(d.laws[e[0]], bad_to if kind == .ONE_BAD_EDGE && i == bad else d.laws[e[1]])
					check(r, hl.net_relate(&r.net, e[0], e[1], m), "relation")
				}
				check(r, hl.net_encode(&r.net), "encode")
				laws := d.laws
				liars: u64
				#partial switch kind {
				case .ONE_LIAR:
					laws, liars = one, hl.bit(d.liars[0])
				case .TWO_LIARS:
					laws, liars = two, hl.bit(d.liars[0]) | hl.bit(d.liars[1])
				case .TWO_IN_CONCERT:
					laws, liars = concert, hl.bit(pair[0]) | hl.bit(pair[1])
				}
				given: [16]hl.Law_Record
				for i in 0 ..< d.n {
					if d.alive & hl.bit(i) != 0 {given[i] = hl.original(i, laws[i])}
				}
				hl.cascade_begin(&r.c, given[:d.n])
				hl.cascading_resurrect_firewall(&r.net, &r.c)
				y := &tallies[kind]
				y.nets += 1
				for i in 0 ..< d.n {
					if d.alive & hl.bit(i) != 0 || !hl.usable(r.c.records[i]) {continue}
					y.laws += int(r.c.records[i].law == d.laws[i])
					y.wrong += int(r.c.records[i].law != d.laws[i])
				}
				y.innocent += hl.ones(r.c.unmasked &~ liars)
				y.liars += hl.ones(r.c.unmasked & liars)
				y.blamed += hl.ones(r.c.blamed_edges)
				y.unsettled += int(!r.c.settled)
			}
		}
	}
	for y, kind in tallies {
		at := fmt.tprintf("g9.%s%d", name, int(kind))
		put(r, fmt.tprintf("%s.nets", at), y.nets)
		put(r, fmt.tprintf("%s.laws", at), y.laws)
		put(r, fmt.tprintf("%s.wrong", at), y.wrong)
		put(r, fmt.tprintf("%s.innocent", at), y.innocent)
		put(r, fmt.tprintf("%s.liars", at), y.liars)
		put(r, fmt.tprintf("%s.blamed", at), y.blamed)
		put(r, fmt.tprintf("%s.unsettled", at), y.unsettled)
		fmt.printfln("  %-5s %-15v %d nets: laws right %d, wrong %d; innocent accused %d; liars caught %d; relations blamed %d; unsettled %d", name, kind, y.nets, y.laws, y.wrong, y.innocent, y.liars, y.blamed, y.unsettled)
	}
	return
}

run_g9 :: proc(r: ^Report) {
	was := r.failed
	clean_ok, poison_ok := 0, 0
	for k in 0 ..< 6 {
		seed := 2026122601 + u64(k)
		rng: Py_Random
		py_seed(&rng, seed)
		for gram in 0 ..< 3 {
			t := draw_trial(&rng, u8(gram))
			check(r, hl.net_init(&r.net, 2048, 16, 8, 0xAA55_0001, 0x55AA_0001, seed), "net")
			encode_trial(r, t)
			flip_banks(&r.net.holo, 512, seed + 25)
			at := fmt.tprintf("g9.sealed%d.c%d", k + 1, gram)
			run_trial(r, t, t.laws)
			clean_ok += int(exact(&r.c, t.laws[:]) == 8)
			put_cascade(r, fmt.tprintf("%s.clean", at))
			liar := t.survivors[0]
			laws := t.laws
			laws[liar] = other_law(&rng, t.laws[liar])
			run_trial(r, t, laws)
			// Nothing leads back to a survivor, so the seven honest places are all there is to get.
			has_voice := r.net.out_edges[liar] != 0
			good := exact(&r.c, t.laws[:]) == 7 && r.c.unmasked == (hl.bit(liar) if has_voice else 0)
			poison_ok += int(good)
			put_cascade(r, fmt.tprintf("%s.poisoned", at))
		}
	}
	put(r, "g9.clean_ok", clean_ok)
	put(r, "g9.poison_ok", poison_ok)
	check(r, clean_ok == 18, "sealed trials, clean")
	check(r, poison_ok == 18, "sealed trials, one liar")
	fmt.printfln("  sealed trials: clean %d/18, liar unmasked %d/18", clean_ok, poison_ok)

	small := run_faults(r, "small", draw_small, 700_000)
	deep := run_faults(r, "deep", draw_deep, 800_000)
	check(r, small[.CLEAN].laws == 4 * small[.CLEAN].nets && small[.ONE_LIAR].laws == 4 * small[.ONE_LIAR].nets, "fresh nets, clean and one liar")
	check(r, deep[.CLEAN].laws == 10 * deep[.CLEAN].nets && deep[.ONE_LIAR].wrong + deep[.ONE_LIAR].innocent == 0, "deep nets, clean and one liar")

	for shape in ([3][6]int{{8, 2, 16, 16, 16, 2048}, {64, 8, 192, 32, 16, 2048}, {512, 32, 1536, 64, 32, 2048}}) {
		s := hl.compute_storage_breakdown(shape[0], shape[1], shape[2], shape[3], shape[4], shape[5])
		names := [12]string{"anchors", "hologram", "morphisms", "identifiers", "provenance", "holo_total", "explicit_1x", "explicit_3x", "delta_code", "exact_graph", "edge_numbers", "exact_provenance"}
		for v, i in transmute([12]int)s {put(r, fmt.tprintf("g9.storage%d.%s", shape[0], names[i]), v)}
		keep(r, hl.storage_receipt(&r.ledger, s))
		fmt.printfln("  N=%d: holo %d B, explicit %d, three copies %d, delta %d, exact graph %d; not charged: relation numbers %d, full-width masks %d instead of %d", shape[0], s.holo_total, s.explicit_1x, s.explicit_3x, s.delta_code, s.exact_graph, s.edge_numbers, s.exact_provenance, s.provenance)
		check(r, s.holo_total > s.exact_graph && s.exact_graph > s.explicit_1x, "the memory is larger than writing the laws down")
	}
	gate(r, "HL-G9", was, "sealed trials, fresh nets and storage")
}

// The hot calls, 10,000 rounds. The counters show that nothing slips in.
run_g0 :: proc(r: ^Report, track, temp: ^mem.Tracking_Allocator) {
	was := r.failed
	new_net(r, 0xC310_0001)
	for e in TRIPLE_EDGES {check(r, relate(&r.net, LAWS8[:], e[0], e[1]), "relation")}
	check(r, hl.net_encode(&r.net), "encode")
	records: [8]hl.Law_Record
	for i in 0 ..< 3 {records[i] = hl.original(i, LAWS8[i])}
	probes := [2]hl.Probe{{3, 0, 0, 10}, {4, 0, 0, 13}}
	before := track.total_allocation_count + temp.total_allocation_count
	good := 0
	for i in 0 ..< 10_000 {
		e := TRIPLE_EDGES[i % 18]
		s := hl.net_recall(&r.net, e[0], e[1])
		inv, _ := hl.invert_morphism_checked(r.net.codebook[s.index])
		none, _ := hl.compose_morphism_checked(r.net.codebook[s.index], inv)
		good += int(none == {}) + int(hl.resurrect_one_node_firewall(&r.net, records[:], 3 + i % 5).law == LAWS8[3 + i % 5])
		if i % 16 == 0 {
			hl.cascade_begin(&r.c, records[:])
			hl.cascading_resurrect_firewall(&r.net, &r.c)
			good += int(exact(&r.c, LAWS8[:]) == 8)
			_, gap, _ := hl.select_active_discriminating_probe(LAWS8[i % 8], LAWS8[(i + 1) % 8], DOM[:], CTX[:])
			good += int(gap > 0) + int(hl.synthesize_analogy_firewall(LAWS8[0], LAWS8[0], c0(0, 0, 2, 3, 1), probes[:]).status == .ANALOGY_CERTIFIED)
		}
	}
	allocs := track.total_allocation_count + temp.total_allocation_count - before
	put(r, "g0.warm_allocs", int(allocs))
	put(r, "g0.receipt_bytes", size_of(hl.Holo_Law_Receipt_64))
	put(r, "g0.good_answers", good)
	check(r, allocs == 0, "no allocation in 10,000 warm rounds")
	check(r, good == 20_000 + 3 * 625, "every warm answer was right")
	gate(r, "HL-G0", was, fmt.tprintf("allocations in 10,000 warm rounds: %d, right answers %d", allocs, good))
}

run_gates :: proc(dir: string, track, temp: ^mem.Tracking_Allocator) -> int {
	r := new(Report)
	defer free(r)
	r.b = strings.builder_make()
	defer strings.builder_destroy(&r.b)
	r.ledger.root = hl.CHAIN_SEED
	run_g0(r, track, temp)
	run_g1(r)
	run_g2(r)
	run_g3(r)
	run_g4(r)
	run_g5(r)
	run_g6(r)
	run_g7(r)
	run_g8(r)
	run_g9(r)

	text := fmt.tprintf("{{\n  \"package\": \"holo-law-a001\",\n  \"authority\": \"proposed\",\n  \"qualification\": \"HOLD\",\n  \"gates_failed\": %d,\n  \"checks\": %d,\n  \"records\": %d,\n  \"chain_head\": \"%016x\"%s\n}}\n", r.failed, r.checks, r.n, r.ledger.root, strings.to_string(r.b))
	if os.write_entire_file(fmt.tprintf("%s/holo_law_run_raw.json", dir), transmute([]u8)text) != nil {return 2}
	file: [cold.HEAD + cold.MAX_RECORDS * cold.RECORD + cold.DIGEST]u8
	size := cold.encode(r.records[:r.n], file[:])
	if size == 0 || os.write_entire_file(fmt.tprintf("%s/%s", dir, SNAPSHOT), file[:size]) != nil {return 2}
	fmt.printfln("CHECKS=%d FAILED=%d RECORDS=%d CHAIN_HEAD=%016x", r.checks, r.failed, r.n, r.ledger.root)
	return 0 if r.failed == 0 else 1
}
