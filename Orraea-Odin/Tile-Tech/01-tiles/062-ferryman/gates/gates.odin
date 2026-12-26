package gates

import "core:slice"
import fm "../src"

// Every count and digest is computed again by oracles/verify_ferryman.py, except the work counters (evals, bids, augs).
// `*_digest` fields fold the actual answers, not only the error counts.
Report :: struct {
	// G1
	static_problems, static_errs:                  int,
	static_digest:                                 u64, // objective and ambiguous rows
	lapjv_evals, hungarian_evals, auction_evals:   [3]int, // 16 problems with n = 64: Random, Grid, Sparse
	tiny_costs, tiny_cost_errs, tiny_ambiguous:    int, // all 2^16 matrices of 0 and 1 with n = 4
	tiny_masks, tiny_mask_errs, tiny_infeasible:   int, // all 2^16 sets of allowed edges with n = 4
	// G2
	moving_solves, moving_errs:                    int,
	moving_digest:                                 u64,
	cold_auction_evals, cold_lapjv_evals:          [2]int, // the 8 worlds, then the 4 fresh ones
	current_evals, current_free, current_cold:     [2]int,
	rent_evals, rent_bids, rent_cold:              [2]int,
	budget_stops:                                  int,
	shock_rent_bids_max, shock_open_bids_max:      int, // at the shock: with the debt check, and without it
	// G3
	flat_naive_bids, flat_aware_bids, flat_errs:   int,
	eps_checks, eps_errs:                          int, // rows of auction answers within eps = 1 of their best offer
	wide_problems, wide_errs, overflow_errs:       int,
	partial_cases, partial_errs:                   int,
	partial_digest:                                u64,
	// G4
	hall_graphs, hall_errs:                        int,
	hall_digest:                                   u64,
	optima_cases, optima_errs, optima_multiple:    int,
	optima_digest:                                 u64,
	// G5
	flow_small, flow_small_errs:                   int,
	flow_signed, flow_signed_errs:                 int,
	flow_large, flow_large_errs:                   int,
	flow_large_augs_max:                           int,
	flow_large_mass_min:                           i64,
	flow_tiny, flow_tiny_errs, flow_tiny_multiple: int, // against every possible plan
	flow_refusal_errs:                             int,
	flow_digest:                                   u64,
	// G6
	tree_exact, tree_exact_errs:                   int,
	tide_moves, tide_errs, tide_plan_errs:         int,
	tide_touched_max:                              int,
	tide_digest:                                   u64,
}

// The quick ones first. With `stop`, ends at the first gate that fails, which is all a test needs to know.
run :: proc(r: ^Report, stop := false) {
	Step :: struct { gate: int, work: [2]proc(r: ^Report) }
	for s in ([6]Step{{5, {gate_flow_tiny, gate_flow}}, {4, {gate_hall, gate_optima}}, {3, {gate_partial, gate_auction}}, {6, {gate_tree, nil}}, {1, {gate_static, gate_tiny}}, {2, {gate_moving, nil}}}) {
		for work in s.work { if work != nil { work(r) } }
		if stop && !passed(r)[s.gate] { return }
	}
}

// The answers to every problem above, as confirmed by the oracle.
PINS :: struct { static, moving, partial, hall, optima, flow, tide: u64 }
PINNED :: PINS{2176522509902852491, 4768962566874096628, 17912831282753276529, 7205436386618041411, 7540663796807972628, 5908351979256814301, 10045448524018849199}

passed :: proc(r: ^Report) -> (ok: [8]bool) {
	ok[1] = r.static_digest == PINNED.static && r.static_errs == 0 && r.tiny_cost_errs == 0 && r.tiny_mask_errs == 0
	for i in 0..<3 { ok[1] &&= r.lapjv_evals[i] < r.hungarian_evals[i] && r.lapjv_evals[i] < r.auction_evals[i] }
	ok[2] = r.moving_digest == PINNED.moving && r.moving_errs == 0 && r.budget_stops == 0
	for i in 0..<2 { ok[2] &&= 5 * r.current_evals[i] < r.cold_auction_evals[i] && 10 * r.current_evals[i] <= 8 * r.cold_lapjv_evals[i] }
	ok[3] = r.partial_digest == PINNED.partial && r.flat_errs == 0 && r.flat_naive_bids > 30 * r.flat_aware_bids && r.eps_errs == 0 && r.wide_errs == 0 && r.overflow_errs == 0 && r.partial_errs == 0
	ok[4] = r.optima_digest == PINNED.optima && r.hall_digest == PINNED.hall && r.hall_errs == 0 && r.optima_errs == 0
	ok[5] = r.flow_digest == PINNED.flow && r.flow_small_errs == 0 && r.flow_signed_errs == 0 && r.flow_large_errs == 0 && r.flow_large_augs_max <= 64 && r.flow_large_mass_min > 5_000_000 && r.flow_tiny_errs == 0 && r.flow_refusal_errs == 0
	ok[6] = r.tide_digest == PINNED.tide && r.tree_exact_errs == 0 && r.tide_errs == 0 && r.tide_plan_errs == 0
	return ok
}

fold :: proc(h: ^u64, values: ..u64) { for v in values { h^ = fm.fold64(h^, v) } }

exact :: proc(r: fm.Ferryman_Receipt_64) -> bool { return r.status == (.OK_EXACT_MULTIPLE_OPTIMA if r.ambiguous_mask_u64 != 0 else .OK_EXACT) }

// The cost of a complete assignment over allowed edges; false if it is not one.
price :: proc(q: ^Instance, a: []u8) -> (total: i64, ok: bool) {
	seen := u64(0)
	for i in 0..<q.n {
		j := int(a[i])
		if j >= q.n || (seen | q.forbidden[i]) & fm.bit(j) != 0 { return 0, false }
		seen |= fm.bit(j)
		total += i64(q.cost[i * q.n + j])
	}
	return total, true
}

// An exact receipt, whose assignment has the stated cost, and whose second optimum is real whenever one is claimed.
sound :: proc(q: ^Instance, s: ^fm.State, r: fm.Ferryman_Receipt_64, other: []u8) -> bool {
	total, ok := price(q, s.row_assign[:q.n])
	if !ok || !exact(r) || total != r.objective_i64 { return false }
	if total, ok = price(q, other); !ok || total != r.objective_i64 { return false }
	changed := u64(0)
	for i in 0..<q.n { if other[i] != s.row_assign[i] { changed |= fm.bit(i) } }
	return (changed != 0) == (r.ambiguous_mask_u64 != 0) && changed &~ r.ambiguous_mask_u64 == 0
}

within_eps :: proc(rep: ^Report, q: ^Instance, s: ^fm.State) {
	for i in 0..<q.n {
		best := max(i64)
		for j in 0..<q.n { if q.forbidden[i] & fm.bit(j) == 0 { best = min(best, i64(q.cost[i * q.n + j]) << s.price_shift + s.prices[j]) } }
		rep.eps_checks += 1
		j := int(s.row_assign[i])
		if i64(q.cost[i * q.n + j]) << s.price_shift + s.prices[j] > best + 1 { rep.eps_errs += 1 }
	}
}

gate_static :: proc(rep: ^Report) {
	c := fm.chain_begin()
	q: Instance
	other, plain: [fm.MAX_N]u8
	one :: proc(rep: ^Report, c: ^fm.Chain, q: ^Instance, other, plain: []u8, world: World) {
		n := q.n
		s: fm.State
		ok := fm.state_init(&s, n, q.forbidden[:n])
		first := fm.op_lapjv(c, &s, costs(q), other[:n])
		ok &&= sound(q, &s, first, other)
		objective, evals, solved := fm.hungarian_dense(costs(q), n, q.forbidden[:n], plain)
		total, valid := price(q, plain)
		ok &&= solved && valid && total == objective && objective == first.objective_i64
		for bidding in ([2]fm.Bidding{.GAUSS_SEIDEL, .JACOBI}) {
			t: fm.State
			_ = fm.state_init(&t, n, q.forbidden[:n])
			r := fm.op_auction(c, &t, costs(q), bidding, other = other[:n])
			ok &&= sound(q, &t, r, other) && r.objective_i64 == objective && r.ambiguous_mask_u64 == first.ambiguous_mask_u64
			if ok { within_eps(rep, q, &t) }
			if n == fm.MAX_N && bidding == .GAUSS_SEIDEL { rep.auction_evals[world] += int(r.evals_u32) }
		}
		if n == fm.MAX_N {
			rep.lapjv_evals[world] += int(first.evals_u32)
			rep.hungarian_evals[world] += evals
		}
		rep.static_problems += 1
		if !ok { rep.static_errs += 1 }
		fold(&rep.static_digest, u64(objective), first.ambiguous_mask_u64)
	}
	for world in World {
		for n in 4..=fm.MAX_N {
			for number in 0..<(16 if n == fm.MAX_N else 2) {
				instance(&q, world, n, number)
				one(rep, &c, &q, other[:], plain[:], world)
			}
		}
	}
}

PERMUTATIONS_OF_4 :: 24

// Every order of 0 to n - 1.
permutations :: proc(n: int, out: [][6]u8) {
	p: [6]u8
	for &x, i in p { x = u8(i) }
	at := 0
	for {
		out[at] = p
		at += 1
		i := n - 2
		for i >= 0 && p[i] > p[i + 1] { i -= 1 }
		if i < 0 { return }
		j := n - 1
		for p[j] < p[i] { j -= 1 }
		p[i], p[j] = p[j], p[i]
		slice.reverse(p[i + 1:n])
	}
}

// The least cost over all permutations, and the rows whose column differs between two of the cheapest.
exhaustive :: proc(q: ^Instance, orders: [][6]u8) -> (best: i64, unsure: u64, found: bool) {
	best = max(i64)
	first: [6]u8
	for &p in orders {
		total, ok := price(q, p[:q.n])
		if !ok || total > best { continue }
		if total < best {
			best, first, unsure = total, p, 0
			found = true
		}
		for i in 0..<q.n { if p[i] != first[i] { unsure |= fm.bit(i) } }
	}
	return best, unsure, found
}

agrees :: proc(q: ^Instance, orders: [][6]u8, s: ^fm.State, r: fm.Ferryman_Receipt_64, other: []u8) -> (ok, found: bool, best: i64, unsure: u64) {
	best, unsure, found = exhaustive(q, orders)
	if !found {
		ok = r.status == .REFUSED_INFEASIBLE && r.objective_i64 == 0 && fm.hall_holds(q.n, q.forbidden[:q.n], r.hall_left_mask_u64, r.hall_right_mask_u64)
	} else {
		ok = sound(q, s, r, other) && r.objective_i64 == best && r.ambiguous_mask_u64 == unsure && r.hall_left_mask_u64 == 0
	}
	return ok, found, best, unsure
}

gate_tiny :: proc(rep: ^Report) {
	c := fm.chain_begin()
	orders: [PERMUTATIONS_OF_4][6]u8
	permutations(4, orders[:])
	q := Instance{n = 4}
	other: [4]u8
	for x in 0..<1 << 16 {
		for i in 0..<16 { q.cost[i] = i32(x >> uint(i) & 1) }
		s: fm.State
		_ = fm.state_init(&s, 4)
		r := fm.op_lapjv(&c, &s, costs(&q), other[:])
		ok, _, _, unsure := agrees(&q, orders[:], &s, r, other[:])
		rep.tiny_costs += 1
		if !ok { rep.tiny_cost_errs += 1 }
		if unsure != 0 { rep.tiny_ambiguous += 1 }
	}
	for i in 0..<16 { q.cost[i] = i32(i * i * 7 & 15) }
	for x in 0..<1 << 16 {
		for i in 0..<4 { q.forbidden[i] = u64(x) >> uint(4 * i) & 15 }
		rep.tiny_masks += 1
		good := true
		for auction in ([2]bool{false, true}) {
			s: fm.State
			_ = fm.state_init(&s, 4, q.forbidden[:4])
			r := fm.op_auction(&c, &s, costs(&q), other = other[:]) if auction else fm.op_lapjv(&c, &s, costs(&q), other[:])
			ok, found, _, _ := agrees(&q, orders[:], &s, r, other[:])
			good &&= ok
			if !found && !auction { rep.tiny_infeasible += 1 }
		}
		if !good { rep.tiny_mask_errs += 1 }
	}
}

gate_moving :: proc(rep: ^Report) {
	c := fm.chain_begin()
	q: Instance
	for number in 0..<12 {
		g := 0 if number < 8 else 1
		w := moving_begin(number)
		current, rent, open: fm.State
		for s in ([3]^fm.State{&current, &rent, &open}) { _ = fm.state_init(s, MOVING_N) }
		other: [MOVING_N]u8
		for tick in 0..<TICKS {
			moving_tick(&w, &q)
			cold: fm.State
			_ = fm.state_init(&cold, MOVING_N)
			truth := fm.op_lapjv(&c, &cold, costs(&q), other[:])
			ok := sound(&q, &cold, truth, other[:])
			rep.cold_lapjv_evals[g] += int(truth.evals_u32)
			auction := fm.op_auction(&c, &cold, costs(&q), other = other[:])
			ok &&= sound(&q, &cold, auction, other[:])
			within_eps(rep, &q, &cold)
			rep.cold_auction_evals[g] += int(auction.evals_u32)
			a := fm.op_current_jv(&c, &current, costs(&q), other = other[:])
			ok &&= sound(&q, &current, a, other[:])
			rep.current_evals[g] += int(a.evals_u32)
			rep.current_free[g] += int(a.free_rows_u16)
			rep.current_cold[g] += int(a.flags & fm.FLAG_COLD)
			b := fm.op_rent_auction_repair(&c, &rent, costs(&q), other = other[:])
			ok &&= sound(&q, &rent, b, other[:])
			if b.solver_used == .AUCTION { within_eps(rep, &q, &rent) }
			rep.rent_evals[g] += int(b.evals_u32)
			if b.solver_used == .AUCTION { rep.rent_bids[g] += int(b.bids_or_augs_u32) }
			rep.rent_cold[g] += int(b.flags & fm.FLAG_COLD)
			if b.flags & fm.FLAG_COLD == 0 && int(b.bids_or_augs_u32) >= fm.RENT_DEFAULT.budget { rep.budget_stops += 1 }
			unchecked := fm.op_rent_auction_repair(&c, &open, costs(&q), {max_invalid = fm.MAX_N, max_debt = 1 << 40, budget = fm.DEFAULT_BUDGET})
			if tick == SHOCK {
				rep.shock_open_bids_max = max(rep.shock_open_bids_max, int(unchecked.bids_or_augs_u32))
				if b.solver_used == .AUCTION { rep.shock_rent_bids_max = max(rep.shock_rent_bids_max, int(b.bids_or_augs_u32)) }
			}
			for r in ([4]fm.Ferryman_Receipt_64{auction, a, b, unchecked}) { ok &&= r.objective_i64 == truth.objective_i64 && r.ambiguous_mask_u64 == truth.ambiguous_mask_u64 }
			rep.moving_solves += 1
			if !ok { rep.moving_errs += 1 }
			fold(&rep.moving_digest, u64(truth.objective_i64), truth.ambiguous_mask_u64)
		}
	}
}

gate_auction :: proc(rep: ^Report) {
	c := fm.chain_begin()
	q := Instance{n = fm.MAX_N}
	other: [fm.MAX_N]u8
	for &x in q.cost { x = 1000 }
	for bidding in ([2]fm.Bidding{.JACOBI_NAIVE, .JACOBI}) {
		s: fm.State
		_ = fm.state_init(&s, fm.MAX_N)
		r := fm.op_auction(&c, &s, costs(&q), bidding, other = other[:])
		if !sound(&q, &s, r, other[:]) || r.objective_i64 != 64_000 || r.ambiguous_mask_u64 != max(u64) { rep.flat_errs += 1 }
		within_eps(rep, &q, &s)
		if bidding == .JACOBI { rep.flat_aware_bids = int(r.bids_or_augs_u32) } else { rep.flat_naive_bids = int(r.bids_or_augs_u32) }
	}
	// the whole range of i32, both ends included, dense and sparse
	for number in 0..<16 {
		instance(&q, .Sparse if number & 1 == 1 else .Random, fm.MAX_N, 100 + number)
		g := seed(3, number)
		for &x in q.cost {
			x = i32(u32(next(&g) >> 32))
			switch below(&g, 8) {
			case 0: x = min(i32)
			case 1: x = max(i32)
			}
		}
		s, t: fm.State
		_ = fm.state_init(&s, fm.MAX_N, q.forbidden[:])
		_ = fm.state_init(&t, fm.MAX_N, q.forbidden[:])
		truth := fm.op_lapjv(&c, &s, costs(&q), other[:])
		ok := sound(&q, &s, truth, other[:])
		r := fm.op_auction(&c, &t, costs(&q), .JACOBI if number & 2 == 2 else .GAUSS_SEIDEL, other = other[:])
		ok &&= sound(&q, &t, r, other[:]) && r.objective_i64 == truth.objective_i64 && r.ambiguous_mask_u64 == truth.ambiguous_mask_u64
		rep.wide_problems += 1
		if !ok { rep.wide_errs += 1 }
	}
	// i64 costs: 2^50 is refused at n = 64; the largest admitted size is solved, one more is refused
	wide := new([fm.MAX_N * fm.MAX_N]i64)
	defer free(wide)
	s: fm.State
	_ = fm.state_init(&s, fm.MAX_N)
	limit := max(i64) / (4 * fm.MAX_N + 4) >> 7
	for top in ([3]i64{1 << 50, limit, limit + 1}) {
		g := seed(4)
		for &x in wide { x = top * i64(between(&g, -1, 1)) }
		r := fm.op_auction(&c, &s, wide[:])
		want := fm.Status.REFUSED_OVERFLOW
		if top == limit { want = .OK_EXACT_MULTIPLE_OPTIMA }
		if r.status != want || (top == limit && r.objective_i64 != -64 * limit) || (top != limit && (r.objective_i64 != 0 || r.evals_u32 != 0)) { rep.overflow_errs += 1 }
	}
}

// Every way to match, destroy and create, by recursion over the rows.
Matcher :: struct {
	cost, destroy, create: []i32,
	forbidden:             []u64,
	best:                  i64,
	now, first:            [4]u8,
	unsure:                u64,
}

match_all :: proc(x: ^Matcher, i: int, used: u64, total: i64) {
	k := len(x.create)
	if i == len(x.destroy) {
		sum := total
		for j in 0..<k { if used & fm.bit(j) == 0 { sum += i64(x.create[j]) } }
		if sum > x.best { return }
		if sum < x.best { x.best, x.first, x.unsure = sum, x.now, 0 }
		for a, at in x.now { if a != x.first[at] { x.unsure |= fm.bit(at) } }
		return
	}
	x.now[i] = fm.NONE
	match_all(x, i + 1, used, total + i64(x.destroy[i]))
	for j in 0..<k {
		if (used | x.forbidden[i]) & fm.bit(j) != 0 { continue }
		x.now[i] = u8(j)
		match_all(x, i + 1, used | fm.bit(j), total + i64(x.cost[i * k + j]))
	}
	x.now[i] = 0
}

gate_partial :: proc(rep: ^Report) {
	c := fm.chain_begin()
	for number in 0..<100 {
		g := seed(5, number)
		m, k := between(&g, 0, 4), between(&g, 1, 4)
		highs := [4]int{3, 10, 50, 1000}
		high := highs[number & 3] // small costs make ties
		cost: [16]i32
		destroy, create: [4]i32
		forbidden: [4]u64
		for &x in cost { x = i32(between(&g, 0, high)) }
		for &x in destroy { x = i32(between(&g, 0, high)) }
		for &x in create { x = i32(between(&g, 0, high)) }
		if number % 5 == 0 { for &x in forbidden { x = next(&g) & 15 } }
		out: fm.Partial
		r := fm.op_partial(&c, cost[:m * k], destroy[:m], create[:k], &out, forbidden[:m])
		x := Matcher{cost = cost[:m * k], destroy = destroy[:m], create = create[:k], forbidden = forbidden[:m], best = max(i64)}
		match_all(&x, 0, 0, 0)
		ok := exact(r) && r.objective_i64 == x.best && r.ambiguous_mask_u64 == x.unsure
		// the reported matching costs what it says
		total, created := i64(0), fm.low_mask(k)
		for i in 0..<m {
			if j := int(out.row_to[i]); j != int(fm.NONE) {
				ok &&= j < k && created &~ forbidden[i] & fm.bit(j) != 0 && out.destroyed & fm.bit(i) == 0
				if !ok { break }
				created &~= fm.bit(j)
				total += i64(cost[i * k + j])
			} else {
				ok &&= out.destroyed & fm.bit(i) != 0
				total += i64(destroy[i])
			}
		}
		for j in 0..<k { if created & fm.bit(j) != 0 { total += i64(create[j]) } }
		ok &&= created == out.created && total == x.best
		rep.partial_cases += 1
		if !ok { rep.partial_errs += 1 }
		fold(&rep.partial_digest, u64(x.best), x.unsure)
	}
}

// Whether every row can have a column, by plain depth-first search.
matchable :: proc(n: int, forbidden: []u64) -> bool {
	owner: [fm.MAX_N]u8 = fm.NONE
	try :: proc(n: int, forbidden: []u64, owner: ^[fm.MAX_N]u8, i: int, seen: ^u64) -> bool {
		for j in 0..<n {
			if (forbidden[i] | seen^) & fm.bit(j) != 0 { continue }
			seen^ |= fm.bit(j)
			if owner[j] == fm.NONE || try(n, forbidden, owner, int(owner[j]), seen) {
				owner[j] = u8(i)
				return true
			}
		}
		return false
	}
	for i in 0..<n {
		seen := u64(0)
		if !try(n, forbidden, &owner, i, &seen) { return false }
	}
	return true
}

gate_hall :: proc(rep: ^Report) {
	c := fm.chain_begin()
	q := Instance{n = 16}
	for number := 0; rep.hall_graphs < 200; number += 1 {
		g := seed(6, number)
		density := between(&g, 2, 5)
		q.forbidden = 0
		for &f in q.forbidden[:16] { for j in 0..<16 { if below(&g, 16) >= density { f |= fm.bit(j) } } }
		for &x in costs(&q) { x = i32(below(&g, 100)) }
		s: fm.State
		_ = fm.state_init(&s, 16, q.forbidden[:16])
		before := s
		r := fm.op_lapjv(&c, &s, costs(&q))
		b := fm.op_auction(&c, &s, costs(&q))
		if matchable(16, q.forbidden[:16]) {
			if !exact(r) || !exact(b) || r.hall_left_mask_u64 != 0 { rep.hall_errs += 1 }
			continue
		}
		rep.hall_graphs += 1
		ok := r.status == .REFUSED_INFEASIBLE && b.status == .REFUSED_INFEASIBLE && s == before && r.objective_i64 == 0
		ok &&= fm.hall_holds(16, q.forbidden[:16], r.hall_left_mask_u64, r.hall_right_mask_u64)
		ok &&= r.hall_left_mask_u64 == b.hall_left_mask_u64 && r.hall_right_mask_u64 == b.hall_right_mask_u64
		if !ok { rep.hall_errs += 1 }
		fold(&rep.hall_digest, r.hall_left_mask_u64, r.hall_right_mask_u64)
	}
}

gate_optima :: proc(rep: ^Report) {
	c := fm.chain_begin()
	orders: [720][6]u8
	permutations(6, orders[:])
	q := Instance{n = 6}
	other: [6]u8
	for number in 0..<200 {
		g := seed(7, number)
		highs := [4]int{3, 9, 30, 100}
		high := highs[number & 3]
		for &x in costs(&q) { x = i32(between(&g, -high, high)) }
		for &f in q.forbidden[:6] { f = next(&g) & next(&g) & 63 if number % 3 == 0 else 0 }
		s: fm.State
		_ = fm.state_init(&s, 6, q.forbidden[:6])
		r := fm.op_lapjv(&c, &s, costs(&q), other[:])
		ok, found, best, unsure := agrees(&q, orders[:], &s, r, other[:])
		// a partner is named exactly where all optima agree
		if found {
			for i in 0..<6 {
				column, p := fm.op_partner(&c, &s, i)
				sure := unsure & fm.bit(i) == 0
				ok &&= column == (int(s.row_assign[i]) if sure else -1) && p.status == (.OK_EXACT if sure else .UNRESOLVED_CORRESPONDENCE)
			}
		}
		rep.optima_cases += 1
		if !ok { rep.optima_errs += 1 }
		if unsure != 0 { rep.optima_multiple += 1 }
		fold(&rep.optima_digest, u64(best) if found else 0, unsure)
	}
}

gate_flow :: proc(rep: ^Report) {
	c := fm.chain_begin()
	f := new(fm.Flow)
	defer free(f)
	cost: [256]i32
	supply, demand: [16]i64
	q: Instance
	for number in 0..<100 {
		g := seed(8, number)
		m, k := between(&g, 1, 8), between(&g, 1, 8)
		mass := between(&g, 1, fm.MAX_N)
		split(&g, mass, supply[:m])
		split(&g, mass, demand[:k])
		for &x in cost[:m * k] { x = i32(between(&g, 0, 60)) }
		r := fm.op_estuary(&c, supply[:m], demand[:k], cost[:m * k], f)
		// one row and one column per unit
		q.n = mass
		row := 0
		for i in 0..<m {
			for _ in 0..<supply[i] {
				column := 0
				for j in 0..<k {
					for _ in 0..<demand[j] {
						q.cost[row * mass + column] = cost[i * k + j]
						column += 1
					}
				}
				row += 1
			}
		}
		s: fm.State
		_ = fm.state_init(&s, mass)
		units := fm.op_lapjv(&c, &s, costs(&q))
		rep.flow_small += 1
		if !exact(r) || !exact(units) || r.objective_i64 != units.objective_i64 { rep.flow_small_errs += 1 }
		fold(&rep.flow_digest, u64(r.objective_i64), r.ambiguous_mask_u64)
	}
	for number in 0..<100 {
		g := seed(9, number)
		m, k := between(&g, 1, 16), between(&g, 1, 16)
		mass := between(&g, 0, 5000)
		split(&g, mass, supply[:m])
		split(&g, mass, demand[:k])
		for &x in cost[:m * k] { x = i32(between(&g, -500, 500)) }
		r := fm.op_estuary(&c, supply[:m], demand[:k], cost[:m * k], f)
		ok := exact(r) && !fm.flow_has_negative_cycle(cost[:m * k], m, k, f.amount[:m * k])
		// the check itself must notice a worse plan: one unit pushed around a cycle that costs something
		found := false
		for i in 0..<m * m * k * k {
			a, b, x, y := i / (m * k * k), i / (k * k) % m, i / k % k, i % k
			extra := i64(cost[a * k + y]) + i64(cost[b * k + x]) - i64(cost[a * k + x]) - i64(cost[b * k + y])
			if a == b || x == y || extra <= 0 || f.amount[a * k + x] == 0 || f.amount[b * k + y] == 0 { continue }
			for at in ([4][2]int{{a * k + x, -1}, {b * k + y, -1}, {a * k + y, 1}, {b * k + x, 1}}) { f.amount[at.x] += i64(at.y) }
			found = true
			break
		}
		if found { ok &&= fm.flow_has_negative_cycle(cost[:m * k], m, k, f.amount[:m * k]) }
		rep.flow_signed += 1
		if !ok { rep.flow_signed_errs += 1 }
		fold(&rep.flow_digest, u64(r.objective_i64), r.ambiguous_mask_u64)
	}
	rep.flow_large_mass_min = max(i64)
	for number in 0..<20 {
		g := seed(10, number)
		mass := between(&g, 5_000_001, 1_000_000_000)
		split(&g, mass, supply[:])
		split(&g, mass, demand[:])
		for &x in cost { x = i32(between(&g, -1000, 1000)) }
		r := fm.op_estuary(&c, supply[:], demand[:], cost[:], f)
		rep.flow_large += 1
		if !exact(r) || fm.flow_has_negative_cycle(cost[:], 16, 16, f.amount[:256]) { rep.flow_large_errs += 1 }
		rep.flow_large_augs_max = max(rep.flow_large_augs_max, int(r.bids_or_augs_u32))
		rep.flow_large_mass_min = min(rep.flow_large_mass_min, i64(mass))
		fold(&rep.flow_digest, u64(r.objective_i64), r.ambiguous_mask_u64)
	}
	Refusal :: struct { supply, demand: [2]i64, cost: i32, want: fm.Status }
	for x in ([?]Refusal{
		{{5, 5}, {5, 4}, 1, .REFUSED_UNBALANCED}, {{0, 0}, {0, 1}, 1, .REFUSED_UNBALANCED}, {{max(i64), 1}, {max(i64), 0}, 1, .REFUSED_UNBALANCED},
		{{-1, 2}, {1, 0}, 1, .REFUSED_CAPACITY}, {{1 << 62, 0}, {1 << 62, 0}, 2, .REFUSED_OVERFLOW}, {{1 << 32, 0}, {0, 1 << 32}, min(i32), .REFUSED_OVERFLOW},
	}) {
		s, d := x.supply, x.demand
		flat := [4]i32{x.cost, x.cost, x.cost, x.cost}
		if r := fm.op_estuary(&c, s[:], d[:], flat[:], f); r.status != x.want || r.objective_i64 != 0 { rep.flow_refusal_errs += 1 }
	}
}

Shipper :: struct {
	m, k:       int,
	cost:       []i32,
	left, need: [3]i64,
	now, first: [9]i64,
	best:       i64,
	unsure:     u64,
}

// Every whole-number plan, cell by cell.
ship_all :: proc(x: ^Shipper, at: int, total: i64) {
	if at == x.m * x.k {
		for d in x.need { if d != 0 { return } }
		if total > x.best { return }
		if total < x.best { x.best, x.first, x.unsure = total, x.now, 0 }
		for a, i in x.now[:at] { if a != x.first[i] { x.unsure |= fm.bit(i / x.k) } }
		return
	}
	i, j := at / x.k, at % x.k
	if j == 0 && i > 0 && x.left[i - 1] != 0 { return }
	high := min(x.left[i], x.need[j])
	low := x.left[i] if j == x.k - 1 else 0
	for amount in low..=high {
		x.now[at] = amount
		x.left[i] -= amount
		x.need[j] -= amount
		ship_all(x, at + 1, total + amount * i64(x.cost[at]))
		x.left[i] += amount
		x.need[j] += amount
	}
}

gate_flow_tiny :: proc(rep: ^Report) {
	c := fm.chain_begin()
	f := new(fm.Flow)
	defer free(f)
	for number in 0..<300 {
		g := seed(11, number)
		m, k := between(&g, 2, 3), between(&g, 2, 3)
		mass := between(&g, 4, 8)
		x := Shipper{m = m, k = k, best = max(i64)}
		split(&g, mass, x.left[:m])
		split(&g, mass, x.need[:k])
		cost: [9]i32
		for &v in cost[:m * k] { v = i32(between(&g, -1, 1)) } // so that ties are common
		x.cost = cost[:m * k]
		r := fm.op_estuary(&c, x.left[:m], x.need[:k], x.cost, f)
		ship_all(&x, 0, 0)
		rep.flow_tiny += 1
		if !exact(r) || r.objective_i64 != x.best || r.ambiguous_mask_u64 != x.unsure { rep.flow_tiny_errs += 1 }
		if x.unsure != 0 { rep.flow_tiny_multiple += 1 }
		fold(&rep.flow_digest, u64(x.best), x.unsure)
	}
}

// Weight of the tree path between two addresses, climbed one edge at a time.
climb :: proc(t: ^fm.Tide, x, y: int) -> (total: i64) {
	for k := t.width; k > 0; k -= 1 {
		side := 1 << uint(k)
		a, b := x & (side - 1), y & (side - 1)
		if a == b { break }
		total += i64(t.weight[side + a]) + i64(t.weight[side + b])
	}
	return total
}

// The plan moves the supply onto the demand for exactly the tree's work.
plan_holds :: proc(t: ^fm.Tide, moves: []fm.Move, r: fm.Ferryman_Receipt_64) -> bool {
	n := 1 << uint(t.width)
	supply, demand := t.supply, t.demand
	total := i64(0)
	for m in moves {
		if m.mass <= 0 { return false }
		supply[m.from] -= m.mass
		demand[m.to] -= m.mass
		total += m.mass * climb(t, int(m.from), int(m.to))
	}
	for x in 0..<n { if supply[x] != 0 || demand[x] != 0 { return false } }
	return r.status == .OK_EXACT && total == t.work && r.objective_i64 == total && len(moves) <= 2 * n
}

tide_random :: proc(c: ^fm.Chain, t: ^fm.Tide, g: ^Rng, width, units, heavy: int) -> fm.Ferryman_Receipt_64 {
	weight: [2 * fm.MAX_LEAVES]i32
	supply, demand: [fm.MAX_LEAVES]i64
	n := 1 << uint(width)
	for &w in weight[2:2 * n] { w = i32(between(g, 0, heavy)) }
	for _ in 0..<units {
		supply[below(g, n)] += 1
		demand[below(g, n)] += 1
	}
	return fm.op_tide_init(c, t, width, weight[:2 * n], supply[:n], demand[:n])
}

gate_tree :: proc(rep: ^Report) {
	c := fm.chain_begin()
	t, again := new(fm.Tide), new(fm.Tide)
	f := new(fm.Flow)
	moves := make([]fm.Move, 2 * fm.MAX_LEAVES)
	defer {
		free(t)
		free(again)
		free(f)
		delete(moves)
	}
	q := Instance{n = 16}
	for number in 0..<100 {
		g := seed(12, number)
		r := tide_random(&c, t, &g, 4, 16, 9)
		ok := r.status == .OK_EXACT
		cost: [256]i32
		for &x, i in cost { x = i32(climb(t, i / 16, i % 16)) }
		flow := fm.op_estuary(&c, t.supply[:16], t.demand[:16], cost[:], f)
		at, to: [16]int
		a, b := 0, 0
		for x in 0..<16 {
			for _ in 0..<t.supply[x] {
				at[a] = x
				a += 1
			}
			for _ in 0..<t.demand[x] {
				to[b] = x
				b += 1
			}
		}
		for x, i in at { for y, j in to { q.cost[i * 16 + j] = cost[x * 16 + y] } }
		s: fm.State
		_ = fm.state_init(&s, 16)
		units := fm.op_lapjv(&c, &s, costs(&q))
		plan, p := fm.op_plan(&c, t, moves)
		ok &&= exact(flow) && exact(units) && flow.objective_i64 == r.objective_i64 && units.objective_i64 == r.objective_i64 && plan_holds(t, plan, p)
		rep.tree_exact += 1
		if !ok { rep.tree_exact_errs += 1 }
		fold(&rep.tide_digest, u64(r.objective_i64))
	}
	for width in ([2]int{8, 10}) {
		g := seed(13, width)
		n := 1 << uint(width)
		_ = tide_random(&c, t, &g, width, 4 * n, 1000)
		for _ in 0..<2000 {
			side := fm.Side(below(&g, 2))
			held := t.supply[:n] if side == .SUPPLY else t.demand[:n]
			x, y := below(&g, n), below(&g, n)
			mass := i64(below(&g, int(held[x]) + 1))
			r := fm.op_relocate(&c, t, side, x, y, mass)
			fresh := fm.op_tide_init(&c, again, width, t.weight[:2 * n], t.supply[:n], t.demand[:n])
			rep.tide_moves += 1
			if r.status != .OK_EXACT || r.objective_i64 != t.work || fresh.objective_i64 != t.work || !slice.equal(t.delta[1:2 * n], again.delta[1:2 * n]) { rep.tide_errs += 1 }
			rep.tide_touched_max = max(rep.tide_touched_max, int(r.evals_u32))
			plan, p := fm.op_plan(&c, t, moves)
			if !plan_holds(t, plan, p) { rep.tide_plan_errs += 1 }
			fold(&rep.tide_digest, u64(t.work))
		}
	}
}
