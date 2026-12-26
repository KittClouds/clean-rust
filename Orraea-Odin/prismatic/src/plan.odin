package prismatic

// P04 PROBE, P05 BUDGET, O04 FORTIFICATION.

MENU_MAX :: 64

PROBE_AVAILABLE  :: u8(1)
PROBE_AUTHORIZED :: u8(2)
PROBE_USABLE     :: PROBE_AVAILABLE | PROBE_AUTHORIZED

Probe :: struct { mask: u64, cost: u32, instrument: u16, domain, flags: u8 }

Method :: enum u8 { AUTO, SWEEP, DIJKSTRA, MEET, GREEDY }

Plan :: struct {
	chosen:  u64, // menu entries, by index
	cost:    u64,
	low:     u64, // proven: no plan is cheaper
	witness: u64, // when nothing on the menu helps: a change of q the whole menu misses
	work:    int,
	outcome: Outcome,
	method:  Method,
	exact:   bool,
	pad:     [5]u8,
}

SWEEP_DIM :: 16
MEET_HALF :: 14
SLOTS     :: 1 << (MEET_HALF + 1)
FAR       :: max(u32)

Plan_Scratch :: struct {
	dist: [1 << SWEEP_DIM]u32,
	set:  [1 << SWEEP_DIM]u64,
	heap: [1 << SWEEP_DIM]u32,
	at:   [1 << SWEEP_DIM]u32, // heap place + 1; 0 = never queued; FAR = done
	key:  [SLOTS]u64,
}

// Plain row-reduced basis of a few masks, each row remembering its sources.
Span :: struct { row, from: [64]u64, pivots: u64 }

span_reduce :: #force_inline proc "contextless" (b: ^Span, m: u64) -> (rest, from: u64) {
	rest = m
	for p := m & b.pivots; p != 0; p &= p - 1 { i := low(p); rest ~= b.row[i]; from ~= b.from[i] }
	return
}

span_add :: proc "contextless" (b: ^Span, m, tag: u64) -> bool {
	rest, from := span_reduce(b, m)
	if rest == 0 { return false }
	from ~= tag
	p := low(rest)
	for q := b.pivots; q != 0; q &= q - 1 { i := low(q); if (b.row[i] >> uint(p)) & 1 != 0 { b.row[i] ~= rest; b.from[i] ~= from } }
	b.pivots |= bit(p)
	b.row[p], b.from[p] = rest, from
	return true
}

@(private)
squeeze :: #force_inline proc "contextless" (v, mask: u64) -> (r: u64) {
	k := uint(0)
	for m := mask; m != 0; m &= m - 1 { r |= ((v >> uint(low(m))) & 1) << k; k += 1 }
	return r
}

@(private)
Residual :: struct { code: u64, cost: u32, id: u8 }

// Cheapest set of probes after which q is settled. Everything already observed is divided out first, and the
// search then runs over what the menu can reach, so the space has at most 2^min(n - rank, menu) points.
budget_plan :: proc "contextless" (o: ^Observer, q: u64, menu: []Probe, limit: u64, s: ^Plan_Scratch, budget: int, want := Method.AUTO) -> (p: Plan) {
	if len(menu) > MENU_MAX { p.outcome = .CAPACITY_EXCEEDED; return }
	if q & ~ones(int(o.n)) != 0 { p.outcome = .UNSUPPORTED; return }
	if _, bad := contradiction(o); bad { p.outcome = .INCONSISTENT; return }
	goal, _, _ := basis_reduce(o, q)
	if goal == 0 { p.exact = true; return }
	// order by cost, so that the first basis is made of the cheapest probes
	item: [MENU_MAX]Residual
	m := 0
	all, there: Span
	for x, i in menu {
		if x.mask & ~ones(int(o.n)) != 0 || x.cost == 0 || x.cost > 1 << 24 { p.outcome = .UNSUPPORTED; return }
		r, _, _ := basis_reduce(o, x.mask)
		if r == 0 { continue }
		_ = span_add(&all, r, 0)
		if x.flags & PROBE_AVAILABLE == 0 { continue }
		_ = span_add(&there, r, 0)
		if x.flags & PROBE_AUTHORIZED == 0 { continue }
		j := m
		for j > 0 && item[j - 1].cost > x.cost { item[j] = item[j - 1]; j -= 1 }
		item[j] = {r, x.cost, u8(i)}
		m += 1
	}
	b: Span
	for x in item[:m] { _ = span_add(&b, x.code, bit(int(x.id))) }
	rest, set := span_reduce(&b, goal)
	if rest != 0 {
		if r, _ := span_reduce(&all, goal); r != 0 {
			p.outcome = .STRUCTURALLY_UNOBSERVABLE
			// free column low(r), carried back through the menu's rows and then through the observed rows
			h := bit(low(r))
			for z := all.pivots; z != 0; z &= z - 1 { i := low(z); if all.row[i] & h & ~all.pivots != 0 { h |= bit(i) } }
			for z := o.pivots; z != 0; z &= z - 1 { i := low(z); if par(o.row[i] & h & ~o.pivots) != 0 { h |= bit(i) } }
			p.witness, p.exact = h, true
			return
		}
		r, _ := span_reduce(&there, goal)
		p.outcome = .AUTHORITY_DENIED if r == 0 else .INSTRUMENT_UNAVAILABLE
		return
	}
	cost_of :: proc "contextless" (menu: []Probe, set: u64) -> (c: u64) { for z := set; z != 0; z &= z - 1 { c += u64(menu[low(z)].cost) }; return c }
	p.chosen, p.cost, p.method = set, cost_of(menu, set), .GREEDY
	// coordinates in the reachable space; of equal probes only the cheapest matters
	dim := pop(b.pivots)
	k := 0
	outer: for x in item[:m] {
		c := squeeze(x.code, b.pivots)
		for y in item[:k] { if y.code == c { continue outer } }
		item[k] = {c, x.cost, x.id}
		k += 1
	}
	to := squeeze(goal, b.pivots)
	for z := to; z != 0; z &= z - 1 { // some chosen probe must read each coordinate that q reads
		for x in item[:k] { if (x.code >> uint(low(z))) & 1 != 0 { p.low = max(p.low, u64(x.cost)); break } }
	}
	how := want
	if how == .AUTO { how = plan_method(dim, k) }
	switch how {
	case .SWEEP:
		if dim > SWEEP_DIM { break }
		size := 1 << uint(dim)
		if k * size >> 1 > budget { break }
		for i in 0..<size { s.dist[i] = FAR; s.set[i] = 0 }
		s.dist[0] = 0
		for x in item[:k] {
			c, j := int(x.code), uint(low(x.code))
			step := 1 << j
			for hi := 0; hi < size; hi += 2 * step { for a in hi..<hi + step {
				z := a ~ c
				da, dz := s.dist[a], s.dist[z]
				if da != FAR && da + x.cost < dz { s.dist[z] = da + x.cost; s.set[z] = s.set[a] | bit(int(x.id)) }
				if dz != FAR && dz + x.cost < da { s.dist[a] = dz + x.cost; s.set[a] = s.set[z] | bit(int(x.id)) }
			} }
		}
		p.work = k * size >> 1
		p.chosen, p.cost, p.exact, p.method = s.set[to], u64(s.dist[to]), true, .SWEEP
	case .DIJKSTRA:
		if dim > SWEEP_DIM { break }
		for i in 0..<1 << uint(dim) { s.at[i] = 0 }
		s.dist[0], s.set[0], s.heap[0], s.at[0] = 0, 0, 0, 1
		n := 1
		for n > 0 {
			v := s.heap[0]
			p.low = max(p.low, u64(s.dist[v]))
			if u64(v) == to { p.chosen, p.cost, p.exact, p.method = s.set[v], u64(s.dist[v]), true, .DIJKSTRA; break }
			if p.work > budget { break }
			s.at[v] = FAR
			n -= 1
			if n > 0 { s.heap[0] = s.heap[n]; s.at[s.heap[0]] = 1; heap_down(s, n) }
			for x in item[:k] {
				p.work += 1
				z := v ~ u32(x.code)
				d := s.dist[v] + x.cost
				if s.at[z] == FAR || (s.at[z] != 0 && s.dist[z] <= d) || u64(d) > p.cost { continue }
				s.dist[z], s.set[z] = d, s.set[v] | bit(int(x.id))
				if s.at[z] == 0 { s.heap[n] = z; n += 1; s.at[z] = u32(n) }
				heap_up(s, int(s.at[z]) - 1)
			}
		}
	case .MEET:
		if k > 2 * MEET_HALF { break }
		ka := k >> 1
		if 1 << uint(k - ka) > budget { break }
		for i in 0..<SLOTS { s.dist[i] = FAR }
		slot :: #force_inline proc "contextless" (s: ^Plan_Scratch, c: u64) -> int {
			i := int((c * 0x9E37_79B9_7F4A_7C15) >> (64 - MEET_HALF - 1))
			for s.dist[i] != FAR && s.key[i] != c { i = (i + 1) & (SLOTS - 1) }
			return i
		}
		code, picked: u64
		cost: u32
		for g in 0..<1 << uint(ka) {
			if g > 0 { x := item[low(u64(g))]; code ~= x.code; picked ~= bit(int(x.id)); cost = cost + x.cost if picked & bit(int(x.id)) != 0 else cost - x.cost }
			i := slot(s, code)
			if cost < s.dist[i] { s.key[i], s.dist[i], s.set[i] = code, cost, picked }
		}
		code, picked, cost = 0, 0, 0
		for g in 0..<1 << uint(k - ka) {
			if g > 0 { x := item[ka + low(u64(g))]; code ~= x.code; picked ~= bit(int(x.id)); cost = cost + x.cost if picked & bit(int(x.id)) != 0 else cost - x.cost }
			i := slot(s, code ~ to)
			if s.dist[i] != FAR && u64(cost) + u64(s.dist[i]) <= p.cost { p.cost, p.chosen, p.method = u64(cost) + u64(s.dist[i]), picked | s.set[i], .MEET }
		}
		p.exact, p.method = true, .MEET
		p.work = 1 << uint(ka) + 1 << uint(k - ka)
	case .AUTO, .GREEDY:
	}
	if p.exact { p.low = p.cost }
	p.outcome = .ACQUIRABLE
	if p.cost > limit { p.outcome = .BUDGET_EXHAUSTED } // proven only when low > limit
	return
}

@(private)
heap_up :: #force_inline proc "contextless" (s: ^Plan_Scratch, from: int) {
	i := from
	v := s.heap[i]
	for i > 0 { up := (i - 1) >> 1; if s.dist[s.heap[up]] <= s.dist[v] { break }; s.heap[i] = s.heap[up]; s.at[s.heap[i]] = u32(i + 1); i = up }
	s.heap[i] = v
	s.at[v] = u32(i + 1)
}

@(private)
heap_down :: #force_inline proc "contextless" (s: ^Plan_Scratch, n: int) {
	i := 0
	v := s.heap[0]
	for { c := 2 * i + 1; if c >= n { break }; if c + 1 < n && s.dist[s.heap[c + 1]] < s.dist[s.heap[c]] { c += 1 }; if s.dist[s.heap[c]] >= s.dist[v] { break }; s.heap[i] = s.heap[c]; s.at[s.heap[i]] = u32(i + 1); i = c }
	s.heap[i] = v
	s.at[v] = u32(i + 1)
}

// --- one probe at a time ---

Policy :: enum u8 { RANDOM, CHEAPEST, RANK, WITNESS, PLAN }

// The next probe to take for q, or -1 with the reason. RANDOM and CHEAPEST ignore usefulness on purpose: controls.
probe_pick :: proc "contextless" (o: ^Observer, q: u64, menu: []Probe, used: u64, how: Policy, r: ^Rng, s: ^Plan_Scratch, budget: int) -> (pick: int, why: Outcome) {
	d := target_query(o, q)
	if d.outcome != .AMBIGUOUS { return -1, d.outcome }
	if how == .PLAN {
		p := budget_plan(o, q, menu, max(u64), s, budget)
		if p.outcome != .ACQUIRABLE { return -1, p.outcome }
		best := low(p.chosen)
		for z := p.chosen; z != 0; z &= z - 1 { if menu[low(z)].cost < menu[best].cost { best = low(z) } }
		return best, .ACQUIRABLE
	}
	pick = -1
	seen := 0
	for x, i in menu {
		if (used >> uint(i)) & 1 != 0 || x.flags & PROBE_USABLE != PROBE_USABLE { continue }
		switch how {
		case .RANDOM: seen += 1; if rng_below(r, seen) == 0 { pick = i }; continue
		case .RANK: rest, _, _ := basis_reduce(o, x.mask); if rest == 0 { continue }
		case .WITNESS: if par(x.mask & d.witness) == 0 { continue }
		case .CHEAPEST, .PLAN:
		}
		if pick < 0 || x.cost < menu[pick].cost { pick = i }
	}
	return pick, .ACQUIRABLE if pick >= 0 else .INSTRUMENT_UNAVAILABLE
}

// --- fortification: weighted multicover ---
//
// Every state change that would alter the decision must upset at least 2k+1 fault domains.

NEEDS :: 4096

Need :: struct { cover: u64, need: u8, pad: [7]u8 }

Fort :: struct {
	need:  [NEEDS]Need,
	count: int,
	cost:  [MENU_MAX]u32,
	id:    [MENU_MAX]u8, // sorted position -> menu entry
	m:     int,
	single: u64,         // probes with a domain of their own
	group: [MENU_MAX]u64,
	groups: int,
	// search stack
	chosen, banned, todo: [MENU_MAX + 1]u64,
	spent: [MENU_MAX + 1]u64,
}

Fort_Plan :: struct {
	chosen:  u64,
	cost, low: u64,
	work:    int,
	exact:   bool,
	outcome: Outcome, // ACQUIRABLE: a plan; STRUCTURALLY_UNOBSERVABLE: the usable menu can never protect it
	pad:     [6]u8,
}

fort_begin :: proc "contextless" (f: ^Fort, menu: []Probe) -> Outcome {
	f.count, f.m, f.groups, f.single = 0, 0, 0, 0
	if len(menu) > MENU_MAX { return .CAPACITY_EXCEEDED }
	for x, i in menu {
		if x.flags & PROBE_USABLE != PROBE_USABLE { continue }
		if x.cost == 0 || x.cost > 1 << 24 { return .UNSUPPORTED }
		j := f.m
		for j > 0 && f.cost[j - 1] > x.cost { f.cost[j] = f.cost[j - 1]; f.id[j] = f.id[j - 1]; j -= 1 }
		f.cost[j], f.id[j] = x.cost, u8(i)
		f.m += 1
	}
	by: [64]u64
	for i in 0..<f.m { by[menu[f.id[i]].domain & 63] |= bit(i) }
	for b in by { if b & (b - 1) == 0 { f.single |= b } else { f.group[f.groups] = b; f.groups += 1 } }
	return .RESOLVED
}

// One dangerous change: which probes notice it (menu masks against h) and how many more domains it needs.
fort_need :: proc "contextless" (f: ^Fort, menu: []Probe, h: u64, taken_domains: u64, need: int) -> bool {
	missing := need - pop(taken_domains)
	if missing <= 0 { return true }
	if f.count >= NEEDS { return false }
	c: u64
	for i in 0..<f.m { x := menu[f.id[i]]; if (taken_domains >> (x.domain & 63)) & 1 == 0 { c |= par(x.mask & h) << uint(i) } }
	f.need[f.count] = {cover = c, need = u8(missing)}
	f.count += 1
	return true
}

// Lists the dangerous changes for "every decision in targets survives k faults" over unrestricted states.
fort_linear :: proc "contextless" (f: ^Fort, o: ^Observer, targets: []u64, menu: []Probe, k: int) -> Outcome {
	if r := fort_begin(f, menu); r != .RESOLVED { return r }
	b: Span
	for x in o.obs[:o.count] { if x.state == .LIVE { _ = span_add(&b, x.mask, 0) } }
	for i in 0..<f.m { _ = span_add(&b, menu[f.id[i]].mask, 0) }
	for q in targets { if r, _ := span_reduce(&b, q); r != 0 { return .STRUCTURALLY_UNOBSERVABLE } }
	dim := pop(b.pivots)
	if dim > 20 { return .CAPACITY_EXCEEDED }
	piv: [64]int
	np := 0
	for p := b.pivots; p != 0; p &= p - 1 { piv[np] = low(p); np += 1 }
	h: u64
	for g in 1..<1 << uint(dim) {
		h ~= bit(piv[low(u64(g))])
		danger := false
		for q in targets { if par(q & h) != 0 { danger = true; break } }
		if !danger { continue }
		have: u64
		for x in o.obs[:o.count] { if x.state == .LIVE && par(x.mask & h) != 0 { have |= bit(int(x.domain)) } }
		if !fort_need(f, menu, h, have, 2 * k + 1) { return .CAPACITY_EXCEEDED }
	}
	return .RESOLVED
}

@(private)
fort_hits :: #force_inline proc "contextless" (f: ^Fort, set: u64) -> (n: int) {
	n = pop(set & f.single)
	for g in f.group[:f.groups] { if set & g != 0 { n += 1 } }
	return n
}

fort_ok :: proc "contextless" (f: ^Fort, set: u64) -> bool {
	for x in f.need[:f.count] { if fort_hits(f, x.cover & set) < int(x.need) { return false } }
	return true
}

@(private)
fort_menu_set :: proc "contextless" (f: ^Fort, set: u64) -> (r: u64) { for z := set; z != 0; z &= z - 1 { r |= bit(int(f.id[low(z)])) }; return r }
@(private)
fort_cost :: proc "contextless" (f: ^Fort, set: u64) -> (c: u64) { for z := set; z != 0; z &= z - 1 { c += u64(f.cost[low(z)]) }; return c }

// Most missing protection per cost, then drop what became superfluous, then try cheaper single swaps.
fort_greedy :: proc "contextless" (f: ^Fort, repair := true) -> (p: Fort_Plan) {
	set: u64
	for {
		best, gain := -1, 0
		for i in 0..<f.m {
			if (set >> uint(i)) & 1 != 0 { continue }
			g := 0
			for x in f.need[:f.count] {
				if (x.cover >> uint(i)) & 1 == 0 { continue }
				have := fort_hits(f, x.cover & set)
				if have < int(x.need) && fort_hits(f, x.cover & (set | bit(i))) > have { g += 1 }
			}
			p.work += f.count
			if g > 0 && (best < 0 || g * int(f.cost[best]) > gain * int(f.cost[i])) { best, gain = i, g }
		}
		if best < 0 { break }
		set |= bit(best)
	}
	if !fort_ok(f, set) { p.outcome = .STRUCTURALLY_UNOBSERVABLE; p.exact = true; return }
	if repair {
		for i := f.m - 1; i >= 0; i -= 1 { if (set >> uint(i)) & 1 != 0 { p.work += f.count; if fort_ok(f, set & ~bit(i)) { set &= ~bit(i) } } }
		swap: for {
			for i := f.m - 1; i >= 0; i -= 1 {
				if (set >> uint(i)) & 1 == 0 { continue }
				for j in 0..<i {
					if (set >> uint(j)) & 1 != 0 || f.cost[j] >= f.cost[i] { continue }
					p.work += f.count
					if fort_ok(f, set & ~bit(i) | bit(j)) { set = set & ~bit(i) | bit(j); continue swap }
				}
			}
			break
		}
	}
	p.outcome, p.chosen, p.cost = .ACQUIRABLE, fort_menu_set(f, set), fort_cost(f, set)
	p.low = 0
	return
}

// The change that is dearest to protect given what is chosen and banned.
@(private)
fort_look :: proc "contextless" (f: ^Fort, set, banned: u64) -> (worst: int, bound: u64, open: bool) {
	worst = -1
	for x, i in f.need[:f.count] {
		have := x.cover & set
		miss := int(x.need) - fort_hits(f, have)
		if miss <= 0 { continue }
		left := x.cover & ~set & ~banned
		for g in f.group[:f.groups] { if have & g != 0 { left &= ~g } }
		c := u64(0)
		for miss > 0 && left != 0 {
			j := low(left)
			c += u64(f.cost[j])
			miss -= 1
			left &= left - 1
			if (f.single >> uint(j)) & 1 == 0 { for g in f.group[:f.groups] { if (g >> uint(j)) & 1 != 0 { left &= ~g; break } } }
		}
		if miss > 0 { return i, max(u64), true }
		if worst < 0 || c > bound { worst, bound = i, c }
	}
	return worst, bound, worst >= 0
}

// Cheapest set by branch and bound. Without enough work budget the best set so far and a proven lower bound remain.
fort_exact :: proc "contextless" (f: ^Fort, budget: int) -> (p: Fort_Plan) {
	p = fort_greedy(f)
	if p.outcome != .ACQUIRABLE { return }
	d := 0
	f.chosen[0], f.banned[0], f.todo[0], f.spent[0] = 0, 0, 0, 0
	enter := true
	for d >= 0 {
		if enter {
			enter = false
			worst, bound, open := fort_look(f, f.chosen[d], f.banned[d])
			p.work += f.count
			if d == 0 { p.low = bound if open else 0 }
			if !open { if f.spent[d] < p.cost { p.cost, p.chosen = f.spent[d], fort_menu_set(f, f.chosen[d]) }; d -= 1; continue }
			if bound == max(u64) || f.spent[d] + bound >= p.cost { d -= 1; continue }
			if p.work > budget { return }
			have := f.need[worst].cover & f.chosen[d]
			left := f.need[worst].cover & ~f.chosen[d] & ~f.banned[d]
			for g in f.group[:f.groups] { if have & g != 0 { left &= ~g } }
			f.todo[d] = left
		}
		if f.todo[d] == 0 { d -= 1; continue }
		i := low(f.todo[d])
		f.todo[d] &= f.todo[d] - 1
		f.chosen[d + 1], f.spent[d + 1], f.banned[d + 1] = f.chosen[d] | bit(i), f.spent[d] + u64(f.cost[i]), f.banned[d]
		f.banned[d] |= bit(i)
		d += 1
		enter = true
	}
	p.exact, p.low = true, p.cost
	return
}
