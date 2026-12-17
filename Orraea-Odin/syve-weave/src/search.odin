package syve_weave

// Exact O(1)-in-G Group-at-a-Time Folding, Pillar 3 Continuous Coverage, and Non-Linear C_max Pruning.
// Guarantees 100% bit-exact (transmute(u32)) parity across Group_TAAT == Group_WTAAT == Group_BMM == Group_Adaptive
// with 0 steady-state heap allocations and ZERO N x G persistent winner matrix.

import "base:intrinsics"
import "core:math"
import "core:math/bits"
import "core:slice"
import sy "../../syve/src"

weave_workspace_init :: proc(num_docs: u32, max_k: int = 1024, allocate_taat: bool = true) -> (ws: Weave_Workspace) {
	n := max(1, int(num_docs))
	h_cap := max(64, max_k + 8)
	ws.heap = make([dynamic]sy.Scored_Hit, 0, h_cap)
	ws.cursors = make([]sy.BM_Cursor_State, MAX_TOTAL_EXPANSIONS)
	ws.alloc_bytes += u64(h_cap * size_of(sy.Scored_Hit)) + u64(MAX_TOTAL_EXPANSIONS * size_of(sy.BM_Cursor_State))

	if allocate_taat {
		t_cap := min(n, 4096)
		ws.doc_pos     = make([]f32, n)
		ws.doc_cov     = make([]f32, n)
		ws.doc_stamp   = make([]u32, n)
		ws.doc_touched = make([dynamic]u32, 0, t_cap)
		ws.doc_cur_st  = 1

		ws.grp_gain    = make([]f32, n)
		ws.grp_qual    = make([]f32, n)
		ws.grp_stamp   = make([]u32, n)
		ws.grp_touched = make([dynamic]u32, 0, t_cap)
		ws.grp_cur_st  = 1

		// Flat O(N), strictly O(1) in group count G!
		ws.alloc_bytes += u64(n) * (4 * size_of(f32) + 2 * size_of(u32)) + u64(2 * t_cap * size_of(u32))
	}
	return ws
}

weave_workspace_destroy :: proc(ws: ^Weave_Workspace) {
	if ws == nil do return
	delete(ws.doc_pos)
	delete(ws.doc_cov)
	delete(ws.doc_stamp)
	delete(ws.doc_touched)
	delete(ws.grp_gain)
	delete(ws.grp_qual)
	delete(ws.grp_stamp)
	delete(ws.grp_touched)
	delete(ws.heap)
	delete(ws.cursors)
	ws^ = {}
}

@(private)
ensure_taat_buffers :: proc(ws: ^Weave_Workspace, num_docs: u32) {
	n := max(1, int(num_docs))
	if len(ws.doc_pos) < n {
		delete(ws.doc_pos); delete(ws.doc_cov); delete(ws.doc_stamp)
		delete(ws.grp_gain); delete(ws.grp_qual); delete(ws.grp_stamp)
		ws.doc_pos   = make([]f32, n)
		ws.doc_cov   = make([]f32, n)
		ws.doc_stamp = make([]u32, n)
		ws.doc_cur_st = 1
		ws.grp_gain  = make([]f32, n)
		ws.grp_qual  = make([]f32, n)
		ws.grp_stamp = make([]u32, n)
		ws.grp_cur_st = 1
	}
}

// Step downward toward zero by `ulps` for conservative positive multiplier on negative priors.
@(private)
prev_down_ulps_f32 :: #force_inline proc "contextless" (x: f32, ulps: int = 2) -> f32 {
	if x <= 0 do return 0.0
	v := x
	for _ in 0 ..< ulps {
		v = math.nextafter(v, f32(0.0))
	}
	return v if v > 0 else 0.0
}

// Continuous coverage multiplier psi(C) = gamma + (1 - gamma) * C^p, strictly monotone in C in [0, 1].
eval_coverage_psi :: #force_inline proc "contextless" (c_in: f32, cfg: Coverage_Config) -> f32 {
	if cfg.gamma >= 1.0 do return 1.0
	c := clamp(c_in, f32(0.0), f32(1.0))
	cp: f32
	if cfg.power == 1.0 {
		cp = c
	} else if cfg.power == 2.0 {
		cp = c * c
	} else {
		cp = math.pow(c, cfg.power)
	}
	return cfg.gamma + (1.0 - cfg.gamma) * cp
}

// Catch 1: Apply continuous coverage strictly to non-negative matched group gain G_pos(d) >= 0,
// then add non-positive document prior prior^-(d) <= 0. Unconditionally monotone even when S_R2 < 0!
finalize_weave_score :: #force_inline proc "contextless" (
	doc_pos:        f32,
	doc_cov:        f32,
	total_vis_info: f32,
	cov_cfg:        Coverage_Config,
	prior_coeff:    f32,
	log2_beta:      f32,
) -> f32 {
	cov_ratio: f32 = 1.0
	if total_vis_info > 0 {
		cov_ratio = min(f32(1.0), doc_cov / total_vis_info)
	}
	psi := eval_coverage_psi(cov_ratio, cov_cfg)
	return doc_pos * psi + prior_coeff * log2_beta
}

// ── Top-K Min-Heap Maintenance (Bit-Identical Tie-Breaking to Ring 1) ────────

@(private)
heap_worst_is_a :: #force_inline proc "contextless" (a, b: sy.Scored_Hit) -> bool {
	return sy.hit_beats(b, a)
}

@(private)
weave_heap_push :: proc(ws: ^Weave_Workspace, hit: sy.Scored_Hit, k: int) -> (theta: f32, has_theta: bool) {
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
	} else if len(h^) > 0 && sy.hit_beats(hit, h^[0]) {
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
weave_finalize_heap :: proc(ws: ^Weave_Workspace, out: ^[dynamic]sy.Scored_Hit) {
	clear(out)
	for h in ws.heap {
		append(out, h)
	}
	slice.sort_by(out^[:], proc(a, b: sy.Scored_Hit) -> bool {
		return sy.hit_beats(a, b)
	})
}

// ── Mode 1: Exact Group-at-a-Time TAAT Oracle (O(1) Persistent State in G) ───

@(private)
search_group_taat :: proc(
	idx:            ^sy.Syve_Index,
	ws:             ^Weave_Workspace,
	plan:           ^Query_Plan,
	query_acl_mask: u64,
	k:              int,
	scorer:         sy.Scorer_Kind,
	cov_cfg:        Coverage_Config,
	prior_coeff:    f32,
	out:            ^[dynamic]sy.Scored_Hit,
	stats:          ^Weave_Search_Stats,
) {
	ensure_taat_buffers(ws, idx.num_docs)
	clear(&ws.doc_touched)
	clear(&ws.heap)
	ws.doc_cur_st += 1
	if ws.doc_cur_st == 0 {
		for i in 0 ..< len(ws.doc_stamp) do ws.doc_stamp[i] = 0
		ws.doc_cur_st = 1
	}
	d_stamp := ws.doc_cur_st

	// Traverse strictly in canonical group order 0 ..< visible_groups (Catch 3: independent max-pooling)
	for gi in 0 ..< plan.visible_groups {
		g := &plan.groups[gi]
		clear(&ws.grp_touched)
		ws.grp_cur_st += 1
		if ws.grp_cur_st == 0 {
			for i in 0 ..< len(ws.grp_stamp) do ws.grp_stamp[i] = 0
			ws.grp_cur_st = 1
		}
		g_stamp := ws.grp_cur_st

		for ei in 0 ..< int(g.exp_count) {
			e := g.exps[ei]
			tm := &idx.terms[e.term_id]
			if tm.block_count == 0 do continue
			eff_qw := g.q_group_mult * e.q_weight
			qual_e := e.q_weight
			end_blk := tm.first_block + tm.block_count
			stats.blocks_total += u64(tm.block_count)

			for bi in tm.first_block ..< end_blk {
				hdr := &idx.blocks[bi]
				if (hdr.block_acl_mask_or & query_acl_mask) == 0 {
					stats.blocks_acl_skipped += 1
					continue
				}
				n := sy.decode_posting_block(idx.arena, hdr, &ws.decode_docs, &ws.decode_tfs)
				stats.blocks_decoded += 1
				sy.block_gains(idx, &ws.decode_docs, &ws.decode_tfs, tm, hdr.active_fields_mask, scorer, 0, n, query_acl_mask, &ws.gains_buf)

				for s in 0 ..< n {
					d := ws.decode_docs[s]
					if (idx.docs_hot[d].acl_mask & query_acl_mask) == 0 do continue
					g_val := eff_qw * ws.gains_buf[s]
					if ws.grp_stamp[d] != g_stamp {
						ws.grp_stamp[d] = g_stamp
						ws.grp_gain[d] = g_val
						ws.grp_qual[d] = qual_e
						append(&ws.grp_touched, d)
					} else {
						// Independent group-local max-pooling: strictly monotone & commutative!
						if g_val > ws.grp_gain[d] do ws.grp_gain[d] = g_val
						if qual_e > ws.grp_qual[d] do ws.grp_qual[d] = qual_e
					}
					stats.docs_scored += 1
				}
			}
		}

		// Fold group g once into O(1)-per-doc accumulators
		w_g := g.w_info
		for d in ws.grp_touched {
			if ws.doc_stamp[d] != d_stamp {
				ws.doc_stamp[d] = d_stamp
				ws.doc_pos[d] = ws.grp_gain[d]
				ws.doc_cov[d] = ws.grp_qual[d] * w_g
				append(&ws.doc_touched, d)
			} else {
				ws.doc_pos[d] += ws.grp_gain[d]
				ws.doc_cov[d] += ws.grp_qual[d] * w_g
			}
		}
	}

	for d in ws.doc_touched {
		dh := &idx.docs_hot[d]
		s := finalize_weave_score(ws.doc_pos[d], ws.doc_cov[d], plan.total_vis_info, cov_cfg, prior_coeff, dh.log2_beta)
		hit := sy.Scored_Hit{
			doc_id    = dh.ext_doc_id,
			score     = s,
			order_key = sy.score_order_key(s),
		}
		_, _ = weave_heap_push(ws, hit, k)
	}
	weave_finalize_heap(ws, out)
}

// ── Mode 2: L1/L2 Windowed Group-at-a-Time with Exact C_max(W) Pruning ───────
// Fixed 65 KiB window accumulators (O(1) in BOTH N and G!), decode-once spanning block caching.

@(private)
search_group_wtaat :: proc(
	idx:            ^sy.Syve_Index,
	ws:             ^Weave_Workspace,
	plan:           ^Query_Plan,
	query_acl_mask: u64,
	k:              int,
	scorer:         sy.Scorer_Kind,
	cov_cfg:        Coverage_Config,
	prior_coeff:    f32,
	out:            ^[dynamic]sy.Scored_Hit,
	stats:          ^Weave_Search_Stats,
) {
	clear(&ws.heap)
	WIN :: WEAVE_WINDOW
	WORDS :: WIN / 64

	// Initialize reusable per-expansion cursors grouped contiguously by visible group
	cur_total := 0
	for gi in 0 ..< plan.visible_groups {
		g := &plan.groups[gi]
		ws.grp_cur_off[gi] = u16(cur_total)
		cnt: u8 = 0
		for ei in 0 ..< int(g.exp_count) {
			e := g.exps[ei]
			tm := &idx.terms[e.term_id]
			if tm.block_count == 0 do continue
			ws.cursors[cur_total] = sy.BM_Cursor_State{
				term_idx    = ei, // stores expansion index inside group g
				q_weight    = g.q_group_mult * e.q_weight,
				meta        = tm^,
				cur_blk     = tm.first_block,
				end_blk     = tm.first_block + tm.block_count,
				blk_decoded = false,
			}
			stats.blocks_total += u64(tm.block_count)
			cur_total += 1
			cnt += 1
		}
		ws.grp_cur_cnt[gi] = cnt
	}
	if cur_total == 0 do return

	prior_coeff_down := prev_down_ulps_f32(prior_coeff, 2)
	theta: f32 = -max(f32)
	has_theta := false
	win_lo := 0

	for {
		// Jump directly to next window containing any unvisited posting
		next_min := max(int)
		for ci in 0 ..< cur_total {
			c := &ws.cursors[ci]
			if c.blk_decoded && c.doc_pos < c.doc_cnt {
				mn := int(c.docs[c.doc_pos])
				if mn < next_min do next_min = mn
			} else if c.cur_blk < c.end_blk {
				mn := int(idx.blocks[c.cur_blk].min_doc_id)
				if mn < next_min do next_min = mn
			}
		}
		if next_min == max(int) do break
		if next_min >= win_lo + WIN {
			win_lo = (next_min / WIN) * WIN
		}
		win_hi := win_lo + WIN - 1
		stats.windows_total += 1

		// Catch 6: Compute conservative window upper bound using window-reachable C_max(W)!
		sum_ug: f32 = 0.0
		cov_num: f32 = 0.0
		max_np: f32 = -max(f32)
		any_contrib := false

		for gi in 0 ..< plan.visible_groups {
			g := &plan.groups[gi]
			off := int(ws.grp_cur_off[gi])
			cnt := int(ws.grp_cur_cnt[gi])
			u_g: f32 = 0.0
			q_g_max: f32 = 0.0
			grp_hit := false

			for ci in off ..< off + cnt {
				c := &ws.cursors[ci]
				qual_e := g.exps[c.term_idx].q_weight
				b := c.cur_blk
				for b < c.end_blk && int(idx.blocks[b].min_doc_id) <= win_hi {
					h := &idx.blocks[b]
					if (h.block_acl_mask_or & query_acl_mask) != 0 {
						u_e := sy.next_up_ulps_f32(c.q_weight * h.block_max_gain, 2)
						if u_e > u_g do u_g = u_e
						if qual_e > q_g_max do q_g_max = qual_e
						if h.bmax_neg_prior > max_np do max_np = h.bmax_neg_prior
						grp_hit = true
					}
					b += 1
				}
			}
			if grp_hit {
				any_contrib = true
				sum_ug = sy.next_up_ulps_f32(sum_ug + u_g, 2)
				cov_num = sy.next_up_ulps_f32(cov_num + sy.next_up_ulps_f32(q_g_max * g.w_info, 2), 2)
			}
		}

		process := any_contrib
		if process && has_theta {
			c_max: f32 = 1.0
			if plan.total_vis_info > 0 {
				c_max = min(f32(1.0), sy.next_up_ulps_f32(cov_num / plan.total_vis_info, 2))
			}
			psi_ub := sy.next_up_ulps_f32(eval_coverage_psi(c_max, cov_cfg), 2)
			ub := sy.next_up_ulps_f32(sum_ug * psi_ub, 2)
			if prior_coeff > 0 {
				ub = sy.next_up_ulps_f32(ub + prior_coeff_down * max_np, 2)
			}
			if ub < theta {
				stats.windows_bound_skipped += 1
				stats.blocks_bound_skipped += 1
				process = false
			}
		}

		if process {
			for wi in 0 ..< WORDS do ws.win_bits[wi] = 0

			// Process strictly in canonical group order 0 ..< visible_groups (bit-exact with Group_TAAT!)
			for gi in 0 ..< plan.visible_groups {
				g := &plan.groups[gi]
				off := int(ws.grp_cur_off[gi])
				cnt := int(ws.grp_cur_cnt[gi])
				if cnt == 0 do continue

				for wi in 0 ..< WORDS do ws.grp_win_bits[wi] = 0
				grp_touched_any := false

				for ci in off ..< off + cnt {
					c := &ws.cursors[ci]
					e := g.exps[c.term_idx]
					tm := &idx.terms[e.term_id]
					eff_qw := c.q_weight
					qual_e := e.q_weight

					for c.cur_blk < c.end_blk && int(idx.blocks[c.cur_blk].min_doc_id) <= win_hi {
						h := &idx.blocks[c.cur_blk]
						if (h.block_acl_mask_or & query_acl_mask) == 0 {
							stats.blocks_acl_skipped += 1
							c.cur_blk += 1
							c.blk_decoded = false
							c.doc_pos = 0
							continue
						}
						if !c.blk_decoded {
							c.doc_cnt = sy.decode_posting_block(idx.arena, h, &c.docs, &c.tfs)
							stats.blocks_decoded += 1
							c.blk_decoded = true
							c.doc_pos = 0
						}
						if c.doc_pos < c.doc_cnt && int(c.docs[c.doc_pos]) < win_lo {
							c.doc_pos, _ = sy.find_doc_in_decoded(c.docs[:c.doc_cnt], c.doc_pos, c.doc_cnt, u32(win_lo))
						}
						lo := c.doc_pos
						hi_t := u32(min(win_hi + 1, int(max(u32))))
						hi, _ := sy.find_doc_in_decoded(c.docs[:c.doc_cnt], lo, c.doc_cnt, hi_t)
						if lo < hi {
							sy.block_gains(idx, &c.docs, &c.tfs, tm, h.active_fields_mask, scorer, lo, hi, query_acl_mask, &ws.gains_buf)
							for s in lo ..< hi {
								d := c.docs[s]
								if (idx.docs_hot[d].acl_mask & query_acl_mask) == 0 do continue
								g_val := eff_qw * ws.gains_buf[s]
								loc := int(d) - win_lo
								bit := u64(1) << u64(loc & 63)
								wd := loc >> 6
								if (ws.grp_win_bits[wd] & bit) == 0 {
									ws.grp_win_bits[wd] |= bit
									ws.grp_win_gain[loc] = g_val
									ws.grp_win_qual[loc] = qual_e
									grp_touched_any = true
								} else {
									if g_val > ws.grp_win_gain[loc] do ws.grp_win_gain[loc] = g_val
									if qual_e > ws.grp_win_qual[loc] do ws.grp_win_qual[loc] = qual_e
								}
								stats.docs_scored += 1
							}
							c.doc_pos = hi
						}
						if c.doc_pos >= c.doc_cnt {
							c.cur_blk += 1
							c.blk_decoded = false
							c.doc_pos = 0
						} else {
							break
						}
					}
				}

				if grp_touched_any {
					w_g := g.w_info
					for wi in 0 ..< WORDS {
						w := ws.grp_win_bits[wi]
						for w != 0 {
							bpos := int(bits.count_trailing_zeros(w))
							w &= w - 1
							loc := wi * 64 + bpos
							bit := u64(1) << u64(bpos)
							if (ws.win_bits[wi] & bit) == 0 {
								ws.win_bits[wi] |= bit
								ws.win_pos[loc] = ws.grp_win_gain[loc]
								ws.win_cov[loc] = ws.grp_win_qual[loc] * w_g
							} else {
								ws.win_pos[loc] += ws.grp_win_gain[loc]
								ws.win_cov[loc] += ws.grp_win_qual[loc] * w_g
							}
						}
					}
				}
			}

			// Finalize all touched docs in window W
			for wi in 0 ..< WORDS {
				w := ws.win_bits[wi]
				for w != 0 {
					bpos := int(bits.count_trailing_zeros(w))
					w &= w - 1
					loc := wi * 64 + bpos
					d := u32(win_lo + loc)
					dh := &idx.docs_hot[d]
					s := finalize_weave_score(ws.win_pos[loc], ws.win_cov[loc], plan.total_vis_info, cov_cfg, prior_coeff, dh.log2_beta)
					hit := sy.Scored_Hit{
						doc_id    = dh.ext_doc_id,
						score     = s,
						order_key = sy.score_order_key(s),
					}
					theta, has_theta = weave_heap_push(ws, hit, k)
				}
			}
		} else {
			// Window skipped: advance past blocks ending inside W, counting ACL skips once per block
			for ci in 0 ..< cur_total {
				c := &ws.cursors[ci]
				for c.cur_blk < c.end_blk && int(idx.blocks[c.cur_blk].max_doc_id) <= win_hi {
					if (idx.blocks[c.cur_blk].block_acl_mask_or & query_acl_mask) == 0 {
						stats.blocks_acl_skipped += 1
					}
					c.cur_blk += 1
					c.blk_decoded = false
					c.doc_pos = 0
				}
			}
		}

		win_lo += WIN
	}

	weave_finalize_heap(ws, out)
}

// ── Mode 3: Group-Level Block-Max MaxScore with Exact C_max Pruning ──────────

@(private)
weave_cursor_seek_ge :: proc(
	c:              ^sy.BM_Cursor_State,
	idx:            ^sy.Syve_Index,
	target_doc:     u32,
	query_acl_mask: u64,
	stats:          ^Weave_Search_Stats,
) {
	if c.exhausted do return
	if c.blk_decoded {
		if target_doc <= idx.blocks[c.cur_blk].max_doc_id {
			pos, _ := sy.find_doc_in_decoded(c.docs[:c.doc_cnt], c.doc_pos, c.doc_cnt, target_doc)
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
		n := sy.decode_posting_block(idx.arena, hdr, &c.docs, &c.tfs)
		stats.blocks_decoded += 1
		c.blk_decoded = true
		c.doc_cnt = n
		pos, _ := sy.find_doc_in_decoded(c.docs[:n], 0, n, target_doc)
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
weave_shallow_block_for_doc :: #force_inline proc "contextless" (
	idx:            ^sy.Syve_Index,
	c:              ^sy.BM_Cursor_State,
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

@(private)
search_group_bmm :: proc(
	idx:            ^sy.Syve_Index,
	ws:             ^Weave_Workspace,
	plan:           ^Query_Plan,
	query_acl_mask: u64,
	k:              int,
	scorer:         sy.Scorer_Kind,
	cov_cfg:        Coverage_Config,
	prior_coeff:    f32,
	out:            ^[dynamic]sy.Scored_Hit,
	stats:          ^Weave_Search_Stats,
) {
	clear(&ws.heap)
	n_g := plan.visible_groups
	if n_g == 0 do return

	cur_total := 0
	for gi in 0 ..< n_g {
		g := &plan.groups[gi]
		ws.grp_cur_off[gi] = u16(cur_total)
		cnt: u8 = 0
		g_ub: f32 = 0.0
		g_qm: f32 = 0.0
		for ei in 0 ..< int(g.exp_count) {
			e := g.exps[ei]
			tm := &idx.terms[e.term_id]
			if tm.block_count == 0 do continue
			eff_qw := g.q_group_mult * e.q_weight
			ws.cursors[cur_total] = sy.BM_Cursor_State{
				term_idx    = ei,
				q_weight    = eff_qw,
				meta        = tm^,
				cur_blk     = tm.first_block,
				end_blk     = tm.first_block + tm.block_count,
				blk_decoded = false,
			}
			stats.blocks_total += u64(tm.block_count)
			weave_cursor_seek_ge(&ws.cursors[cur_total], idx, 0, query_acl_mask, stats)
			eu := sy.next_up_ulps_f32(eff_qw * tm.max_impact, 2)
			if eu > g_ub do g_ub = eu
			if e.q_weight > g_qm do g_qm = e.q_weight
			cur_total += 1
			cnt += 1
		}
		ws.grp_cur_cnt[gi] = cnt
		ws.bmm_order[gi] = u16(gi)
		ws.bmm_grp_ub[gi] = g_ub
		ws.bmm_grp_qmax[gi] = g_qm
	}
	if cur_total == 0 do return

	// Sort groups by ascending max group impact (non-essential groups on left, essential on right)
	for i in 1 ..< n_g {
		ord := ws.bmm_order[i]
		ub  := ws.bmm_grp_ub[i]
		qm  := ws.bmm_grp_qmax[i]
		j := i - 1
		for j >= 0 && ws.bmm_grp_ub[j] > ub {
			ws.bmm_order[j + 1]    = ws.bmm_order[j]
			ws.bmm_grp_ub[j + 1]   = ws.bmm_grp_ub[j]
			ws.bmm_grp_qmax[j + 1] = ws.bmm_grp_qmax[j]
			j -= 1
		}
		ws.bmm_order[j + 1]    = ord
		ws.bmm_grp_ub[j + 1]   = ub
		ws.bmm_grp_qmax[j + 1] = qm
	}

	// Prefix conservative upper bounds for non-essential sets [0 ..= i] including non-linear coverage psi(C)!
	run_ub: f32 = 0.0
	run_cov: f32 = 0.0
	for i in 0 ..< n_g {
		og := int(ws.bmm_order[i])
		run_ub = sy.next_up_ulps_f32(run_ub + ws.bmm_grp_ub[i], 2)
		run_cov = sy.next_up_ulps_f32(run_cov + sy.next_up_ulps_f32(ws.bmm_grp_qmax[i] * plan.groups[og].w_info, 2), 2)
		ws.bmm_rem_ub[i] = run_ub
		ws.bmm_rem_cov[i] = run_cov
		c_ne: f32 = 1.0
		if plan.total_vis_info > 0 {
			c_ne = min(f32(1.0), sy.next_up_ulps_f32(run_cov / plan.total_vis_info, 2))
		}
		psi_ne := sy.next_up_ulps_f32(eval_coverage_psi(c_ne, cov_cfg), 2)
		ws.bmm_rem_comb[i] = sy.next_up_ulps_f32(run_ub * psi_ne, 2)
	}

	prior_coeff_down := prev_down_ulps_f32(prior_coeff, 2)
	theta: f32 = -max(f32)
	has_theta := false
	first_ess := 0

	g_gain: [MAX_WEAVE_GROUPS]f32
	g_qual: [MAX_WEAVE_GROUPS]f32
	g_hit:  [MAX_WEAVE_GROUPS]bool

	for {
		// Advance non-essential boundary whenever max score from [0..=first_ess] alone is strictly < theta
		for has_theta && first_ess < n_g && ws.bmm_rem_comb[first_ess] < theta {
			first_ess += 1
		}
		if first_ess >= n_g do break

		// Find minimum current doc across all essential groups
		cand_doc := max(u32)
		for i in first_ess ..< n_g {
			og := int(ws.bmm_order[i])
			off := int(ws.grp_cur_off[og])
			cnt := int(ws.grp_cur_cnt[og])
			for ci in off ..< off + cnt {
				d := ws.cursors[ci].cur_doc
				if d < cand_doc do cand_doc = d
			}
		}
		if cand_doc == max(u32) do break

		dh := &idx.docs_hot[cand_doc]
		if (dh.acl_mask & query_acl_mask) == 0 {
			next_d := cand_doc + 1
			for i in first_ess ..< n_g {
				og := int(ws.bmm_order[i])
				off := int(ws.grp_cur_off[og])
				cnt := int(ws.grp_cur_cnt[og])
				for ci in off ..< off + cnt {
					if ws.cursors[ci].cur_doc == cand_doc {
						weave_cursor_seek_ge(&ws.cursors[ci], idx, next_d, query_acl_mask, stats)
					}
				}
			}
			continue
		}

		for gi in 0 ..< n_g {
			g_gain[gi] = 0.0
			g_qual[gi] = 0.0
			g_hit[gi] = false
		}

		// Stage A: Evaluate all essential groups at cand_doc & advance their cursors
		ess_pos: f32 = 0.0
		ess_cov: f32 = 0.0
		next_d := cand_doc + 1
		for i in first_ess ..< n_g {
			og := int(ws.bmm_order[i])
			g := &plan.groups[og]
			off := int(ws.grp_cur_off[og])
			cnt := int(ws.grp_cur_cnt[og])
			best_g: f32 = 0.0
			best_q: f32 = 0.0
			hit_any := false
			for ci in off ..< off + cnt {
				c := &ws.cursors[ci]
				if c.cur_doc == cand_doc {
					e := g.exps[c.term_idx]
					hdr := &idx.blocks[c.cur_blk]
					sc_val := sy.score_posting(idx, cand_doc, &c.tfs, c.doc_pos, hdr.active_fields_mask, &idx.terms[e.term_id], scorer)
					gv := c.q_weight * sc_val
					if !hit_any || gv > best_g do best_g = gv
					if !hit_any || e.q_weight > best_q do best_q = e.q_weight
					hit_any = true
					stats.docs_scored += 1
					weave_cursor_seek_ge(c, idx, next_d, query_acl_mask, stats)
				}
			}
			if hit_any {
				g_gain[og] = best_g
				g_qual[og] = best_q
				g_hit[og] = true
				ess_pos = sy.next_up_ulps_f32(ess_pos + best_g, 2)
				ess_cov = sy.next_up_ulps_f32(ess_cov + sy.next_up_ulps_f32(best_q * g.w_info, 2), 2)
			}
		}

		// Stage B: Shallow block-max bound over non-essential groups BEFORE decoding any non-essential blocks
		pruned := false
		if has_theta && first_ess > 0 {
			ne_pos_ub: f32 = 0.0
			ne_cov_ub: f32 = 0.0
			for i in 0 ..< first_ess {
				og := int(ws.bmm_order[i])
				g := &plan.groups[og]
				off := int(ws.grp_cur_off[og])
				cnt := int(ws.grp_cur_cnt[og])
				ug: f32 = 0.0
				qg: f32 = 0.0
				may_hit := false
				for ci in off ..< off + cnt {
					c := &ws.cursors[ci]
					if c.exhausted do continue
					blk, ok := weave_shallow_block_for_doc(idx, c, cand_doc, query_acl_mask)
					if !ok do continue
					h := &idx.blocks[blk]
					if h.min_doc_id <= cand_doc && cand_doc <= h.max_doc_id {
						ue := sy.next_up_ulps_f32(c.q_weight * h.block_max_gain, 2)
						if ue > ug do ug = ue
						qe := g.exps[c.term_idx].q_weight
						if qe > qg do qg = qe
						may_hit = true
					}
				}
				if may_hit {
					ne_pos_ub = sy.next_up_ulps_f32(ne_pos_ub + ug, 2)
					ne_cov_ub = sy.next_up_ulps_f32(ne_cov_ub + sy.next_up_ulps_f32(qg * g.w_info, 2), 2)
				}
			}
			tot_pos_ub := sy.next_up_ulps_f32(ess_pos + ne_pos_ub, 2)
			tot_cov_ub := sy.next_up_ulps_f32(ess_cov + ne_cov_ub, 2)
			c_ub: f32 = 1.0
			if plan.total_vis_info > 0 {
				c_ub = min(f32(1.0), sy.next_up_ulps_f32(tot_cov_ub / plan.total_vis_info, 2))
			}
			psi_ub := sy.next_up_ulps_f32(eval_coverage_psi(c_ub, cov_cfg), 2)
			ub := sy.next_up_ulps_f32(tot_pos_ub * psi_ub, 2)
			if prior_coeff > 0 {
				ub = sy.next_up_ulps_f32(ub + prior_coeff_down * dh.log2_beta, 2)
			}
			if ub < theta {
				pruned = true
			}
		}
		if pruned do continue

		// Stage C: Seek & score non-essential groups at cand_doc
		for i in 0 ..< first_ess {
			og := int(ws.bmm_order[i])
			g := &plan.groups[og]
			off := int(ws.grp_cur_off[og])
			cnt := int(ws.grp_cur_cnt[og])
			best_g: f32 = 0.0
			best_q: f32 = 0.0
			hit_any := false
			for ci in off ..< off + cnt {
				c := &ws.cursors[ci]
				if c.cur_doc < cand_doc {
					weave_cursor_seek_ge(c, idx, cand_doc, query_acl_mask, stats)
				}
				if c.cur_doc == cand_doc {
					e := g.exps[c.term_idx]
					hdr := &idx.blocks[c.cur_blk]
					sc_val := sy.score_posting(idx, cand_doc, &c.tfs, c.doc_pos, hdr.active_fields_mask, &idx.terms[e.term_id], scorer)
					gv := c.q_weight * sc_val
					if !hit_any || gv > best_g do best_g = gv
					if !hit_any || e.q_weight > best_q do best_q = e.q_weight
					hit_any = true
					stats.docs_scored += 1
				}
			}
			if hit_any {
				g_gain[og] = best_g
				g_qual[og] = best_q
				g_hit[og] = true
			}
		}

		// Canonical group-order accumulation (0 ..< n_g) -> 100% bit-exact parity with Group_TAAT & Group_WTAAT!
		canon_pos: f32 = 0.0
		canon_cov: f32 = 0.0
		for og in 0 ..< n_g {
			if g_hit[og] {
				canon_pos += g_gain[og]
				canon_cov += g_qual[og] * plan.groups[og].w_info
			}
		}
		s := finalize_weave_score(canon_pos, canon_cov, plan.total_vis_info, cov_cfg, prior_coeff, dh.log2_beta)
		hit := sy.Scored_Hit{
			doc_id    = dh.ext_doc_id,
			score     = s,
			order_key = sy.score_order_key(s),
		}
		theta, has_theta = weave_heap_push(ws, hit, k)
	}

	weave_finalize_heap(ws, out)
}

// ── Public Ring 2 Search Entry Point (0 Steady-State Heap Allocations) ───────

weave_search_plan :: proc(
	wi:             ^Weave_Index,
	ws:             ^Weave_Workspace,
	plan:           ^Query_Plan,
	query_acl_mask: u64,
	k_in:           int,
	scorer:         sy.Scorer_Kind,
	cov_cfg:        Coverage_Config,
	mode:           Weave_Mode,
	out:            ^[dynamic]sy.Scored_Hit,
) -> (stats: Weave_Search_Stats) {
	clear(out)
	if wi == nil || ws == nil || plan == nil || wi.core.num_docs == 0 || k_in <= 0 || query_acl_mask == 0 {
		return stats
	}
	if plan.zero_visible_query || plan.visible_groups == 0 {
		stats.zero_visible_query = true
		return stats
	}

	// Catch 4: Lock prior weight strictly per visible concept group (never expansion count!)
	prior_coeff := sy.scorer_prior_scale(&wi.core, scorer) * plan.sum_vis_group_mult

	eff_mode := mode
	if eff_mode == .Group_Adaptive {
		is_restricted_acl := (query_acl_mask & wi.core.universal_acl_mask) == 0 && intrinsics.count_ones(query_acl_mask) <= 2
		if wi.core.num_docs < 32_768 || is_restricted_acl {
			eff_mode = .Group_TAAT
		} else if plan.visible_groups <= 4 && k_in <= 24 {
			eff_mode = .Group_BMM
		} else {
			eff_mode = .Group_WTAAT
		}
	}
	if scorer != wi.core.active_scorer && (eff_mode == .Group_WTAAT || eff_mode == .Group_BMM) {
		eff_mode = .Group_TAAT
	}
	stats.mode_used = eff_mode

	switch eff_mode {
	case .Group_TAAT:
		search_group_taat(&wi.core, ws, plan, query_acl_mask, k_in, scorer, cov_cfg, prior_coeff, out, &stats)
	case .Group_WTAAT:
		search_group_wtaat(&wi.core, ws, plan, query_acl_mask, k_in, scorer, cov_cfg, prior_coeff, out, &stats)
	case .Group_BMM:
		search_group_bmm(&wi.core, ws, plan, query_acl_mask, k_in, scorer, cov_cfg, prior_coeff, out, &stats)
	case .Group_Adaptive:
		search_group_taat(&wi.core, ws, plan, query_acl_mask, k_in, scorer, cov_cfg, prior_coeff, out, &stats)
	}
	return stats
}

weave_search_text :: proc(
	wi:             ^Weave_Index,
	ws:             ^Weave_Workspace,
	query_text:     string,
	query_acl_mask: u64,
	k_in:           int,
	scorer:         sy.Scorer_Kind,
	cov_cfg:        Coverage_Config,
	mode:           Weave_Mode,
	out:            ^[dynamic]sy.Scored_Hit,
) -> (plan: Query_Plan, stats: Weave_Search_Stats) {
	plan = weave_compile_query(wi, query_text, cov_cfg)
	stats = weave_search_plan(wi, ws, &plan, query_acl_mask, k_in, scorer, cov_cfg, mode, out)
	return
}
