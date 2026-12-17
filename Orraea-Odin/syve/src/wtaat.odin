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
		for slot + 8 <= hi {
			d_arr:     [8]u32
			t_ib_arr:  [8]f32
			t_mlm_arr: [8]f32
			for k_i in 0 ..< 8 {
				d := docs[slot + k_i]
				d_arr[k_i] = d
				dh := &idx.docs_hot[d]
				if (dh.acl_mask & acl) != 0 {
					#partial switch scorer {
					case .MLM_QLD_Bits:
						t_mlm_arr[k_i] = compute_t_mlm(idx, dh, tfs, slot + k_i, am)
					case .LXQ_Plus, .BXQ_Plus:
						t_ib_arr[k_i], t_mlm_arr[k_i] = compute_t_ib_and_mlm(idx, dh, tfs, slot + k_i, am)
					case:
						t_ib_arr[k_i] = compute_t_ib(dh, tfs, slot + k_i, am)
					}
				}
			}
			g := score_8_lanes(idx, d_arr, transmute(#simd[8]f32)t_ib_arr, transmute(#simd[8]f32)t_mlm_arr, tm, scorer)
			for k_i in 0 ..< 8 do gains[slot + k_i] = g[k_i]
			slot += 8
		}
	}
	for slot < hi {
		gains[slot] = score_posting(idx, docs[slot], tfs, slot, am, tm, scorer)
		slot += 1
	}
}

// L1-windowed SIMD block-TAAT. Docs are processed in fixed windows of `wtaat_window` internal doc ids; each
// window uses a 16 KiB accumulator plus a touched-bitset (no stamp array). Terms are applied in query order inside
// each window, so per-doc float summation order is identical to Exhaustive_TAAT (bit-exact). A whole window is
// skipped when its conservative upper bound (sum of per-term max block_max_gain over ACL-visible overlapping blocks
// + negative-prior horizon) is strictly < theta.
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
	blk:     [MAX_QUERY_TERMS]u32
	blk_end: [MAX_QUERY_TERMS]u32
	for qt, i in qterms {
		tm := &idx.terms[qt.term_id]
		blk[i] = tm.first_block
		blk_end[i] = tm.first_block + tm.block_count
		stats.blocks_total += u64(tm.block_count)
	}

	prior_coeff := scorer_prior_scale(idx, scorer) * sum_q_weight
	theta: f32 = -max(f32)
	has_theta := false
	gains: [BLOCK_SIZE]f32
	win_lo := 0

	for {
		// Jump straight to the next window that contains any remaining posting block.
		next_min := max(int)
		for i in 0 ..< n_q {
			if blk[i] < blk_end[i] {
				mn := int(idx.blocks[blk[i]].min_doc_id)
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
			term_ub: f32 = 0.0
			touched := false
			b := blk[i]
			for b < blk_end[i] && int(idx.blocks[b].min_doc_id) <= win_hi {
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
				tm := &idx.terms[qterms[i].term_id]
				qw := qterms[i].q_weight
				b := blk[i]
				for b < blk_end[i] && int(idx.blocks[b].min_doc_id) <= win_hi {
					h := &idx.blocks[b]
					if (h.block_acl_mask_or & query_acl_mask) == 0 {
						b += 1
						continue
					}
					n := decode_posting_block(idx.arena, h, &ws.decode_docs, &ws.decode_tfs)
					stats.blocks_decoded += 1
					lo, _ := find_doc_in_decoded(ws.decode_docs[:n], 0, n, u32(win_lo))
					hi_t := u32(min(win_hi + 1, int(max(u32))))
					hi, _ := find_doc_in_decoded(ws.decode_docs[:n], lo, n, hi_t)
					if lo < hi {
						block_gains(idx, &ws.decode_docs, &ws.decode_tfs, tm, h.active_fields_mask, scorer, lo, hi, query_acl_mask, &gains)
						for s in lo ..< hi {
							d := ws.decode_docs[s]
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
					}
					b += 1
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
		}

		// Blocks ending inside this window are fully consumed (processed or skipped); count ACL skips exactly once per block.
		for i in 0 ..< n_q {
			for blk[i] < blk_end[i] && int(idx.blocks[blk[i]].max_doc_id) <= win_hi {
				if (idx.blocks[blk[i]].block_acl_mask_or & query_acl_mask) == 0 {
					stats.blocks_acl_skipped += 1
				}
				blk[i] += 1
			}
		}
		win_lo += win
	}

	finalize_heap(ws, out)
}
