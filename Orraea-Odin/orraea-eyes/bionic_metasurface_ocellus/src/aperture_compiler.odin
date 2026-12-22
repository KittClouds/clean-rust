package bionic_metasurface_ocellus

import "core:math/bits"
import "core:simd"

// ============================================================================
// Blade 1: Demand-Driven Coded Aperture Compiler (Live-Balanced Top-Bottom
// Pairing, Canonical NB2-G1 Set-Cover Compiler, 2-Plane Bit-Sliced Kernel
// with #simd[4]i64 eval, and Multi-Operator Fused Spell Bank).
// Zero floats, zero heap allocations.
// ============================================================================

ternary_row_is_valid :: #force_inline proc "contextless" (r: Ternary_Row, dead_halo: u64) -> bool {
	if (r.pos_mask & r.neg_mask) != 0 {
		return false
	}
	if ((r.pos_mask | r.neg_mask) & dead_halo) != 0 {
		return false
	}
	return true
}

ternary_row_is_fog_balanced :: #force_inline proc "contextless" (r: Ternary_Row) -> bool {
	return (r.pos_mask & r.neg_mask) == 0 && bits.count_ones(r.pos_mask) == bits.count_ones(r.neg_mask)
}

// Fast exact dot product a . x over 2-plane bit-sliced ternary row.
ternary_dot_i64 :: #force_inline proc "contextless" (r: Ternary_Row, x: []i64) -> i64 {
	acc: i64 = 0
	n := min(len(x), MAX_BM_CHANNELS)
	pm := r.pos_mask
	nm := r.neg_mask
	for pm != 0 {
		idx := int(bits.count_trailing_zeros(pm))
		if idx < n {
			acc += x[idx]
		}
		pm &= pm - 1
	}
	for nm != 0 {
		idx := int(bits.count_trailing_zeros(nm))
		if idx < n {
			acc -= x[idx]
		}
		nm &= nm - 1
	}
	return acc
}

// #simd[4]i64 vectorized dot product (Expansion #1): evaluates all N channels
// branchlessly in 4-wide i64 lanes from the 2-plane (pos_mask, neg_mask) representation.
ternary_dot_simd4_i64 :: proc "contextless" (r: Ternary_Row, x: []i64, n_channels: int) -> i64 {
	n := min(n_channels, min(len(x), MAX_BM_CHANNELS))
	acc: #simd[4]i64
	i := 0
	for ; i + 4 <= n; i += 4 {
		xv := #simd[4]i64{x[i], x[i + 1], x[i + 2], x[i + 3]}
		w0 := i64((r.pos_mask >> u64(i)) & 1) - i64((r.neg_mask >> u64(i)) & 1)
		w1 := i64((r.pos_mask >> u64(i + 1)) & 1) - i64((r.neg_mask >> u64(i + 1)) & 1)
		w2 := i64((r.pos_mask >> u64(i + 2)) & 1) - i64((r.neg_mask >> u64(i + 2)) & 1)
		w3 := i64((r.pos_mask >> u64(i + 3)) & 1) - i64((r.neg_mask >> u64(i + 3)) & 1)
		wv := #simd[4]i64{w0, w1, w2, w3}
		acc += xv * wv
	}
	sum := simd.reduce_add_ordered(acc)
	for ; i < n; i += 1 {
		w := i64((r.pos_mask >> u64(i)) & 1) - i64((r.neg_mask >> u64(i)) & 1)
		sum += x[i] * w
	}
	return sum
}

ternary_row_to_dense :: proc "contextless" (r: Ternary_Row, n_channels: int, dst: []i128) {
	n := min(n_channels, min(len(dst), MAX_BM_CHANNELS))
	for j in 0 ..< n {
		if ((r.pos_mask >> u64(j)) & 1) != 0 {
			dst[j] = 1
		} else if ((r.neg_mask >> u64(j)) & 1) != 0 {
			dst[j] = -1
		} else {
			dst[j] = 0
		}
	}
}

// Canonical sign orientation: flips mask or vector so its first nonzero live coordinate is > 0.
canonical_orient_row :: proc "contextless" (r: Ternary_Row, n_channels: int) -> Ternary_Row {
	for j in 0 ..< min(n_channels, MAX_BM_CHANNELS) {
		bit := u64(1) << u64(j)
		if (r.pos_mask & bit) != 0 {
			return r
		}
		if (r.neg_mask & bit) != 0 {
			return Ternary_Row{pos_mask = r.neg_mask, neg_mask = r.pos_mask}
		}
	}
	return r
}

canonical_orient_vec :: proc "contextless" (d: []i64, live_mask: u64, n_channels: int) {
	n := min(n_channels, min(len(d), MAX_BM_CHANNELS))
	flip := false
	for j in 0 ..< n {
		if ((live_mask >> u64(j)) & 1) == 0 {
			continue
		}
		if d[j] > 0 {
			return
		}
		if d[j] < 0 {
			flip = true
			break
		}
	}
	if flip {
		for j in 0 ..< n {
			d[j] = -d[j]
		}
	}
}

// Exact globally optimal balanced ternary mask maximizing a . d_vec subject to
// support <= live_mask and (when require_fog_cancel) popcnt(pos) == popcnt(neg).
// Breaks equal-value ties canonically by channel index (d[idx], idx).
optimal_balanced_ternary_mask :: proc "contextless" (
	d_vec:              []i64,
	live_mask:          u64,
	n_channels:         int,
	require_fog_cancel: bool = true,
) -> (row: Ternary_Row, max_sep: i64) {
	n := min(n_channels, min(len(d_vec), MAX_BM_CHANNELS))
	if !require_fog_cancel {
		for j in 0 ..< n {
			if ((live_mask >> u64(j)) & 1) == 0 {
				continue
			}
			bit := u64(1) << u64(j)
			if d_vec[j] > 0 {
				row.pos_mask |= bit
				max_sep += d_vec[j]
			} else if d_vec[j] < 0 {
				row.neg_mask |= bit
				max_sep -= d_vec[j]
			}
		}
		return row, max_sep
	}

	// Gather live channel indices and insertion-sort by (d_vec[idx], idx).
	live: [MAX_BM_CHANNELS]int
	lc := 0
	for j in 0 ..< n {
		if ((live_mask >> u64(j)) & 1) != 0 {
			live[lc] = j
			lc += 1
		}
	}
	for i := 1; i < lc; i += 1 {
		key := live[i]
		kv := d_vec[key]
		pos := i - 1
		for pos >= 0 {
			pv := d_vec[live[pos]]
			if pv > kv || (pv == kv && live[pos] > key) {
				live[pos + 1] = live[pos]
				pos -= 1
			} else {
				break
			}
		}
		live[pos + 1] = key
	}

	lo := 0
	hi := lc - 1
	for lo < hi {
		v_lo := d_vec[live[lo]]
		v_hi := d_vec[live[hi]]
		if v_hi > v_lo {
			row.pos_mask |= u64(1) << u64(live[hi])
			row.neg_mask |= u64(1) << u64(live[lo])
			max_sep += v_hi - v_lo
			lo += 1
			hi -= 1
		} else {
			break
		}
	}
	return row, max_sep
}

// Canonical lexicographic ordering of two Ternary_Row masks for NB2-G1 tie-breaking.
@(private)
ternary_row_gt :: proc "contextless" (a, b: Ternary_Row, n_channels: int) -> bool {
	n := min(n_channels, MAX_BM_CHANNELS)
	for j in 0 ..< n {
		bit := u64(1) << u64(j)
		va := i8(1) if (a.pos_mask & bit) != 0 else (i8(-1) if (a.neg_mask & bit) != 0 else i8(0))
		vb := i8(1) if (b.pos_mask & bit) != 0 else (i8(-1) if (b.neg_mask & bit) != 0 else i8(0))
		if va != vb {
			return va > vb
		}
	}
	return false
}

// Canonical NB2-G1 & arrival-order invariant demand-driven aperture compiler.
// Evaluates ALL unresolved consequence pairs (zero rem[:24] windowing!).
compile_aperture_canonical :: proc "contextless" (
	h_vecs:             [][MAX_BM_CHANNELS]i64,
	classes:            []u32,
	n_channels:         int,
	dead_halo:          u64,
	delta_req:          i64,
	require_fog_cancel: bool = true,
	dead_raw:           u64 = 0,
	max_rows:           int = MAX_BM_ROWS,
) -> Compiled_Aperture {
	out := Compiled_Aperture{
		status     = .Invalid_Input,
		n_channels = u8(n_channels),
		fog_cancel = require_fog_cancel,
		dead_raw   = dead_raw,
		dead_halo  = dead_halo,
	}
	m := len(h_vecs)
	if m == 0 || m > MAX_BM_HYPS || len(classes) < m || n_channels <= 0 || n_channels > MAX_BM_CHANNELS || delta_req <= 0 {
		return out
	}
	all_mask := ~u64(0)
	if n_channels < 64 {
		all_mask = (u64(1) << u64(n_channels)) - 1
	}
	live_mask := all_mask & ~dead_halo
	out.live_mask = live_mask

	MAX_PAIRS :: (MAX_BM_HYPS * (MAX_BM_HYPS - 1)) / 2
	pair_d:      [MAX_PAIRS][MAX_BM_CHANNELS]i64
	pair_active: [MAX_PAIRS]bool
	pair_a:      [MAX_PAIRS]u8
	pair_b:      [MAX_PAIRS]u8
	n_pairs := 0

	// Build canonically oriented difference vectors for all consequence-bearing pairs.
	for i in 0 ..< m {
		for j := i + 1; j < m; j += 1 {
			if classes[i] == classes[j] {
				continue
			}
			for c in 0 ..< n_channels {
				pair_d[n_pairs][c] = h_vecs[i][c] - h_vecs[j][c]
			}
			canonical_orient_vec(pair_d[n_pairs][:], live_mask, n_channels)
			_, ms := optimal_balanced_ternary_mask(pair_d[n_pairs][:], live_mask, n_channels, require_fog_cancel)
			if ms < delta_req {
				out.status = .Aperture_Infeasible_Dead_Blindspot
				out.fail_pair_a = u8(i)
				out.fail_pair_b = u8(j)
				out.max_sep = ms
				return out
			}
			pair_active[n_pairs] = true
			pair_a[n_pairs] = u8(i)
			pair_b[n_pairs] = u8(j)
			n_pairs += 1
		}
	}

	rem_count := n_pairs
	row_cap := min(max_rows, MAX_BM_ROWS)
	for rem_count > 0 {
		if int(out.n_rows) >= row_cap {
			out.status = .Capacity_Exceeded
			return out
		}
		// Build deduplicated candidate pool across ALL remaining unresolved pairs.
		cands: [MAX_PAIRS]Ternary_Row
		n_cands := 0
		for p in 0 ..< n_pairs {
			if !pair_active[p] {
				continue
			}
			cm, _ := optimal_balanced_ternary_mask(pair_d[p][:], live_mask, n_channels, require_fog_cancel)
			cm = canonical_orient_row(cm, n_channels)
			dup := false
			for ci in 0 ..< n_cands {
				if cands[ci].pos_mask == cm.pos_mask && cands[ci].neg_mask == cm.neg_mask {
					dup = true
					break
				}
			}
			if !dup {
				cands[n_cands] = cm
				n_cands += 1
			}
		}

		// Score every candidate purely canonically: (cov, min_m, sum_m, canonical_mask).
		best_cov := -1
		best_min_m: i64 = -1
		best_sum_m: i64 = -1
		best_mask: Ternary_Row
		for ci in 0 ..< n_cands {
			cand := cands[ci]
			cov := 0
			min_m := max(i64)
			sum_m: i64 = 0
			for p in 0 ..< n_pairs {
				if !pair_active[p] {
					continue
				}
				mv := ternary_dot_i64(cand, pair_d[p][:n_channels])
				if mv < 0 {
					mv = -mv
				}
				if mv >= delta_req {
					cov += 1
					if mv < min_m {
						min_m = mv
					}
					sum_m += mv
				}
			}
			better := false
			if cov > best_cov {
				better = true
			} else if cov == best_cov {
				if min_m > best_min_m {
					better = true
				} else if min_m == best_min_m {
					if sum_m > best_sum_m {
						better = true
					} else if sum_m == best_sum_m && ternary_row_gt(cand, best_mask, n_channels) {
						better = true
					}
				}
			}
			if better {
				best_cov = cov
				best_min_m = min_m
				best_sum_m = sum_m
				best_mask = cand
			}
		}
		if best_cov <= 0 {
			out.status = .Aperture_Infeasible_Dead_Blindspot
			return out
		}
		out.rows[out.n_rows] = best_mask
		out.n_rows += 1
		for p in 0 ..< n_pairs {
			if !pair_active[p] {
				continue
			}
			mv := ternary_dot_i64(best_mask, pair_d[p][:n_channels])
			if mv < 0 {
				mv = -mv
			}
			if mv >= delta_req {
				pair_active[p] = false
				rem_count -= 1
			}
		}
	}
	out.status = .Compiled
	return out
}

// ── Expansion #2: Multi-Operator Fused Spell Bank ─────────────────────────────

@(private)
finalize_fused_spell :: proc "contextless" (s: ^Fused_Spell_Row, n_channels: int, dead_halo: u64) -> bool {
	s.n_channels = u8(n_channels)
	sum: i64 = 0
	for j in 0 ..< min(n_channels, MAX_BM_CHANNELS) {
		if s.weights[j] != 0 && ((dead_halo >> u64(j)) & 1) != 0 {
			s.fog_safe = false
			return false
		}
		sum += s.weights[j]
	}
	s.weight_sum = sum
	s.fog_safe = (sum == 0)
	return s.fog_safe
}

// 1-shot fused LeGall 5/3 integer lifting detail row: [-1, +2, -1] centered at `center`.
make_fused_wavelet_53_spell :: proc "contextless" (n_channels, center: int, dead_halo: u64 = 0) -> (Fused_Spell_Row, bool) {
	s: Fused_Spell_Row
	if n_channels < 3 || n_channels > MAX_BM_CHANNELS || center <= 0 || center >= n_channels - 1 {
		return s, false
	}
	s.weights[center - 1] = -1
	s.weights[center] = 2
	s.weights[center + 1] = -1
	return s, finalize_fused_spell(&s, n_channels, dead_halo)
}

// 2D discrete 5-point Laplacian stencil [0,-1,0; -1,+4,-1; 0,-1,0] over row-major width x height <= 64.
make_fused_laplacian2d_spell :: proc "contextless" (width, height, cx, cy: int, dead_halo: u64 = 0) -> (Fused_Spell_Row, bool) {
	s: Fused_Spell_Row
	n := width * height
	if width < 3 || height < 3 || n > MAX_BM_CHANNELS || cx <= 0 || cx >= width - 1 || cy <= 0 || cy >= height - 1 {
		return s, false
	}
	idx := cy * width + cx
	s.weights[idx] = 4
	s.weights[idx - 1] = -1
	s.weights[idx + 1] = -1
	s.weights[idx - width] = -1
	s.weights[idx + width] = -1
	return s, finalize_fused_spell(&s, n, dead_halo)
}

// Signed Haar contrast dipole [+1, +1, -1, -1] starting at `start`.
make_fused_haar_spell :: proc "contextless" (n_channels, start: int, dead_halo: u64 = 0) -> (Fused_Spell_Row, bool) {
	s: Fused_Spell_Row
	if n_channels < 4 || n_channels > MAX_BM_CHANNELS || start < 0 || start + 4 > n_channels {
		return s, false
	}
	s.weights[start] = 1
	s.weights[start + 1] = 1
	s.weights[start + 2] = -1
	s.weights[start + 3] = -1
	return s, finalize_fused_spell(&s, n_channels, dead_halo)
}

eval_fused_spell :: proc "contextless" (s: ^Fused_Spell_Row, x: []i64) -> i64 {
	acc: i64 = 0
	n := min(int(s.n_channels), min(len(x), MAX_BM_CHANNELS))
	for j in 0 ..< n {
		acc += s.weights[j] * x[j]
	}
	return acc
}
