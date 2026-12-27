package synodia

// X, Y and Z damage on one sheet with perfect checks. A Y shows in both kinds of check, so the two healings can help each
// other: a cell that one of them flips is likely to be hit in the other way too, and counts as lost there.
Pair_Healer :: struct {
	u:                 Union,
	m:                 Match,
	flips, phases:     Graph,
	seen_f, seen_p:    [MAX_NODES]bool,
	fix_f, fix_p:      [MAX_EDGES]bool,
}

Healer :: enum u8 {UNION, MATCH}

pair_init :: proc "contextless" (p: ^Pair_Healer, d: int) -> bool {
	return graph_init(&p.flips, .FLIP, d) && graph_init(&p.phases, .PHASE, d)
}

heal_one :: proc "contextless" (p: ^Pair_Healer, by: Healer, g: ^Graph, marks, lost, fix: []bool) -> bool {
	if by == .MATCH {return heal_match(&p.m, g, marks, lost, fix)}
	heal_union(&p.u, g, marks, lost, fix)
	return true
}

// Fills fix_f and fix_p from seen_f and seen_p. `whispers`: how often they are healed again, each with the other's last
// repair in mind. 0 heals them apart.
heal_pair :: proc "contextless" (p: ^Pair_Healer, by: Healer, whispers: int) -> bool {
	heal_one(p, by, &p.flips, p.seen_f[:], nil, p.fix_f[:]) or_return
	if whispers == 0 {return heal_one(p, by, &p.phases, p.seen_p[:], nil, p.fix_p[:])}
	for _ in 0 ..< whispers {
		heal_one(p, by, &p.phases, p.seen_p[:], p.fix_f[:], p.fix_p[:]) or_return
		heal_one(p, by, &p.flips, p.seen_f[:], p.fix_p[:], p.fix_f[:]) or_return
	}
	return true
}
