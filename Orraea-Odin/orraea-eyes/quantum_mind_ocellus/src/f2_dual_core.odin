package quantum_mind_ocellus

import "core:math/bits"

// ============================================================================
// Blade 1: Bit-Parallel u64 F2 Solver, Matroid-Circuit Dual Witness,
// MUS Deletion-Minimizer, Multi-Circuit Enumerator, and Exact Min-Splits.
// Zero floats, zero heap allocations.
// ============================================================================

@(private)
highest_bit_u64 :: #force_inline proc "contextless" (v: u64) -> int {
	return 63 - int(bits.count_leading_zeros(v))
}

verify_dual_cert :: proc "contextless" (rows: []u64, rhs: []u8, dual_mask: u64) -> bool {
	if dual_mask == 0 || len(rows) > MAX_QM_CONTEXTS || len(rhs) < len(rows) {
		return false
	}
	if len(rows) < 64 && (dual_mask >> u64(len(rows))) != 0 {
		return false
	}
	chk_a: u64 = 0
	chk_b: u8 = 0
	for i in 0 ..< len(rows) {
		if ((dual_mask >> u64(i)) & 1) != 0 {
			chk_a ~= rows[i]
			chk_b ~= rhs[i] & 1
		}
	}
	return chk_a == 0 && chk_b == 1
}

verify_sat_assignment :: proc "contextless" (rows: []u64, rhs: []u8, x: u64) -> bool {
	if len(rhs) < len(rows) {
		return false
	}
	for i in 0 ..< len(rows) {
		par := u8(bits.count_ones(rows[i] & x) & 1)
		if par != (rhs[i] & 1) {
			return false
		}
	}
	return true
}

gf2_solve_or_dual :: proc "contextless" (rows: []u64, rhs: []u8) -> F2_Solve_Result {
	if len(rows) > MAX_QM_CONTEXTS || len(rhs) < len(rows) {
		return F2_Solve_Result{status = .UNSAT, valid_cert = false}
	}
	piv_a:    [64]u64
	piv_b:    [64]u8
	piv_comb: [64]u64
	piv_used: [64]bool
	rank: u8 = 0

	for i in 0 ..< len(rows) {
		a := rows[i]
		b := rhs[i] & 1
		comb := u64(1) << u64(i)
		for a != 0 {
			p := highest_bit_u64(a)
			if piv_used[p] {
				a ~= piv_a[p]
				b ~= piv_b[p]
				comb ~= piv_comb[p]
			} else {
				piv_a[p] = a
				piv_b[p] = b
				piv_comb[p] = comb
				piv_used[p] = true
				rank += 1
				break
			}
		}
		if a == 0 && b == 1 {
			return F2_Solve_Result{
				status     = .UNSAT,
				dual_mask  = comb,
				rank       = rank,
				core_size  = u8(bits.count_ones(comb)),
				valid_cert = verify_dual_cert(rows, rhs, comb),
			}
		}
	}

	x: u64 = 0
	for p in 0 ..< 64 {
		if !piv_used[p] {
			continue
		}
		if (u8(bits.count_ones(piv_a[p] & x) & 1)) != piv_b[p] {
			x |= u64(1) << u64(p)
		}
	}
	return F2_Solve_Result{
		status     = .SAT,
		assignment = x,
		rank       = rank,
		valid_cert = verify_sat_assignment(rows, rhs, x),
	}
}

gf2_solve_masked :: proc "contextless" (rows: []u64, rhs: []u8, active_mask: u64) -> F2_Solve_Result {
	sub_rows: [MAX_QM_CONTEXTS]u64
	sub_rhs:  [MAX_QM_CONTEXTS]u8
	orig_idx: [MAX_QM_CONTEXTS]u8
	m := 0
	n := min(len(rows), MAX_QM_CONTEXTS)
	for i in 0 ..< n {
		if ((active_mask >> u64(i)) & 1) != 0 {
			sub_rows[m] = rows[i]
			sub_rhs[m] = rhs[i] & 1
			orig_idx[m] = u8(i)
			m += 1
		}
	}
	res := gf2_solve_or_dual(sub_rows[:m], sub_rhs[:m])
	if res.status == .UNSAT {
		mapped: u64 = 0
		for pos in 0 ..< m {
			if ((res.dual_mask >> u64(pos)) & 1) != 0 {
				mapped |= u64(1) << u64(orig_idx[pos])
			}
		}
		res.dual_mask = mapped
		res.core_size = u8(bits.count_ones(mapped))
		res.valid_cert = verify_dual_cert(rows[:n], rhs[:n], mapped)
	}
	return res
}

// Deletion-minimized irreducible dual witness (MUS) in O(k * rank).
// Guarantees every proper subset of returned core_mask is SAT.
minimize_dual_core :: proc "contextless" (rows: []u64, rhs: []u8, init_mask: u64) -> u64 {
	if !verify_dual_cert(rows, rhs, init_mask) {
		return 0
	}
	cur := init_mask
	n := min(len(rows), MAX_QM_CONTEXTS)
	for i in 0 ..< n {
		if ((cur >> u64(i)) & 1) == 0 {
			continue
		}
		sub := cur & ~(u64(1) << u64(i))
		r := gf2_solve_masked(rows[:n], rhs[:n], sub)
		if r.status == .UNSAT {
			cur = r.dual_mask
		}
	}
	return cur
}

is_dual_irreducible :: proc "contextless" (rows: []u64, rhs: []u8, dual_mask: u64) -> bool {
	if !verify_dual_cert(rows, rhs, dual_mask) {
		return false
	}
	n := min(len(rows), MAX_QM_CONTEXTS)
	for i in 0 ..< n {
		if ((dual_mask >> u64(i)) & 1) == 0 {
			continue
		}
		sub := dual_mask & ~(u64(1) << u64(i))
		r := gf2_solve_masked(rows[:n], rhs[:n], sub)
		if r.status != .SAT {
			return false
		}
	}
	return true
}

@(private)
core_set_contains :: #force_inline proc "contextless" (s: ^Dual_Core_Set, m: u64) -> bool {
	for i in 0 ..< int(s.count) {
		if s.masks[i] == m {
			return true
		}
	}
	return false
}

// Expansion #4: Discovers up to MAX_QM_CORES distinct inclusion-minimal odd-parity
// dual circuits so Blade 2 can pick the tightest max_c CF_dual(c).
enumerate_minimal_dual_cores :: proc "contextless" (rows: []u64, rhs: []u8, max_cores: int = MAX_QM_CORES) -> Dual_Core_Set {
	out: Dual_Core_Set
	n := min(len(rows), MAX_QM_CONTEXTS)
	if n == 0 || len(rhs) < n {
		return out
	}
	cap_cores := min(max_cores, MAX_QM_CORES)
	all_mask := ~u64(0)
	if n < 64 {
		all_mask = (u64(1) << u64(n)) - 1
	}

	first := gf2_solve_masked(rows[:n], rhs[:n], all_mask)
	if first.status != .UNSAT {
		return out
	}
	c0 := minimize_dual_core(rows[:n], rhs[:n], first.dual_mask)
	if c0 == 0 {
		return out
	}
	out.masks[0] = c0
	out.count = 1

	// BFS over single-row exclusions of discovered cores (stack-only, bounded).
	queue: [MAX_QM_CORES]u64
	q_head := 0
	q_tail := 1
	queue[0] = all_mask

	for q_head < q_tail && int(out.count) < cap_cores {
		cur_mask := queue[q_head]
		q_head += 1
		r := gf2_solve_masked(rows[:n], rhs[:n], cur_mask)
		if r.status != .UNSAT {
			continue
		}
		core := minimize_dual_core(rows[:n], rhs[:n], r.dual_mask)
		if core != 0 && !core_set_contains(&out, core) {
			out.masks[out.count] = core
			out.count += 1
			if int(out.count) >= cap_cores {
				break
			}
		}
		for i in 0 ..< n {
			if ((core >> u64(i)) & 1) == 0 {
				continue
			}
			next_mask := cur_mask & ~(u64(1) << u64(i))
			if next_mask == 0 || q_tail >= MAX_QM_CORES {
				continue
			}
			dup := false
			for q in 0 ..< q_tail {
				if queue[q] == next_mask {
					dup = true
					break
				}
			}
			if !dup {
				queue[q_tail] = next_mask
				q_tail += 1
			}
		}
	}
	return out
}

@(private)
solve_split_budget :: proc "contextless" (rows: []u64, rhs: []u8, active_mask: u64, budget: int) -> (ok: bool, split_mask: u64) {
	r := gf2_solve_masked(rows, rhs, active_mask)
	if r.status == .SAT {
		return true, 0
	}
	if budget == 0 {
		return false, 0
	}
	circuit := r.dual_mask
	n := min(len(rows), MAX_QM_CONTEXTS)
	for i in 0 ..< n {
		if ((circuit >> u64(i)) & 1) == 0 {
			continue
		}
		sub_ok, sub_mask := solve_split_budget(rows, rhs, active_mask & ~(u64(1) << u64(i)), budget - 1)
		if sub_ok {
			return true, sub_mask | (u64(1) << u64(i))
		}
	}
	return false, 0
}

// Exact minimum number of single-context variable splits (= row deletions)
// needed to restore global F2 consistency, branching strictly on active circuits.
min_context_splits :: proc "contextless" (rows: []u64, rhs: []u8, active_mask: u64 = 0, max_depth: int = 8) -> (cost: int, split_mask: u64) {
	n := min(len(rows), MAX_QM_CONTEXTS)
	if n == 0 || len(rhs) < n {
		return 0, 0
	}
	mask := active_mask
	if mask == 0 {
		mask = ~u64(0)
		if n < 64 {
			mask = (u64(1) << u64(n)) - 1
		}
	}
	for d in 0 ..= max_depth {
		ok, sm := solve_split_budget(rows[:n], rhs[:n], mask, d)
		if ok {
			return d, sm
		}
	}
	return -1, 0
}
