package quantum_mind_ocellus

import "core:math/bits"

// ============================================================================
// Blade 3: Gauge-Invariant Contextual Atlas & Cech H^1 Gluing.
// Solves the exact F2 overlap system over kernel shift coefficients delta_a
// so arbitrary local particular-solution choices NEVER cause fake coboundaries.
// Zero floats, zero heap allocations.
// ============================================================================

@(private)
solve_chart_with_gauge :: proc "contextless" (
	rows:      []u64,
	rhs:       []u8,
	eq_mask:   u64,
	gauge_rng: u64,
) -> (chart: Atlas_Chart, ok: bool) {
	n := min(len(rows), MAX_QM_CONTEXTS)
	piv_a:    [64]u64
	piv_b:    [64]u8
	piv_used: [64]bool
	var_mask: u64 = 0

	for i in 0 ..< n {
		if ((eq_mask >> u64(i)) & 1) == 0 {
			continue
		}
		var_mask |= rows[i]
		a := rows[i]
		b := rhs[i] & 1
		for a != 0 {
			p := highest_bit_u64(a)
			if piv_used[p] {
				a ~= piv_a[p]
				b ~= piv_b[p]
			} else {
				piv_a[p] = a
				piv_b[p] = b
				piv_used[p] = true
				break
			}
		}
		if a == 0 && b == 1 {
			return {}, false
		}
	}

	backsub :: proc "contextless" (piv_a: ^[64]u64, piv_b: ^[64]u8, piv_used: ^[64]bool, free_mask: u64, zero_rhs: bool) -> u64 {
		sol := free_mask
		for p in 0 ..< 64 {
			if !piv_used[p] {
				continue
			}
			rhs_bit := u8(0) if zero_rhs else piv_b[p]
			if u8(bits.count_ones(piv_a[p] & sol) & 1) != rhs_bit {
				sol |= u64(1) << u64(p)
			}
		}
		return sol
	}

	x0 := backsub(&piv_a, &piv_b, &piv_used, 0, false)
	kc := 0
	chart.ker_basis = {}
	for v in 0 ..< 64 {
		if ((var_mask >> u64(v)) & 1) == 0 || piv_used[v] {
			continue
		}
		if kc < len(chart.ker_basis) {
			bv := backsub(&piv_a, &piv_b, &piv_used, u64(1) << u64(v), true)
			chart.ker_basis[kc] = bv
			if ((gauge_rng >> u64(kc & 63)) & 1) != 0 {
				x0 ~= bv
			}
			kc += 1
		}
	}
	chart.eq_mask = eq_mask
	chart.var_mask = var_mask
	chart.x0 = x0
	chart.ker_count = u8(kc)
	return chart, true
}

// Builds maximal greedy consistent charts covering all contexts (each chart is locally F2-SAT).
build_maximal_consistent_cover :: proc "contextless" (rows: []u64, rhs: []u8) -> (chart_masks: [MAX_QM_CHARTS]u64, count: int) {
	n := min(len(rows), MAX_QM_CONTEXTS)
	all_mask := ~u64(0)
	if n < 64 {
		all_mask = (u64(1) << u64(n)) - 1
	}
	covered: u64 = 0
	for covered != all_mask && count < MAX_QM_CHARTS {
		cur: u64 = 0
		// Seed with first uncovered equation.
		for i in 0 ..< n {
			if ((covered >> u64(i)) & 1) == 0 {
				cur = u64(1) << u64(i)
				break
			}
		}
		// Greedily absorb any compatible equation (preferring uncovered ones first).
		for i in 0 ..< n {
			if ((cur >> u64(i)) & 1) != 0 || ((covered >> u64(i)) & 1) != 0 {
				continue
			}
			cand := cur | (u64(1) << u64(i))
			if gf2_solve_masked(rows[:n], rhs[:n], cand).status == .SAT {
				cur = cand
			}
		}
		for i in 0 ..< n {
			if ((cur >> u64(i)) & 1) != 0 {
				continue
			}
			cand := cur | (u64(1) << u64(i))
			if gf2_solve_masked(rows[:n], rhs[:n], cand).status == .SAT {
				cur = cand
			}
		}
		chart_masks[count] = cur
		covered |= cur
		count += 1
	}
	return chart_masks, count
}

// Gauge-invariant Cech H^1 gluing check over explicit chart masks and optional adversarial
// kernel gauge shifts (one u64 bitmask per chart).
cech_atlas_gluing_check :: proc "contextless" (
	rows:         []u64,
	rhs:          []u8,
	chart_masks:  []u64,
	gauge_shifts: []u64 = nil,
) -> Cech_H1_Result {
	out: Cech_H1_Result
	k := len(chart_masks)
	if k == 0 || k > MAX_QM_CHARTS {
		return out
	}
	var_offsets: [MAX_QM_CHARTS]int
	total_kvars := 0

	for a in 0 ..< k {
		g := gauge_shifts[a] if (gauge_shifts != nil && a < len(gauge_shifts)) else u64(0)
		ch, ok := solve_chart_with_gauge(rows, rhs, chart_masks[a], g)
		if !ok {
			return out
		}
		if total_kvars + int(ch.ker_count) > 64 {
			return out
		}
		out.charts[a] = ch
		var_offsets[a] = total_kvars
		total_kvars += int(ch.ker_count)
	}
	out.n_charts = u8(k)
	out.total_ker_vars = u16(total_kvars)

	g_rows: [MAX_QM_CONTEXTS]u64
	g_rhs:  [MAX_QM_CONTEXTS]u8
	g_count := 0
	for a in 0 ..< k {
		for b := a + 1; b < k; b += 1 {
			overlap := out.charts[a].var_mask & out.charts[b].var_mask
			for v in 0 ..< 64 {
				if ((overlap >> u64(v)) & 1) == 0 {
					continue
				}
				if g_count >= MAX_QM_CONTEXTS {
					return out
				}
				row: u64 = 0
				for r in 0 ..< int(out.charts[a].ker_count) {
					if ((out.charts[a].ker_basis[r] >> u64(v)) & 1) != 0 {
						row |= u64(1) << u64(var_offsets[a] + r)
					}
				}
				for s in 0 ..< int(out.charts[b].ker_count) {
					if ((out.charts[b].ker_basis[s] >> u64(v)) & 1) != 0 {
						row |= u64(1) << u64(var_offsets[b] + s)
					}
				}
				rhs_bit := u8(((out.charts[a].x0 >> u64(v)) & 1) ~ ((out.charts[b].x0 >> u64(v)) & 1))
				g_rows[g_count] = row
				g_rhs[g_count] = rhs_bit
				g_count += 1
			}
		}
	}
	out.total_gluing_eqs = u16(g_count)
	res := gf2_solve_or_dual(g_rows[:g_count], g_rhs[:g_count])
	out.gluing_status = res.status
	out.dual_gluing_mask = res.dual_mask
	out.valid = true
	return out
}

// Answers a context-scoped query: if the query's variable mask is determined identically
// inside a local chart (and agrees across overlapping charts covering it), Local_Chart_Proven;
// if different charts permit contradicting parity evaluations on query_mask, Context_Dependent_Outcome.
query_contextual_atlas :: proc "contextless" (
	atlas:      ^Cech_H1_Result,
	query_mask: u64,
	chart_idx:  int,
) -> (verdict: Query_Scope_Verdict, local_parity: u8) {
	if atlas == nil || !atlas.valid || chart_idx < 0 || chart_idx >= int(atlas.n_charts) || query_mask == 0 {
		return .Unresolved_No_Chart, 0
	}
	ch := &atlas.charts[chart_idx]
	if (query_mask & ~ch.var_mask) != 0 {
		return .Unresolved_No_Chart, 0
	}
	// Check whether query_mask is invariant across ch.ker_basis (determined inside chart_idx).
	for r in 0 ..< int(ch.ker_count) {
		if (bits.count_ones(ch.ker_basis[r] & query_mask) & 1) != 0 {
			return .Unresolved_No_Chart, 0
		}
	}
	local_parity = u8(bits.count_ones(ch.x0 & query_mask) & 1)
	if atlas.gluing_status == .SAT {
		return .Local_Chart_Proven, local_parity
	}
	// Check if any OTHER chart covering query_mask forces the opposite parity.
	for j in 0 ..< int(atlas.n_charts) {
		if j == chart_idx {
			continue
		}
		cj := &atlas.charts[j]
		if (query_mask & ~cj.var_mask) != 0 {
			continue
		}
		determined := true
		for r in 0 ..< int(cj.ker_count) {
			if (bits.count_ones(cj.ker_basis[r] & query_mask) & 1) != 0 {
				determined = false
				break
			}
		}
		if determined {
			other_par := u8(bits.count_ones(cj.x0 & query_mask) & 1)
			if other_par != local_parity {
				return .Context_Dependent_Outcome, local_parity
			}
		}
	}
	return .Local_Chart_Proven, local_parity
}
