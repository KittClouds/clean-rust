package ferryman

Certificate :: struct {
	proven:    bool,
	objective: i64,
	ambiguous: u64,        // rows that lie on a cycle of `next`
	next:      [MAX_N]u64, // next[i], bit k: row i can take over the column of row k at no cost
}

// Checks an answer against the costs alone: a is a permutation over allowed edges, u_i + v_j <= c_ij everywhere, and the
// duals add up to the cost of a. By weak duality no assignment is cheaper. Then finds the rows that can change.
//
// Works in 64 bits, except for the sums; numbers beyond 2^61, for which that is not safe, prove nothing.
certify :: proc(cost: []$T, n: int, forbidden: []u64, a: []u8, u, v: []i64) -> (r: Certificate) {
	SAFE :: u64(1) << 61
	owner: [MAX_N]u8
	seen := u64(0)
	total, dual := i128(0), i128(0)
	for x in cost { if u64(i64(x) + i64(SAFE)) > 2 * SAFE { return {} } } // wraps around for the largest numbers, which is refused too
	for i in 0..<n {
		j := int(a[i])
		if j >= n || seen & bit(j) != 0 || forbidden[i] & bit(j) != 0 { return {} }
		seen |= bit(j)
		owner[j] = u8(i)
		if u64(v[i] + i64(SAFE)) > 2 * SAFE { return {} }
		total += i128(cost[i * n + j])
		dual += i128(u[i]) + i128(v[i])
	}
	if total != dual || total != i128(i64(total)) { return {} }
	for i in 0..<n {
		h: [MAX_N]i64
		if reduced_row(cost[i * n:][:n], v, forbidden[i], &h) < u[i] { return {} }
		for m := places_of(h[:n], u[i]) &~ forbidden[i] &~ bit(int(a[i])); m != 0; m &= m - 1 { r.next[i] |= bit(int(owner[lowest(m)])) }
	}
	r.proven = true
	r.objective = i64(total)
	r.ambiguous = on_cycles(&r.next, n)
	return r
}

// Rows without forbidden columns are scanned by plain loops, which the compiler turns into vector code: several times
// faster than going from bit to bit. Rows with forbidden columns are often short, and there the bits win.

smallest :: #force_inline proc(h: []i64) -> (low: i64) {
	low = max(i64)
	for x in h { low = min(low, x) }
	return low
}

places_of :: #force_inline proc(h: []i64, value: i64) -> (m: u64) {
	for x, j in h { m |= u64(x == value) << uint(j) }
	return m
}

// Writes c_ij - v_j for one row and returns the smallest of the allowed ones. The other places of `out` are left alone.
reduced_row :: #force_inline proc(row: []$T, v: []i64, forbidden: u64, out: ^[MAX_N]i64) -> (low: i64) {
	n := len(row)
	p, h := v[:n], out[:n]
	low = max(i64)
	if forbidden == 0 {
		for x, j in row { h[j] = i64(x) - p[j] }
		return smallest(h)
	}
	for m := low_mask(n) &~ forbidden; m != 0; m &= m - 1 {
		j := lowest(m)
		h[j] = i64(row[j]) - p[j]
		low = min(low, h[j])
	}
	return low
}

// The vertices in strongly connected components of two or more (Tarjan). An assignment is the only optimum exactly if
// there are none: a second optimum differs from the first by cycles of tight edges.
on_cycles :: proc(next: ^[MAX_N]u64, n: int) -> (cyclic: u64) {
	index, low, stack, path: [MAX_N]u8
	left := next^
	seen, open := u64(0), u64(0)
	count, height := 0, 0
	for start in 0..<n {
		if seen & bit(start) != 0 { continue }
		depth := 0
		enter := start
		for {
			if enter >= 0 {
				index[enter], low[enter] = u8(count), u8(count)
				count += 1
				seen |= bit(enter)
				open |= bit(enter)
				stack[height] = u8(enter)
				height += 1
				path[depth] = u8(enter)
				depth += 1
				enter = -1
			}
			i := int(path[depth - 1])
			if left[i] != 0 {
				k := lowest(left[i])
				left[i] &= left[i] - 1
				if seen & bit(k) == 0 {
					enter = k
				} else if open & bit(k) != 0 {
					low[i] = min(low[i], index[k])
				}
				continue
			}
			if low[i] == index[i] {
				group := u64(0)
				for group & bit(i) == 0 {
					height -= 1
					group |= bit(int(stack[height]))
				}
				open &~= group
				if group != bit(i) { cyclic |= group }
			}
			depth -= 1
			if depth == 0 { break }
			up := path[depth - 1]
			low[up] = min(low[up], low[i])
		}
	}
	return cyclic
}

// Another optimal assignment, which gives row r a different column. Follows a shortest cycle of tight edges through r.
other_optimum :: proc(next: ^[MAX_N]u64, a: []u8, r: int, out: []u8) -> bool {
	from, queue: [MAX_N]u8
	queue[0] = u8(r)
	seen := bit(r)
	for head, tail := 0, 1; head < tail; head += 1 {
		i := int(queue[head])
		if next[i] & bit(r) != 0 {
			copy(out, a)
			to := r
			for i != r {
				out[i] = a[to]
				to, i = i, int(from[i])
			}
			out[r] = a[to]
			return true
		}
		for m := next[i] &~ seen; m != 0; m &= m - 1 {
			k := lowest(m)
			from[k] = u8(i)
			queue[tail] = u8(k)
			tail += 1
		}
		seen |= next[i]
	}
	return false
}

// Exact duals for an assignment, starting from any v: relaxes the tight-edge inequalities until they all hold. That
// takes at most n rounds if the assignment is optimal, and never ends otherwise, so a further change refutes it.
exact_duals :: proc(cost: []$T, n: int, forbidden: []u64, a: []u8, u, v: []i64) -> bool {
	for _ in 0..=n {
		changed := false
		for i in 0..<n {
			row := cost[i * n:][:n]
			u[i] = i64(row[a[i]]) - v[a[i]]
			for m := low_mask(n) &~ forbidden[i]; m != 0; m &= m - 1 {
				j := lowest(m)
				if d := i64(row[j]) - u[i]; d < v[j] { v[j], changed = d, true }
			}
		}
		if !changed { return true }
	}
	return false
}

// The largest matching over allowed edges, grown from `a` where that is still allowed. If some row stays without a
// column, `left` holds every row that alternating paths reach from such rows, and `right` all their allowed columns.
// Those columns are all taken by rows of `left`, so there are fewer of them: no perfect matching can exist.
// The two sets do not depend on which largest matching was found.
hall_witness :: proc(n: int, forbidden: []u64, a: []u8) -> (left, right: u64) {
	owner, mine, from, queue: [MAX_N]u8 // mine: the column of a row; NONE to begin with
	mine = NONE
	taken, placed := u64(0), u64(0)
	all := low_mask(n)
	allowed :: #force_inline proc(forbidden: []u64, all: u64, i: int) -> u64 { return all &~ forbidden[i] }
	place :: #force_inline proc(owner, mine: ^[MAX_N]u8, taken, placed: ^u64, i, j: int) {
		owner[j], mine[i] = u8(i), u8(j)
		taken^ |= bit(j)
		placed^ |= bit(i)
	}
	for j, i in a { if int(j) < n && allowed(forbidden, all, i) &~ taken & bit(int(j)) != 0 { place(&owner, &mine, &taken, &placed, i, int(j)) } }
	for i in 0..<n {
		if placed & bit(i) != 0 { continue }
		if m := allowed(forbidden, all, i) &~ taken; m != 0 { place(&owner, &mine, &taken, &placed, i, lowest(m)) }
	}
	for root in 0..<n {
		if placed & bit(root) != 0 { continue }
		// columns are the vertices here; from[j] is the row that reached column j
		reached := u64(0)
		queue[0] = u8(root)
		search: for head, tail := 0, 1; head < tail; head += 1 {
			i := int(queue[head])
			fresh := allowed(forbidden, all, i) &~ reached
			reached |= fresh
			for m := fresh; m != 0; m &= m - 1 { from[lowest(m)] = u8(i) }
			if end := fresh &~ taken; end != 0 {
				j := lowest(end)
				taken |= bit(j)
				placed |= bit(root)
				for { // hand the columns back along the path
					row := int(from[j])
					before := mine[row]
					owner[j], mine[row] = u8(row), u8(j)
					if row == root { break search }
					j = int(before)
				}
			}
			for m := fresh; m != 0; m &= m - 1 {
				queue[tail] = owner[lowest(m)]
				tail += 1
			}
		}
	}
	left = all &~ placed
	if left == 0 { return 0, 0 }
	for todo := left; todo != 0; {
		fresh := allowed(forbidden, all, lowest(todo)) &~ right
		todo &= todo - 1
		right |= fresh
		for m := fresh; m != 0; m &= m - 1 {
			i := bit(int(owner[lowest(m)]))
			todo |= i &~ left
			left |= i
		}
	}
	return left, right
}

// N(left) computed again from the edges, and smaller than left.
hall_holds :: proc(n: int, forbidden: []u64, left, right: u64) -> bool {
	near := u64(0)
	for i in 0..<n { if left & bit(i) != 0 { near |= low_mask(n) &~ forbidden[i] } }
	return left &~ low_mask(n) == 0 && near == right && count(right) < count(left)
}

count :: #force_inline proc(m: u64) -> (n: int) {
	for x := m; x != 0; x &= x - 1 { n += 1 }
	return n
}

// Looks for a cycle of negative cost in the residual graph of a flow, by Bellman-Ford over the given costs. A flow that
// meets the supplies and demands is optimal exactly if there is none.
flow_has_negative_cycle :: proc(cost: []i32, m, k: int, amount: []i64) -> bool {
	source, sink: [MAX_N]i64
	for _ in 0..=m + k {
		changed := false
		for i in 0..<m {
			for j in 0..<k {
				c := i64(cost[i * k + j])
				if source[i] + c < sink[j] { sink[j], changed = source[i] + c, true }
				if amount[i * k + j] > 0 && sink[j] - c < source[i] { source[i], changed = sink[j] - c, true }
			}
		}
		if !changed { return false }
	}
	return true
}
