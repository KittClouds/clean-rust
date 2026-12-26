package ferryman

Bidding :: enum u8 {
	GAUSS_SEIDEL,  // one row at a time, each seeing the latest prices
	JACOBI,        // all free rows at once; rows with tied offers spread out
	JACOBI_NAIVE,  // the same without spreading: ties go to the lowest column. Only for comparison
}

DEFAULT_BUDGET :: 1 << 20

// The exact optimum by auction. Costs, i32 or i64, are multiplied by a power of two above n, so that an answer within
// n * eps = n of the optimum is the optimum. Refuses when prices might not fit, or when the bids run out.
op_auction :: proc(c: ^Chain, s: ^State, cost: []$T, bidding := Bidding.GAUSS_SEIDEL, budget := DEFAULT_BUDGET, other: []u8 = nil) -> Ferryman_Receipt_64 {
	t: State
	w: Work
	if r, ok := begin(c, s, &t, len(cost), .AUCTION); !ok { return r }
	n := int(t.n)
	top := i128(0)
	for x in cost { top = max(top, abs(i128(x))) }
	if !auction_admits(n, top) { return refuse(c, .AUCTION, .REFUSED_OVERFLOW, n, s.epoch) }
	k := bit_length(n)
	t.prices, t.row_assign, t.col_owner = 0, NONE, NONE
	if !auction(&t, cost, k, max(i64(top) << k >> 5, 1), bidding, budget, &w) { return refuse(c, .AUCTION, .REFUSED_BUDGET, n, s.epoch, w) }
	return finish(c, s, &t, cost, .AUCTION, w, other)
}

// Prices stay below about 2n times the largest scaled cost in the first stage, and each later stage adds up to n times
// its own step to what the last one left. 4n + 4 covers both.
auction_admits :: proc(n: int, max_abs_cost: i128) -> bool {
	return max_abs_cost <= i128(max(i64)) && i128(4 * n + 4) * (max_abs_cost << bit_length(n)) <= i128(max(i64))
}

@(private)
Offer :: struct { best, second: i64, tied: u64 } // cost plus price; `tied` holds every column at the best offer

@(private)
best_offer :: #force_inline proc(s: ^State, cost: []$T, i: int, k: uint, w: ^Work) -> Offer {
	n := int(s.n)
	row := cost[i * n:][:n]
	if s.forbidden_mask[i] == 0 {
		h: [MAX_N]i64
		p, all := s.prices[:n], h[:n]
		for x, j in row { all[j] = i64(x) << k + p[j] }
		best := smallest(all)
		tied := places_of(all, best)
		w.evals += n
		if tied & (tied - 1) != 0 { return {best, best, tied} }
		all[lowest(tied)] = max(i64)
		return {best, smallest(all), tied}
	}
	o := Offer{max(i64), max(i64), 0}
	for m := low_mask(n) &~ s.forbidden_mask[i]; m != 0; m &= m - 1 {
		j := lowest(m)
		h := (i64(row[j]) << k) + s.prices[j]
		w.evals += 1
		if h < o.best {
			o = {h, o.best, bit(j)}
		} else if h == o.best {
			o.second = h
			o.tied |= bit(j)
		} else {
			o.second = min(o.second, h)
		}
	}
	return o
}

// Runs stages with eps falling to 1, by a factor of 8 each time. A stage keeps every row that is within the new eps of its best offer and lets the
// others bid again. Rows may come in assigned; then they must be within the first eps. False: out of bids.
auction :: proc(s: ^State, cost: []$T, k: uint, first_eps: i64, bidding: Bidding, budget: int, w: ^Work) -> bool {
	n := int(s.n)
	s.price_shift = u8(k)
	low, high := max(i64), min(i64)
	for x in cost {
		low = min(low, i64(x))
		high = max(high, i64(x))
	}
	alone := (high - low) << k // how far a row with a single allowed column raises its price
	for eps := first_eps; ; eps = max(eps >> 3, 1) {
		if eps != first_eps {
			normalize(s)
			for i in 0..<n {
				o := best_offer(s, cost, i, k, w)
				at := s.row_assign[i]
				if (i64(cost[i * n + int(at)]) << k) + s.prices[at] > o.best + eps { s.col_owner[at], s.row_assign[i] = NONE, NONE }
			}
		}
		free := u64(0)
		for i in 0..<n { if s.row_assign[i] == NONE { free |= bit(i) } }
		if bidding == .GAUSS_SEIDEL {
			if !bid_in_turn(s, cost, k, eps, alone, free, budget, w) { return false }
		} else {
			if !bid_at_once(s, cost, k, eps, alone, free, bidding == .JACOBI, budget, w) { return false }
		}
		if eps == 1 { break }
	}
	normalize(s)
	return true
}

// The first tied column from column i on, wrapping around, with free columns first.
@(private)
spread :: #force_inline proc(s: ^State, tied: u64, i: int) -> int {
	open := u64(0)
	for m := tied; m != 0; m &= m - 1 { if s.col_owner[lowest(m)] == NONE { open |= bit(lowest(m)) } }
	m := open if open != 0 else tied
	above := m &~ low_mask(i)
	return lowest(above if above != 0 else m)
}

@(private)
raise :: #force_inline proc(o: Offer, eps, alone: i64) -> i64 { return (o.second - o.best if o.second != max(i64) else alone) + eps }

@(private)
bid_in_turn :: proc(s: ^State, cost: []$T, k: uint, eps, alone: i64, waiting: u64, budget: int, w: ^Work) -> bool {
	queue: [MAX_N]u8
	head, tail := 0, 0
	for m := waiting; m != 0; m &= m - 1 {
		queue[tail & (MAX_N - 1)] = u8(lowest(m))
		tail += 1
	}
	for head < tail {
		if w.augs >= budget { return false }
		w.augs += 1
		i := int(queue[head & (MAX_N - 1)])
		head += 1
		o := best_offer(s, cost, i, k, w)
		j := spread(s, o.tied, i)
		s.prices[j] += raise(o, eps, alone)
		if before := s.col_owner[j]; before != NONE {
			s.row_assign[before] = NONE
			queue[tail & (MAX_N - 1)] = before
			tail += 1
		}
		give(s, i, j)
	}
	return true
}

@(private)
bid_at_once :: proc(s: ^State, cost: []$T, k: uint, eps, alone: i64, waiting: u64, aware: bool, budget: int, w: ^Work) -> bool {
	free := waiting
	for free != 0 {
		offer: [MAX_N]i64 // the highest new price offered for each column this round, by the lowest row
		winner: [MAX_N]u8
		wanted := u64(0)
		for m := free; m != 0; m &= m - 1 {
			if w.augs >= budget { return false }
			w.augs += 1
			i := lowest(m)
			o := best_offer(s, cost, i, k, w)
			j := spread(s, o.tied, i) if aware else lowest(o.tied)
			price := s.prices[j] + raise(o, eps, alone)
			if wanted & bit(j) == 0 || price > offer[j] { offer[j], winner[j] = price, u8(i) }
			wanted |= bit(j)
		}
		for m := wanted; m != 0; m &= m - 1 {
			j := lowest(m)
			if before := s.col_owner[j]; before != NONE {
				s.row_assign[before] = NONE
				free |= bit(int(before))
			}
			s.prices[j] = offer[j]
			give(s, int(winner[j]), j)
			free &~= bit(int(winner[j]))
		}
	}
	return true
}
