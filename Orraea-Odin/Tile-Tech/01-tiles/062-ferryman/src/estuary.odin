package ferryman

Flow :: struct {
	amount:  [MAX_N * MAX_N]i64, // m * k values, row by row
	from:    [MAX_N]u64,         // from[j]: the sources that send something to sink j
	u, v:    [MAX_N]i64,         // u_i + v_j <= c_ij, and equal where something flows
}

// Moves whole masses from m sources to k sinks at the least cost. Costs may be negative. One step moves as much as the
// path can carry, so the work does not grow with the mass.
//
// Each source in turn sends its supply along shortest paths of reduced cost. The duals start at the smallest cost of
// each column and row, which takes care of negative costs without shifting them.
op_estuary :: proc(c: ^Chain, supply, demand: []i64, cost: []i32, f: ^Flow) -> Ferryman_Receipt_64 {
	m, k := len(supply), len(demand)
	n := max(m, k)
	if m < 1 || k < 1 || n > MAX_N || len(cost) != m * k { return refuse(c, .ESTUARY_FLOW, .REFUSED_CAPACITY, n) }
	sent, wanted, top := i128(0), i128(0), i128(0)
	for x in supply {
		if x < 0 { return refuse(c, .ESTUARY_FLOW, .REFUSED_CAPACITY, n) }
		sent += i128(x)
	}
	for x in demand {
		if x < 0 { return refuse(c, .ESTUARY_FLOW, .REFUSED_CAPACITY, n) }
		wanted += i128(x)
	}
	if sent != wanted { return refuse(c, .ESTUARY_FLOW, .REFUSED_UNBALANCED, n) }
	for x in cost { top = max(top, abs(i128(x))) }
	if sent * max(top, 1) > i128(max(i64)) { return refuse(c, .ESTUARY_FLOW, .REFUSED_OVERFLOW, n) }
	w: Work
	estuary(supply, demand, cost, f, &w)
	objective, ok := flow_certify(supply, demand, cost, f)
	if !ok { return refuse(c, .ESTUARY_FLOW, .UNRESOLVED_CORRESPONDENCE, n, 0, w) }
	unsure := flow_ambiguous(m, k, cost, f)
	return seal(c, {
		objective_i64 = objective, ambiguous_mask_u64 = unsure, n_dim_u16 = u16(n),
		solver_used = .ESTUARY_FLOW, status = .OK_EXACT_MULTIPLE_OPTIMA if unsure != 0 else .OK_EXACT,
	}, w)
}

@(private)
estuary :: proc(supply, demand: []i64, cost: []i32, f: ^Flow, w: ^Work) {
	m, k := len(supply), len(demand)
	f^ = {v = max(i64)}
	for i in 0..<m { for j in 0..<k { f.v[j] = min(f.v[j], i64(cost[i * k + j])) } }
	w.evals += m * k
	open: [MAX_N]i64 // demand not met yet
	copy(open[:], demand)
	for root in 0..<m {
		f.u[root] = max(i64)
		for j in 0..<k { f.u[root] = min(f.u[root], i64(cost[root * k + j]) - f.v[j]) }
		w.evals += k
		for left := supply[root]; left > 0; { left -= pour(root, left, m, k, cost, f, open[:], w) }
	}
}

// One shortest path from a source to a sink with open demand, and as much as fits along it.
@(private)
pour :: proc(root: int, left: i64, m, k: int, cost: []i32, f: ^Flow, open: []i64, w: ^Work) -> i64 {
	dist: [MAX_N]i64 = max(i64) // of the sinks
	when_reached: [MAX_N]i64    // of the sources
	from, back: [MAX_N]u8       // the source before a sink, and the sink before a source
	queue: [MAX_N]u8
	queue[0] = u8(root)
	head, tail := 0, 1
	sources, done := bit(root), u64(0)
	near, end := i64(0), -1
	for {
		for ; head < tail; head += 1 {
			i := int(queue[head])
			row := cost[i * k:][:k]
			base := when_reached[i] - f.u[i]
			for s := low_mask(k) &~ done; s != 0; s &= s - 1 {
				j := lowest(s)
				if d := base + i64(row[j]) - f.v[j]; d < dist[j] { dist[j], from[j] = d, u8(i) }
			}
			w.evals += k - count(done)
		}
		at := -1
		best := max(i64)
		for s := low_mask(k) &~ done; s != 0; s &= s - 1 {
			j := lowest(s)
			if dist[j] < best || (dist[j] == best && open[j] > 0 && open[at] == 0) { best, at = dist[j], j }
		}
		assert(at >= 0, "supply and demand must balance")
		near = best
		if open[at] > 0 {
			end = at
			break
		}
		done |= bit(at)
		for s := f.from[at] &~ sources; s != 0; s &= s - 1 {
			i := lowest(s)
			when_reached[i], back[i] = near, u8(at)
			queue[tail] = u8(i)
			tail += 1
		}
		sources |= f.from[at]
	}
	for s := sources; s != 0; s &= s - 1 { f.u[lowest(s)] += near - when_reached[lowest(s)] }
	for s := done; s != 0; s &= s - 1 { f.v[lowest(s)] -= near - dist[lowest(s)] }

	mass := min(left, open[end])
	for i := int(from[end]); i != root; i = int(from[back[i]]) { mass = min(mass, f.amount[i * k + int(back[i])])
	}
	j := end
	for {
		i := int(from[j])
		f.amount[i * k + j] += mass
		f.from[j] |= bit(i)
		if i == root { break }
		j = int(back[i])
		f.amount[i * k + j] -= mass
		if f.amount[i * k + j] == 0 { f.from[j] &~= bit(i) }
	}
	open[end] -= mass
	w.augs += 1
	return mass
}

// Marginals, dual inequalities, and equality wherever something flows.
flow_certify :: proc(supply, demand: []i64, cost: []i32, f: ^Flow) -> (objective: i64, ok: bool) {
	m, k := len(supply), len(demand)
	total := i128(0)
	into: [MAX_N]i128
	for i in 0..<m {
		out := i128(0)
		for j in 0..<k {
			x := f.amount[i * k + j]
			slack := i128(cost[i * k + j]) - i128(f.u[i]) - i128(f.v[j])
			if x < 0 || slack < 0 || (x > 0 && slack != 0) || (x > 0) != (f.from[j] & bit(i) != 0) { return 0, false }
			out += i128(x)
			into[j] += i128(x)
			total += i128(x) * i128(cost[i * k + j])
		}
		if out != i128(supply[i]) { return 0, false }
	}
	for j in 0..<k { if into[j] != i128(demand[j]) { return 0, false } }
	return i64(total), true
}

// The sources whose shipments differ between two optimal flows. Source i can change if it can send one unit more to some
// sink j at no loss, and one less to another sink j': that needs a path of tight residual edges from j to j' around i.
@(private)
flow_ambiguous :: proc(m, k: int, cost: []i32, f: ^Flow) -> (unsure: u64) {
	tight, sends: [MAX_N]u64 // sinks, for each source
	for i in 0..<m {
		for j in 0..<k {
			if i64(cost[i * k + j]) == f.u[i] + f.v[j] { tight[i] |= bit(j) }
			if f.from[j] & bit(i) != 0 { sends[i] |= bit(j) }
		}
	}
	for i in 0..<m {
		if sends[i] == 0 { continue }
		try: for s := tight[i]; s != 0; s &= s - 1 {
			start := lowest(s)
			sinks, sources := bit(start), bit(i)
			for todo := sinks; todo != 0; {
				j := lowest(todo)
				todo &= todo - 1
				for next := f.from[j] &~ sources; next != 0; next &= next - 1 {
					fresh := tight[lowest(next)] &~ sinks
					sinks |= fresh
					todo |= fresh
				}
				sources |= f.from[j]
				if sends[i] & sinks &~ bit(start) != 0 {
					unsure |= bit(i)
					break try
				}
			}
		}
	}
	return unsure
}
