package gates

import fm "../src"

// Measurements beyond the gates. Work is in costs read.

Drift_Row :: struct {
	drift:                            int, // the largest move per tick and direction, in a square of 1,000
	free_per_tick_x100:               int,
	current, current_half, repair:    int, // per tick; current_half goes cold when more than half of the rows broke
	cold, cold_auction:               int,
}

// 10 worlds of 32 walkers, 31 ticks each after a cold start, without a shock.
drift_row :: proc(drift: int) -> (row: Drift_Row) {
	c := fm.chain_begin()
	q: Instance
	row.drift = drift
	SOLVES :: 10 * (SHOCK - 1)
	for number in 0..<10 {
		w := moving_begin(1000 + number)
		warm, half, rent: fm.State
		for s in ([3]^fm.State{&warm, &half, &rent}) { _ = fm.state_init(s, MOVING_N) }
		for tick in 0..<SHOCK {
			moving_tick(&w, &q, drift)
			cold: fm.State
			_ = fm.state_init(&cold, MOVING_N)
			a := fm.op_current_jv(&c, &warm, costs(&q))
			b := fm.op_current_jv(&c, &half, costs(&q), MOVING_N / 2)
			r := fm.op_rent_auction_repair(&c, &rent, costs(&q))
			d := fm.op_lapjv(&c, &cold, costs(&q))
			e := fm.op_auction(&c, &cold, costs(&q))
			if tick == 0 { continue }
			row.free_per_tick_x100 += 100 * int(a.free_rows_u16)
			row.current += int(a.evals_u32)
			row.current_half += int(b.evals_u32)
			row.repair += int(r.evals_u32)
			row.cold += int(d.evals_u32)
			row.cold_auction += int(e.evals_u32)
		}
	}
	for x in ([6]^int{&row.free_per_tick_x100, &row.current, &row.current_half, &row.repair, &row.cold, &row.cold_auction}) { x^ /= SOLVES }
	return row
}

Replace_Row :: struct { n, rows, expected, current, by_default, cold: int } // expected: n * n * (1 + 1 + 1/2 + ... + 1/rows)

// Some rows get costs that have nothing to do with the old ones: 20 problems each. `current` never goes cold.
replace_row :: proc(n, rows: int) -> (row: Replace_Row) {
	c := fm.chain_begin()
	q: Instance
	row = {n = n, rows = rows, expected = n * n}
	for k in 1..=rows { row.expected += n * n / k }
	for number in 0..<20 {
		instance(&q, .Random, n, 900 + number)
		s, cold: fm.State
		_ = fm.state_init(&s, n)
		_ = fm.state_init(&cold, n)
		_ = fm.op_lapjv(&c, &s, costs(&q))
		g := seed(23, n, rows, number)
		for &x in q.cost[:rows * n] { x = i32(below(&g, 1000)) }
		again := s
		row.current += int(fm.op_current_jv(&c, &s, costs(&q), fm.ANY_FREE).evals_u32)
		row.by_default += int(fm.op_current_jv(&c, &again, costs(&q)).evals_u32)
		row.cold += int(fm.op_lapjv(&c, &cold, costs(&q)).evals_u32)
	}
	for x in ([3]^int{&row.current, &row.by_default, &row.cold}) { x^ /= 20 }
	return row
}

Size_Row :: struct { n, allowed, lapjv, hungarian, auction, repeat_rows: int } // allowed columns per row; repeat_rows: share of rows, in percent, that differ between optima

// 20 fresh problems with costs from 0 to high - 1.
size_row :: proc(n, allowed, high: int) -> (row: Size_Row) {
	c := fm.chain_begin()
	q: Instance
	a: [fm.MAX_N]u8
	row.n, row.allowed = n, allowed
	unsure := 0
	for number in 0..<20 {
		g := seed(20, n, allowed, high, number)
		q.n = n
		for &x in costs(&q) { x = i32(below(&g, high)) }
		planted, others: [fm.MAX_N]int
		shuffle(&g, planted[:n])
		for i in 0..<n {
			shuffle(&g, others[:n])
			m := fm.bit(planted[i])
			for j in others[:n] { if fm.count(m) < allowed { m |= fm.bit(j) } }
			q.forbidden[i] = fm.low_mask(n) &~ m
		}
		s: fm.State
		_ = fm.state_init(&s, n, q.forbidden[:n])
		r := fm.op_lapjv(&c, &s, costs(&q))
		row.lapjv += int(r.evals_u32)
		unsure += fm.count(r.ambiguous_mask_u64)
		_, evals, _ := fm.hungarian_dense(costs(&q), n, q.forbidden[:n], a[:])
		row.hungarian += evals
		row.auction += int(fm.op_auction(&c, &s, costs(&q)).evals_u32)
	}
	for x in ([3]^int{&row.lapjv, &row.hungarian, &row.auction}) { x^ /= 20 }
	row.repeat_rows = 100 * unsure / (20 * n)
	return row
}

Range_Row :: struct { high, lapjv, auction_bids_mean, auction_bids_max, over_budget: int }

// Auction against the size of the costs, at n = 64: 20 problems each.
range_row :: proc(high: int, world: World) -> (row: Range_Row) {
	c := fm.chain_begin()
	q: Instance
	row.high = high
	for number in 0..<20 {
		instance(&q, world, fm.MAX_N, 500 + number)
		g := seed(21, high, number)
		for &x in costs(&q) { x = i32(below(&g, high)) }
		s: fm.State
		_ = fm.state_init(&s, fm.MAX_N, q.forbidden[:])
		row.lapjv += int(fm.op_lapjv(&c, &s, costs(&q)).evals_u32) / 20
		r := fm.op_auction(&c, &s, costs(&q))
		row.auction_bids_mean += int(r.bids_or_augs_u32) / 20
		row.auction_bids_max = max(row.auction_bids_max, int(r.bids_or_augs_u32))
		if r.status == .REFUSED_BUDGET { row.over_budget += 1 }
	}
	return row
}

Mass_Row :: struct { sites, mass, augs_mean, augs_max, evals: int }

// Flow against size and mass: 20 problems each with costs from -1000 to 1000.
mass_row :: proc(sites, mass: int) -> (row: Mass_Row) {
	c := fm.chain_begin()
	f := new(fm.Flow)
	defer free(f)
	cost: [fm.MAX_N * fm.MAX_N]i32
	supply, demand: [fm.MAX_N]i64
	row.sites, row.mass = sites, mass
	for number in 0..<20 {
		g := seed(22, sites, mass, number)
		split(&g, mass, supply[:sites])
		split(&g, mass, demand[:sites])
		for &x in cost { x = i32(between(&g, -1000, 1000)) }
		r := fm.op_estuary(&c, supply[:sites], demand[:sites], cost[:sites * sites], f)
		row.augs_mean += int(r.bids_or_augs_u32)
		row.augs_max = max(row.augs_max, int(r.bids_or_augs_u32))
		row.evals += int(r.evals_u32)
	}
	row.augs_mean /= 20
	row.evals /= 20
	return row
}
