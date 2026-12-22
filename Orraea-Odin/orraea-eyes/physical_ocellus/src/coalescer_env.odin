package physical_ocellus

import ar "../../eye_arith"

// ============================================================================
// Blade 5 · [Portable Coalescer & Concave Cost Envelope]
// 1. Authority-Aware Optimal Gap Coalescing:
//      Merge gap (i_j, i_{j+1}) iff g*B <= lambda AND (gap_bits & ~permitted_mask) == 0.
//    Provably never discloses an unauthorized intervening block!
// 2. Portable Concave Cost Envelope:
//      Pareto-prunes dominated 4D cost plans (bytes, runs, cpu, hashes) and
//      certifies concavity L(theta*w1 + (1-theta)*w2) >= theta*L(w1) + (1-theta)*L(w2).
// ============================================================================

gap_bitmask :: proc "contextless" (a, b: u16) -> u64 {
	if b <= a + 1 {
		return 0
	}
	g := u64(b - a - 1)
	if g >= 64 {
		return max(u64)
	}
	return ((u64(1) << g) - 1) << u64(a + 1)
}

// Computes optimal authority-aware coalesced runs over sorted permitted blocks in [0..63].
// Returns (run_count, total_cost_bytes, illegal_gaps_blocked, ok).
// Total cost = run_count * lambda + sum(blocks_read * B).
coalesce_authority_aware :: proc "contextless" (
	blocks:         []u16,
	block_bytes:    u64,
	lambda_bytes:   u64,
	permitted_mask: u64,
	runs_out:       []Coalesce_Run,
) -> (run_count: int, total_cost: u128, blocked_gaps: int, ok: bool) {
	k := len(blocks)
	if k == 0 || k > MAX_COALESCE_K || len(runs_out) < k {
		return 0, 0, 0, false
	}
	// Verify strictly sorted and every requested block is permitted.
	for i := 0; i < k; i += 1 {
		b := blocks[i]
		if b >= 64 || ((permitted_mask >> u64(b)) & 1) == 0 {
			return 0, 0, 0, false
		}
		if i > 0 && b <= blocks[i - 1] {
			return 0, 0, 0, false
		}
	}

	cur_start := blocks[0]
	cur_end := blocks[0]
	cur_gap := u16(0)
	for i := 1; i < k; i += 1 {
		nxt := blocks[i]
		g := u64(nxt - cur_end - 1)
		gb := gap_bitmask(cur_end, nxt)
		cost_ok := (u128(g) * u128(block_bytes)) <= u128(lambda_bytes)
		auth_ok := (gb & ~permitted_mask) == 0
		if cost_ok && !auth_ok {
			blocked_gaps += 1
		}
		if cost_ok && auth_ok {
			cur_end = nxt
			cur_gap += u16(g)
		} else {
			runs_out[run_count] = Coalesce_Run{start_block = cur_start, end_block = cur_end, gap_blocks = cur_gap}
			run_count += 1
			total_cost += u128(lambda_bytes) + u128(cur_end - cur_start + 1) * u128(block_bytes)
			cur_start = nxt
			cur_end = nxt
			cur_gap = 0
		}
	}
	runs_out[run_count] = Coalesce_Run{start_block = cur_start, end_block = cur_end, gap_blocks = cur_gap}
	run_count += 1
	total_cost += u128(lambda_bytes) + u128(cur_end - cur_start + 1) * u128(block_bytes)
	return run_count, total_cost, blocked_gaps, true
}

// Exhaustive 2^(k-1) lawful cut reference for PO-G4 verification.
coalesce_exhaustive_optimal_cost :: proc "contextless" (
	blocks:         []u16,
	block_bytes:    u64,
	lambda_bytes:   u64,
	permitted_mask: u64,
) -> (best_cost: u128, ok: bool) {
	k := len(blocks)
	if k == 0 || k > MAX_COALESCE_K {
		return 0, false
	}
	best_cost = max(u128)
	n_masks := u32(1) << u32(k - 1)
	for cm := u32(0); cm < n_masks; cm += 1 {
		valid := true
		cost := u128(0)
		rs := blocks[0]
		re := blocks[0]
		for i := 0; i < k - 1; i += 1 {
			merge := ((cm >> u32(i)) & 1) != 0
			if merge {
				gb := gap_bitmask(blocks[i], blocks[i + 1])
				if (gb & ~permitted_mask) != 0 {
					valid = false
					break
				}
				re = blocks[i + 1]
			} else {
				cost += u128(lambda_bytes) + u128(re - rs + 1) * u128(block_bytes)
				rs = blocks[i + 1]
				re = blocks[i + 1]
			}
		}
		if !valid {
			continue
		}
		cost += u128(lambda_bytes) + u128(re - rs + 1) * u128(block_bytes)
		if cost < best_cost {
			best_cost = cost
		}
	}
	return best_cost, true
}

// Returns true iff plan `a` weakly dominates `b` across all 4 dimensions and strictly beats at least one.
plan_dominates :: proc "contextless" (a, b: Cost_Vec4) -> bool {
	strict := false
	for i := 0; i < 4; i += 1 {
		if a[i] > b[i] {
			return false
		}
		if a[i] < b[i] {
			strict = true
		}
	}
	return strict
}

pareto_prune_plans :: proc "contextless" (plans: []Cost_Vec4, out: []Cost_Vec4) -> (kept: int, ok: bool) {
	n := len(plans)
	if n == 0 || n > MAX_PLANS || len(out) < n {
		return 0, false
	}
	for i := 0; i < n; i += 1 {
		dom := false
		for j := 0; j < n; j += 1 {
			if i == j { continue }
			if plan_dominates(plans[j], plans[i]) {
				dom = true
				break
			}
			// Drop exact duplicate keeping earliest index.
			if j < i && plans[j] == plans[i] {
				dom = true
				break
			}
		}
		if !dom {
			out[kept] = plans[i]
			kept += 1
		}
	}
	return kept, true
}

envelope_eval_min :: proc "contextless" (plans: []Cost_Vec4, w: [4]f64) -> (f64, bool) {
	if len(plans) == 0 {
		return 0.0, false
	}
	best := 0.0
	for p_idx := 0; p_idx < len(plans); p_idx += 1 {
		val := 0.0
		for i := 0; i < 4; i += 1 {
			if !ar.f64_is_finite_bits(w[i]) || w[i] < 0.0 {
				return 0.0, false
			}
			val += w[i] * f64(plans[p_idx][i])
		}
		if p_idx == 0 || val < best {
			best = val
		}
	}
	return best, true
}
