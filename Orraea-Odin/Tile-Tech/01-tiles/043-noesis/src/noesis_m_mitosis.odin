package noesis

import "core:time"

// ============================================================================
// N01 · Certified Latent Populations & Factor-of-2 Distinction
// N02 · Mitosis Partitioners + Exact Branch-and-Bound Oracle
// ============================================================================

Noesis_Mitosis_Item :: struct {
	node_id : i32,
	weight  : i64,
	coset   : i32,
}

Noesis_N01_N02_Report :: struct {
	kerdock_pairs_checked   : u32,
	kerdock_self_ok         : bool,
	kerdock_intra_max       : i64,
	kerdock_cross_max       : i64,
	kerdock_viol            : u32,
	interval_checks         : u32,
	interval_viols          : u32,
	neg_w1_d10_raw_pass     : bool,
	neg_w1_d10_cert_pass    : bool,
	neg_w1_d10_L_act        : i64,
	neg_w1_d10_U_inact      : i64,
	edge_dup_ok             : bool,
	edge_empty_ok           : bool,
	edge_zero_ok            : bool,
	edge_max_ok             : bool,
	edge_bad_coset_ok       : bool,
	edge_bad_gen_ok         : bool,
	edge_overflow_ok        : bool,
	pop10k_global_cert      : u32,
	pop10k_coset_cert_in    : u32,
	pop10k_coset_cert_cross : u32,
	pop10k_raw_dot_only     : u32,
	ce_ffd_pops             : u32,
	ce_bestfit_pops         : u32,
	ce_repair_pops          : u32,
	ce_opt_pops             : u32,
	ce_repair_valid         : bool,
	ce_p1_lhs               : i64,
	ce_p1_rhs               : i64,
	ce_p2_lhs               : i64,
	ce_p2_rhs               : i64,
	rand500_total           : u32,
	rand500_ffd_subopt      : u32,
	rand500_bf_subopt       : u32,
	rand500_rep_subopt      : u32,
	rand500_ffd_tot_pops    : u32,
	rand500_bf_tot_pops     : u32,
	rand500_rep_tot_pops    : u32,
	rand500_opt_tot_pops    : u32,
	coset_mitosis_viols     : u32,
	ns_repair_500           : i64,
	ns_oracle_500           : i64,
}

// Distinct separation predicates (NEVER promote within-coset to cross-coset!)
noe_pred_raw_within_coset :: #force_inline proc "contextless" (w_i, W, W_c: i64) -> bool {
	return (w_i << 4) > (W - W_c) // 16*w_i > W - W_c [RAW DOT ONLY!]
}

noe_pred_cert_within_coset :: #force_inline proc "contextless" (w_i, W, W_c: i64) -> bool {
	return (w_i << 3) > (W - W_c) // 8*w_i > W - W_c [CERTIFIED L_act > U_inact!]
}

noe_pred_cert_cross_coset :: #force_inline proc "contextless" (w_i, W, W_ci, min_Wc_any: i64) -> bool {
	return (w_i << 4) > (W - W_ci) + (W - min_Wc_any) // universal over all admissible cosets
}

noe_pred_global_scalar :: #force_inline proc "contextless" (w_min, W: i64) -> bool {
	return 17 * w_min > (W << 1) // 17*w_min > 2*W
}

noe_pop_valid_global_cert :: proc "contextless" (weights: []i64) -> bool {
	if len(weights) == 0 { return true }
	mn := weights[0]
	s: i64 = 0
	for w in weights {
		if w <= 0 { return false }
		if w < mn { mn = w }
		if s > (i64(1) << 56) - w { return false } // overflow guard
		s += w
	}
	return 17 * mn > (s << 1)
}

// Certified interval check within coset (8*w_i > W - W_c) with strict coset & overflow guards
noe_pop_valid_coset_cert :: proc "contextless" (items: []Noesis_Mitosis_Item, n_cosets: int) -> bool {
	if n_cosets <= 0 || n_cosets > NOESIS_MAX_COSETS { return false }
	if len(items) == 0 { return true }
	Wc: [NOESIS_MAX_COSETS]i64
	W: i64 = 0
	for it in items {
		if it.weight <= 0 { return false }
		if it.coset < 0 || int(it.coset) >= n_cosets { return false }
		if W > (i64(1) << 52) - it.weight { return false }
		Wc[it.coset] += it.weight
		W += it.weight
	}
	for it in items {
		if !noe_pred_cert_within_coset(it.weight, W, Wc[it.coset]) {
			return false
		}
	}
	return true
}

// Strict universal cross-coset check (checks against min Wc across ALL n_cosets, including unused cosets = 0!)
noe_pop_valid_cross_coset_cert :: proc "contextless" (items: []Noesis_Mitosis_Item, n_cosets: int) -> bool {
	if n_cosets <= 0 || n_cosets > NOESIS_MAX_COSETS { return false }
	if len(items) == 0 { return true }
	Wc: [NOESIS_MAX_COSETS]i64
	W: i64 = 0
	for it in items {
		if it.weight <= 0 || it.coset < 0 || int(it.coset) >= n_cosets { return false }
		if W > (i64(1) << 52) - it.weight { return false }
		Wc[it.coset] += it.weight
		W += it.weight
	}
	min_wc := Wc[0]
	for c in 1 ..< n_cosets {
		if Wc[c] < min_wc { min_wc = Wc[c] }
	}
	for it in items {
		if !noe_pred_cert_cross_coset(it.weight, W, Wc[it.coset], min_wc) {
			return false
		}
	}
	return true
}

// Helper: checked aggregation of duplicate atoms, rejecting overflow/invalid coset/gen mismatch
noe_aggregate_pop_checked :: proc "contextless" (
	items: []Noesis_Mitosis_Item, n_cosets: int, expected_gen, actual_gen: u32,
	out_weights: []i64, out_cosets: []i32, out_ids: []i32,
) -> (int, i64, [NOESIS_MAX_COSETS]i64, bool) {
	Wc: [NOESIS_MAX_COSETS]i64
	if expected_gen != actual_gen { return 0, 0, Wc, false }
	if n_cosets <= 0 || n_cosets > NOESIS_MAX_COSETS { return 0, 0, Wc, false }
	n_out := 0
	W: i64 = 0
	for it in items {
		if it.weight < 0 { return 0, 0, Wc, false }
		if it.coset < 0 || int(it.coset) >= n_cosets { return 0, 0, Wc, false }
		if it.weight == 0 { continue }
		if W > (i64(1) << 52) - it.weight { return 0, 0, Wc, false }
		found := -1
		for j in 0 ..< n_out {
			if out_ids[j] == it.node_id {
				if out_cosets[j] != it.coset { return 0, 0, Wc, false }
				found = j
				break
			}
		}
		if found >= 0 {
			out_weights[found] += it.weight
		} else {
			out_ids[n_out] = it.node_id
			out_weights[n_out] = it.weight
			out_cosets[n_out] = it.coset
			n_out += 1
		}
		W += it.weight
		Wc[it.coset] += it.weight
	}
	return n_out, W, Wc, true
}

// ============================================================================
// N02 · Scalar Mitosis Partitioners (fixed-capacity zero-alloc hot buffers)
// ============================================================================

NOE_MAX_BINS  :: 32
NOE_MAX_ITEMS :: 32

Noe_Bins :: struct {
	n_bins : int,
	cnt    : [NOE_MAX_BINS]int,
	vals   : [NOE_MAX_BINS][NOE_MAX_ITEMS]i64,
}

@(private)
noe_bin_valid :: proc "contextless" (b: ^Noe_Bins, bi: int) -> bool {
	if b.cnt[bi] == 0 { return true }
	return noe_pop_valid_global_cert(b.vals[bi][:b.cnt[bi]])
}

@(private)
noe_sort_desc :: proc "contextless" (a: []i64) {
	for i in 1 ..< len(a) {
		k := a[i]
		j := i - 1
		for j >= 0 && a[j] < k {
			a[j + 1] = a[j]
			j -= 1
		}
		a[j + 1] = k
	}
}

noe_mitosis_ffd :: proc "contextless" (weights: []i64, out: ^Noe_Bins) {
	ord: [NOE_MAX_ITEMS]i64
	n := len(weights)
	for i in 0 ..< n { ord[i] = weights[i] }
	noe_sort_desc(ord[:n])
	out^ = {}
	for i in 0 ..< n {
		w := ord[i]
		placed := false
		for bi in 0 ..< out.n_bins {
			c := out.cnt[bi]
			out.vals[bi][c] = w
			out.cnt[bi] = c + 1
			if noe_bin_valid(out, bi) {
				placed = true
				break
			}
			out.cnt[bi] = c
		}
		if !placed {
			bi := out.n_bins
			out.vals[bi][0] = w
			out.cnt[bi] = 1
			out.n_bins += 1
		}
	}
}

noe_mitosis_bestfit :: proc "contextless" (weights: []i64, out: ^Noe_Bins) {
	ord: [NOE_MAX_ITEMS]i64
	n := len(weights)
	for i in 0 ..< n { ord[i] = weights[i] }
	noe_sort_desc(ord[:n])
	out^ = {}
	for i in 0 ..< n {
		w := ord[i]
		best_bi := -1
		best_slack := i64(1) << 60
		for bi in 0 ..< out.n_bins {
			c := out.cnt[bi]
			mn := w
			s := w
			for j in 0 ..< c {
				v := out.vals[bi][j]
				if v < mn { mn = v }
				s += v
			}
			slack := 17 * mn - (s << 1)
			if slack > 0 && slack < best_slack {
				best_slack = slack
				best_bi = bi
			}
		}
		if best_bi >= 0 {
			c := out.cnt[best_bi]
			out.vals[best_bi][c] = w
			out.cnt[best_bi] = c + 1
		} else {
			bi := out.n_bins
			out.vals[bi][0] = w
			out.cnt[bi] = 1
			out.n_bins += 1
		}
	}
}

// Helper: delete element at idx from bin bi, shifting left
@(private)
noe_bin_remove_at :: proc "contextless" (b: ^Noe_Bins, bi, idx: int) -> i64 {
	v := b.vals[bi][idx]
	c := b.cnt[bi]
	for j in idx ..< c - 1 {
		b.vals[bi][j] = b.vals[bi][j + 1]
	}
	b.cnt[bi] = c - 1
	return v
}

@(private)
noe_bin_drop :: proc "contextless" (b: ^Noe_Bins, bi: int) {
	for j in bi ..< b.n_bins - 1 {
		b.cnt[j] = b.cnt[j + 1]
		for k in 0 ..< b.cnt[j] { b.vals[j][k] = b.vals[j + 1][k] }
	}
	b.n_bins -= 1
}

// Bounded Local Repair: FFD + 1-move + 1-1 swap + 2-1 swap bin elimination
noe_mitosis_repair :: proc "contextless" (weights: []i64, out: ^Noe_Bins) {
	noe_mitosis_ffd(weights, out)
	improved := true
	for improved && out.n_bins > 1 {
		improved = false
		t_idx := 0
		for i in 1 ..< out.n_bins {
			if out.cnt[i] < out.cnt[t_idx] { t_idx = i }
		}
		if out.cnt[t_idx] != 1 { break }
		orphan := out.vals[t_idx][0]
		np := out.n_bins

		for b in 0 ..< np {
			if b == t_idx { continue }
			for a in 0 ..< np {
				if a == t_idx || a == b { continue }
				na_arr: [NOE_MAX_ITEMS]i64
				nb_arr: [NOE_MAX_ITEMS]i64
				ca := out.cnt[a]
				cb := out.cnt[b]

				// 1-move: y from b -> a, orphan -> b
				for bi in 0 ..< cb {
					y := out.vals[b][bi]
					na_len := 0; nb_len := 0
					for k in 0 ..< ca { na_arr[na_len] = out.vals[a][k]; na_len += 1 }
					na_arr[na_len] = y; na_len += 1
					for k in 0 ..< cb { if k != bi { nb_arr[nb_len] = out.vals[b][k]; nb_len += 1 } }
					nb_arr[nb_len] = orphan; nb_len += 1
					if noe_pop_valid_global_cert(na_arr[:na_len]) && noe_pop_valid_global_cert(nb_arr[:nb_len]) {
						out.cnt[a] = na_len; for k in 0 ..< na_len { out.vals[a][k] = na_arr[k] }
						out.cnt[b] = nb_len; for k in 0 ..< nb_len { out.vals[b][k] = nb_arr[k] }
						noe_bin_drop(out, t_idx)
						improved = true
						break
					}
				}
				if improved { break }

				// 1-for-1 swap: x from a <-> y from b, orphan -> b
				for ai in 0 ..< ca {
					x := out.vals[a][ai]
					for bi in 0 ..< cb {
						y := out.vals[b][bi]
						na_len := 0; nb_len := 0
						for k in 0 ..< ca { if k != ai { na_arr[na_len] = out.vals[a][k]; na_len += 1 } }
						na_arr[na_len] = y; na_len += 1
						for k in 0 ..< cb { if k != bi { nb_arr[nb_len] = out.vals[b][k]; nb_len += 1 } }
						nb_arr[nb_len] = x; nb_len += 1
						nb_arr[nb_len] = orphan; nb_len += 1
						if noe_pop_valid_global_cert(na_arr[:na_len]) && noe_pop_valid_global_cert(nb_arr[:nb_len]) {
							out.cnt[a] = na_len; for k in 0 ..< na_len { out.vals[a][k] = na_arr[k] }
							out.cnt[b] = nb_len; for k in 0 ..< nb_len { out.vals[b][k] = nb_arr[k] }
							noe_bin_drop(out, t_idx)
							improved = true
							break
						}
					}
					if improved { break }
				}
				if improved { break }

				// 2-for-1 swap: x from a -> b (with orphan), y1,y2 from b -> a
				if cb >= 2 {
					for ai in 0 ..< ca {
						x := out.vals[a][ai]
						for b1 in 0 ..< cb {
							for b2 in b1 + 1 ..< cb {
								na_len := 0; nb_len := 0
								for k in 0 ..< ca { if k != ai { na_arr[na_len] = out.vals[a][k]; na_len += 1 } }
								na_arr[na_len] = out.vals[b][b1]; na_len += 1
								na_arr[na_len] = out.vals[b][b2]; na_len += 1
								for k in 0 ..< cb { if k != b1 && k != b2 { nb_arr[nb_len] = out.vals[b][k]; nb_len += 1 } }
								nb_arr[nb_len] = x; nb_len += 1
								nb_arr[nb_len] = orphan; nb_len += 1
								if noe_pop_valid_global_cert(na_arr[:na_len]) && noe_pop_valid_global_cert(nb_arr[:nb_len]) {
									out.cnt[a] = na_len; for k in 0 ..< na_len { out.vals[a][k] = na_arr[k] }
									out.cnt[b] = nb_len; for k in 0 ..< nb_len { out.vals[b][k] = nb_arr[k] }
									noe_bin_drop(out, t_idx)
									improved = true
									break
								}
							}
							if improved { break }
						}
						if improved { break }
					}
				}
				if improved { break }
			}
			if improved { break }
		}
	}
}

// Exact Branch-and-Bound Oracle for small K (<= 12)
@(private)
noe_bnb_dfs :: proc "contextless" (weights: []i64, rem_mask: u32, cur_bins: int, best: ^int) {
	if cur_bins >= best^ { return }
	if rem_mask == 0 {
		best^ = cur_bins
		return
	}
	// Pick lowest set bit as anchor of next bin
	first := -1
	n := len(weights)
	for i in 0 ..< n {
		if ((rem_mask >> uint(i)) & 1) != 0 { first = i; break }
	}
	rest := rem_mask & ~(u32(1) << uint(first))
	// Enumerate subsets of rest
	sub := rest
	for {
		subset_mask := sub | (u32(1) << uint(first))
		mn := weights[first]
		s: i64 = 0
		for i in 0 ..< n {
			if ((subset_mask >> uint(i)) & 1) != 0 {
				w := weights[i]
				if w < mn { mn = w }
				s += w
			}
		}
		if 17 * mn > (s << 1) {
			noe_bnb_dfs(weights, rem_mask & ~subset_mask, cur_bins + 1, best)
			if best^ == cur_bins + 1 && cur_bins + 1 == 1 { return }
		}
		if sub == 0 { break }
		sub = (sub - 1) & rest
	}
}

noe_mitosis_exact_oracle :: proc "contextless" (weights: []i64) -> int {
	n := len(weights)
	if n == 0 { return 0 }
	best := n
	// Seed upper bound with repair solution!
	rb: Noe_Bins
	noe_mitosis_repair(weights, &rb)
	best = rb.n_bins
	if best <= 1 { return best }
	// Check if 1 bin is possible
	if noe_pop_valid_global_cert(weights) { return 1 }
	all_mask := (u32(1) << uint(n)) - 1
	noe_bnb_dfs(weights, all_mask, 0, &best)
	return best
}

// Coset-Aware Mitosis Partitioner (8*w_i > W - W_c)
Noe_Coset_Bins :: struct {
	n_bins : int,
	cnt    : [NOE_MAX_BINS]int,
	items  : [NOE_MAX_BINS][NOE_MAX_ITEMS]Noesis_Mitosis_Item,
}

noe_mitosis_coset_partition :: proc "contextless" (items: []Noesis_Mitosis_Item, n_cosets: int, out: ^Noe_Coset_Bins) {
	ord: [NOE_MAX_ITEMS]Noesis_Mitosis_Item
	n := len(items)
	for i in 0 ..< n { ord[i] = items[i] }
	// Sort by (coset asc, weight desc)
	for i in 1 ..< n {
		k := ord[i]
		j := i - 1
		for j >= 0 && (ord[j].coset > k.coset || (ord[j].coset == k.coset && ord[j].weight < k.weight)) {
			ord[j + 1] = ord[j]
			j -= 1
		}
		ord[j + 1] = k
	}
	out^ = {}
	for i in 0 ..< n {
		it := ord[i]
		placed := false
		for bi in 0 ..< out.n_bins {
			c := out.cnt[bi]
			out.items[bi][c] = it
			out.cnt[bi] = c + 1
			if noe_pop_valid_coset_cert(out.items[bi][:c + 1], n_cosets) {
				placed = true
				break
			}
			out.cnt[bi] = c
		}
		if !placed {
			bi := out.n_bins
			out.items[bi][0] = it
			out.cnt[bi] = 1
			out.n_bins += 1
		}
	}
}

// ============================================================================
// Complete N01 + N02 Verification & Benchmark Runner
// ============================================================================

noe_run_n01_n02 :: proc() -> (rep: Noesis_N01_N02_Report) {
	kg := noe_kerdock_build_gen()
	// Verify Kerdock correlation identities across 64 atoms (16 per coset) -> 64*63/2 = 2,016 pairs
	N_CW :: 64
	cws: [N_CW]Noesis_Vec1024
	cosets: [N_CW]u32
	for i in 0 ..< N_CW {
		c := u32(i & 3)
		a := u32((i * 23 + 7) & 1023)
		cws[i] = noe_kerdock_codeword(&kg, c, a)
		cosets[i] = c
	}
	rep.kerdock_self_ok = true
	for i in 0 ..< N_CW {
		if noe_cw_dot_cw(&cws[i], &cws[i]) != 1024 {
			rep.kerdock_self_ok = false
			rep.kerdock_viol += 1
		}
		for j in i + 1 ..< N_CW {
			d := noe_cw_dot_cw(&cws[i], &cws[j])
			ad := d if d >= 0 else -d
			rep.kerdock_pairs_checked += 1
			if cosets[i] == cosets[j] {
				if ad > rep.kerdock_intra_max { rep.kerdock_intra_max = ad }
				if ad != 0 { rep.kerdock_viol += 1 }
			} else {
				if ad > rep.kerdock_cross_max { rep.kerdock_cross_max = ad }
				if ad > 32 { rep.kerdock_viol += 1 }
			}
		}
	}

	// Sound interval checks over 200 random weighted populations
	rng: u64 = 12023
	for _ in 0 ..< 200 {
		h: [NOESIS_DIM]i32
		W: i64 = 0
		Wc: [4]i64
		w_of: [N_CW]i64
		k := 2 + int(noe_rng_range(&rng, 10))
		for _ in 0 ..< k {
			idx := int(noe_rng_range(&rng, N_CW))
			w := i64(1 + noe_rng_range(&rng, 10))
			noe_latent_add_cw(&h, &cws[idx], i32(w))
			w_of[idx] += w
			W += w
			Wc[cosets[idx]] += w
		}
		for j in 0 ..< N_CW {
			dj := noe_latent_dot_cw(&h, &cws[j])
			lo, hi := noe_coset_interval_bounds(dj, W, Wc[cosets[j]])
			exact := w_of[j] << 10
			rep.interval_checks += 1
			if exact < lo || exact > hi { rep.interval_viols += 1 }
		}
	}

	// Mandatory negative witness: w_i = 1, W - W_c = 10
	rep.neg_w1_d10_raw_pass = noe_pred_raw_within_coset(1, 11, 1)
	rep.neg_w1_d10_cert_pass = noe_pred_cert_within_coset(1, 11, 1)
	rep.neg_w1_d10_L_act = 1024 - 64 * 10 // 384
	rep.neg_w1_d10_U_inact = 64 * 10      // 640

	// Edge cases: duplicate, empty, zero, max, invalid coset, gen mismatch, overflow
	{
		out_w: [8]i64; out_c: [8]i32; out_id: [8]i32
		dup_in := [3]Noesis_Mitosis_Item{{1, 5, 0}, {1, 7, 0}, {2, 3, 1}}
		nd, Wd, _, okd := noe_aggregate_pop_checked(dup_in[:], 4, 1, 1, out_w[:], out_c[:], out_id[:])
		rep.edge_dup_ok = okd && nd == 2 && Wd == 15 && out_w[0] == 12
		empty_in: [0]Noesis_Mitosis_Item
		ne, We, _, oke := noe_aggregate_pop_checked(empty_in[:], 4, 1, 1, out_w[:], out_c[:], out_id[:])
		rep.edge_empty_ok = oke && ne == 0 && We == 0
		zero_in := [2]Noesis_Mitosis_Item{{1, 0, 0}, {2, 4, 1}}
		nz, Wz, _, okz := noe_aggregate_pop_checked(zero_in[:], 4, 1, 1, out_w[:], out_c[:], out_id[:])
		rep.edge_zero_ok = okz && nz == 1 && Wz == 4
		max_in := [1]Noesis_Mitosis_Item{{1, i64(1) << 50, 0}}
		_, _, _, okm := noe_aggregate_pop_checked(max_in[:], 4, 1, 1, out_w[:], out_c[:], out_id[:])
		rep.edge_max_ok = okm
		badc_in := [1]Noesis_Mitosis_Item{{1, 5, 7}}
		_, _, _, okbc := noe_aggregate_pop_checked(badc_in[:], 4, 1, 1, out_w[:], out_c[:], out_id[:])
		rep.edge_bad_coset_ok = !okbc
		_, _, _, okbg := noe_aggregate_pop_checked(dup_in[:], 4, 1, 2, out_w[:], out_c[:], out_id[:])
		rep.edge_bad_gen_ok = !okbg
		ovf_in := [2]Noesis_Mitosis_Item{{1, i64(1) << 52, 0}, {2, i64(1) << 52, 1}}
		_, _, _, okov := noe_aggregate_pop_checked(ovf_in[:], 4, 1, 1, out_w[:], out_c[:], out_id[:])
		rep.edge_overflow_ok = !okov
	}

	// 10,000 random populations (K=2..24, w=1..20, 4 cosets)
	rng10k: u64 = 12023
	for _ in 0 ..< 10000 {
		k := 2 + int(noe_rng_range(&rng10k, 23))
		ws: [24]i64
		cs: [24]i32
		W: i64 = 0
		wmin: i64 = 1 << 40
		Wc: [4]i64
		for i in 0 ..< k {
			wi := 1 + i64(noe_rng_range(&rng10k, 20))
			ci := i32(noe_rng_range(&rng10k, 4))
			ws[i] = wi; cs[i] = ci; W += wi; Wc[ci] += wi
			if wi < wmin { wmin = wi }
		}
		min_wc := Wc[0]
		for c in 1 ..< 4 { if Wc[c] < min_wc { min_wc = Wc[c] } }
		ok_in := true; ok_cr := true; ok_raw := true
		for i in 0 ..< k {
			if !noe_pred_cert_within_coset(ws[i], W, Wc[cs[i]]) { ok_in = false }
			if !noe_pred_cert_cross_coset(ws[i], W, Wc[cs[i]], min_wc) { ok_cr = false }
			if !noe_pred_raw_within_coset(ws[i], W, Wc[cs[i]]) { ok_raw = false }
		}
		if noe_pred_global_scalar(wmin, W) { rep.pop10k_global_cert += 1 }
		if ok_in { rep.pop10k_coset_cert_in += 1 }
		if ok_cr { rep.pop10k_coset_cert_cross += 1 }
		if ok_raw { rep.pop10k_raw_dot_only += 1 }
	}

	// Mandatory regression fixture: (40, 31, 29, 29, 22, 20, 19, 6, 5)
	ce := [9]i64{40, 31, 29, 29, 22, 20, 19, 6, 5}
	bf_ce, ff_ce, rp_ce: Noe_Bins
	noe_mitosis_ffd(ce[:], &ff_ce)
	noe_mitosis_bestfit(ce[:], &bf_ce)
	noe_mitosis_repair(ce[:], &rp_ce)
	opt_ce := noe_mitosis_exact_oracle(ce[:])
	rep.ce_ffd_pops = u32(ff_ce.n_bins)
	rep.ce_bestfit_pops = u32(bf_ce.n_bins)
	rep.ce_repair_pops = u32(rp_ce.n_bins)
	rep.ce_opt_pops = u32(opt_ce)
	rep.ce_repair_valid = (rp_ce.n_bins == 2)
	for bi in 0 ..< rp_ce.n_bins {
		if !noe_bin_valid(&rp_ce, bi) { rep.ce_repair_valid = false }
	}
	if rp_ce.n_bins == 2 {
		mn0 := rp_ce.vals[0][0]; s0: i64 = 0
		for j in 0 ..< rp_ce.cnt[0] { v := rp_ce.vals[0][j]; if v < mn0 { mn0 = v }; s0 += v }
		mn1 := rp_ce.vals[1][0]; s1: i64 = 0
		for j in 0 ..< rp_ce.cnt[1] { v := rp_ce.vals[1][j]; if v < mn1 { mn1 = v }; s1 += v }
		rep.ce_p1_lhs = 17 * mn0; rep.ce_p1_rhs = s0 << 1
		rep.ce_p2_lhs = 17 * mn1; rep.ce_p2_rhs = s1 << 1
	}

	// 500 random 9-item instances vs exact B&B oracle
	rng500: u64 = 20261223
	arrs: [500][9]i64
	for t in 0 ..< 500 {
		for j in 0 ..< 9 { arrs[t][j] = 1 + i64(noe_rng_range(&rng500, 40)) }
		noe_sort_desc(arrs[t][:])
	}
	opts: [500]int
	t0 := time.tick_now()
	for t in 0 ..< 500 {
		opts[t] = noe_mitosis_exact_oracle(arrs[t][:])
	}
	rep.ns_oracle_500 = time.duration_nanoseconds(time.tick_since(t0))

	t1 := time.tick_now()
	for t in 0 ..< 500 {
		bf, ff, rp: Noe_Bins
		noe_mitosis_ffd(arrs[t][:], &ff)
		noe_mitosis_bestfit(arrs[t][:], &bf)
		noe_mitosis_repair(arrs[t][:], &rp)
		o := opts[t]
		rep.rand500_total += 1
		rep.rand500_ffd_tot_pops += u32(ff.n_bins)
		rep.rand500_bf_tot_pops += u32(bf.n_bins)
		rep.rand500_rep_tot_pops += u32(rp.n_bins)
		rep.rand500_opt_tot_pops += u32(o)
		if ff.n_bins > o { rep.rand500_ffd_subopt += 1 }
		if bf.n_bins > o { rep.rand500_bf_subopt += 1 }
		if rp.n_bins > o { rep.rand500_rep_subopt += 1 }
		for bi in 0 ..< rp.n_bins {
			if !noe_bin_valid(&rp, bi) { rep.coset_mitosis_viols += 1 }
		}
	}
	rep.ns_repair_500 = time.duration_nanoseconds(time.tick_since(t1))

	// Coset-aware mitosis validity checks on 100 random populations
	for _ in 0 ..< 100 {
		its: [16]Noesis_Mitosis_Item
		for j in 0 ..< 16 {
			its[j] = {i32(j), 1 + i64(noe_rng_range(&rng500, 20)), i32(noe_rng_range(&rng500, 4))}
		}
		cb: Noe_Coset_Bins
		noe_mitosis_coset_partition(its[:], 4, &cb)
		for bi in 0 ..< cb.n_bins {
			if !noe_pop_valid_coset_cert(cb.items[bi][:cb.cnt[bi]], 4) {
				rep.coset_mitosis_viols += 1
			}
		}
	}
	return rep
}
