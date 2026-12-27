package noetica_a001

// Exact Sparse Spectral Disagreement Engine & Zero-Division Integer Objective.
// Strictly enforces NOETICA-PREFLIGHT-V01.md:
//   - Wide i64 accumulators (N * H^2 <= 2^32 never overflows)
//   - Original H NEVER shrinks on opposite-bias cancellation
//   - Full honest op billing: H inserts + probes + A(A-1)/2 pairs + probes + compaction
//   - Peak live keys recorded BEFORE cancellation
//   - Zero-division integer objective: score(q) = D(q) - 2*H*(lambda*C(q) + mu*S(q))

court_reset :: proc(core: ^Noetica_Core, dim: u32) {
	core.dim = dim
	core.hyp_count = 0
	core.active_count = 0
	core.term_count = 0
	core.dc_coeff = 0
	core.stats = Build_Stats{}
}

court_add_hyp :: proc(core: ^Noetica_Core, mask: u16, bias: u8) -> bool {
	if core.hyp_count >= MAX_HYP {
		return false
	}
	idx := core.hyp_count
	core.hyp_mask[idx] = mask
	core.hyp_bias[idx] = bias & 1
	core.hyp_alive[idx] = 1
	core.hyp_count += 1
	return true
}

// Clear only touched slots of merge table (zero wasted full-table sweeps)
merge_table_clear :: proc(core: ^Noetica_Core) {
	for i := u32(0); i < core.merge_touched_cnt; i += 1 {
		slot := core.merge_touched[i]
		core.merge_used[slot] = 0
		core.merge_key[slot] = 0
		core.merge_weight[slot] = 0
	}
	core.merge_touched_cnt = 0
}

// Clear only touched slots of spectral table
spec_table_clear :: proc(core: ^Noetica_Core) {
	for i := u32(0); i < core.spec_touched_cnt; i += 1 {
		slot := core.spec_touched[i]
		core.spec_used[slot] = 0
		core.spec_key[slot] = 0
		core.spec_coeff[slot] = 0
	}
	core.spec_touched_cnt = 0
}

// Step 1: Merge alive hypotheses by mask into signed weights w_m = sum_{a_i == m} (-1)^{b_i}.
// CRITICAL: returns original alive H in core.stats.orig_h; H NEVER shrinks on cancellation!
court_merge_masks :: proc(core: ^Noetica_Core) -> Build_Stats {
	merge_table_clear(core)
	st := Build_Stats{}
	core.active_count = 0

	for i := u32(0); i < core.hyp_count; i += 1 {
		if core.hyp_alive[i] == 0 {
			continue
		}
		st.orig_h += 1
		m := core.hyp_mask[i]
		eps := i16(1)
		if (core.hyp_bias[i] & 1) != 0 {
			eps = -1
		}

		slot := hash_mask16(m, MERGE_MASK)
		probed: u32 = 0
		inserted := false
		for probed < MERGE_CAP {
			st.merge_ops += 1 // bill every hash probe
			probed += 1
			if core.merge_used[slot] == 0 {
				core.merge_used[slot] = 1
				core.merge_key[slot] = m
				core.merge_weight[slot] = eps
				if core.merge_touched_cnt < MAX_HYP {
					core.merge_touched[core.merge_touched_cnt] = u16(slot)
					core.merge_touched_cnt += 1
				} else {
					st.overflow = true
				}
				st.merged_distinct_a += 1
				st.merge_ops += 1 // bill insertion
				inserted = true
				break
			}
			if core.merge_key[slot] == m {
				core.merge_weight[slot] += eps
				st.merge_ops += 1 // bill weight accumulation
				inserted = true
				break
			}
			slot = (slot + 1) & MERGE_MASK
		}
		if !inserted {
			st.overflow = true
		}
	}

	// Extract nonzero weights while preserving original H and billing cancellations
	for i := u32(0); i < core.merge_touched_cnt; i += 1 {
		slot := core.merge_touched[i]
		w := core.merge_weight[slot]
		st.merge_ops += 1 // bill extraction/cancellation inspection
		if w == 0 {
			st.merge_cancellations += 1
		} else {
			core.active_mask[core.active_count] = core.merge_key[slot]
			core.active_weight[core.active_count] = w
			core.active_count += 1
		}
	}
	st.merged_nonzero_a = core.active_count
	st.total_build_ops = st.merge_ops
	core.stats = st
	return st
}

// Helper: add delta into spectral open-addressed table, billing every probe and update
spec_table_add :: proc(core: ^Noetica_Core, key: u16, delta: i64, ops: ^i64, overflow: ^bool) {
	slot := hash_mask16(key, SPEC_MASK)
	probed: u32 = 0
	for probed < SPEC_CAP {
		ops^ += 1 // bill hash probe
		probed += 1
		if core.spec_used[slot] == 0 {
			core.spec_used[slot] = 1
			core.spec_key[slot] = key
			core.spec_coeff[slot] = delta
			if core.spec_touched_cnt < SPEC_CAP {
				core.spec_touched[core.spec_touched_cnt] = u16(slot)
				core.spec_touched_cnt += 1
			} else {
				overflow^ = true
			}
			ops^ += 1 // bill insertion
			return
		}
		if core.spec_key[slot] == key {
			core.spec_coeff[slot] += delta
			ops^ += 1 // bill accumulation
			return
		}
		slot = (slot + 1) & SPEC_MASK
	}
	overflow^ = true
}

// Full exact sparse spectral disagreement expansion:
//   D(x) = (H^2 - sum w_r^2) - 2 * sum_{r < r'} w_r * w_{r'} * chi_{m_r ^ m_{r'}}(x)
// Bills H insertions + probes, A(A-1)/2 pair updates + probes, peak live keys BEFORE cancellation,
// and compaction/cancellation scans.
court_build_sparse_spectrum :: proc(core: ^Noetica_Core) -> Build_Stats {
	st := court_merge_masks(core)
	spec_table_clear(core)
	core.term_count = 0
	core.dc_coeff = 0

	h64 := i64(st.orig_h)
	sum_w2: i64 = 0
	for r := u32(0); r < core.active_count; r += 1 {
		w := i64(core.active_weight[r])
		sum_w2 += w * w
		st.pair_ops += 1
	}

	// Insert DC term (mask 0) using ORIGINAL H^2 - sum w_r^2 (NEVER shrunk H!)
	dc_val := h64 * h64 - sum_w2
	spec_table_add(core, 0, dc_val, &st.pair_ops, &st.overflow)

	// Insert all A*(A-1)/2 unordered pairs: delta = -2 * w_r * w_{r'} at key (m_r ^ m_{r'})
	for r := u32(0); r < core.active_count; r += 1 {
		mr := core.active_mask[r]
		wr := i64(core.active_weight[r])
		for rp := r + 1; rp < core.active_count; rp += 1 {
			key := mr ~ core.active_mask[rp]
			wrp := i64(core.active_weight[rp])
			delta := -(wr * wrp) << 1
			spec_table_add(core, key, delta, &st.pair_ops, &st.overflow)
		}
	}

	// Record peak live keys BEFORE cancellation
	st.peak_live_keys_before_cancel = core.spec_touched_cnt

	// Compact surviving nonzero terms; count exact cancellations
	for i := u32(0); i < core.spec_touched_cnt; i += 1 {
		slot := core.spec_touched[i]
		key := core.spec_key[slot]
		coeff := core.spec_coeff[slot]
		st.compact_ops += 1
		if key == 0 {
			core.dc_coeff = coeff
		} else if coeff == 0 {
			st.pair_cancellations += 1
		} else {
			if core.term_count < MAX_TERMS {
				core.term_mask[core.term_count] = key
				core.term_coeff[core.term_count] = coeff
				core.term_count += 1
			} else {
				st.overflow = true
			}
		}
	}

	st.final_non_dc_sparsity_s = core.term_count
	st.total_build_ops = st.merge_ops + st.pair_ops + st.compact_ops
	core.stats = st
	return st
}

// Score a single address x using the compacted sparse spectrum.
// Bills 1 DC init op + 1 op per non-DC term (parity + sign-select + accumulate).
eval_sparse_d :: proc(core: ^Noetica_Core, x: u16, ops: ^i64) -> i64 {
	acc := core.dc_coeff
	ops^ += 1
	for i := u32(0); i < core.term_count; i += 1 {
		if parity16(core.term_mask[i] & x) == 0 {
			acc += core.term_coeff[i]
		} else {
			acc -= core.term_coeff[i]
		}
		ops^ += 1
	}
	return acc
}

// Direct exhaustive scoring from unmerged alive hypotheses (L * H predictions + L finish ops)
eval_direct_lh_d :: proc(core: ^Noetica_Core, x: u16, ops: ^i64) -> i64 {
	n0: i64 = 0
	n1: i64 = 0
	for i := u32(0); i < core.hyp_count; i += 1 {
		if core.hyp_alive[i] == 0 {
			continue
		}
		pred := parity16(core.hyp_mask[i] & x) ~ core.hyp_bias[i]
		if pred == 0 {
			n0 += 1
		} else {
			n1 += 1
		}
		ops^ += 1
	}
	ops^ += 1 // tally finish: 4 * n0 * n1
	return (n0 * n1) << 2
}

// Direct scoring from merged nonzero masks (L * A predictions + L finish ops)
eval_direct_la_d :: proc(core: ^Noetica_Core, x: u16, ops: ^i64) -> i64 {
	a_sum: i64 = 0
	for r := u32(0); r < core.active_count; r += 1 {
		w := i64(core.active_weight[r])
		if parity16(core.active_mask[r] & x) == 0 {
			a_sum += w
		} else {
			a_sum -= w
		}
		ops^ += 1
	}
	ops^ += 1 // finish: H^2 - A(x)^2 using ORIGINAL H
	h64 := i64(core.stats.orig_h)
	return h64 * h64 - a_sum * a_sum
}

// Verify unnormalized Walsh sum: sum_{x=0}^{N-1} D(x) * chi_k(x) == N * c_k (wide i64!)
verify_walsh_coeff_exact :: proc(core: ^Noetica_Core, k: u16, expected_ck: i64) -> bool {
	n_addr := u32(1) << core.dim
	w_sum: i64 = 0
	dummy_ops: i64 = 0
	for x := u32(0); x < n_addr; x += 1 {
		d_val := eval_direct_lh_d(core, u16(x), &dummy_ops)
		if parity16(k & u16(x)) == 0 {
			w_sum += d_val
		} else {
			w_sum -= d_val
		}
	}
	return w_sum == i64(n_addr) * expected_ck
}

// Zero-division exact integer measurement objective from NOETICA-PREFLIGHT-V01.md:
//   score(q) = D(q) - 2 * H * (lambda * C(q) + mu * S_pub(q))
// Keeps abstention (D=0, C=0, S=0 => score=0) explicitly comparable with zero division.
score_integer_objective :: proc(d_val: i64, h: i64, lambda_c: i64, cost: i64, mu_s: i64, public_scar: i64) -> i64 {
	penalty := (h << 1) * (lambda_c * cost + mu_s * public_scar)
	return d_val - penalty
}
