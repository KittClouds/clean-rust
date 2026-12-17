package syve

import "core:math/bits"

// Gains for decoded slots [lo, hi) of one posting block: 8-wide SIMD chunks + scalar tail.
// Lanes for unauthorized docs are computed but ignored by the caller (ACL is rechecked per doc).
block_gains :: proc "contextless" (
	idx:    ^Syve_Index,
	docs:   ^[BLOCK_SIZE]u32,
	tfs:    ^[MAX_FIELDS][BLOCK_SIZE]u16,
	tm:     ^Term_Meta,
	am:     u8,
	scorer: Scorer_Kind,
	lo, hi: int,
	acl:    u64,
	gains:  ^[BLOCK_SIZE]f32,
) {
	slot := lo
	if scorer != .DPH_F {
		need_ib  := scorer != .MLM_QLD_Bits
		need_mlm := scorer == .MLM_QLD_Bits || scorer == .LXQ_Plus || scorer == .BXQ_Plus || scorer == .O_LXQ_Plus || scorer == .ZF_BXQ_Plus
		small_y_only := tm.ln_1p_rho < ZFSPL_Y_SPLICE
		for slot + 8 <= hi {
			d_arr: [8]u32
			for k_i in 0 ..< 8 {
				d_arr[k_i] = docs[slot + k_i]
			}
			v_tib, v_tmlm, any_auth := gather_8_t_ib_and_mlm(idx, d_arr, tfs, slot, am, acl, need_ib, need_mlm)
			if any_auth {
				g := score_8_lanes(idx, d_arr, v_tib, v_tmlm, tm, scorer, small_y_only)
				for k_i in 0 ..< 8 do gains[slot + k_i] = g[k_i]
			} else {
				for k_i in 0 ..< 8 do gains[slot + k_i] = 0.0
			}
			slot += 8
		}
	}
	for slot < hi {
		gains[slot] = score_posting(idx, docs[slot], tfs, slot, am, tm, scorer)
		slot += 1
	}
}

// L1-windowed SIMD block-TAAT with decode-once cursor caching across spanning multi-window blocks.
// Each window uses a 16 KiB accumulator plus a touched-bitset (no stamp array) and skips whole windows
// when conservative UB < theta.
search_wtaat :: proc(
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
	win := idx.adaptive_cfg.wtaat_window
	if win < 64 do win = 64
	if win > WTAAT_MAX_WINDOW do win = WTAAT_MAX_WINDOW
	win = (win / 64) * 64
	words := win / 64

	n_q := len(qterms)
	for qt, i in qterms {
		tm := &idx.terms[qt.term_id]
		ws.bm_cursors[i] = BM_Cursor_State{
			term_idx    = i,
			q_weight    = qt.q_weight,
			meta        = tm^,
			cur_blk     = tm.first_block,
			end_blk     = tm.first_block + tm.block_count,
			blk_decoded = false,
		}
		stats.blocks_total += u64(tm.block_count)
	}

	prior_coeff := scorer_prior_scale(idx, scorer) * sum_q_weight
	theta: f32 = -max(f32)
	has_theta := false
	gains: [BLOCK_SIZE]f32
	win_lo := 0

	for {
		// Jump directly to the next window containing any unvisited posting/block.
		next_min := max(int)
		for i in 0 ..< n_q {
			c := &ws.bm_cursors[i]
			if c.blk_decoded && c.doc_pos < c.doc_cnt {
				mn := int(c.docs[c.doc_pos])
				if mn < next_min do next_min = mn
			} else if c.cur_blk < c.end_blk {
				mn := int(idx.blocks[c.cur_blk].min_doc_id)
				if mn < next_min do next_min = mn
			}
		}
		if next_min == max(int) do break
		if next_min >= win_lo + win {
			win_lo = (next_min / win) * win
		}
		win_hi := win_lo + win - 1

		// Window upper bound (strict '<' skip rule, +ULP conservative accumulation).
		ub: f32 = 0.0
		max_np: f32 = -max(f32)
		any_contrib := false
		for i in 0 ..< n_q {
			c := &ws.bm_cursors[i]
			term_ub: f32 = 0.0
			touched := false
			b := c.cur_blk
			for b < c.end_blk && int(idx.blocks[b].min_doc_id) <= win_hi {
				h := &idx.blocks[b]
				if (h.block_acl_mask_or & query_acl_mask) != 0 {
					if h.block_max_gain > term_ub do term_ub = h.block_max_gain
					if h.bmax_neg_prior > max_np do max_np = h.bmax_neg_prior
					touched = true
				}
				b += 1
			}
			if touched {
				any_contrib = true
				ub = next_up_ulps_f32(ub + next_up_ulps_f32(qterms[i].q_weight * term_ub, 2), 1)
			}
		}

		process := any_contrib
		if process && prior_coeff > 0 {
			ub = next_up_ulps_f32(ub + prior_coeff * max_np, 2)
		}
		if process && has_theta && ub < theta {
			stats.blocks_bound_skipped += 1
			process = false
		}

		if process {
			for wi in 0 ..< words do ws.win_bits[wi] = 0

			for i in 0 ..< n_q {
				c := &ws.bm_cursors[i]
				tm := &idx.terms[qterms[i].term_id]
				qw := qterms[i].q_weight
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
						c.doc_cnt = decode_posting_block(idx.arena, h, &c.docs, &c.tfs)
						stats.blocks_decoded += 1
						c.blk_decoded = true
						c.doc_pos = 0
					}
					if c.doc_pos < c.doc_cnt && int(c.docs[c.doc_pos]) < win_lo {
						c.doc_pos, _ = find_doc_in_decoded(c.docs[:c.doc_cnt], c.doc_pos, c.doc_cnt, u32(win_lo))
					}
					lo := c.doc_pos
					hi_t := u32(min(win_hi + 1, int(max(u32))))
					hi, _ := find_doc_in_decoded(c.docs[:c.doc_cnt], lo, c.doc_cnt, hi_t)
					if lo < hi {
						block_gains(idx, &c.docs, &c.tfs, tm, h.active_fields_mask, scorer, lo, hi, query_acl_mask, &gains)
						for s in lo ..< hi {
							d := c.docs[s]
							dh := &idx.docs_hot[d]
							if (dh.acl_mask & query_acl_mask) == 0 {
								stats.docs_acl_rejected += 1
								continue
							}
							gain := qw * gains[s]
							off := int(d) - win_lo
							bit := u64(1) << u64(off & 63)
							wd := off >> 6
							if (ws.win_bits[wd] & bit) == 0 {
								ws.win_bits[wd] |= bit
								ws.win_acc[off] = prior_coeff * dh.log2_beta + gain
							} else {
								ws.win_acc[off] += gain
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
						// Spanning block continues in a later window; keep decoded cache and exit inner loop.
						break
					}
				}
			}

			for wi in 0 ..< words {
				w := ws.win_bits[wi]
				for w != 0 {
					bpos := int(bits.count_trailing_zeros(w))
					w &= w - 1
					off := wi * 64 + bpos
					d := u32(win_lo + off)
					s := ws.win_acc[off]
					hit := Scored_Hit{
						doc_id    = idx.docs_hot[d].ext_doc_id,
						score     = s,
						order_key = score_order_key(s),
					}
					theta, has_theta = heap_push_topk(ws, hit, k)
				}
			}
		} else {
			// Window skipped: advance past blocks ending inside this window and count ACL skips once per block.
			for i in 0 ..< n_q {
				c := &ws.bm_cursors[i]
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

		win_lo += win
	}

	finalize_heap(ws, out)
}
