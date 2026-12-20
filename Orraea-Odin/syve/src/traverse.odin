package syve

import "base:intrinsics"
import "core:slice"

workspace_init :: proc(num_docs: u32, max_k: int = 1024) -> Scorer_Workspace {
	n := max(1, int(num_docs))
	return Scorer_Workspace{
		acc_score   = make([]f32, n),
		acc_stamp   = make([]u32, n),
		acc_touched = make([dynamic]u32, 0, min(n, 4096)),
		cur_stamp   = 1,
		heap        = make([dynamic]Scored_Hit, 0, max(64, max_k + 8)),
	}
}

workspace_destroy :: proc(ws: ^Scorer_Workspace) {
	if ws == nil do return
	delete(ws.acc_score)
	delete(ws.acc_stamp)
	delete(ws.acc_touched)
	delete(ws.heap)
	ws^ = {}
}

workspace_ensure_docs :: proc(ws: ^Scorer_Workspace, num_docs: u32) {
	n := max(1, int(num_docs))
	if len(ws.acc_score) < n {
		delete(ws.acc_score)
		delete(ws.acc_stamp)
		ws.acc_score = make([]f32, n)
		ws.acc_stamp = make([]u32, n)
		ws.cur_stamp = 1
	}
}

// Min-heap maintenance (worst item at index 0: lowest order_key, tie -> larger ext_doc_id).
@(private)
heap_worst_is_a :: #force_inline proc "contextless" (a, b: Scored_Hit) -> bool {
	return hit_beats(b, a)
}

@(private)
heap_push_topk :: proc(ws: ^Scorer_Workspace, hit: Scored_Hit, k: int) -> (theta: f32, has_theta: bool) {
	h := &ws.heap
	if len(h^) < k {
		append(h, hit)
		ci := len(h^) - 1
		for ci > 0 {
			pi := (ci - 1) >> 1
			if heap_worst_is_a(h^[ci], h^[pi]) {
				h^[ci], h^[pi] = h^[pi], h^[ci]
				ci = pi
			} else {
				break
			}
		}
	} else if len(h^) > 0 && hit_beats(hit, h^[0]) {
		h^[0] = hit
		pi := 0
		n := len(h^)
		for {
			l := pi * 2 + 1
			r := l + 1
			if l >= n do break
			best := l
			if r < n && heap_worst_is_a(h^[r], h^[l]) {
				best = r
			}
			if heap_worst_is_a(h^[best], h^[pi]) {
				h^[pi], h^[best] = h^[best], h^[pi]
				pi = best
			} else {
				break
			}
		}
	}

	if len(h^) >= k {
		return h^[0].score, true
	}
	return -max(f32), false
}

@(private)
finalize_heap :: proc(ws: ^Scorer_Workspace, out: ^[dynamic]Scored_Hit) {
	clear(out)
	for h in ws.heap {
		append(out, h)
	}
	slice.sort_by(out^[:], proc(a, b: Scored_Hit) -> bool {
		return hit_beats(a, b)
	})
}

// ── Exhaustive TAAT Oracle (100% Exact) ──────────────────────────────────────

@(private)
search_exhaustive_taat :: proc(
	idx:            ^Syve_Index,
	ws:             ^Scorer_Workspace,
	qterms:         []Query_Term,
	query_acl_mask: u64,
	k:              int,
	scorer:         Scorer_Kind,
	sum_q_weight:   f32,
	out:            ^[dynamic]Scored_Hit,
	stats:          ^Search_Stats,
) {
	clear(&ws.acc_touched)
	clear(&ws.heap)
	ws.cur_stamp += 1
	if ws.cur_stamp == 0 {
		for i in 0 ..< len(ws.acc_stamp) do ws.acc_stamp[i] = 0
		ws.cur_stamp = 1
	}
	stamp := ws.cur_stamp

	prior_coeff := scorer_prior_scale(idx, scorer) * sum_q_weight
	need_ib  := scorer != .MLM_QLD_Bits
	need_mlm := scorer == .MLM_QLD_Bits || scorer == .LXQ_Plus || scorer == .BXQ_Plus || scorer == .O_LXQ_Plus || scorer == .ZF_BXQ_Plus

	for qt in qterms {
		tm := &idx.terms[qt.term_id]
		if tm.block_count == 0 do continue
		end_blk := tm.first_block + tm.block_count
		stats.blocks_total += u64(tm.block_count)
		small_y_only := tm.ln_1p_rho < ZFSPL_Y_SPLICE

		for bi in tm.first_block ..< end_blk {
			hdr := &idx.blocks[bi]
			if (hdr.block_acl_mask_or & query_acl_mask) == 0 {
				stats.blocks_acl_skipped += 1
				continue
			}

			n := decode_posting_block(idx.arena, hdr, &ws.decode_docs, &ws.decode_tfs)
			stats.blocks_decoded += 1
			am := hdr.active_fields_mask

			slot := 0
			if scorer != .DPH_F {
				for slot + 8 <= n {
					d_arr: [8]u32
					for k_i in 0 ..< 8 {
						d_arr[k_i] = ws.decode_docs[slot + k_i]
					}
					v_tib, v_tmlm, any_auth := gather_8_t_ib_and_mlm(idx, d_arr, &ws.decode_tfs, slot, am, query_acl_mask, need_ib, need_mlm)
					if !any_auth {
						stats.docs_acl_rejected += 8
						slot += 8
						continue
					}
					gains := score_8_lanes(idx, d_arr, v_tib, v_tmlm, tm, scorer, small_y_only)
					for k_i in 0 ..< 8 {
						d := d_arr[k_i]
						dh := &idx.docs_hot[d]
						if (dh.acl_mask & query_acl_mask) == 0 {
							stats.docs_acl_rejected += 1
							continue
						}
						gain := qt.q_weight * gains[k_i]
						if ws.acc_stamp[d] != stamp {
							ws.acc_stamp[d] = stamp
							ws.acc_score[d] = prior_coeff * dh.log2_beta + gain
							append(&ws.acc_touched, d)
						} else {
							ws.acc_score[d] += gain
						}
						stats.docs_scored += 1
					}
					slot += 8
				}
			}

			for slot < n {
				d := ws.decode_docs[slot]
				dh := &idx.docs_hot[d]
				if (dh.acl_mask & query_acl_mask) == 0 {
					stats.docs_acl_rejected += 1
					slot += 1
					continue
				}
				gain := qt.q_weight * score_posting(idx, d, &ws.decode_tfs, slot, am, tm, scorer)
				if ws.acc_stamp[d] != stamp {
					ws.acc_stamp[d] = stamp
					ws.acc_score[d] = prior_coeff * dh.log2_beta + gain
					append(&ws.acc_touched, d)
				} else {
					ws.acc_score[d] += gain
				}
				stats.docs_scored += 1
				slot += 1
			}
		}
	}

	for d in ws.acc_touched {
		s := ws.acc_score[d]
		hit := Scored_Hit{
			doc_id    = idx.docs_hot[d].ext_doc_id,
			score     = s,
			order_key = score_order_key(s),
		}
		_, _ = heap_push_topk(ws, hit, k)
	}
	finalize_heap(ws, out)
}

// ── Shared Block Cursor Seek for BMW & BMM (Zero Allocations) ────────────────

@(private)
cursor_seek_ge :: proc(
	c:              ^BM_Cursor_State,
	idx:            ^Syve_Index,
	target_doc:     u32,
	query_acl_mask: u64,
	stats:          ^Search_Stats,
) {
	if c.exhausted do return

	if c.blk_decoded {
		if target_doc <= idx.blocks[c.cur_blk].max_doc_id {
			pos, _ := find_doc_in_decoded(c.docs[:c.doc_cnt], c.doc_pos, c.doc_cnt, target_doc)
			if pos < c.doc_cnt {
				c.doc_pos = pos
				c.cur_doc = c.docs[pos]
				return
			}
		}
		c.cur_blk += 1
		c.blk_decoded = false
	}

	for c.cur_blk < c.end_blk {
		hdr := &idx.blocks[c.cur_blk]
		if hdr.max_doc_id < target_doc {
			stats.blocks_bound_skipped += 1
			c.cur_blk += 1
			continue
		}
		if (hdr.block_acl_mask_or & query_acl_mask) == 0 {
			stats.blocks_acl_skipped += 1
			c.cur_blk += 1
			continue
		}

		n := decode_posting_block(idx.arena, hdr, &c.docs, &c.tfs)
		stats.blocks_decoded += 1
		c.blk_decoded = true
		c.doc_cnt = n
		pos, _ := find_doc_in_decoded(c.docs[:n], 0, n, target_doc)
		if pos < n {
			c.doc_pos = pos
			c.cur_doc = c.docs[pos]
			return
		}
		c.cur_blk += 1
		c.blk_decoded = false
	}

	c.exhausted = true
	c.cur_doc = max(u32)
}

@(private)
shallow_block_for_doc :: #force_inline proc "contextless" (
	idx:            ^Syve_Index,
	c:              ^BM_Cursor_State,
	target_doc:     u32,
	query_acl_mask: u64,
) -> (blk: u32, ok: bool) {
	blk = c.cur_blk
	for blk < c.end_blk {
		hdr := &idx.blocks[blk]
		if hdr.max_doc_id < target_doc || (hdr.block_acl_mask_or & query_acl_mask) == 0 {
			blk += 1
			continue
		}
		return blk, true
	}
	return c.end_blk, false
}

// ── Block-Max WAND with Negative-Prior Skip Horizon & Strict '<' ─────────────

@(private)
search_bmw :: proc(
	idx:            ^Syve_Index,
	ws:             ^Scorer_Workspace,
	qterms:         []Query_Term,
	query_acl_mask: u64,
	k:              int,
	scorer:         Scorer_Kind,
	sum_q_weight:   f32,
	out:            ^[dynamic]Scored_Hit,
	stats:          ^Search_Stats,
) {
	clear(&ws.heap)
	m := 0
	for qt, qi in qterms {
		tm := idx.terms[qt.term_id]
		if tm.block_count == 0 do continue
		stats.blocks_total += u64(tm.block_count)
		c := &ws.bm_cursors[m]
		c^ = BM_Cursor_State{
			term_idx = qi,
			q_weight = qt.q_weight,
			meta     = tm,
			cur_blk  = tm.first_block,
			end_blk  = tm.first_block + tm.block_count,
		}
		cursor_seek_ge(c, idx, 0, query_acl_mask, stats)
		if !c.exhausted {
			ws.bm_order[m] = u8(m)
			m += 1
		}
	}
	if m == 0 {
		clear(out)
		return
	}

	sort_order :: proc "contextless" (cursors: ^[MAX_QUERY_TERMS]BM_Cursor_State, order: []u8, n: int) {
		for i in 1 ..< n {
			key := order[i]
			kd := cursors[key].cur_doc
			j := i - 1
			for j >= 0 && cursors[order[j]].cur_doc > kd {
				order[j + 1] = order[j]
				j -= 1
			}
			order[j + 1] = key
		}
	}

	prior_coeff := next_toward_zero_ulps_f32(scorer_prior_scale(idx, scorer) * sum_q_weight, 2)
	exact_prior := scorer_prior_scale(idx, scorer) * sum_q_weight
	theta: f32 = -max(f32)
	has_theta := false

	for m > 0 {
		sort_order(&ws.bm_cursors, ws.bm_order[:], m)

		// Find global WAND pivot p (when !has_theta, threshold is -inf so smallest cur_doc[0] is ALWAYS pivot p=0!)
		ub_global: f32 = 0.0
		p := 0
		if has_theta {
			p = -1
			for i in 0 ..< m {
				ci := &ws.bm_cursors[ws.bm_order[i]]
				ub_global = next_up_ulps_f32(ub_global + next_up_ulps_f32(ci.q_weight * ci.meta.max_impact, 2), 1)
				if !(ub_global < theta) { // >= theta (strict '<' skip rule!)
					p = i
					break
				}
			}
			if p < 0 {
				// Global UB across ALL remaining terms < theta -> done!
				stats.blocks_bound_skipped += 1
				break
			}
		}

		d_p := ws.bm_cursors[ws.bm_order[p]].cur_doc
		for p + 1 < m && ws.bm_cursors[ws.bm_order[p + 1]].cur_doc == d_p {
			p += 1
		}

		// Shallow block-max bound check over 0..=p with exact negative-prior skip horizon
		if has_theta {
			ub_blk: f32 = 0.0
			skip_ceil := ws.bm_cursors[ws.bm_order[p + 1]].cur_doc - 1 if p + 1 < m else max(u32)
			max_neg_p: f32 = -max(f32)
			any_neg := false

			for i in 0 ..< p + 1 {
				ci := &ws.bm_cursors[ws.bm_order[i]]
				blk, bok := shallow_block_for_doc(idx, ci, d_p, query_acl_mask)
				if !bok do continue
				hdr := &idx.blocks[blk]
				if d_p < hdr.min_doc_id {
					if hdr.min_doc_id - 1 < skip_ceil {
						skip_ceil = hdr.min_doc_id - 1
					}
				} else {
					ub_blk = next_up_ulps_f32(ub_blk + next_up_ulps_f32(ci.q_weight * hdr.block_max_gain, 2), 1)
					if hdr.max_doc_id < skip_ceil {
						skip_ceil = hdr.max_doc_id
					}
					if !any_neg || hdr.bmax_neg_prior > max_neg_p {
						max_neg_p = hdr.bmax_neg_prior
						any_neg = true
					}
				}
			}
			if prior_coeff > 0 && any_neg {
				ub_blk = next_up_ulps_f32(ub_blk + prior_coeff * max_neg_p, 1)
			}

			if ub_blk < theta {
				stats.blocks_bound_skipped += 1
				if skip_ceil == max(u32) {
					break
				}
				next_t := skip_ceil + 1
				w := 0
				for i in 0 ..< m {
					oi := ws.bm_order[i]
					ci := &ws.bm_cursors[oi]
					if i <= p && ci.cur_doc < next_t {
						cursor_seek_ge(ci, idx, next_t, query_acl_mask, stats)
					}
					if !ci.exhausted {
						ws.bm_order[w] = oi
						w += 1
					}
				}
				m = w
				continue
			}
		}

		// Pivot alignment check
		if ws.bm_cursors[ws.bm_order[0]].cur_doc == d_p {
			dh := &idx.docs_hot[d_p]
			if (dh.acl_mask & query_acl_mask) == 0 {
				stats.docs_acl_rejected += 1
			} else {
				t_gains: [MAX_QUERY_TERMS]f32
				for i in 0 ..= p {
					ci := &ws.bm_cursors[ws.bm_order[i]]
					am := idx.blocks[ci.cur_blk].active_fields_mask
					t_gains[ci.term_idx] = ci.q_weight * score_posting(idx, d_p, &ci.tfs, ci.doc_pos, am, &ci.meta, scorer)
				}
				score := exact_prior * dh.log2_beta
				for ti in 0 ..< len(qterms) {
					score += t_gains[ti]
				}
				stats.docs_scored += 1
				hit := Scored_Hit{doc_id = dh.ext_doc_id, score = score, order_key = score_order_key(score)}
				theta, has_theta = heap_push_topk(ws, hit, k)
			}

			if d_p == max(u32) do break
			next_d := d_p + 1
			w := 0
			for i in 0 ..< m {
				oi := ws.bm_order[i]
				ci := &ws.bm_cursors[oi]
				if i <= p {
					cursor_seek_ge(ci, idx, next_d, query_acl_mask, stats)
				}
				if !ci.exhausted {
					ws.bm_order[w] = oi
					w += 1
				}
			}
			m = w
		} else {
			// Advance misaligned cursor 0 directly to d_p
			oi0 := ws.bm_order[0]
			c0 := &ws.bm_cursors[oi0]
			cursor_seek_ge(c0, idx, d_p, query_acl_mask, stats)
			if c0.exhausted {
				ws.bm_order[0] = ws.bm_order[m - 1]
				m -= 1
			}
		}
	}

	finalize_heap(ws, out)
}

// ── Block-Max MaxScore with Exact Single-Doc Prior & Strict '<' ──────────────

@(private)
search_bmm :: proc(
	idx:            ^Syve_Index,
	ws:             ^Scorer_Workspace,
	qterms:         []Query_Term,
	query_acl_mask: u64,
	k:              int,
	scorer:         Scorer_Kind,
	sum_q_weight:   f32,
	out:            ^[dynamic]Scored_Hit,
	stats:          ^Search_Stats,
) {
	clear(&ws.heap)
	m := 0
	for qt, qi in qterms {
		tm := idx.terms[qt.term_id]
		if tm.block_count == 0 do continue
		stats.blocks_total += u64(tm.block_count)
		c := &ws.bm_cursors[m]
		c^ = BM_Cursor_State{
			term_idx = qi,
			q_weight = qt.q_weight,
			meta     = tm,
			cur_blk  = tm.first_block,
			end_blk  = tm.first_block + tm.block_count,
		}
		cursor_seek_ge(c, idx, 0, query_acl_mask, stats)
		if !c.exhausted {
			ws.bm_order[m] = u8(m)
			m += 1
		}
	}
	if m == 0 {
		clear(out)
		return
	}

	// Sort query cursors ascending by U_t = q_t * Term_Meta.max_impact
	for i in 1 ..< m {
		key := ws.bm_order[i]
		ci := &ws.bm_cursors[key]
		ku := next_up_ulps_f32(ci.q_weight * ci.meta.max_impact, 2)
		j := i - 1
		for j >= 0 {
			cj := &ws.bm_cursors[ws.bm_order[j]]
			ju := next_up_ulps_f32(cj.q_weight * cj.meta.max_impact, 2)
			if ju > ku {
				ws.bm_order[j + 1] = ws.bm_order[j]
				j -= 1
			} else {
				break
			}
		}
		ws.bm_order[j + 1] = key
	}

	// Prefix cumulative UBs with +2 ULP conservative rounding
	acc_ub: f32 = 0.0
	for i in 0 ..< m {
		ci := &ws.bm_cursors[ws.bm_order[i]]
		ut := next_up_ulps_f32(ci.q_weight * ci.meta.max_impact, 2)
		acc_ub = next_up_ulps_f32(acc_ub + ut, 2)
		ws.bmm_rem_ub[i] = acc_ub
	}

	exact_prior := scorer_prior_scale(idx, scorer) * sum_q_weight
	theta: f32 = -max(f32)
	has_theta := false
	first_ess := 0

	recompute_ess :: proc "contextless" (rem_ub: []f32, m: int, theta: f32, has_theta: bool) -> int {
		if !has_theta do return 0
		for i in 0 ..< m {
			if !(rem_ub[i] < theta) {
				return i
			}
		}
		return m
	}

	for first_ess < m {
		// Pick minimum doc_id across all essential cursors first_ess ..< m
		d_star := max(u32)
		for i in first_ess ..< m {
			ci := &ws.bm_cursors[ws.bm_order[i]]
			if !ci.exhausted && ci.cur_doc < d_star {
				d_star = ci.cur_doc
			}
		}
		if d_star == max(u32) do break

		dh := &idx.docs_hot[d_star]
		if (dh.acl_mask & query_acl_mask) == 0 {
			stats.docs_acl_rejected += 1
			if d_star == max(u32) do break
			nxt := d_star + 1
			for i in first_ess ..< m {
				ci := &ws.bm_cursors[ws.bm_order[i]]
				if !ci.exhausted && ci.cur_doc == d_star {
					cursor_seek_ge(ci, idx, nxt, query_acl_mask, stats)
				}
			}
			continue
		}

		// Seed score with EXACT single-doc prior (already in L1 from acl_mask!) + all aligned essential terms
		t_gains: [MAX_QUERY_TERMS]f32
		acc := exact_prior * dh.log2_beta
		nxt := d_star + 1 if d_star < max(u32) else max(u32)
		for i in first_ess ..< m {
			ci := &ws.bm_cursors[ws.bm_order[i]]
			if !ci.exhausted && ci.cur_doc == d_star {
				am := idx.blocks[ci.cur_blk].active_fields_mask
				g := ci.q_weight * score_posting(idx, d_star, &ci.tfs, ci.doc_pos, am, &ci.meta, scorer)
				t_gains[ci.term_idx] = g
				acc += g
				if d_star < max(u32) {
					cursor_seek_ge(ci, idx, nxt, query_acl_mask, stats)
				} else {
					ci.exhausted = true
				}
			}
		}

		// Probe non-essential prefix descending with shallow block-max & remaining-UB short-circuits
		pruned := false
		if has_theta && first_ess > 0 {
			if next_up_ulps_f32(acc + ws.bmm_rem_ub[first_ess - 1], 2) < theta {
				stats.blocks_bound_skipped += 1
				pruned = true
			}
		}

		if !pruned && first_ess > 0 {
			for i := first_ess - 1; i >= 0; i -= 1 {
				rem_prev := ws.bmm_rem_ub[i - 1] if i > 0 else f32(0.0)
				ci := &ws.bm_cursors[ws.bm_order[i]]
				if ci.exhausted {
					if has_theta && next_up_ulps_f32(acc + rem_prev, 2) < theta {
						stats.blocks_bound_skipped += 1
						pruned = true
						break
					}
					continue
				}

				if has_theta {
					blk, bok := shallow_block_for_doc(idx, ci, d_star, query_acl_mask)
					if !bok {
						if next_up_ulps_f32(acc + rem_prev, 2) < theta {
							stats.blocks_bound_skipped += 1
							pruned = true
							break
						}
						continue
					}
					hdr := &idx.blocks[blk]
					if d_star < hdr.min_doc_id {
						if next_up_ulps_f32(acc + rem_prev, 2) < theta {
							stats.blocks_bound_skipped += 1
							pruned = true
							break
						}
						continue
					}
					blk_ub := next_up_ulps_f32(ci.q_weight * hdr.block_max_gain, 2)
					if next_up_ulps_f32(acc + blk_ub + rem_prev, 2) < theta {
						stats.blocks_bound_skipped += 1
						pruned = true
						break
					}
				}

				cursor_seek_ge(ci, idx, d_star, query_acl_mask, stats)
				if !ci.exhausted && ci.cur_doc == d_star {
					am := idx.blocks[ci.cur_blk].active_fields_mask
					g := ci.q_weight * score_posting(idx, d_star, &ci.tfs, ci.doc_pos, am, &ci.meta, scorer)
					t_gains[ci.term_idx] = g
					acc += g
				}
				if has_theta && next_up_ulps_f32(acc + rem_prev, 2) < theta {
					stats.blocks_bound_skipped += 1
					pruned = true
					break
				}
			}
		}

		if !pruned {
			stats.docs_scored += 1
			canon_score := exact_prior * dh.log2_beta
			for ti in 0 ..< len(qterms) {
				canon_score += t_gains[ti]
			}
			hit := Scored_Hit{doc_id = dh.ext_doc_id, score = canon_score, order_key = score_order_key(canon_score)}
			new_theta, new_has := heap_push_topk(ws, hit, k)
			theta = new_theta
			has_theta = new_has
			first_ess = recompute_ess(ws.bmm_rem_ub[:], m, theta, has_theta)
		}
	}

	finalize_heap(ws, out)
}

// ── Public Unified Search Entry Point (0 Steady-State Allocs) ────────────────

syve_search :: proc(
	idx:            ^Syve_Index,
	ws:             ^Scorer_Workspace,
	terms:          []Query_Term,
	query_acl_mask: u64,
	k_in:           int,
	scorer:         Scorer_Kind,
	mode:           Traversal_Mode,
	out:            ^[dynamic]Scored_Hit,
) -> (stats: Search_Stats) {
	clear(out)
	if idx == nil || ws == nil || idx.num_docs == 0 || len(terms) == 0 || k_in <= 0 || query_acl_mask == 0 {
		return stats
	}
	workspace_ensure_docs(ws, idx.num_docs)

	// Deduplicate / clamp valid query terms up to MAX_QUERY_TERMS without allocating
	n_q := 0
	q_buf: [MAX_QUERY_TERMS]Query_Term
	sum_qw: f32 = 0.0
	for qt in terms {
		if int(qt.term_id) >= len(idx.terms) do continue
		if n_q >= MAX_QUERY_TERMS do break
		qw := qt.q_weight if qt.q_weight > 0 else f32(1.0)
		// Combine repeated query term weights cleanly
		merged := false
		for j in 0 ..< n_q {
			if q_buf[j].term_id == qt.term_id && q_buf[j].group_id == qt.group_id {
				q_buf[j].q_weight += qw
				sum_qw += qw
				merged = true
				break
			}
		}
		if !merged {
			q_buf[n_q] = Query_Term{term_id = qt.term_id, q_weight = qw, group_id = qt.group_id}
			sum_qw += qw
			n_q += 1
		}
	}
	if n_q == 0 do return stats

	eff_mode := mode
	if eff_mode == .Adaptive {
		// Empirical 4-way crossover router locked from a017 500K ZF_BXQ_Plus 5-rep medians:
		// 1. Small corpora (N < 32,768) or sparse restricted ACL -> dense SIMD Exhaustive_TAAT
		// 2. Short low-k public queries (len(q) <= 4 && k <= 24) -> Block_Max_MaxScore
		// 3. Mid-length queries (len(q) <= 12) -> Exhaustive_TAAT (26.5/29.7ms vs 34.2/37.6ms W-TAAT)
		// 4. Long queries (len(q) >= 13) -> decode-once L1-windowed TAAT
		is_restricted_acl := (query_acl_mask & idx.universal_acl_mask) == 0 && intrinsics.count_ones(query_acl_mask) <= 2
		if idx.num_docs < 32_768 || is_restricted_acl {
			eff_mode = .Exhaustive_TAAT
		} else if n_q <= 4 && k_in <= 24 {
			eff_mode = .Block_Max_MaxScore
		} else if n_q <= 12 {
			eff_mode = .Exhaustive_TAAT
		} else {
			eff_mode = .Windowed_TAAT
		}
	}
	// Safety guard: bound-based modes require block_max_gain tuned for `scorer`
	if scorer != idx.active_scorer && (eff_mode == .Block_Max_WAND || eff_mode == .Block_Max_MaxScore || eff_mode == .Windowed_TAAT) {
		eff_mode = .Exhaustive_TAAT
	}
	stats.mode_used = eff_mode

	switch eff_mode {
	case .Exhaustive_TAAT:
		search_exhaustive_taat(idx, ws, q_buf[:n_q], query_acl_mask, k_in, scorer, sum_qw, out, &stats)
	case .Block_Max_WAND:
		search_bmw(idx, ws, q_buf[:n_q], query_acl_mask, k_in, scorer, sum_qw, out, &stats)
	case .Block_Max_MaxScore:
		search_bmm(idx, ws, q_buf[:n_q], query_acl_mask, k_in, scorer, sum_qw, out, &stats)
	case .Windowed_TAAT:
		search_wtaat(idx, ws, q_buf[:n_q], query_acl_mask, k_in, scorer, sum_qw, out, &stats)
	case .Adaptive:
		search_exhaustive_taat(idx, ws, q_buf[:n_q], query_acl_mask, k_in, scorer, sum_qw, out, &stats)
	}
	return stats
}
