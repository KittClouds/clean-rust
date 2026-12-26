// What observations from outside can settle: checking one law, telling two laws apart, finishing A : B :: C : ?.
package holo_law

Probe :: struct {
	x0, x1: i32,
	ctx:    u8,
	y:      i64, // observed, not computed from the law under test
}

// Certifies only on two different points where the law says something. Equal points count once. Every rival has to be
// told apart by at least one point. Certified means: agrees on these points and is none of these rivals.
verify_external_probes_strict :: proc "contextless" (law: Law_Atom, probes: []Probe, rivals: []Law_Atom) -> (status: Status, tier: Tier) {
	if !validate_law(law) {return .REFUSED_DOMAIN_INVALID, .NONE}
	if len(probes) == 0 {return .REFUSED_VACUOUS_PROBES, .NONE}
	first := -1
	enough := false
	for p, i in probes {
		said := eval_law(law, p.x0, p.x1, p.ctx)
		if said != p.y {return .REFUSED_CONTRADICTION, .NONE}
		if said == 0 {continue}
		if first < 0 {
			first = i
			continue
		}
		// A line needs two places on its axis. An interval may be one place wide, so any other point will do.
		q := probes[first]
		same_place := p.x0 == q.x0 if law.feat == 0 else p.x1 == q.x1
		same_point := p.x0 == q.x0 && p.x1 == q.x1 && p.ctx == q.ctx
		enough ||= !same_point if law.gram == GRAM_C1_INTERVAL else !same_place
	}
	if !enough {return .REFUSED_INACTIVE_PROBES, .NONE}
	for r in rivals {
		if r == law {continue}
		apart := false
		for p in probes {
			if eval_law(r, p.x0, p.x1, p.ctx) != p.y {
				apart = true
				break
			}
		}
		if !apart {return .REFUSED_NON_DISCRIM, .NONE}
	}
	return .OK, .EXT_VERIFIED
}

// The point of dom x dom x ctxs where the two laws differ most; the first one in that order. Axes that neither law
// reads stay at their first value, which leaves the answer unchanged.
select_active_discriminating_probe :: proc "contextless" (a, b: Law_Atom, dom: []i32, ctxs: []u8) -> (at: Probe, gap: i64, status: Status) {
	if !validate_law(a) || !validate_law(b) {return {}, 0, .REFUSED_DOMAIN_INVALID}
	if len(dom) == 0 || len(ctxs) == 0 {return {}, 0, .REFUSED_VACUOUS_PROBES}
	on_x0 := dom if a.feat == 0 || b.feat == 0 else dom[:1]
	on_x1 := dom if a.feat == 1 || b.feat == 1 else dom[:1]
	on_ctx := ctxs if a.gram == GRAM_C2_PARITY || b.gram == GRAM_C2_PARITY else ctxs[:1]
	at = {on_x0[0], on_x1[0], on_ctx[0], 0}
	for x0 in on_x0 {
		for x1 in on_x1 {
			for ctx in on_ctx {
				d := abs64(eval_law(a, x0, x1, ctx) - eval_law(b, x0, x1, ctx))
				if d > gap {gap, at = d, {x0, x1, ctx, 0}}
			}
		}
	}
	return at, gap, .OK if gap > 0 else .OBS_EQUIVALENT
}

Analogy :: struct {
	status: Status,
	tier:   Tier,
	laws:   [2]Law_Atom, // the candidates still standing
	n:      int,
}

synthesize_analogy_firewall :: proc "contextless" (a, b, c: Law_Atom, probes: []Probe) -> (r: Analogy) {
	both, st := extract_all_morphisms(a, b)
	if st != .OK {return {status = st}}
	if !validate_law(c) {return {status = .REFUSED_DOMAIN_INVALID}}
	if c.gram != a.gram {return {status = .REFUSED_GRAMMAR_MISMATCH}}
	cands: [2]Law_Atom
	n := 0
	for m in both {
		d, ok := apply_morphism_checked(c, m)
		if ok != .OK || n == 1 && cands[0] == d {continue}
		cands[n] = d
		n += 1
	}
	if n == 0 {return {status = .REFUSED_DOMAIN_INVALID}}
	if len(probes) == 0 {return {status = .AMBIGUOUS_MORPHISM if n > 1 else .REFUSED_VACUOUS_PROBES, laws = cands, n = n}}
	rivals: [2]Law_Atom
	n_rivals := 0
	for d in cands[:n] {
		fits := true
		for p in probes {fits &&= eval_law(d, p.x0, p.x1, p.ctx) == p.y}
		if fits {
			r.laws[r.n] = d
			r.n += 1
		} else {
			rivals[n_rivals] = d
			n_rivals += 1
		}
	}
	switch r.n {
	case 0:
		r.status = .REFUSED_CONTRADICTION
	case 1:
		r.status, r.tier = verify_external_probes_strict(r.laws[0], probes, rivals[:n_rivals])
		if r.status == .OK {r.status = .ANALOGY_CERTIFIED}
	case:
		r.status = .AMBIGUOUS_MORPHISM
	}
	return
}

// What a world may be asked to obey.
AXIOM_ASSOCIATIVE :: u16(1)
AXIOM_LEFT_UNIT :: u16(2)
AXIOM_RIGHT_UNIT :: u16(4)
AXIOM_INVERSE :: u16(8)
AXIOM_COMMUTATIVE :: u16(16)
AXIOM_IDEMPOTENT :: u16(32)
AXIOMS_ALL :: u16(63)

// A step proved with some axioms may be repeated in another world only if that world has them all. A step that names no
// axioms is refused: nothing is known about what it needs.
verify_cross_world_analogy :: proc "contextless" (word_axiom_mask, target_world_mask: u16) -> (status: Status, missing: u16) {
	missing = word_axiom_mask &~ (target_world_mask & AXIOMS_ALL)
	return .OK if word_axiom_mask != 0 && missing == 0 else .REFUSED_CROSS_WORLD, missing
}

Storage :: struct {
	anchors, hologram, morphisms, identifiers, provenance, holo_total: int,
	explicit_1x, explicit_3x, delta_code, exact_graph:                 int,
	edge_numbers:     int, // src and dst of every relation, which edge masks need: not in holo_total
	exact_provenance: int, // masks wide enough for every node and relation: holo_total charges 16 bytes a law
}

compute_storage_breakdown :: proc "contextless" (n_laws, n_anchors, n_edges, n_morphs, n_banks, dim_bits: int) -> (s: Storage) {
	s.anchors = n_anchors << 3
	s.hologram = n_banks * (dim_bits >> 3)
	s.morphisms = n_morphs << 3
	s.identifiers = 16 + n_laws + n_morphs
	s.provenance = n_laws << 4
	s.holo_total = s.anchors + s.hologram + s.morphisms + s.identifiers + s.provenance
	s.explicit_1x = n_laws << 3
	s.explicit_3x = s.explicit_1x * 3
	s.delta_code = 8 + (n_laws - 1) * 6
	s.exact_graph = s.anchors + (n_edges << 2) + s.morphisms + s.provenance
	id_bytes := 1 if n_laws <= 256 else 2
	s.edge_numbers = n_edges * id_bytes * 2
	s.exact_provenance = n_laws * (((n_laws + 63) >> 6) + ((n_edges + 63) >> 6)) * 8
	return
}

probe_receipt :: proc "contextless" (l: ^Ledger, law: Law_Atom, st: Status, tier: Tier, n_probes: int) -> Holo_Law_Receipt_64 {
	return seal(l, {organ = .PROBE_GATE, status_u8 = st, belnap_u8 = belnap_of(st), tier_u8 = tier, gram_u8 = law.gram, result_u64 = law_hash(law), metric_a_i64 = i64(n_probes), ops_u32 = u32(n_probes)})
}

discrim_receipt :: proc "contextless" (l: ^Ledger, a, b: Law_Atom, at: Probe, gap: i64, st: Status) -> Holo_Law_Receipt_64 {
	place := u64(u16(i16(at.x0))) | u64(u16(i16(at.x1))) << 16 | u64(at.ctx) << 32
	return seal(l, {organ = .ACTIVE_DISCRIM, status_u8 = st, belnap_u8 = belnap_of(st), gram_u8 = a.gram, result_u64 = place, aux_u64 = law_hash(a) ~ law_hash(b), metric_a_i64 = gap})
}

analogy_receipt :: proc "contextless" (l: ^Ledger, a: Analogy) -> Holo_Law_Receipt_64 {
	r := Holo_Law_Receipt_64{organ = .ANALOGY_SYNTH, status_u8 = a.status, belnap_u8 = belnap_of(a.status), tier_u8 = a.tier, gram_u8 = a.laws[0].gram, metric_a_i64 = i64(a.n)}
	if a.n > 0 {r.result_u64 = law_hash(a.laws[0])}
	if a.n > 1 {r.aux_u64 = law_hash(a.laws[1])}
	return seal(l, r)
}

cross_world_receipt :: proc "contextless" (l: ^Ledger, needs, has: u16) -> Holo_Law_Receipt_64 {
	st, missing := verify_cross_world_analogy(needs, has)
	return seal(l, {organ = .CROSS_WORLD, status_u8 = st, belnap_u8 = belnap_of(st), result_u64 = u64(needs), aux_u64 = u64(has), metric_a_i64 = i64(missing)})
}

storage_receipt :: proc "contextless" (l: ^Ledger, s: Storage) -> Holo_Law_Receipt_64 {
	return seal(l, {organ = .STORAGE_AUDIT, status_u8 = .OK, belnap_u8 = .TRUE, result_u64 = u64(s.holo_total), aux_u64 = u64(s.exact_graph), metric_a_i64 = i64(s.explicit_1x), metric_b_i64 = i64(s.explicit_3x)})
}
