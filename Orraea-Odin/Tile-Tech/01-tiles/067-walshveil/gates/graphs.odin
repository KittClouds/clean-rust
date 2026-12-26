package walshveil_gates

import wv "../src"
import "core:slice"

Named_Graph :: struct {
	name:   string,
	g:      wv.Wv_Graph,
	expect: int, // known chromatic number, 0 when unknown
}

graph_zoo :: proc(rng: ^Rng) -> []Named_Graph {
	list: [dynamic]Named_Graph
	chain, tree, grid, bip, full, empty, directed, wheel: wv.Wv_Graph
	chain.n = 40
	for i in 1 ..< 40 { wv.graph_link(&chain, i, i - 1) }
	tree.n = 50
	for i in 1 ..< 50 { wv.graph_link(&tree, i, rng_below(rng, i)) }
	grid.n = 49
	for i in 0 ..< 49 {
		if i % 7 != 6 { wv.graph_link(&grid, i, i + 1) }
		if i < 42 { wv.graph_link(&grid, i, i + 7) }
	}
	bip.n = 40
	wv.graph_link(&bip, 0, 20)
	for i in 0 ..< 20 { for j in 20 ..< 40 { if rng_below(rng, 4) == 0 { wv.graph_link(&bip, i, j) } } }
	full.n = 12
	for i in 0 ..< 12 { for j in 0 ..< i { wv.graph_link(&full, i, j) } }
	empty.n = 30
	directed.n = 9 // a one-way ring of 9: each block feeds the next
	for i in 0 ..< 9 { wv.graph_link(&directed, (i + 1) % 9, i) }
	wheel.n = 6 // a hub and a ring of five: no three blocks form more than a triangle, yet four colours are needed
	for i in 0 ..< 5 {
		wv.graph_link(&wheel, i, (i + 1) % 5)
		wv.graph_link(&wheel, i, 5)
	}
	append(&list, Named_Graph{"chain", chain, 2}, Named_Graph{"tree", tree, 2}, Named_Graph{"grid", grid, 2}, Named_Graph{"bipartite", bip, 2})
	append(&list, Named_Graph{"king_8x8", king_graph(8), 4}, Named_Graph{"complete_12", full, 12}, Named_Graph{"disconnected", empty, 1})
	append(&list, Named_Graph{"directed_ring_9", directed, 3}, Named_Graph{"wheel_5", wheel, 4})
	append(&list, Named_Graph{"sparse_64", random_graph(rng, 64, 6), 0}, Named_Graph{"medium_40", random_graph(rng, 40, 25), 0}, Named_Graph{"dense_24", random_graph(rng, 24, 70), 0})
	append(&list, Named_Graph{"sparse_256", random_graph(rng, 256, 2), 0})
	return list[:]
}

gate_chromatic :: proc(r: ^Report, seed: u64, old: ^Inherited) {
	G :: 13
	rng := Rng{seed}
	p, s := new(wv.Wv_Partition), new(wv.Wv_Label_Schedule)
	proven := 0
	for &item in graph_zoo(&rng) {
		g := &item.g
		counts: [5]int
		best: wv.Wv_Coloring
		for method in wv.Color_Method {
			c := new(wv.Wv_Coloring)
			wv.graph_color(g, method, c)
			check(r, G, wv.coloring_clashes(g, c.color[:g.n]) == 0 && c.colors >= item.expect, "%s: %v joins linked blocks", item.name, method)
			counts[int(method)] = c.colors
			if method == .DSATUR { best = c^ }
		}
		wv.color_recolor(g, &best)
		check(r, G, wv.coloring_clashes(g, best.color[:g.n]) == 0 && best.colors <= counts[2], "%s: recolouring", item.name)
		counts[3] = best.colors
		wv.color_exact(g, 200_000, &best)
		check(r, G, wv.coloring_clashes(g, best.color[:g.n]) == 0 && best.colors <= counts[3], "%s: exact search", item.name)
		check(r, G, item.expect == 0 || (best.colors == item.expect && best.proven), "%s: %d colours, %d expected", item.name, best.colors, item.expect)
		counts[4] = best.colors
		proven += int(best.proven)
		check(r, G, wv.schedule_from_coloring(g, &best, s) == .CERTIFIED_EXACT, "%s: schedule refused", item.name)

		width := 2
		d := g.n * width
		o := new(Sparse_Op)
		o^ = {edges = graph_edges(&rng, g, width), width = width, d = d, epoch = 5}
		if item.name == "directed_ring_9" { // keep one direction only
			kept: [dynamic]Edge
			for e in o.edges { if e.to == e.from || e.to == (e.from + 1) % 9 { append(&kept, e) } }
			o.edges = kept[:]
		}
		op := sparse_operator(o)
		x := random_vector(&rng, d, 9)
		w := desk(d)
		wv.partition_even(p, g.n, width)
		_, rec := pinch(&op, p, s, x, w)
		want := wv.Wv_Status.CERTIFIED_EXACT if s.injective else .CERTIFIED_CONDITIONAL
		check(r, G, rec.status == want && slice.equal(w.acc, diagonal_truth(o.edges, width, d, x)), "%s: pinching gave %v", item.name, rec.status)
		fact(r, G, item.name, counts)
		case_open(r, "coloring")
		case_put(r, "name", item.name)
		case_put(r, "n", g.n)
		links: [dynamic]int
		for i in 0 ..< g.n { for j in 0 ..< i { if wv.set_has(g.adj[i], j) { append(&links, i, j) } } }
		case_list(r, "links", links[:])
		case_list(r, "color", best.color[:g.n])
		case_put(r, "colors", best.colors)
		case_put(r, "proven", best.proven)
		case_close(r)
	}
	fact(r, G, "columns", "\"greedy, by degree, DSATUR, recoloured, exact search\"")
	fact(r, G, "minimum_proven_for", proven)

	// The inherited king's graph: 4 calls instead of 64.
	{
		c := new(wv.Wv_Coloring)
		wv.graph_color(&old.king, .GREEDY, c)
		wv.schedule_from_coloring(&old.king, c, s)
		o := new(Sparse_Op)
		o^ = {edges = old.edges, width = 4, d = 256, epoch = 5}
		op := sparse_operator(o)
		w := desk(256)
		wv.partition_even(p, 64, 4)
		truth := diagonal_truth(old.edges, 4, 256, old.x3)
		_, rec := pinch(&op, p, s, old.x3, w)
		check(r, G, c.colors == 4 && rec.calls == 4 && slice.equal(w.acc, truth), "inherited king's graph")
		fact(r, G, "inherited_calls", rec.calls)
		calls, st := wv.direct_isolate(&op, p, old.x3, w.out, w.sx, w.y)
		check(r, G, st == .CERTIFIED_EXACT && calls == 64 && slice.equal(w.out, truth), "inherited isolation")

		rogue := Edge{to = 0, from = 2}
		for &v in rogue.a { v = 5 }
		o.extra = {rogue}
		_, rec = pinch(&op, p, s, old.x3, w)
		leaked := 0
		for v, j in w.acc { leaked += int(v != truth[j]) }
		check(r, 14, leaked == 4, "the inherited undeclared edge leaks into %d entries", leaked)
		check(r, 14, rec.status == .CERTIFIED_CONDITIONAL && rec.flags & wv.FLAG_ASSUMES_GRAPH != 0, "a leaking result is certified without condition")
		fact(r, 14, "inherited_leaking_entries", leaked)
		wv.labels_make(s, .STANDARD, 64)
		_, rec = pinch(&op, p, s, old.x3, w)
		check(r, 14, rec.status == .CERTIFIED_EXACT && slice.equal(w.acc, truth), "distinct labels do not remove the undeclared edge")
	}

	saved := 0
	for t in 0 ..< 200 {
		g := random_graph(&rng, 12 + rng_below(&rng, 40), 5 + rng_below(&rng, 60))
		c := new(wv.Wv_Coloring)
		wv.graph_color(&g, .GREEDY, c)
		before := c.colors
		wv.color_recolor(&g, c)
		saved += before - c.colors
		check(r, G, wv.coloring_clashes(&g, c.color[:g.n]) == 0 && c.colors <= before, "recolouring random graph %d", t)
	}
	fact(r, G, "colors_saved_by_recolouring_200_greedy_results", saved)

	// A new edge: only one end moves.
	g := king_graph(6)
	c := new(wv.Wv_Coloring)
	wv.graph_color(&g, .DSATUR, c)
	moved := 0
	for t in 0 ..< 30 {
		before := c.color
		wv.color_add_edge(&g, c, rng_below(&rng, 36), rng_below(&rng, 36))
		changed := 0
		for q, i in c.color[:36] { changed += int(q != before[i]) }
		moved += changed
		check(r, G, wv.coloring_clashes(&g, c.color[:36]) == 0 && changed <= 1, "update %d", t)
	}
	fact(r, G, "blocks_moved_by_30_added_edges", moved)
	c.color[1] = c.color[0]
	check(r, G, wv.schedule_from_coloring(&g, c, s) == .REFUSED_GRAPH_MISMATCH, "a clashing colouring becomes a schedule")
}

// A coloured operator on the 8 x 8 king's graph with extra edges, ready to be audited.
Suspect :: struct {
	o:     ^Sparse_Op,
	op:    wv.Wv_Operator,
	truth: []i64,
	w:     Desk,
	st:    wv.Wv_Stream,
	rows:  []i64,
	shadow: []i64,
}

suspect :: proc(rng: ^Rng, p: ^wv.Wv_Partition, s: ^wv.Wv_Label_Schedule, extra: []Edge, x: []i64) -> ^Suspect {
	u := new(Suspect)
	g := king_graph(8)
	u.o = new(Sparse_Op)
	u.o^ = {edges = graph_edges(rng, &g, 4), extra = extra, width = 4, d = 256, epoch = 5}
	u.op = sparse_operator(u.o)
	u.truth = diagonal_truth(u.o.edges, 4, 256, x)
	u.w = desk(256)
	u.rows, u.shadow = make([]i64, 256 * 6), make([]i64, 256)
	wv.stream_begin(&u.st, &u.op, p, s, x, u.w.acc, u.w.sx, u.w.y, nil, 0)
	wv.stream_run(&u.st, max(u32))
	return u
}

run_audit :: proc(u: ^Suspect, p: ^wv.Wv_Partition, s: ^wv.Wv_Label_Schedule, x: []i64, a: ^wv.Wv_Audit_State) -> wv.Wv_Status {
	return wv.audit_shared_labels(&u.op, p, s, x, u.w.acc, u.shadow, u.w.sx, u.w.y, u.rows, 5, max(u32), a)
}

same_color_pair :: proc(rng: ^Rng, s: ^wv.Wv_Label_Schedule) -> (i, j: int) {
	for {
		i, j = rng_below(rng, 64), rng_below(rng, 64)
		if i != j && s.label[i] == s.label[j] { return }
	}
}

gate_audit :: proc(r: ^Report, seed: u64) {
	rng := Rng{seed}
	p, s, apart := new(wv.Wv_Partition), new(wv.Wv_Label_Schedule), new(wv.Wv_Label_Schedule)
	g := king_graph(8)
	c := new(wv.Wv_Coloring)
	wv.graph_color(&g, .DSATUR, c)
	wv.schedule_from_coloring(&g, c, s)
	wv.partition_even(p, 64, 4)
	x := random_vector(&rng, 256, 9)
	for &v in x { if v == 0 { v = 1 } }
	a: wv.Wv_Audit_State

	u := suspect(&rng, p, s, nil, x)
	st := run_audit(u, p, s, x, &a)
	check(r, 15, st == .CERTIFIED_CONDITIONAL && a.calls == 24 && a.excited == a.pairs && wv.audit_coverage(&a) == 255, "a clean operator gave %v", st)
	fact(r, 15, "audit_calls", a.calls)

	located, random_missed := 0, 0
	for t in 0 ..< 40 {
		i, j := same_color_pair(&rng, s)
		u = suspect(&rng, p, s, {random_block(&rng, i, j, 4, 6)}, x)
		leaks := 0
		for v, q in u.w.acc { leaks += int(v >> 2 != u.truth[q]) }
		// random labels as a one-shot check separate a given pair only half the time
		random_missed += int(rng_next(&rng) >> 63 == rng_next(&rng) >> 63)
		if leaks == 0 { continue }
		st = run_audit(u, p, s, x, &a)
		hit := st == .REFUSED_GRAPH_MISMATCH && a.edges == 1 && a.edge[0] == {u16(i), u16(j)}
		wv.normalize(u.w.acc, 2)
		hit &&= slice.equal(u.w.acc, u.truth)
		located += int(hit)
		check(r, 15, hit, "undeclared edge %d <- %d, trial %d: %v", i, j, t, st)
		// a schedule that gives the suspected source its own label confirms it
		check(r, 15, wv.relabel_apart(s, j, apart) == .CERTIFIED_EXACT && apart.label[j] != apart.label[i], "relabelling")
		_, rec := pinch(&u.op, p, apart, x, u.w)
		check(r, 15, slice.equal(u.w.acc, u.truth) && rec.calls == 8, "the separating schedule disagrees")
		if t < 6 {
			case_open(r, "audit")
			case_put(r, "to", i)
			case_put(r, "from", j)
			case_list(r, "label", s.label[:64])
			case_put(r, "found_to", int(a.edge[0][0]))
			case_put(r, "found_from", int(a.edge[0][1]))
			case_close(r)
		}
	}
	fact(r, 15, "edges_located", located)
	fact(r, 15, "one_random_extra_bit_would_miss", random_missed)
	fact(r, 15, "calls_isolation_64_injective_64_audited_chromatic", 28)

	// Edges in different rows are found together.
	i1, j1 := same_color_pair(&rng, s)
	i2, j2 := same_color_pair(&rng, s)
	for i2 == i1 { i2, j2 = same_color_pair(&rng, s) }
	u = suspect(&rng, p, s, {random_block(&rng, i1, j1, 4, 6), random_block(&rng, i2, j2, 4, 6)}, x)
	st = run_audit(u, p, s, x, &a)
	wv.normalize(u.w.acc, 2)
	check(r, 15, st == .REFUSED_GRAPH_MISMATCH && a.edges == 2 && slice.equal(u.w.acc, u.truth), "two edges: %v, %d located", st, a.edges)

	// Two unequal sources into one row are reported as such.
	alias := 0
	for t in 0 ..< 40 {
		i, j := same_color_pair(&rng, s)
		k := j
		for k == j || k == i || s.label[k] != s.label[i] { k = rng_below(&rng, 64) }
		u = suspect(&rng, p, s, {random_block(&rng, i, j, 4, 6), random_block(&rng, i, k, 4, 6)}, x)
		st = run_audit(u, p, s, x, &a)
		alias += int(st == .UNRESOLVED_ALIAS)
		check(r, 16, st == .UNRESOLVED_ALIAS, "two unequal sources gave %v, trial %d", st, t)
	}
	fact(r, 16, "two_sources_reported_as_alias", alias)

	// Unexcited: the source block is zero at this input.
	i, j := same_color_pair(&rng, s)
	quiet := slice.clone(x)
	for &v in quiet[j * 4:][:4] { v = 0 }
	u = suspect(&rng, p, s, {random_block(&rng, i, j, 4, 6)}, quiet)
	st = run_audit(u, p, s, quiet, &a)
	check(r, 16, st == .UNRESOLVED_AUDIT && a.excited < a.pairs && wv.audit_coverage(&a) < 255, "an unexcited edge gave %v", st)
	fact(r, 16, "coverage_of_255_with_one_silent_block", wv.audit_coverage(&a))
	// Hidden: the block is live, but this input sits in the edge's null space. Correct here, and only here.
	hidden := Edge{to = i, from = j}
	for q in 0 ..< 4 { hidden.a[q * 4], hidden.a[q * 4 + 1] = x[j * 4 + 1], -x[j * 4] }
	u = suspect(&rng, p, s, {hidden}, x)
	st = run_audit(u, p, s, x, &a)
	wv.normalize(u.w.acc, 2)
	check(r, 16, st == .CERTIFIED_CONDITIONAL && slice.equal(u.w.acc, u.truth), "an edge in the null space gave %v", st)
	// Cancelling: two equal and opposite sources. The projection is right, the audit still sees both.
	k := j
	for k == j || k == i || s.label[k] != s.label[i] { k = rng_below(&rng, 64) }
	first, second := Edge{to = i, from = j}, Edge{to = i, from = k}
	for q in 0 ..< 4 { first.a[q * 4], second.a[q * 4] = x[k * 4] * i64(q + 1), -x[j * 4] * i64(q + 1) }
	u = suspect(&rng, p, s, {first, second}, x)
	before := slice.clone(u.w.acc)
	wv.normalize(before, 2)
	check(r, 16, slice.equal(before, u.truth), "the two sources do not cancel")
	st = run_audit(u, p, s, x, &a)
	check(r, 16, st == .UNRESOLVED_ALIAS || st == .REFUSED_GRAPH_MISMATCH, "cancelling edges gave %v", st)
	fact(r, 16, "cancelling_edges_status", int(st))

	// Two equal sources at i ~ 2 and i ~ 4 read as one at i ~ 6. Located wrongly, but never certified, and the schedule
	// that gives i ~ 6 its own label contradicts the correction.
	i = 27
	equal := [2]Edge{{to = i, from = i ~ 2}, {to = i, from = i ~ 4}}
	copy(x[(i ~ 2) * 4:][:4], x[(i ~ 4) * 4:][:4])
	for &e in equal { for q in 0 ..< 4 { e.a[q * 4] = i64(q + 1) } }
	u = suspect(&rng, p, s, equal[:], x)
	st = run_audit(u, p, s, x, &a)
	wv.normalize(u.w.acc, 2)
	claimed := slice.clone(u.w.acc)
	check(r, 16, st == .REFUSED_GRAPH_MISMATCH && a.edge[0] == {u16(i), u16(i ~ 6)} && !slice.equal(claimed, u.truth), "two equal sources gave %v", st)
	wv.relabel_apart(s, i ~ 6, apart)
	pinch(&u.op, p, apart, x, u.w)
	check(r, 16, !slice.equal(u.w.acc, claimed), "the separating schedule agrees with a wrong correction")

	// Three sources that hide from every bit: the known hole. The result is wrong, conditional, and not exact.
	three := [3]Edge{{to = i, from = i ~ 2}, {to = i, from = i ~ 4}, {to = i, from = i ~ 6}}
	copy(x[(i ~ 6) * 4:][:4], x[(i ~ 4) * 4:][:4])
	for &e, n in three { for q in 0 ..< 4 { e.a[q * 4] = i64(q + 1) * (-1 if n == 2 else 1) } }
	u = suspect(&rng, p, s, three[:], x)
	st = run_audit(u, p, s, x, &a)
	wv.normalize(u.w.acc, 2)
	check(r, 16, st == .CERTIFIED_CONDITIONAL && !slice.equal(u.w.acc, u.truth), "three conspiring sources gave %v", st)
	full := new(wv.Wv_Label_Schedule)
	wv.labels_make(full, .STANDARD, 64)
	_, rec := pinch(&u.op, p, full, x, u.w)
	check(r, 16, rec.status == .CERTIFIED_EXACT && slice.equal(u.w.acc, u.truth), "distinct labels do not exclude three sources")
	fact(r, 16, "three_conspiring_sources_pass_the_audit_and_leak", true)

	st = wv.audit_shared_labels(&u.op, p, s, x, u.w.acc, u.shadow, u.w.sx, u.w.y, u.rows, 5, 23, &a)
	check(r, 16, st == .REFUSED_BUDGET && a.calls == 0, "an audit past its budget gave %v", st)
	st = wv.audit_shared_labels(&u.op, p, s, x, u.w.acc, u.shadow, u.w.sx, u.w.y, u.rows, 4, 99, &a)
	check(r, 16, st == .REFUSED_EPOCH_MISMATCH, "an audit of another epoch gave %v", st)
}
