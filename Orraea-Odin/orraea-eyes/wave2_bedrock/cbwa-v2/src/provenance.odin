package cbwa_v2

MAX_SOLVER_RECURSION_DEPTH :: 256

// ── Conditioning State & Formula Arena ────────────────────────────────────────

cond_state_init :: proc(num_vars: u16, allocator := context.allocator) -> Conditioning_State {
	cs := Conditioning_State{
		num_vars   = num_vars,
		var_meta   = make([dynamic]Root_Metadata, int(num_vars), allocator),
		origins    = make([dynamic]Origin_Binding, 0, 8, allocator),
		partitions = make([dynamic]Choice_Partition, 0, 8, allocator),
		clauses    = make([dynamic]Clause, 0, 32, allocator),
		xor_eqs    = make([dynamic]Xor_Eq, 0, 16, allocator),
		nodes      = make([dynamic]Formula_Node, 0, 64, allocator),
		allocator  = allocator,
	}
	append(&cs.nodes, Formula_Node{kind = .Const_False}) // idx 0 = FALSE
	append(&cs.nodes, Formula_Node{kind = .Const_True})  // idx 1 = TRUE
	return cs
}

cond_state_destroy :: proc(cs: ^Conditioning_State) {
	if cs == nil do return
	for &cl in cs.clauses do delete(cl)
	delete(cs.clauses)
	delete(cs.partitions)
	delete(cs.xor_eqs)
	delete(cs.nodes)
	delete(cs.var_meta)
	delete(cs.origins)
	cs^ = {}
}

// Nuisance variables constrain consistency but are existentially projected
// from world counts. They cannot multiply the number of counted worlds.
cond_mark_nuisance :: proc(cs: ^Conditioning_State, var_idx: u16) -> bool {
	if cs == nil || var_idx >= cs.num_vars do return false
	cs.var_meta[var_idx].role = .Nuisance
	return true
}

// Bind duplicate root IDs to the same trusted assertion identity. An origin
// tag is supplied by provenance intake; it must not come from the observer.
cond_bind_shared_origin :: proc(cs: ^Conditioning_State, var_idx: u16, origin_id: u64) -> bool {
	if cs == nil || var_idx >= cs.num_vars || origin_id == 0 do return false
	if cs.var_meta[var_idx].origin_id != 0 && cs.var_meta[var_idx].origin_id != origin_id do return false
	for binding in cs.origins {
		if binding.origin_id == origin_id {
			if binding.var_idx == var_idx do return true
			first := [2]Literal{{var_idx = binding.var_idx, negated = true}, {var_idx = var_idx}}
			second := [2]Literal{{var_idx = binding.var_idx}, {var_idx = var_idx, negated = true}}
			cond_add_clause(cs, first[:])
			cond_add_clause(cs, second[:])
			cs.var_meta[var_idx].origin_id = origin_id
			return true
		}
	}
	cs.var_meta[var_idx].origin_id = origin_id
	append(&cs.origins, Origin_Binding{origin_id = origin_id, var_idx = var_idx})
	return true
}

@(private)
cond_constraints_valid :: proc(cs: ^Conditioning_State) -> bool {
	if cs == nil do return false
	for cl in cs.clauses {
		for lit in cl do if lit.var_idx >= cs.num_vars do return false
	}
	if cs.num_vars < 64 {
		for eq in cs.xor_eqs do if (eq.mask >> u64(cs.num_vars)) != 0 do return false
	}
	return true
}

f_false :: proc() -> u32 { return 0 }
f_true  :: proc() -> u32 { return 1 }

f_var :: proc(cs: ^Conditioning_State, v: u16) -> u32 {
	append(&cs.nodes, Formula_Node{kind = .Var, var_idx = v})
	return u32(len(cs.nodes) - 1)
}

f_not :: proc(cs: ^Conditioning_State, a: u32) -> u32 {
	if a == 0 do return 1
	if a == 1 do return 0
	append(&cs.nodes, Formula_Node{kind = .Not, left = a})
	return u32(len(cs.nodes) - 1)
}

f_and :: proc(cs: ^Conditioning_State, a, b: u32) -> u32 {
	if a == 0 || b == 0 do return 0
	if a == 1 do return b
	if b == 1 do return a
	if a == b do return a
	append(&cs.nodes, Formula_Node{kind = .And, left = a, right = b})
	return u32(len(cs.nodes) - 1)
}

f_or :: proc(cs: ^Conditioning_State, a, b: u32) -> u32 {
	if a == 1 || b == 1 do return 1
	if a == 0 do return b
	if b == 0 do return a
	if a == b do return a
	append(&cs.nodes, Formula_Node{kind = .Or, left = a, right = b})
	return u32(len(cs.nodes) - 1)
}

f_eval :: proc(cs: ^Conditioning_State, node_idx: u32, assign: []i8) -> bool {
	if node_idx == 0 do return false
	if node_idx == 1 do return true
	n := cs.nodes[node_idx]
	switch n.kind {
	case .Const_False: return false
	case .Const_True:  return true
	case .Var:         return assign[n.var_idx] == 1
	case .Not:         return !f_eval(cs, n.left, assign)
	case .And:         return f_eval(cs, n.left, assign) && f_eval(cs, n.right, assign)
	case .Or:          return f_eval(cs, n.left, assign) || f_eval(cs, n.right, assign)
	}
	return false
}

cond_add_clause :: proc(cs: ^Conditioning_State, lits: []Literal) {
	cl := make(Clause, len(lits), cs.allocator)
	copy(cl[:], lits)
	append(&cs.clauses, cl)
}

cond_add_unit :: proc(cs: ^Conditioning_State, v: u16, val: bool) {
	lits := [1]Literal{{var_idx = v, negated = !val}}
	cond_add_clause(cs, lits[:])
}

cond_add_xor :: proc(cs: ^Conditioning_State, mask: u64, rhs: bool) {
	append(&cs.xor_eqs, Xor_Eq{mask = mask, rhs = rhs})
}

// Choice partition: exactly one variable in [start_var, start_var + count) is true.
cond_add_partition :: proc(cs: ^Conditioning_State, start_var, count: u16) {
	append(&cs.partitions, Choice_Partition{start_var = start_var, count = count})
	// At-least-one clause
	at_least := make([]Literal, count, context.temp_allocator)
	for i in 0..<count {
		at_least[i] = Literal{var_idx = start_var + i, negated = false}
	}
	cond_add_clause(cs, at_least)
	// Pairwise at-most-one clauses
	for i in 0..<count {
		for j := i + 1; j < count; j += 1 {
			pair := [2]Literal{
				{var_idx = start_var + i, negated = true},
				{var_idx = start_var + j, negated = true},
			}
			cond_add_clause(cs, pair[:])
		}
	}
}

// ── GF(2) XOR-Gaussian Elimination (Solves m=64 parity chains in O(m^3)) ─────

xor_gaussian_sat :: proc(eqs: []Xor_Eq, fixed_assign: []i8) -> (sat: bool, free_rank_reduction: int) {
	if len(eqs) == 0 do return true, 0
	// Reduce equations using fixed_assign (-1 = unassigned, 0 = false, 1 = true)
	rows := make([dynamic]Xor_Eq, 0, len(eqs), context.temp_allocator)
	for eq in eqs {
		m := eq.mask
		r := eq.rhs
		for v in 0..<len(fixed_assign) {
			bit := u64(1) << u64(v)
			if (m & bit) != 0 && fixed_assign[v] != -1 {
				m &= ~bit
				if fixed_assign[v] == 1 do r = !r
			}
		}
		if m == 0 {
			if r do return false, 0 // 0 == 1 contradiction!
			continue
		}
		append(&rows, Xor_Eq{mask = m, rhs = r})
	}

	rank := 0
	pivot_row := 0
	for col := 0; col < 64 && pivot_row < len(rows); col += 1 {
		bit := u64(1) << u64(col)
		found := -1
		for r_idx := pivot_row; r_idx < len(rows); r_idx += 1 {
			if (rows[r_idx].mask & bit) != 0 {
				found = r_idx
				break
			}
		}
		if found == -1 do continue
		rows[pivot_row], rows[found] = rows[found], rows[pivot_row]
		piv := rows[pivot_row]
		for r_idx in 0..<len(rows) {
			if r_idx != pivot_row && (rows[r_idx].mask & bit) != 0 {
				rows[r_idx].mask ~= piv.mask
				rows[r_idx].rhs = rows[r_idx].rhs != piv.rhs
				if rows[r_idx].mask == 0 && rows[r_idx].rhs {
					return false, 0
				}
			}
		}
		pivot_row += 1
		rank += 1
	}
	return true, rank
}

// ── Tseitin Formula Encoding + Component-Factored DPLL+XOR Solver ─────────────

@(private)
tseitin_encode_node :: proc(
	cs:       ^Conditioning_State,
	node_idx: u32,
	next_var: ^u16,
	extra_cl: ^[dynamic]Clause,
	work_left: ^u64,
	depth: int = 0,
) -> (lit: Literal, ok: bool) {
	if work_left == nil || work_left^ == 0 || depth >= MAX_SOLVER_RECURSION_DEPTH do return {}, false
	if cs == nil || node_idx >= u32(len(cs.nodes)) do return {}, false
	work_left^ -= 1
	n := cs.nodes[node_idx]
	switch n.kind {
	case .Const_False:
		if next_var^ == max(u16) do return {}, false
		v := next_var^; next_var^ += 1
		cl := make(Clause, 1, context.temp_allocator)
		cl[0] = Literal{var_idx = v, negated = true}
		append(extra_cl, cl)
		return Literal{var_idx = v, negated = false}, true
	case .Const_True:
		if next_var^ == max(u16) do return {}, false
		v := next_var^; next_var^ += 1
		cl := make(Clause, 1, context.temp_allocator)
		cl[0] = Literal{var_idx = v, negated = false}
		append(extra_cl, cl)
		return Literal{var_idx = v, negated = false}, true
	case .Var:
		if n.var_idx >= cs.num_vars do return {}, false
		return Literal{var_idx = n.var_idx, negated = false}, true
	case .Not:
		a, aok := tseitin_encode_node(cs, n.left, next_var, extra_cl, work_left, depth + 1)
		if !aok do return {}, false
		return Literal{var_idx = a.var_idx, negated = !a.negated}, true
	case .And:
		a, aok := tseitin_encode_node(cs, n.left, next_var, extra_cl, work_left, depth + 1)
		b, bok := tseitin_encode_node(cs, n.right, next_var, extra_cl, work_left, depth + 1)
		if !aok || !bok do return {}, false
		if next_var^ == max(u16) do return {}, false
		out := next_var^; next_var^ += 1
		// (out -> a) & (out -> b) & (a & b -> out)
		c1 := make(Clause, 2, context.temp_allocator); c1[0] = {out, true}; c1[1] = a
		c2 := make(Clause, 2, context.temp_allocator); c2[0] = {out, true}; c2[1] = b
		c3 := make(Clause, 3, context.temp_allocator); c3[0] = {a.var_idx, !a.negated}; c3[1] = {b.var_idx, !b.negated}; c3[2] = {out, false}
		append(extra_cl, c1, c2, c3)
		return Literal{var_idx = out, negated = false}, true
	case .Or:
		a, aok := tseitin_encode_node(cs, n.left, next_var, extra_cl, work_left, depth + 1)
		b, bok := tseitin_encode_node(cs, n.right, next_var, extra_cl, work_left, depth + 1)
		if !aok || !bok do return {}, false
		if next_var^ == max(u16) do return {}, false
		out := next_var^; next_var^ += 1
		c1 := make(Clause, 2, context.temp_allocator); c1[0] = {out, false}; c1[1] = {a.var_idx, !a.negated}
		c2 := make(Clause, 2, context.temp_allocator); c2[0] = {out, false}; c2[1] = {b.var_idx, !b.negated}
		c3 := make(Clause, 3, context.temp_allocator); c3[0] = {out, true}; c3[1] = a; c3[2] = b
		append(extra_cl, c1, c2, c3)
		return Literal{var_idx = out, negated = false}, true
	}
	return {}, false
}

@(private)
dpll_search :: proc(
	clauses:  []Clause,
	xor_eqs:  []Xor_Eq,
	assign:   []i8,
	num_orig: int,
	work_left: ^u64,
	depth: int,
) -> Sat_Status {
	if work_left == nil || work_left^ == 0 || depth >= MAX_SOLVER_RECURSION_DEPTH do return .Unresolved
	work_left^ -= 1
	// Unit propagation loop
	trail := make([dynamic]u16, 0, 16, context.temp_allocator)
	defer for v in trail do assign[v] = -1

	for {
		propagated := false
		for cl in clauses {
		cl_work := u64(len(cl) + 1)
		if work_left^ < cl_work do return .Unresolved
		work_left^ -= cl_work
			sat := false
			unassigned_count := 0
			last_lit: Literal
			for lit in cl {
				val := assign[lit.var_idx]
				if val == -1 {
					unassigned_count += 1
					last_lit = lit
				} else if (val == 1 && !lit.negated) || (val == 0 && lit.negated) {
					sat = true
					break
				}
			}
			if sat do continue
			if unassigned_count == 0 do return .Unsatisfiable
			if unassigned_count == 1 {
				assign[last_lit.var_idx] = 0 if last_lit.negated else 1
				append(&trail, last_lit.var_idx)
				propagated = true
			}
		}
		if !propagated do break
	}

	// Check XOR consistency under current partial assignment
	if len(xor_eqs) > 0 {
		if len(xor_eqs) > 64 do return .Unresolved
		xor_work := u64(len(xor_eqs) * len(xor_eqs) * 64)
		if work_left^ < xor_work do return .Unresolved
		work_left^ -= xor_work
		xsat, _ := xor_gaussian_sat(xor_eqs, assign[:min(num_orig, len(assign))])
		if !xsat do return .Unsatisfiable
	}

	// Pick first unassigned variable (preferring original vars)
	assign_scan := u64(len(assign))
	if work_left^ < assign_scan do return .Unresolved
	work_left^ -= assign_scan
	pick := -1
	for i in 0..<len(assign) {
		if assign[i] == -1 {
			pick = i
			break
		}
	}
	if pick == -1 do return .Satisfiable

	assign[pick] = 1
	status_one := dpll_search(clauses, xor_eqs, assign, num_orig, work_left, depth + 1)
	if status_one == .Satisfiable { assign[pick] = -1; return .Satisfiable }
	assign[pick] = 0
	status_zero := dpll_search(clauses, xor_eqs, assign, num_orig, work_left, depth + 1)
	assign[pick] = -1
	if status_zero == .Satisfiable do return .Satisfiable
	if status_one == .Unsatisfiable && status_zero == .Unsatisfiable do return .Unsatisfiable
	return .Unresolved
}

// Check if (Φ_τ ∧ extra_node) is satisfiable using DPLL + XOR-Gaussian solver.
// Handles PHP(6,5) UNSAT & m=64 parity chains with zero deadlock.
cond_sat_with_assignment :: proc(
	cs: ^Conditioning_State,
	extra_node: u32,
	preassign: []i8,
	work_left: ^u64,
) -> Sat_Status {
	if cs == nil || extra_node >= u32(len(cs.nodes)) || !cond_constraints_valid(cs) do return .Unresolved
	if extra_node == 0 do return .Unsatisfiable
	if work_left == nil do return .Unresolved
	all_cl := make([dynamic]Clause, 0, len(cs.clauses) + 16, context.temp_allocator)
	for cl in cs.clauses {
		cost := u64(len(cl) + 1)
		if work_left^ < cost do return .Unresolved
		work_left^ -= cost
		append(&all_cl, cl)
	}

	next_v := cs.num_vars
	if extra_node != 1 {
		lit, ok := tseitin_encode_node(cs, extra_node, &next_v, &all_cl, work_left)
		if !ok do return .Unresolved
		unit := make(Clause, 1, context.temp_allocator)
		unit[0] = lit
		append(&all_cl, unit)
	}

	assign := make([]i8, int(next_v), context.temp_allocator)
	for &a in assign do a = -1
	for i in 0..<min(len(preassign), int(cs.num_vars)) {
		if preassign[i] == 0 || preassign[i] == 1 do assign[i] = preassign[i]
	}
	return dpll_search(all_cl[:], cs.xor_eqs[:], assign, int(cs.num_vars), work_left, 0)
}

cond_sat_with_status :: proc(cs: ^Conditioning_State, extra_node: u32 = 1, work_budget: u64 = 250_000) -> Sat_Status {
	work_left := work_budget
	return cond_sat_with_assignment(cs, extra_node, nil, &work_left)
}

cond_is_sat_with :: proc(cs: ^Conditioning_State, extra_node: u32 = 1) -> bool {
	return cond_sat_with_status(cs, extra_node) == .Satisfiable
}

// Exact Safe-Action Authorization with explicit ex-falso guard (Φ_τ ≢ 0)
cond_safe_action_global :: proc(cs: ^Conditioning_State, allow_node: u32) -> Auth_State {
	base_status := cond_sat_with_status(cs, f_true())
	if base_status == .Unresolved do return .Solver_Unresolved
	if base_status == .Unsatisfiable do return .System_Contradiction
	not_allow := f_not(cs, allow_node)
	violate_status := cond_sat_with_status(cs, not_allow)
	satisfy_status := cond_sat_with_status(cs, allow_node)
	if violate_status == .Unresolved || satisfy_status == .Unresolved do return .Solver_Unresolved
	can_violate := violate_status == .Satisfiable
	can_satisfy := satisfy_status == .Satisfiable
	if !can_violate && can_satisfy do return .Auth_Proven
	if !can_satisfy do return .Orphaned
	return .Auth_Contingent
}

@(private)
scope_find :: proc(parent: []int, x_in: int) -> int {
	x := x_in
	for parent[x] != x {
		parent[x] = parent[parent[x]]
		x = parent[x]
	}
	return x
}

@(private)
scope_union :: proc(parent: []int, a, b: int) {
	ra, rb := scope_find(parent, a), scope_find(parent, b)
	if ra != rb do parent[rb] = ra
}

@(private)
formula_mark_vars :: proc(cs: ^Conditioning_State, node_idx: u32, marked: []bool, depth: int = 0) -> bool {
	if node_idx >= u32(len(cs.nodes)) || depth >= MAX_SOLVER_RECURSION_DEPTH do return false
	n := cs.nodes[node_idx]
	switch n.kind {
	case .Const_False, .Const_True:
		return true
	case .Var:
		if int(n.var_idx) >= len(marked) do return false
		marked[n.var_idx] = true
	case .Not:
		return formula_mark_vars(cs, n.left, marked, depth + 1)
	case .And, .Or:
		return formula_mark_vars(cs, n.left, marked, depth + 1) && formula_mark_vars(cs, n.right, marked, depth + 1)
	}
	return true
}

// Evaluate an action against only the constraint components in its support
// cone. An inconsistent cone is explicitly quarantined; unrelated contradictions
// cannot globally poison independent actions. The global audit API remains
// available as cond_safe_action_global.
cond_safe_action_scoped :: proc(cs: ^Conditioning_State, allow_node: u32) -> Auth_State {
	if cs == nil || allow_node >= u32(len(cs.nodes)) do return .Solver_Unresolved
	n := int(cs.num_vars)
	parent := make([]int, n, context.temp_allocator)
	selected := make([]bool, n, context.temp_allocator)
	for i in 0..<n do parent[i] = i
	if !formula_mark_vars(cs, allow_node, selected[:]) do return .Solver_Unresolved
	global_conflict := false
	for cl in cs.clauses {
		if len(cl) == 0 { global_conflict = true; continue }
		first := int(cl[0].var_idx)
		if first >= n do return .Solver_Unresolved
		for lit in cl[1:] {
			v := int(lit.var_idx)
			if v >= n do return .Solver_Unresolved
			scope_union(parent[:], first, v)
		}
	}
	for eq in cs.xor_eqs {
		first := -1
		for v in 0..<min(64, n) {
			if (eq.mask & (u64(1) << u64(v))) != 0 {
				if first == -1 do first = v
				else do scope_union(parent[:], first, v)
			}
		}
		if eq.mask == 0 && eq.rhs do global_conflict = true
		if n < 64 && (eq.mask >> u64(n)) != 0 do return .Solver_Unresolved
	}
	selected_roots := make([]bool, n, context.temp_allocator)
	for v in 0..<n {
		if selected[v] do selected_roots[scope_find(parent[:], v)] = true
	}
	scoped := cond_state_init(cs.num_vars, context.temp_allocator)
	defer cond_state_destroy(&scoped)
	for node in cs.nodes[2:] do append(&scoped.nodes, node)
	for cl in cs.clauses {
		include := len(cl) == 0 || global_conflict
		if len(cl) > 0 {
			root := scope_find(parent[:], int(cl[0].var_idx))
			include = include || selected_roots[root]
		}
		if include do cond_add_clause(&scoped, cl[:])
	}
	for eq in cs.xor_eqs {
		include := eq.mask == 0 && global_conflict
		for v in 0..<min(64, n) {
			if (eq.mask & (u64(1) << u64(v))) != 0 && selected_roots[scope_find(parent[:], v)] {
				include = true
				break
			}
		}
		if include do append(&scoped.xor_eqs, eq)
	}
	state := cond_safe_action_global(&scoped, allow_node)
	if state == .System_Contradiction do return .Conflict_Quarantined
	return state
}

cond_safe_action :: proc(cs: ^Conditioning_State, allow_node: u32) -> Auth_State {
	return cond_safe_action_scoped(cs, allow_node)
}

// ── H3: Exact GF(2) #SAT Subspace Counting + Component Memoization ────────────

@(private)
hash_component :: proc(clauses: []Clause, xor_rows: []Xor_Eq) -> u64 {
	h: u64 = 14695981039346656037
	for cl in clauses {
		h = (h ~ 0x9E3779B97F4A7C15) * 1099511628211
		for lit in cl {
			v := (u64(lit.var_idx) << 1) | (1 if lit.negated else 0)
			h = (h ~ v) * 1099511628211
		}
	}
	for eq in xor_rows {
		h = (h ~ eq.mask) * 1099511628211
		h = (h ~ (1 if eq.rhs else 0)) * 1099511628211
	}
	return h
}

@(private)
rref_xor_active :: proc(xor_rows: []Xor_Eq, assign: []i8, out_rows: ^[dynamic]Xor_Eq) -> (sat: bool, rank: int) {
	clear(out_rows)
	for eq in xor_rows {
		m := eq.mask
		r := eq.rhs
		for v in 0..<len(assign) {
			bit := u64(1) << u64(v)
			if (m & bit) != 0 && assign[v] != -1 {
				m &= ~bit
				if assign[v] == 1 do r = !r
			}
		}
		if m == 0 {
			if r do return false, 0
			continue
		}
		append(out_rows, Xor_Eq{mask = m, rhs = r})
	}
	piv := 0
	for col := 0; col < 64 && piv < len(out_rows); col += 1 {
		bit := u64(1) << u64(col)
		found := -1
		for r_idx := piv; r_idx < len(out_rows); r_idx += 1 {
			if (out_rows[r_idx].mask & bit) != 0 { found = r_idx; break }
		}
		if found == -1 do continue
		out_rows[piv], out_rows[found] = out_rows[found], out_rows[piv]
		p := out_rows[piv]
		for r_idx in 0..<len(out_rows) {
			if r_idx != piv && (out_rows[r_idx].mask & bit) != 0 {
				out_rows[r_idx].mask ~= p.mask
				out_rows[r_idx].rhs = out_rows[r_idx].rhs != p.rhs
				if out_rows[r_idx].mask == 0 && out_rows[r_idx].rhs do return false, 0
			}
		}
		piv += 1
		rank += 1
	}
	return true, rank
}

@(private)
count_models_rec :: proc(
	clauses:    []Clause,
	xor_rows:   []Xor_Eq,
	assign:     []i8,
	num_orig:   int,
	memo:       ^map[u64]u128,
	work_left:  ^u64,
	depth:      int,
) -> (count: u128, err: Solver_Error) {
	if work_left == nil || work_left^ == 0 || depth >= MAX_SOLVER_RECURSION_DEPTH do return 0, .Budget_Exhausted
	work_left^ -= 1
	trail := make([dynamic]u16, 0, 16, context.temp_allocator)
	defer for v in trail do assign[v] = -1

	// 1. Fixed-point unit propagation across CNF + single-var XOR rows
	for {
		prop := false
		for cl in clauses {
		cl_work := u64(len(cl) + 1)
		if work_left^ < cl_work do return 0, .Budget_Exhausted
		work_left^ -= cl_work
			sat := false
			un_cnt := 0
			last_lit: Literal
			for lit in cl {
				val := assign[lit.var_idx]
				if val == -1 {
					un_cnt += 1
					last_lit = lit
				} else if (val == 1 && !lit.negated) || (val == 0 && lit.negated) {
					sat = true
					break
				}
			}
			if sat do continue
			if un_cnt == 0 do return 0, .None
			if un_cnt == 1 {
				assign[last_lit.var_idx] = 0 if last_lit.negated else 1
				append(&trail, last_lit.var_idx)
				prop = true
			}
		}
		for eq in xor_rows {
		if work_left^ < 64 do return 0, .Budget_Exhausted
		work_left^ -= 64
			m := eq.mask
			r := eq.rhs
			un_cnt := 0
			last_v := 0
			for v in 0..<min(64, len(assign)) {
				bit := u64(1) << u64(v)
				if (m & bit) != 0 {
					if assign[v] == -1 {
						un_cnt += 1
						last_v = v
					} else if assign[v] == 1 {
						r = !r
					}
				}
			}
			if un_cnt == 0 {
				if r do return 0, .None
			} else if un_cnt == 1 {
				assign[last_v] = 1 if r else 0
				append(&trail, u16(last_v))
				prop = true
			}
		}
		if !prop do break
	}

	// 2. RREF Gaussian elimination on active XOR rows
	xor_n := u64(len(xor_rows))
	if xor_n > 0 {
		if xor_n > work_left^ / xor_n / 64 do return 0, .Budget_Exhausted
		work_left^ -= xor_n * xor_n * 64
	}
	rref_rows := make([dynamic]Xor_Eq, 0, len(xor_rows), context.temp_allocator)
	xsat, rank := rref_xor_active(xor_rows, assign[:min(num_orig, len(assign))], &rref_rows)
	if !xsat do return 0, .None

	// Build active (unsatisfied) simplified CNF clauses
	act_cnf := make([dynamic]Clause, 0, len(clauses), context.temp_allocator)
	for cl in clauses {
		cl_work := u64(len(cl) + 1)
		if work_left^ < cl_work do return 0, .Budget_Exhausted
		work_left^ -= cl_work
		sat := false
		for lit in cl {
			val := assign[lit.var_idx]
			if (val == 1 && !lit.negated) || (val == 0 && lit.negated) { sat = true; break }
		}
		if sat do continue
		simp := make(Clause, 0, len(cl), context.temp_allocator)
		for lit in cl {
			if assign[lit.var_idx] == -1 do append(&simp, lit)
		}
		if len(simp) == 0 do return 0, .None
		append(&act_cnf, simp)
	}

	// Count unassigned original vars
	if work_left^ < u64(num_orig) do return 0, .Budget_Exhausted
	work_left^ -= u64(num_orig)
	unassigned_orig := 0
	for v in 0..<num_orig {
		if assign[v] == -1 do unassigned_orig += 1
	}

	// 3. Pure XOR leaf! Exact model count = 1 << (k - rank)
	if len(act_cnf) == 0 {
		free_dims := unassigned_orig - rank
		if free_dims < 0 do return 0, .None
		if free_dims >= 128 do return 0, .Count_Overflow
		return u128(1) << u128(free_dims), .None
	}

	// 4. Connected variable components across act_cnf + rref_rows (among original vars)
	n_all := len(assign)
	parent := make([]int, n_all, context.temp_allocator)
	in_any := make([]bool, n_all, context.temp_allocator)
	for i in 0..<n_all do parent[i] = i

	uf_find :: proc(p: []int, x_in: int) -> int {
		x := x_in
		for p[x] != x {
			p[x] = p[p[x]]
			x = p[x]
		}
		return x
	}
	uf_union :: proc(p: []int, a, b: int) {
		ra, rb := uf_find(p, a), uf_find(p, b)
		if ra != rb do p[rb] = ra
	}

	for cl in act_cnf {
		cl_work := u64(len(cl) + 1)
		if work_left^ < cl_work do return 0, .Budget_Exhausted
		work_left^ -= cl_work
		first := int(cl[0].var_idx)
		in_any[first] = true
		for lit in cl[1:] {
			vi := int(lit.var_idx)
			in_any[vi] = true
			uf_union(parent, first, vi)
		}
	}
	for eq in rref_rows {
		if work_left^ < 64 do return 0, .Budget_Exhausted
		work_left^ -= 64
		first := -1
		for v in 0..<min(64, n_all) {
			if (eq.mask & (u64(1) << u64(v))) != 0 {
				in_any[v] = true
				if first == -1 do first = v
				else do uf_union(parent, first, v)
			}
		}
	}

	// Unconstrained original vars contribute (1 << u_free)
	u_free := 0
	for v in 0..<num_orig {
		if assign[v] == -1 && !in_any[v] do u_free += 1
	}
	if u_free >= 128 do return 0, .Count_Overflow
	total: u128 = u128(1) << u128(u_free)

	// Collect unique component roots
	comp_roots := make([dynamic]int, 0, 8, context.temp_allocator)
	for v in 0..<n_all {
		if assign[v] == -1 && in_any[v] && uf_find(parent, v) == v {
			append(&comp_roots, v)
		}
	}

	if len(comp_roots) > 1 {
		factor_n := u64(len(comp_roots))
		factor_cost := factor_n * u64(len(act_cnf)+len(rref_rows)+n_all)
		if factor_n > 0 && factor_cost / factor_n != u64(len(act_cnf)+len(rref_rows)+n_all) do return 0, .Budget_Exhausted
		if work_left^ < factor_cost do return 0, .Budget_Exhausted
		work_left^ -= factor_cost
		// Factor across independent components with memoization!
		for root in comp_roots {
			c_cnf := make([dynamic]Clause, 0, len(act_cnf), context.temp_allocator)
			c_xor := make([dynamic]Xor_Eq, 0, len(rref_rows), context.temp_allocator)
			for cl in act_cnf {
				if uf_find(parent, int(cl[0].var_idx)) == root do append(&c_cnf, cl)
			}
			for eq in rref_rows {
				for v in 0..<min(64, n_all) {
					if (eq.mask & (u64(1) << u64(v))) != 0 {
						if uf_find(parent, v) == root do append(&c_xor, eq)
						break
					}
				}
			}
			// Temporarily mark vars outside this component as 0 so count_models_rec only counts this component
			comp_orig := 0
			saved := make([dynamic]int, 0, n_all, context.temp_allocator)
			for v in 0..<n_all {
				if assign[v] == -1 {
					if !in_any[v] || uf_find(parent, v) != root {
						assign[v] = 0
						append(&saved, v)
					} else if v < num_orig {
						comp_orig += 1
					}
				}
			}
			// Check memo on pure original-var components
			hkey := hash_component(c_cnf[:], c_xor[:]) ~ (u64(comp_orig) << 48)
			sub_cnt: u128
			sub_err: Solver_Error
			if cached, cok := memo[hkey]; cok && len(c_cnf) + len(c_xor) > 0 && n_all == num_orig {
				sub_cnt = cached
			} else {
				sub_cnt, sub_err = count_models_rec(c_cnf[:], c_xor[:], assign, num_orig, memo, work_left, depth + 1)
				if sub_err == .None && n_all == num_orig {
					memo[hkey] = sub_cnt
				}
			}
			for v in saved do assign[v] = -1
			if sub_err != .None do return 0, sub_err
			if sub_cnt == 0 do return 0, .None
			if sub_cnt != 0 && total > (~u128(0)) / sub_cnt do return 0, .Count_Overflow
			total *= sub_cnt
		}
		return total, .None
	}

	// 5. Single non-trivial component: branch on highest-degree CNF variable.
	// Note: u_free is counted once at each leaf via unassigned_orig, so do NOT multiply by total here!
	branch_scan := u64(len(act_cnf) + n_all)
	if work_left^ < branch_scan do return 0, .Budget_Exhausted
	work_left^ -= branch_scan
	deg := make([]int, n_all, context.temp_allocator)
	best_v := -1
	best_d := -1
	for cl in act_cnf {
		for lit in cl {
			vi := int(lit.var_idx)
			deg[vi] += 1
			if deg[vi] > best_d {
				best_d = deg[vi]
				best_v = vi
			}
		}
	}
	if best_v == -1 do return total, .None

	assign[best_v] = 1
	c1, e1 := count_models_rec(act_cnf[:], rref_rows[:], assign, num_orig, memo, work_left, depth + 1)
	assign[best_v] = 0
	c0, e0 := count_models_rec(act_cnf[:], rref_rows[:], assign, num_orig, memo, work_left, depth + 1)
	assign[best_v] = -1
	if e1 != .None do return 0, e1
	if e0 != .None do return 0, e0
	if c1 > (~u128(0)) - c0 do return 0, .Count_Overflow

	return c1 + c0, .None
}

count_models_with :: proc(cs: ^Conditioning_State, extra_node: u32 = 1, work_budget: u64 = 250_000) -> (count: u128, err: Solver_Error) {
	if cs == nil || extra_node >= u32(len(cs.nodes)) || !cond_constraints_valid(cs) do return 0, .Invalid_Formula
	if extra_node == 0 do return 0, .None
	work_left := work_budget
	all_cl := make([dynamic]Clause, 0, len(cs.clauses) + 16, context.temp_allocator)
	for cl in cs.clauses {
		cost := u64(len(cl) + 1)
		if work_left < cost do return 0, .Budget_Exhausted
		work_left -= cost
		append(&all_cl, cl)
	}

	next_v := cs.num_vars
	if extra_node != 1 {
		lit, ok := tseitin_encode_node(cs, extra_node, &next_v, &all_cl, &work_left)
		if !ok do return 0, .Budget_Exhausted
		unit := make(Clause, 1, context.temp_allocator)
		unit[0] = lit
		append(&all_cl, unit)
	}

	assign := make([]i8, int(next_v), context.temp_allocator)
	for &a in assign do a = -1
	memo := make(map[u64]u128, 64, context.temp_allocator)
	return count_models_rec(all_cl[:], cs.xor_eqs[:], assign, int(cs.num_vars), &memo, &work_left, 0)
}

count_models_with_bounds :: proc(cs: ^Conditioning_State, extra_node: u32 = 1, work_budget: u64 = 250_000) -> Model_Count_Bounds {
	if cs == nil do return Model_Count_Bounds{status = .Invalid_Formula, work_budget = work_budget}
	count, err := count_models_with(cs, extra_node, work_budget)
	if err == .None do return Model_Count_Bounds{lower = count, upper = count, exact = true, work_budget = work_budget}
	if err != .Invalid_Formula && int(cs.num_vars) <= 24 {
		fallback_budget := work_budget / 2
		bounded := projected_world_count(cs, extra_node, fallback_budget, count_all_variables = true)
		bounded.work_budget += work_budget
		return bounded
	}
	upper := ~u128(0)
	upper_saturated := int(cs.num_vars) >= 128
	if !upper_saturated do upper = u128(1) << u128(cs.num_vars)
	return Model_Count_Bounds{lower = 0, upper = upper, upper_is_saturated = upper_saturated, exact = false, work_budget = work_budget, status = err}
}

@(private)
u128_pow2_bound :: proc(exponent: int) -> u128 {
	if exponent >= 128 do return ~u128(0)
	if exponent < 0 do return 0
	return u128(1) << u128(exponent)
}

@(private)
u128_add_bound :: proc(a, b: u128) -> u128 {
	limit := ~u128(0)
	if limit - a < b do return limit
	return a + b
}

Projected_Count_State :: struct {
	cs:         ^Conditioning_State,
	extra_node: u32,
	world_vars: []u16,
	assign:     []i8,
	work_left:  ^u64,
}

@(private)
projected_count_rec :: proc(state: ^Projected_Count_State, depth: int) -> Model_Count_Bounds {
	remaining := len(state.world_vars) - depth
	if state.work_left == nil || state.work_left^ == 0 {
		return Model_Count_Bounds{lower = 0, upper = u128_pow2_bound(remaining), status = .Budget_Exhausted}
	}
	state.work_left^ -= 1
	if depth == len(state.world_vars) {
		sat := cond_sat_with_assignment(state.cs, state.extra_node, state.assign, state.work_left)
		switch sat {
		case .Satisfiable:   return Model_Count_Bounds{lower = 1, upper = 1, exact = true}
		case .Unsatisfiable: return Model_Count_Bounds{lower = 0, upper = 0, exact = true}
		case .Unresolved:   return Model_Count_Bounds{lower = 0, upper = 1, status = .Budget_Exhausted}
		}
	}
	var_idx := int(state.world_vars[depth])
	state.assign[var_idx] = 0
	zero := projected_count_rec(state, depth + 1)
	state.assign[var_idx] = 1
	one := projected_count_rec(state, depth + 1)
	state.assign[var_idx] = -1
	return Model_Count_Bounds{
		lower = u128_add_bound(zero.lower, one.lower),
		upper = u128_add_bound(zero.upper, one.upper),
		exact = zero.exact && one.exact,
		status = .Budget_Exhausted if !(zero.exact && one.exact) else .None,
	}
}

// Count satisfying world-root assignments while existentially projecting
// nuisance variables. This removes model-count inflation from branch-local
// auxiliary choices. The enumeration is explicitly capped and returns sound
// intervals when the cap is reached.
projected_world_count :: proc(
	cs: ^Conditioning_State,
	extra_node: u32,
	work_budget: u64 = 100_000,
	count_all_variables: bool = false,
) -> Model_Count_Bounds {
	if cs == nil || extra_node >= u32(len(cs.nodes)) do return Model_Count_Bounds{status = .Invalid_Formula, work_budget = work_budget}
	world_vars := make([dynamic]u16, 0, int(cs.num_vars), context.temp_allocator)
	for v in 0..<int(cs.num_vars) {
		role := Variable_Role.World_Root
		if v < len(cs.var_meta) do role = cs.var_meta[v].role
		if count_all_variables || role == .World_Root do append(&world_vars, u16(v))
	}
	if len(world_vars) > 24 {
		return Model_Count_Bounds{
			lower = 0,
			upper = u128_pow2_bound(len(world_vars)),
			upper_is_saturated = len(world_vars) >= 128,
			status = .Budget_Exhausted,
			work_budget = work_budget,
		}
	}
	assign := make([]i8, int(cs.num_vars), context.temp_allocator)
	for &v in assign do v = -1
	work_left := work_budget
	state := Projected_Count_State{cs = cs, extra_node = extra_node, world_vars = world_vars[:], assign = assign, work_left = &work_left}
	result := projected_count_rec(&state, 0)
	result.work_budget = work_budget
	if !result.exact && result.status == .None do result.status = .Budget_Exhausted
	return result
}

@(private)
probability_from_bounds :: proc(num, denom: Model_Count_Bounds, work_budget: u64) -> Probability_Interval {
	if denom.exact && denom.upper == 0 {
		return Probability_Interval{lower = 0, upper = 1, exact = false, work_budget = work_budget, status = .No_Conditioned_Worlds}
	}
	lower: f64 = 0
	upper: f64 = 1
	if denom.upper > 0 && !denom.upper_is_saturated do lower = min(1.0, f64(num.lower) / f64(denom.upper))
	if denom.lower > 0 && !num.upper_is_saturated do upper = min(1.0, f64(num.upper) / f64(denom.lower))
	exact := num.exact && denom.exact && denom.lower > 0
	if exact {
		p := min(1.0, f64(num.lower) / f64(denom.lower))
		lower, upper = p, p
	}
	status := Solver_Error.None
	if !exact do status = .Budget_Exhausted
	return Probability_Interval{lower = lower, upper = upper, exact = exact, work_budget = work_budget, status = status}
}

// Vantage-conditioned probability. Evidence/world roots are counted; variables
// explicitly marked Nuisance are existentially projected. On budget exhaustion
// the result is an honest interval, never a fabricated point estimate.
cond_vantage_prob :: proc(cs: ^Conditioning_State, vantage_psi: u32, target_psi: u32, work_budget: u64 = 100_000) -> Probability_Interval {
	if cs == nil || vantage_psi >= u32(len(cs.nodes)) || target_psi >= u32(len(cs.nodes)) {
		return Probability_Interval{lower = 0, upper = 1, work_budget = work_budget, status = .Invalid_Formula}
	}
	has_nuisance := false
	for v in 0..<int(cs.num_vars) {
		if v < len(cs.var_meta) && cs.var_meta[v].role == .Nuisance { has_nuisance = true; break }
	}
	if has_nuisance {
		d := projected_world_count(cs, vantage_psi, work_budget)
		both := f_and(cs, vantage_psi, target_psi)
		n := projected_world_count(cs, both, work_budget)
		return probability_from_bounds(n, d, work_budget)
	}
	d := count_models_with_bounds(cs, vantage_psi, work_budget)
	if !d.exact && d.status != .Invalid_Formula && int(cs.num_vars) <= 24 {
		d = projected_world_count(cs, vantage_psi, work_budget / 2, count_all_variables = true)
		d.work_budget += work_budget
	}
	if d.exact && d.upper == 0 do return probability_from_bounds(Model_Count_Bounds{}, d, work_budget)
	both := f_and(cs, vantage_psi, target_psi)
	n := count_models_with_bounds(cs, both, work_budget)
	if !n.exact && n.status != .Invalid_Formula && int(cs.num_vars) <= 24 {
		n = projected_world_count(cs, both, work_budget / 2, count_all_variables = true)
		n.work_budget += work_budget
	}
	return probability_from_bounds(n, d, work_budget)
}
