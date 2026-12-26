package ferryman

ANY_FREE      :: MAX_N      // no limit on the rows a warm start may place again
THREE_QUARTER :: max(int)   // up to three quarters of them

// The exact optimum for new costs, starting from the last answer: keeps every row whose edge is still tight under the
// old column duals and sends only the others through shortest paths. With more than `max_free` such rows it starts cold.
// Where rows are replaced rather than drifting, a cold start is already cheaper from about 8 rows on at n = 32 and
// about 10 at n = 64, and a limit there is the better choice.
op_current_jv :: proc(c: ^Chain, s: ^State, cost: []i32, max_free := THREE_QUARTER, other: []u8 = nil) -> Ferryman_Receipt_64 {
	t: State
	w: Work
	if r, ok := begin(c, s, &t, len(cost), .CURRENT_JV); !ok { return r }
	if t.solved && current_jv(&t, cost, max_free, &w) { return finish(c, s, &t, cost, .CURRENT_JV, w, other) }
	broken := w.free
	lapjv(&t, cost, &w)
	w.free = broken
	return finish(c, s, &t, cost, .LAPJV, w, other, FLAG_COLD)
}

// Returns false, with only the scan done, if too many rows have to move.
current_jv :: proc(s: ^State, cost: []i32, max_free: int, w: ^Work) -> bool {
	n := int(s.n)
	if s.price_shift > 0 {
		for &p in s.prices[:n] { p = -(p >> s.price_shift) }
		s.price_shift = 0
	}
	free: [MAX_N]u8
	broken := 0
	for i in 0..<n {
		h: [MAX_N]i64
		low := reduced_row(cost[i * n:][:n], s.prices[:n], s.forbidden_mask[i], &h)
		w.evals += n - count(s.forbidden_mask[i])
		at := int(s.row_assign[i])
		if h[at] != low || s.forbidden_mask[i] & bit(at) != 0 {
			free[broken] = u8(i)
			broken += 1
		}
	}
	w.free = broken
	if broken > (n - n >> 2 if max_free == THREE_QUARTER else max_free) { return false }
	for i in free[:broken] {
		s.col_owner[s.row_assign[i]] = NONE
		s.row_assign[i] = NONE
	}
	for i in free[:broken] { augment(s, cost, int(i), w) }
	normalize(s)
	return true
}

// When a warm auction is worth trying. Debt is what a row pays above its best offer at the old prices.
Rent_Policy :: struct {
	max_invalid: int,
	max_debt:    i64, // all rows together, in cost units
	budget:      int, // bids
}
RENT_DEFAULT :: Rent_Policy{max_invalid = 16, max_debt = 64, budget = 4096}

// Repairs the last answer by auction. First adds up the debt of all rows, which reads every cost once; if the world has
// changed too much, or the bids run out, it solves from a cold start instead. All of that is on the bill.
op_rent_auction_repair :: proc(c: ^Chain, s: ^State, cost: []i32, policy := RENT_DEFAULT, other: []u8 = nil) -> Ferryman_Receipt_64 {
	t: State
	w: Work
	if r, ok := begin(c, s, &t, len(cost), .AUCTION); !ok { return r }
	n := int(t.n)
	k := bit_length(n)
	if t.solved {
		if t.price_shift == 0 { prices_from_duals(&t, k) }
		top, all := i64(0), i64(0)
		debt: [MAX_N]i64
		for i in 0..<n {
			o := best_offer(&t, cost, i, k, &w)
			at := t.row_assign[i]
			// an edge that is no longer allowed is a debt no one can carry
			debt[i] = (i64(cost[i * n + int(at)]) << k) + t.prices[at] - o.best if t.forbidden_mask[i] & bit(int(at)) == 0 else i64(1) << 60
			if debt[i] > 1 {
				w.free += 1
				top = max(top, debt[i])
				all += min(debt[i], i64(1) << 50)
			}
		}
		if w.free <= policy.max_invalid && all <= policy.max_debt << k {
			eps := max(top >> 3, 1)
			for i in 0..<n {
				if debt[i] > eps { t.col_owner[t.row_assign[i]], t.row_assign[i] = NONE, NONE }
			}
			if auction(&t, cost, k, eps, .GAUSS_SEIDEL, policy.budget, &w) { return finish(c, s, &t, cost, .AUCTION, w, other) }
		}
	}
	broken := w.free
	lapjv(&t, cost, &w)
	w.free = broken
	prices_from_duals(&t, k) // the next repair starts from these
	return finish(c, s, &t, cost, .LAPJV, w, other, FLAG_COLD)
}

@(private)
prices_from_duals :: proc(s: ^State, k: uint) {
	for &p in s.prices[:s.n] { p = -p << k }
	normalize(s)
	s.price_shift = u8(k)
}
