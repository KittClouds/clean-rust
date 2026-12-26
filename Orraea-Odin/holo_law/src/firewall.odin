// Rebuilding erased laws from witnesses, and deciding what the witnesses are worth.
package holo_law

MAX_WAVES :: 6

// The laws' relations: the memory itself, the vectors that name nodes and relations, and which relation has which bit.
Net :: struct {
	holo:      Hologram,
	nodes:     [MAX_NODES]Holo_Vec_Max,
	morphs:    [MAX_MORPHS]Holo_Vec_Max,
	codebook:  [MAX_MORPHS]Morph_Atom,
	n_nodes:   int,
	n_morphs:  int,
	edges:     [MAX_EDGES]Edge,
	n_edges:   int,
	edge_no:   [MAX_NODES][MAX_NODES]i8, // position in edges, or -1
	out_edges: [MAX_NODES]u64,
}

net_init :: proc(n: ^Net, dim_bits, n_banks, n_nodes: int, node_seed, morph_seed: u64, salt := u64(0)) -> bool {
	holo, ok := hologram_shape(dim_bits, n_banks)
	if !ok || n_nodes < 1 || n_nodes > MAX_NODES {return false}
	n^ = {holo = holo, n_nodes = n_nodes}
	for &row in n.edge_no {row = -1}
	for &v, i in n.nodes[:n_nodes] {v = hv_from_seed(salt ~ (node_seed + u64(i)), holo.n_words)}
	for &v, i in n.morphs {v = hv_from_seed(salt ~ (morph_seed + u64(i)), holo.n_words)}
	return true
}

// Adds a relation. Equal relations share one entry of the codebook. Each pair of nodes can be tied once.
net_relate :: proc(n: ^Net, src, dst: int, m: Morph_Atom) -> bool {
	if src < 0 || dst < 0 || src >= n.n_nodes || dst >= n.n_nodes || src == dst {return false}
	if n.n_edges == MAX_EDGES || n.edge_no[src][dst] >= 0 || !validate_morphism(m) {return false}
	k := 0
	for k < n.n_morphs && n.codebook[k] != m {k += 1}
	if k == n.n_morphs {
		if k == MAX_MORPHS {return false}
		n.codebook[k] = m
		n.n_morphs += 1
	}
	n.edges[n.n_edges] = {u8(src), u8(dst), u8(k)}
	n.edge_no[src][dst] = i8(n.n_edges)
	n.out_edges[src] |= bit(n.n_edges)
	n.n_edges += 1
	return true
}

net_encode :: proc(n: ^Net) -> bool {
	return encode_banked_hologram(&n.holo, n.edges[:n.n_edges], n.nodes[:n.n_nodes], n.morphs[:n.n_morphs])
}

net_recall :: proc(n: ^Net, src, dst: int) -> Snap {
	return recall_edge_exact_snap(&n.holo, src, dst, n.nodes[:n.n_nodes], n.morphs[:n.n_morphs])
}

original :: proc "contextless" (id: int, law: Law_Atom) -> Law_Record {
	return {law = law, root_mask = bit(id), tier = .INDEP_INTERNAL, active = true}
}

// The largest number of witnesses no two of which share an origin. A witness without an origin does not count.
max_disjoint_root_count :: proc "contextless" (masks: []u64) -> (count: int, ok: bool) {
	if len(masks) > MAX_WITNESSES {return 0, false}
	sorted: [MAX_WITNESSES]u64
	n := 0
	for m in masks {
		if m == 0 {continue}
		at := n
		for at > 0 && ones(sorted[at - 1]) > ones(m) {
			sorted[at] = sorted[at - 1]
			at -= 1
		}
		sorted[at] = m
		n += 1
	}
	search :: proc "contextless" (ms: []u64, from: int, used: u64, have: int, best: ^int) {
		best^ = max(best^, have)
		for j in from ..< len(ms) {
			if have + len(ms) - j <= best^ {return}
			if ms[j] & used == 0 {search(ms, j + 1, used | ms[j], have + 1, best)}
		}
	}
	search(sorted[:n], 0, 0, 0, &count)
	return count, true
}

Verdict :: struct {
	status:    Status,
	tier:      Tier,
	law:       Law_Atom, // only when the status is one of RESURRECTED_*
	root_mask: u64,
	edge_mask: u64,
	agree:     u64, // witnesses for the law
	accused:   u64, // witnesses against it; empty unless the tier is INDEP_INTERNAL
	support:   int, // witnesses for the law no two of which share an origin
	n_valid:   int,
	flags:     u16,
}

resurrect_one_node_firewall :: proc(n: ^Net, records: []Law_Record, target: int) -> (v: Verdict) {
	Vote :: struct {
		law:          Law_Atom,
		id:           int,
		roots, edges: u64,
	}
	votes: [MAX_WITNESSES]Vote
	circular := false
	for rec, s in records {
		if s == target || !rec.active || rec.quarantined || rec.tier == .NONE {continue}
		if rec.root_mask & bit(target) != 0 || rec.edge_mask & n.out_edges[target] != 0 { // it rests on the very law in question
			circular = true
			continue
		}
		snap := net_recall(n, s, target)
		if !snap.ok || n.edge_no[s][target] < 0 {continue}
		law, st := apply_morphism_checked(rec.law, n.codebook[snap.index])
		if st != .OK {continue}
		if rec.root_mask == 0 {
			v.flags |= FLAG_NO_ORIGIN
			continue
		}
		if v.n_valid == MAX_WITNESSES {return {status = .REFUSED_DOMAIN_INVALID, flags = FLAG_TOO_MANY, n_valid = v.n_valid}}
		votes[v.n_valid] = {law, s, rec.root_mask, rec.edge_mask | bit(int(n.edge_no[s][target]))}
		v.n_valid += 1
	}
	if v.n_valid == 0 {
		v.status = .REFUSED_CIRCULAR if circular else .ORPHAN_UNRECOVERABLE
		return
	}

	// The candidate with most votes, and how many the runner-up has.
	top, top_count, runner_up := 0, 0, 0
	for a, i in votes[:v.n_valid] {
		count, seen := 0, false
		for b, j in votes[:v.n_valid] {
			if b.law != a.law {continue}
			count += 1
			seen ||= j < i
		}
		if seen {continue}
		if count > top_count {
			runner_up, top_count, top = top_count, count, i
		} else {
			runner_up = max(runner_up, count)
		}
	}
	if top_count < 2 || top_count << 1 <= v.n_valid {
		v.status = .CONTESTED_TIE if top_count == runner_up else .CONTESTED_PLURALITY
		return
	}

	pros, cons: [MAX_WITNESSES]u64
	n_pro, n_con := 0, 0
	common_roots, common_edges := ~u64(0), ~u64(0)
	dissent: u64
	for a in votes[:v.n_valid] {
		if a.law != votes[top].law {
			cons[n_con] = a.roots
			n_con += 1
			dissent |= bit(a.id)
			continue
		}
		pros[n_pro] = a.roots
		n_pro += 1
		v.agree |= bit(a.id)
		v.root_mask |= a.roots
		v.edge_mask |= a.edges
		common_roots &= a.roots
		common_edges &= a.edges
	}
	separate_pro, _ := max_disjoint_root_count(pros[:n_pro])
	separate_con, _ := max_disjoint_root_count(cons[:n_con])
	v.support = separate_pro
	if separate_pro >= 2 && separate_pro > separate_con && common_roots == 0 && common_edges == 0 {
		v.tier, v.law = .INDEP_INTERNAL, votes[top].law
		v.accused = dissent
		v.status = .RESURRECTED_UNMASKED if dissent != 0 else .RESURRECTED_INDEP
		if dissent != 0 {v.flags |= FLAG_LAW_OR_EDGE}
		return
	}
	if dissent != 0 || ones(v.root_mask) < 2 {
		return {status = .CONTESTED_SHARED_ROOT, n_valid = v.n_valid, flags = v.flags, support = v.support}
	}
	v.tier, v.law, v.status = .DERIVED, votes[top].law, .RESURRECTED_DERIVED
	return
}

Cascade :: struct {
	records:      [MAX_NODES]Law_Record,
	first:        [MAX_NODES]Law_Record, // what was handed in
	accused_by:   [MAX_NODES]u64, // the targets whose verdicts speak against this node
	unmasked:     u64, // quarantined at some time and not acquitted since
	cured:        u64,
	acquitted:    u64,
	withdrawn:    u64, // laws taken back because something they rest on was quarantined
	blamed_edges: u64, // relations found at fault instead of their witness
	waves:        int, // the last one that changed anything
	settled:      bool, // one more wave would change nothing
	burned:       int,
}

cascade_begin :: proc(c: ^Cascade, survivors: []Law_Record) {
	c^ = {burned = len(survivors)}
	for rec, i in survivors {
		c.first[i], c.records[i] = rec, rec
		if rec.active {c.burned -= 1}
	}
}

usable :: #force_inline proc "contextless" (r: Law_Record) -> bool {return r.active && !r.quarantined}

// Target t no longer speaks against w. When nobody does, w is acquitted, and heard again if it has no other law by now.
drop_accusation :: proc "contextless" (c: ^Cascade, w, t: int) {
	if c.accused_by[w] & bit(t) == 0 {return}
	c.accused_by[w] &~= bit(t)
	if c.accused_by[w] != 0 {return}
	c.unmasked &~= bit(w)
	c.cured &~= bit(w)
	c.acquitted |= bit(w)
	if !usable(c.records[w]) {c.records[w] = c.first[w]}
}

// Takes back the law of node t and, with it, every accusation its verdict made.
withdraw :: proc "contextless" (c: ^Cascade, t: int) {
	c.records[t].active = false
	c.cured &~= bit(t)
	for w in 0 ..< MAX_NODES {drop_accusation(c, w, t)}
}

// Rebuilds in waves; every wave judges on what stood when it began. Beyond the vote itself it keeps five rules:
//   a rebuilt law is judged again in every wave, without the witnesses that rest on it, and falls when the evidence has
//     turned against it: it must not matter which witnesses came first;
//   a witness that dissents at one target and is confirmed by two separate others at another one, or at home, has a
//     right law, for a wrong law cannot give a right one over a sound relation, so the relation is blamed;
//   of two verdicts where one accuses a supporter of the other, only one with more separate support stands;
//   whatever rests on a quarantined or fallen node is taken back, accusations included;
//   a node whose accusers were all taken back is acquitted.
cascading_resurrect_firewall :: proc(n: ^Net, c: ^Cascade, max_waves := MAX_WAVES) {
	for wave in 1 ..= max_waves {
		verdicts: [MAX_NODES]Verdict
		for t in 0 ..< n.n_nodes {
			if !usable(c.records[t]) || c.records[t].edge_mask != 0 {verdicts[t] = resurrect_one_node_firewall(n, c.records[:n.n_nodes], t)}
		}
		for &v, t in verdicts[:n.n_nodes] {
			for w in 0 ..< n.n_nodes {
				if v.accused & bit(w) == 0 || !confirmed_elsewhere(c, verdicts[:n.n_nodes], w, t) {continue}
				v.accused &~= bit(w)
				c.blamed_edges |= bit(int(n.edge_no[w][t]))
				drop_accusation(c, w, t)
			}
		}
		void, fallen: u64
		for v, t in verdicts[:n.n_nodes] {
			for u, s in verdicts[:n.n_nodes] {
				if u.accused & v.agree == 0 {continue}
				if u.support >= v.support {void |= bit(t)}
				if v.support >= u.support {void |= bit(s)}
			}
		}
		for v, t in verdicts[:n.n_nodes] {
			if !usable(c.records[t]) || c.records[t].edge_mask == 0 {continue}
			if void & bit(t) != 0 || belnap_of(v.status) == .CONTESTED || v.tier != .NONE && v.law != c.records[t].law {fallen |= bit(t)}
		}
		// Verdicts that rest on a node found guilty or fallen in this same wave fall too, until nothing more falls.
		guilty, tainted: u64 // nodes; relations that start at them
		for before := ~void; before != void; {
			before = void
			guilty, tainted = 0, 0
			for v, t in verdicts[:n.n_nodes] {
				if void & bit(t) == 0 {guilty |= v.accused}
			}
			for w in 0 ..< n.n_nodes {
				if (guilty | fallen) & bit(w) != 0 {tainted |= n.out_edges[w]}
			}
			for v, t in verdicts[:n.n_nodes] {
				if v.edge_mask & tainted != 0 {void |= bit(t)}
			}
		}
		for t in 0 ..< n.n_nodes {
			if (guilty | fallen) & bit(t) == 0 && (!c.records[t].active || c.records[t].edge_mask & tainted == 0) {continue}
			withdraw(c, t)
			if guilty & bit(t) == 0 {c.withdrawn |= bit(t)}
		}
		for w in 0 ..< n.n_nodes {
			if guilty & bit(w) == 0 {continue}
			for v, t in verdicts[:n.n_nodes] {
				if void & bit(t) == 0 && v.accused & bit(w) != 0 {c.accused_by[w] |= bit(t)}
			}
			c.records[w].quarantined = true
			c.unmasked |= bit(w)
			c.acquitted &~= bit(w)
		}
		progress := guilty | fallen != 0
		for v, t in verdicts[:n.n_nodes] {
			if v.tier == .NONE || void & bit(t) != 0 || usable(c.records[t]) {continue}
			if c.unmasked & bit(t) != 0 {c.cured |= bit(t)}
			c.withdrawn &~= bit(t)
			c.records[t] = {law = v.law, root_mask = v.root_mask, edge_mask = v.edge_mask, tier = v.tier, active = true}
			progress = true
		}
		if !progress {
			c.settled = true
			return
		}
		c.waves = wave
	}
}

// Whether node w speaks for the law of another target that two others with separate origins carry without it, or was
// itself rebuilt from two others with separate origins, the present target not counted.
confirmed_elsewhere :: proc(c: ^Cascade, verdicts: []Verdict, w, except: int) -> bool {
	for v, t in verdicts {
		at_home := t == w && usable(c.records[w]) && v.law == c.records[w].law
		if t == except || v.tier != .INDEP_INTERNAL || v.agree & bit(w) == 0 && !at_home {continue}
		roots: [MAX_WITNESSES]u64
		k := 0
		for rec, s in c.records[:len(verdicts)] {
			if s != w && s != except && v.agree & bit(s) != 0 {
				roots[k] = rec.root_mask
				k += 1
			}
		}
		if count, _ := max_disjoint_root_count(roots[:k]); count >= 2 {return true}
	}
	return false
}

active_mask :: proc "contextless" (c: ^Cascade) -> (mask: u64) {
	for r, i in c.records {
		if usable(r) {mask |= bit(i)}
	}
	return
}

verdict_receipt :: proc "contextless" (l: ^Ledger, v: Verdict) -> Holo_Law_Receipt_64 {
	r := Holo_Law_Receipt_64{organ = .TRIANGULATE, status_u8 = v.status, belnap_u8 = belnap_of(v.status), tier_u8 = v.tier, gram_u8 = v.law.gram, flags_u16 = v.flags, metric_a_i64 = i64(v.support), metric_b_i64 = i64(ones(v.accused)), ops_u32 = u32(v.n_valid)}
	r.result_u64 = law_hash(v.law) if v.tier != .NONE else 0
	r.aux_u64 = v.edge_mask
	return seal(l, r)
}

cascade_receipt :: proc "contextless" (l: ^Ledger, n: ^Net, c: ^Cascade) -> Holo_Law_Receipt_64 {
	alive := active_mask(c)
	lowest := Tier.EXT_VERIFIED
	for r in c.records[:n.n_nodes] {
		if usable(r) {lowest = min(lowest, r.tier)}
	}
	st := Status.ORPHAN_UNRECOVERABLE
	if ones(alive) == n.n_nodes {
		st = .RESURRECTED_UNMASKED if c.unmasked != 0 else .RESURRECTED_DERIVED if lowest == .DERIVED else .RESURRECTED_INDEP
	}
	flags := (FLAG_EDGE_BLAMED if c.blamed_edges != 0 else 0) | (FLAG_WITHDRAWN if c.withdrawn | c.acquitted != 0 else 0) | (0 if c.settled else FLAG_UNSETTLED)
	return seal(l, {organ = .CASCADE_FIREWALL, status_u8 = st, belnap_u8 = belnap_of(st), tier_u8 = lowest if alive != 0 else .NONE, flags_u16 = flags, result_u64 = alive, aux_u64 = c.unmasked, metric_a_i64 = i64(c.burned), metric_b_i64 = i64(c.waves), ops_u32 = u32(n.n_edges)})
}
