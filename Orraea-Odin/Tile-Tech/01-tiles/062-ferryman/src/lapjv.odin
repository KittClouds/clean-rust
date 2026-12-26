package ferryman

// The exact optimum from a cold start (Jonker and Volgenant), reading only allowed edges.
op_lapjv :: proc(c: ^Chain, s: ^State, cost: []i32, other: []u8 = nil) -> Ferryman_Receipt_64 {
	t: State
	w: Work
	if r, ok := begin(c, s, &t, len(cost), .LAPJV); !ok { return r }
	lapjv(&t, cost, &w)
	return finish(c, s, &t, cost, .LAPJV, w, other)
}

// Refuses what no solver should see, and copies the state, so that a refusal leaves it as it was.
@(private)
begin :: proc(c: ^Chain, s, t: ^State, costs: int, solver: Solver) -> (r: Ferryman_Receipt_64, ok: bool) {
	n := int(s.n)
	if n < 1 || n > MAX_N || costs != n * n { return refuse(c, solver, .REFUSED_CAPACITY, n, s.epoch), false }
	t^ = s^
	some := u64(0)
	for i in 0..<n { some |= t.forbidden_mask[i] }
	if some != 0 {
		if left, right := hall_witness(n, t.forbidden_mask[:n], t.row_assign[:n] if t.solved else nil); left != 0 {
			return seal(c, {
				solver_used = solver, status = .REFUSED_INFEASIBLE, n_dim_u16 = u16(n), state_epoch = s.epoch,
				hall_left_mask_u64 = left, hall_right_mask_u64 = right,
			}), false
		}
	}
	return {}, true
}

// Proves the answer in t, looks for other optima, and only then makes it the new state.
// `other`, if given, receives a second optimal assignment, or the same one if there is no second.
@(private)
finish :: proc(c: ^Chain, s, t: ^State, cost: []$T, solver: Solver, w: Work, other: []u8 = nil, flags: u8 = 0) -> Ferryman_Receipt_64 {
	n := int(t.n)
	a, f := t.row_assign[:n], t.forbidden_mask[:n]
	u: [MAX_N]i64
	v: [MAX_N]i64 = t.prices
	proven := true
	if t.price_shift > 0 {
		for j in 0..<n { v[j] = -(v[j] >> t.price_shift) }
		proven = exact_duals(cost, n, f, a, u[:], v[:])
	} else {
		for i in 0..<n { u[i] = i64(cost[i * n + int(a[i])]) - v[a[i]] }
	}
	proof: Certificate
	if proven { proof = certify(cost, n, f, a, u[:n], v[:n]) }
	if !proof.proven || (other != nil && len(other) != n) { return refuse(c, solver, .UNRESOLVED_CORRESPONDENCE, n, s.epoch, w) }
	if other != nil {
		copy(other, a)
		if proof.ambiguous != 0 { _ = other_optimum(&proof.next, a, lowest(proof.ambiguous), other) }
	}
	t.epoch += 1
	t.solved, t.ambiguous, t.objective = true, proof.ambiguous, proof.objective
	s^ = t^
	return seal(c, {
		objective_i64 = proof.objective, ambiguous_mask_u64 = proof.ambiguous, state_epoch = t.epoch, n_dim_u16 = u16(n),
		solver_used = solver, status = .OK_EXACT_MULTIPLE_OPTIMA if proof.ambiguous != 0 else .OK_EXACT, flags = flags,
	}, w)
}

// The column of one row in the current answer, if every optimal answer agrees on it.
op_partner :: proc(c: ^Chain, s: ^State, row: int) -> (column: int, r: Ferryman_Receipt_64) {
	n := int(s.n)
	if row < 0 || row >= n { return -1, refuse(c, .CURRENT_JV, .REFUSED_CAPACITY, n, s.epoch) }
	if !s.solved || s.ambiguous & bit(row) != 0 {
		return -1, seal(c, {solver_used = .CURRENT_JV, status = .UNRESOLVED_CORRESPONDENCE, n_dim_u16 = s.n, state_epoch = s.epoch, ambiguous_mask_u64 = s.ambiguous})
	}
	return int(s.row_assign[row]), seal(c, {solver_used = .CURRENT_JV, status = .OK_EXACT, n_dim_u16 = s.n, state_epoch = s.epoch, objective_i64 = s.objective, ambiguous_mask_u64 = s.ambiguous})
}

@(private)
Two :: struct { best, second: i64, at, next: int } // `next` is -1, and `second` the largest number, if only one column is allowed

// The two smallest c_ij - v_j of a row.
@(private)
two_smallest :: #force_inline proc(s: ^State, cost: []i32, i: int, w: ^Work) -> Two {
	n := int(s.n)
	row := cost[i * n:][:n]
	r := Two{max(i64), max(i64), -1, -1}
	for m := low_mask(n) &~ s.forbidden_mask[i]; m != 0; m &= m - 1 {
		j := lowest(m)
		h := i64(row[j]) - s.prices[j]
		w.evals += 1
		if h < r.best {
			r = {h, r.best, j, r.at}
		} else if h < r.second {
			r.second, r.next = h, j
		}
	}
	return r
}

@(private)
give :: #force_inline proc(s: ^State, i, j: int) {
	s.row_assign[i] = u8(j)
	s.col_owner[j] = u8(i)
}

// Needs a feasible problem.
lapjv :: proc(s: ^State, cost: []i32, w: ^Work) {
	n := int(s.n)
	all := low_mask(n)
	s.price_shift = 0
	s.row_assign, s.col_owner = NONE, NONE
	for j in 0..<n { s.prices[j] = max(i64) }

	// column reduction: every column asks its cheapest row, and each row keeps one column
	cheapest: [MAX_N]u8
	for i in 0..<n {
		row := cost[i * n:][:n]
		for m := all &~ s.forbidden_mask[i]; m != 0; m &= m - 1 {
			j := lowest(m)
			w.evals += 1
			if h := i64(row[j]); h < s.prices[j] { s.prices[j], cheapest[j] = h, u8(i) }
		}
	}
	asked_again := u64(0)
	for j := n - 1; j >= 0; j -= 1 {
		i := int(cheapest[j])
		if s.row_assign[i] == NONE { give(s, i, j) } else { asked_again |= bit(i) }
	}

	// reduction transfer: a row asked only once lowers its column as far as its second choice allows
	free: [MAX_N]u8
	count := 0
	for i in 0..<n {
		if s.row_assign[i] == NONE {
			free[count] = u8(i)
			count += 1
		} else if asked_again & bit(i) == 0 {
			t := two_smallest(s, cost, i, w)
			// its own column has reduced cost 0, the smallest there is; a tie leaves nothing to transfer
			if t.next >= 0 { s.prices[s.row_assign[i]] -= t.second }
		}
	}
	count = row_reduction(s, cost, free[:], count, 2, w)
	w.free = count
	for i in free[:count] { augment(s, cost, int(i), w) }
	normalize(s)
}

// Augmenting row reduction: a free row takes its best column and lowers it as far as its second choice allows. The row
// that loses the column waits for the next pass. (Letting it bid again at once, as is usual, read 12 to 20 % more costs.)
@(private)
row_reduction :: proc(s: ^State, cost: []i32, free: []u8, waiting, passes: int, w: ^Work) -> (count: int) {
	count = waiting
	for _ in 0..<passes {
		todo := count
		count = 0
		for k in 0..<todo {
			i := int(free[k])
			t := two_smallest(s, cost, i, w)
			j := t.at
			before := s.col_owner[j]
			if t.next < 0 && before != NONE { // its only column is taken
				free[count] = u8(i)
				count += 1
				continue
			}
			if t.best < t.second && t.next >= 0 {
				s.prices[j] -= t.second - t.best
			} else if before != NONE {
				j = t.next
				before = s.col_owner[j]
			}
			give(s, i, j)
			if before != NONE {
				s.row_assign[before] = NONE
				free[count] = before
				count += 1
			}
		}
	}
	return count
}

// Dijkstra from one free row to the nearest free column, over reduced costs, then moves the rows along the path.
@(private)
augment :: proc(s: ^State, cost: []i32, root: int, w: ^Work) {
	n := int(s.n)
	dist: [MAX_N]i64 = max(i64)
	from: [MAX_N]u8
	reached, done := u64(0), u64(0)
	i, end := root, -1
	near, shift := i64(0), i64(0) // distance of the row being scanned, and what its costs are measured from
	for end < 0 {
		row := cost[i * n:][:n]
		for m := low_mask(n) &~ s.forbidden_mask[i] &~ done; m != 0; m &= m - 1 {
			j := lowest(m)
			w.evals += 1
			d := i64(row[j]) - s.prices[j] - shift
			if d >= dist[j] { continue }
			dist[j], from[j] = d, u8(i)
			reached |= bit(j)
			if d == near && i != root && s.col_owner[j] == NONE { // nothing can be nearer
				end = j
				break
			}
		}
		if end >= 0 { break }
		at := -1
		best := max(i64)
		for m := reached &~ done; m != 0; m &= m - 1 {
			j := lowest(m)
			if dist[j] < best || (dist[j] == best && s.col_owner[j] == NONE) { best, at = dist[j], j }
		}
		assert(at >= 0, "augment needs a feasible problem")
		near = best
		if s.col_owner[at] == NONE {
			end = at
		} else {
			done |= bit(at)
			i = int(s.col_owner[at])
			shift = i64(cost[i * n + at]) - s.prices[at] - near
			w.evals += 1
		}
	}
	for m := done; m != 0; m &= m - 1 {
		j := lowest(m)
		s.prices[j] += dist[j] - near
	}
	j := end
	for {
		row := int(from[j])
		before := int(s.row_assign[row])
		give(s, row, j)
		if row == root { break }
		j = before
	}
	w.augs += 1
}

@(private)
normalize :: proc(s: ^State) {
	low := max(i64)
	for p in s.prices[:s.n] { low = min(low, p) }
	for &p in s.prices[:s.n] { p -= low }
}

FORBIDDEN_COST :: i64(1) << 40 // more than 64 edges of any i32 cost can add up to

// The plain dense method, kept as a second opinion: one row at a time, every column looked at, no use of sparsity.
hungarian_dense :: proc(cost: []i32, n: int, forbidden: []u64, a: []u8) -> (objective: i64, evals: int, ok: bool) {
	u, v, slack: [MAX_N + 1]i64
	owner, back: [MAX_N + 1]int // column 0 is the start; rows and columns count from 1
	for i in 1..=n {
		owner[0] = i
		for j in 0..=n { slack[j] = max(i64) }
		used: [MAX_N + 1]bool
		at := 0
		for owner[at] != 0 {
			used[at] = true
			row, next := owner[at], 0
			delta := max(i64)
			for j in 1..=n {
				if used[j] { continue }
				evals += 1
				h := FORBIDDEN_COST if forbidden[row - 1] & bit(j - 1) != 0 else i64(cost[(row - 1) * n + j - 1])
				if d := h - u[row] - v[j]; d < slack[j] { slack[j], back[j] = d, at }
				if slack[j] < delta { delta, next = slack[j], j }
			}
			for j in 0..=n {
				if used[j] {
					u[owner[j]] += delta
					v[j] -= delta
				} else {
					slack[j] -= delta
				}
			}
			at = next
		}
		for at != 0 {
			owner[at] = owner[back[at]]
			at = back[at]
		}
	}
	for j in 1..=n {
		i := owner[j] - 1
		if forbidden[i] & bit(j - 1) != 0 { return 0, evals, false }
		a[i] = u8(j - 1)
		objective += i64(cost[i * n + j - 1])
	}
	return objective, evals, true
}
