package ferryman

Partial :: struct {
	row_to:    [MAX_N]u8, // a column, or NONE: destroyed
	destroyed: u64,
	created:   u64,       // columns that no row went to
}

// Assigns m rows to k columns where rows may stay unmatched for destroy[i] and columns for create[j].
// m + k must be at most 64. `forbidden`, if given, has one mask per row.
//
// Solved as a square problem of m + k: row i also gets a column of its own at destroy[i], column j a row of its own at
// create[j], and those extra rows and columns match each other for nothing. Since each row has only its own way out, its
// column in the square problem says exactly what happens to it, and so does the ambiguity of its bit in the receipt.
op_partial :: proc(c: ^Chain, cost, destroy, create: []i32, out: ^Partial, forbidden: []u64 = nil) -> Ferryman_Receipt_64 {
	m, k := len(destroy), len(create)
	n := m + k
	if n < 1 || n > MAX_N || len(cost) != m * k || (forbidden != nil && len(forbidden) != m) { return refuse(c, .LAPJV, .REFUSED_CAPACITY, n) }
	square: [MAX_N * MAX_N]i32
	s: State
	s.n = u16(n)
	for i in 0..<m {
		s.forbidden_mask[i] = (low_mask(n) &~ low_mask(k) &~ bit(k + i)) | (forbidden[i] & low_mask(k) if forbidden != nil else 0)
		copy(square[i * n:], cost[i * k:][:k])
		square[i * n + k + i] = destroy[i]
	}
	for j in 0..<k {
		s.forbidden_mask[m + j] = low_mask(k) &~ bit(j)
		square[(m + j) * n + j] = create[j]
	}
	w: Work
	lapjv(&s, square[:n * n], &w) // always feasible: everything can be destroyed and created
	u: [MAX_N]i64
	for i in 0..<n { u[i] = i64(square[i * n + int(s.row_assign[i])]) - s.prices[s.row_assign[i]] }
	proof := certify(square[:n * n], n, s.forbidden_mask[:n], s.row_assign[:n], u[:n], s.prices[:n])
	if !proof.proven { return refuse(c, .LAPJV, .UNRESOLVED_CORRESPONDENCE, n, 0, w) }
	out^ = {row_to = NONE, created = low_mask(k)}
	for i in 0..<m {
		if j := int(s.row_assign[i]); j < k {
			out.row_to[i] = u8(j)
			out.created &~= bit(j)
		} else {
			out.destroyed |= bit(i)
		}
	}
	unsure := proof.ambiguous & low_mask(m)
	return seal(c, {
		objective_i64 = proof.objective, ambiguous_mask_u64 = unsure, n_dim_u16 = u16(n),
		solver_used = .LAPJV, status = .OK_EXACT_MULTIPLE_OPTIMA if unsure != 0 else .OK_EXACT,
	}, w)
}
