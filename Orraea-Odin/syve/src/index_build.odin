package syve

import "core:math"
import "core:math/bits"
import "core:slice"

syve_index_destroy :: proc(idx: ^Syve_Index) {
	if idx == nil do return
	delete(idx.docs_hot)
	delete(idx.docs_cold)
	delete(idx.ext_to_int)
	delete(idx.terms)
	delete(idx.term_hash_map)
	delete(idx.blocks)
	delete(idx.arena)
	idx^ = {}
}

@(private)
doc_len_bucket :: #force_inline proc "contextless" (total_len: u32) -> u32 {
	if total_len == 0 do return 0
	return u32(32 - bits.leading_zeros(total_len))
}

// Recompute conservative (+2 ULP) block_max_gain & Term_Meta.max_impact for any zero-BM25 Scorer_Kind.
syve_retune_scorer :: proc(idx: ^Syve_Index, scorer: Scorer_Kind) {
	if idx == nil do return
	idx.active_scorer = scorer
	tmp_docs: [BLOCK_SIZE]u32
	tmp_tfs:  [MAX_FIELDS][BLOCK_SIZE]u16

	for &t in idx.terms {
		term_max: f32 = 0.0
		end_blk := t.first_block + t.block_count
		for bi in t.first_block ..< end_blk {
			hdr := &idx.blocks[bi]
			n := decode_posting_block(idx.arena, hdr, &tmp_docs, &tmp_tfs)
			blk_max: f32 = 0.0
			for slot in 0 ..< n {
				g := score_posting(idx, tmp_docs[slot], &tmp_tfs, slot, hdr.active_fields_mask, &t, scorer)
				if g > blk_max do blk_max = g
			}
			hdr.block_max_gain = next_up_ulps_f32(blk_max, 2)
			if hdr.block_max_gain > term_max {
				term_max = hdr.block_max_gain
			}
		}
		t.max_impact = next_up_ulps_f32(term_max, 2)
	}
}

@(private)
median_f32_positive :: proc(vals: ^[dynamic]f32) -> f32 {
	w := 0
	for v in vals^ {
		if v > 0 {
			vals^[w] = v
			w += 1
		}
	}
	resize(vals, w)
	if w == 0 do return 1.0
	slice.sort(vals^[:])
	if (w & 1) == 1 {
		return vals^[w / 2]
	}
	return 0.5 * (vals^[w / 2 - 1] + vals^[w / 2])
}

syve_build_index :: proc(
	raw_docs:  []Raw_Doc,
	raw_terms: []Raw_Term_Input,
	weights:   [MAX_FIELDS]f32,
	scorer:    Scorer_Kind = .BXQ_Plus,
	cfg:       Index_Config = DEFAULT_INDEX_CONFIG_V13,
) -> Syve_Index {
	n_docs := len(raw_docs)
	idx := Syve_Index{
		num_docs      = u32(n_docs),
		weights       = weights,
		active_scorer = scorer,
		cfg           = cfg,
		zfspl_k0      = cfg.zfspl_k0,
		adaptive_cfg  = DEFAULT_ADAPTIVE_CONFIG,
		ext_to_int    = make(map[u32]u32, max(16, n_docs * 2)),
		term_hash_map = make(map[u64]u32, max(16, len(raw_terms) * 2)),
	}
	if n_docs == 0 do return idx

	// 1. Sort documents by (acl_mask, primary_len_bucket, ext_doc_id) cleanly
	Sort_Doc_Item :: struct {
		acl:    u64,
		bucket: u32,
		ext_id: u32,
		src_i:  int,
	}
	order := make([]Sort_Doc_Item, n_docs, context.temp_allocator)
	field_sum: [MAX_FIELDS]u64
	field_cnt: [MAX_FIELDS]u64
	total_toks: u64 = 0
	univ_acl: u64 = max(u64)

	for d, i in raw_docs {
		univ_acl &= d.acl_mask
		tot: u32 = 0
		for f in 0 ..< MAX_FIELDS {
			fl := d.field_len[f]
			tot += fl
			if fl > 0 {
				field_sum[f] += u64(fl)
				field_cnt[f] += 1
			}
		}
		total_toks += u64(tot)
		order[i] = Sort_Doc_Item{
			acl    = d.acl_mask,
			bucket = doc_len_bucket(tot),
			ext_id = d.ext_doc_id,
			src_i  = i,
		}
	}
	idx.total_tokens = max(u64(1), total_toks)
	idx.universal_acl_mask = univ_acl

	slice.sort_by(order, proc(a, b: Sort_Doc_Item) -> bool {
		if a.acl != b.acl do return a.acl < b.acl
		if a.bucket != b.bucket do return a.bucket < b.bucket
		return a.ext_id < b.ext_id
	})

	// Mean length per active field + normalized MLM Dirichlet weights
	gamma_dir_f64 := f64(cfg.mlm_gamma_dir)
	ib_delta_f64  := f64(cfg.ib_delta)
	ib_c_f64      := f64(cfg.ib_c)
	w_active_sum: f64 = 0.0
	for f in 0 ..< MAX_FIELDS {
		if field_cnt[f] > 0 && weights[f] > 0 {
			idx.avg_dl[f] = f64(field_sum[f]) / f64(field_cnt[f])
			idx.mu_dir[f] = gamma_dir_f64 * idx.avg_dl[f]
			w_active_sum += f64(weights[f])
		}
	}
	if w_active_sum > 0 {
		for f in 0 ..< MAX_FIELDS {
			if idx.avg_dl[f] > 0 && weights[f] > 0 {
				idx.alpha_dir[f] = f64(weights[f]) / w_active_sum
			}
		}
	}

	// Per-field MLM reference multiplier for an average-length doc (saturation unit: tf=1 at avg length == 1.0)
	{
		beta_avg: f64 = 0.0
		for f in 0 ..< MAX_FIELDS {
			if idx.avg_dl[f] > 0 && idx.alpha_dir[f] > 0 {
				beta_avg += idx.alpha_dir[f] * idx.mu_dir[f] / (idx.avg_dl[f] + idx.mu_dir[f])
			}
		}
		if beta_avg <= 0 do beta_avg = 1.0
		for f in 0 ..< MAX_FIELDS {
			if idx.avg_dl[f] > 0 && idx.alpha_dir[f] > 0 {
				r := idx.alpha_dir[f] / ((idx.avg_dl[f] + idx.mu_dir[f]) * beta_avg)
				idx.mlm_ref[f] = f32(r)
				idx.mlm_inv_ref[f] = f32(1.0 / r)
			}
		}
	}

	// 2. Populate reordered Doc_Hot (48 B) & Doc_Cold (24 B) with precomputed length multipliers
	idx.docs_hot = make([]Doc_Hot, n_docs)
	idx.docs_cold = make([]Doc_Cold, n_docs)

	for it, int_i in order {
		rd := raw_docs[it.src_i]
		idx.ext_to_int[rd.ext_doc_id] = u32(int_i)

		tot: u32 = 0
		beta_d: f64 = 0.0
		for f in 0 ..< MAX_FIELDS {
			fl := rd.field_len[f]
			tot += fl
			idx.docs_cold[int_i].field_len[f] = fl
			if idx.avg_dl[f] > 0 && idx.alpha_dir[f] > 0 {
				beta_d += idx.alpha_dir[f] * (idx.mu_dir[f] / (f64(fl) + idx.mu_dir[f]))
			}
		}
		if beta_d <= 0 do beta_d = 1.0
		if beta_d > 1.0 do beta_d = 1.0
		idx.docs_cold[int_i].total_len = tot

		dh := Doc_Hot{
			acl_mask   = rd.acl_mask,
			ext_doc_id = rd.ext_doc_id,
			log2_beta  = math.log2(f32(beta_d)),
		}
		if dh.log2_beta > 0 do dh.log2_beta = 0.0 // Ensure conservative <= 0 bound

		for f in 0 ..< MAX_FIELDS {
			fl := rd.field_len[f]
			if fl > 0 && idx.avg_dl[f] > 0 {
				dh.ib_mul[f] = f32(f64(weights[f]) * (ib_delta_f64 + math.log2(1.0 + ib_c_f64 * (idx.avg_dl[f] / f64(fl)))))
			}
			if idx.avg_dl[f] > 0 && idx.alpha_dir[f] > 0 {
				dh.mlm_mul[f] = f32(idx.alpha_dir[f] / ((f64(fl) + idx.mu_dir[f]) * beta_d))
			}
		}
		idx.docs_hot[int_i] = dh
	}

	// 3. Build Terms + 128-doc Compressed Blocks + Global Scaling Constants (kappa_lxq, kappa_bxq)
	n_terms := len(raw_terms)
	idx.terms = make([]Term_Meta, n_terms)
	blocks_dyn := make([dynamic]Posting_Block_Header, 0, max(16, n_terms))
	arena_dyn := make([dynamic]u8, 0, max(1024, n_terms * 64))

	Int_Posting :: struct {
		doc_id: u32,
		tf:     [MAX_FIELDS]u16,
	}
	sorted_posts := make([dynamic]Int_Posting, 0, 256, context.temp_allocator)
	blk_docs: [BLOCK_SIZE]u32
	blk_tfs:  [BLOCK_SIZE][MAX_FIELDS]u16

	m_slgd  := make([dynamic]f32, 0, max(8, n_terms), context.temp_allocator)
	m_bspl  := make([dynamic]f32, 0, max(8, n_terms), context.temp_allocator)
	m_qld   := make([dynamic]f32, 0, max(8, n_terms), context.temp_allocator)
	m_oslgd := make([dynamic]f32, 0, max(8, n_terms), context.temp_allocator)
	m_zfspl := make([dynamic]f32, 0, max(8, n_terms), context.temp_allocator)
	tmp_docs: [BLOCK_SIZE]u32
	tmp_tfs:  [MAX_FIELDS][BLOCK_SIZE]u16

	n_f64 := f64(n_docs)
	c_f64 := f64(idx.total_tokens)

	for rt, ti in raw_terms {
		idx.term_hash_map[rt.term_hash] = u32(ti)
		clear(&sorted_posts)
		for rp in rt.postings {
			if int_id, ok := idx.ext_to_int[rp.ext_doc_id]; ok {
				any_nz := false
				for f in 0 ..< MAX_FIELDS {
					if rp.tf[f] > 0 && idx.docs_cold[int_id].field_len[f] > 0 {
						any_nz = true
					}
				}
				if any_nz {
					append(&sorted_posts, Int_Posting{doc_id = int_id, tf = rp.tf})
				}
			}
		}
		if len(sorted_posts) == 0 do continue

		slice.sort_by(sorted_posts[:], proc(a, b: Int_Posting) -> bool {
			return a.doc_id < b.doc_id
		})

		// Coalesce duplicate doc_ids defensively while summing ctf
		w := 0
		ctf_u64: u64 = 0
		for p in sorted_posts {
			for f in 0 ..< MAX_FIELDS do ctf_u64 += u64(p.tf[f])
			if w > 0 && sorted_posts[w - 1].doc_id == p.doc_id {
				for f in 0 ..< MAX_FIELDS {
					sum_tf := u32(sorted_posts[w - 1].tf[f]) + u32(p.tf[f])
					sorted_posts[w - 1].tf[f] = u16(min(sum_tf, u32(max(u16))))
				}
			} else {
				sorted_posts[w] = p
				w += 1
			}
		}
		resize(&sorted_posts, w)

		df_u32 := u32(w)
		df_f64 := f64(df_u32)
		ctf_f64 := f64(max(ctf_u64, u64(df_u32)))
		burst := max(1.0, ctf_f64 / df_f64)
		lam_df := (df_f64 + 0.5) / (n_f64 + 1.0)
		lam_ctf := min(0.999999, (ctf_f64 + 0.5) / (n_f64 + 1.0))
		eps_1m := (n_f64 - df_f64 + 0.5) / (n_f64 + 1.0)
		rho_f64 := (n_f64 - df_f64 + 0.5) / (df_f64 + 0.5)
		ln1p_rho := math.ln(1.0 + rho_f64)
		log21p_rho := math.log2(1.0 + rho_f64)
		c_exc := rho_f64 * (0.5 - rho_f64 / 12.0) if rho_f64 < 1.0e-6 else (rho_f64 / ln1p_rho - 1.0)

		tm := Term_Meta{
			term_hash            = rt.term_hash,
			ctf                  = ctf_u64,
			df                   = df_u32,
			first_block          = u32(len(blocks_dyn)),
			inv_lambda_df        = f32(1.0 / lam_df),
			inv_lambda_ctf       = f32(1.0 / lam_ctf),
			log2_lambda_df       = f32(math.log2(lam_df)),
			eps_one_minus_lambda = f32(eps_1m),
			alpha_burst_slgd     = f32(SLGD_ALPHA_0 * (1.0 + BURST_GAMMA * math.ln(burst))),
			alpha_burst_bspl     = f32(BSPL_ALPHA_0 * (1.0 + BURST_GAMMA * math.ln(burst))),
			inv_prob_c           = f32(c_f64 / ctf_f64),
			rho_odds             = f32(rho_f64),
			ln_1p_rho            = f32(ln1p_rho),
			log2_1p_rho          = f32(log21p_rho),
			c_spl_excess         = f32(c_exc),
			alpha_burst_zfspl    = f32(ZFSPL_BURST_ALPHA * math.ln(burst)),
		}

		max_slgd_t:  f32 = 0.0
		max_bspl_t:  f32 = 0.0
		max_qld_t:   f32 = 0.0
		max_oslgd_t: f32 = 0.0
		max_zfspl_t: f32 = 0.0

		pos := 0
		for pos < w {
			cnt := min(BLOCK_SIZE, w - pos)
			acl_or: u64 = 0
			max_neg_p: f32 = -max(f32)
			for k in 0 ..< cnt {
				p := sorted_posts[pos + k]
				blk_docs[k] = p.doc_id
				blk_tfs[k] = p.tf
				dh := &idx.docs_hot[p.doc_id]
				acl_or |= dh.acl_mask
				if dh.log2_beta > max_neg_p do max_neg_p = dh.log2_beta
			}
			if max_neg_p > 0 do max_neg_p = 0.0

			hdr := Posting_Block_Header{
				bmax_neg_prior    = max_neg_p,
				block_acl_mask_or = acl_or,
			}
			encode_posting_block(&arena_dyn, blk_docs[:cnt], blk_tfs[:cnt], &hdr)

			// Measure SLGD / BSPL / MLM-QLD maxima on first decode to derive global kappa_lxq / kappa_bxq cleanly
			dn := decode_posting_block(arena_dyn[:], &hdr, &tmp_docs, &tmp_tfs)
			for s in 0 ..< dn {
				d := tmp_docs[s]
				dh := &idx.docs_hot[d]
				t_ib, t_mlm := compute_t_ib_and_mlm(&idx, dh, &tmp_tfs, s, hdr.active_fields_mask)
				g1 := score_slgd_from_t(t_ib, &tm)
				g2 := score_bspl_from_t(t_ib, &tm)
				g3 := fast_log2_f32(1.0 + t_mlm * tm.inv_prob_c) if t_mlm > 0 else f32(0.0)
				g4 := score_oslgd_from_t(t_ib, &tm)
				g5 := score_zfspl_from_t(t_ib, &tm, idx.zfspl_k0)
				if g1 > max_slgd_t  do max_slgd_t = g1
				if g2 > max_bspl_t  do max_bspl_t = g2
				if g3 > max_qld_t   do max_qld_t = g3
				if g4 > max_oslgd_t do max_oslgd_t = g4
				if g5 > max_zfspl_t do max_zfspl_t = g5
			}

			append(&blocks_dyn, hdr)
			pos += cnt
		}
		tm.block_count = u32(len(blocks_dyn)) - tm.first_block
		idx.terms[ti] = tm

		append(&m_slgd,  max_slgd_t)
		append(&m_bspl,  max_bspl_t)
		append(&m_qld,   max_qld_t)
		append(&m_oslgd, max_oslgd_t)
		append(&m_zfspl, max_zfspl_t)
	}

	med_slgd  := median_f32_positive(&m_slgd)
	med_bspl  := median_f32_positive(&m_bspl)
	med_qld   := median_f32_positive(&m_qld)
	med_oslgd := median_f32_positive(&m_oslgd)
	med_zfspl := median_f32_positive(&m_zfspl)
	idx.kappa_lxq   = med_slgd  / med_qld   if med_qld   > 0 else 1.0
	idx.kappa_bxq   = med_bspl  / med_qld   if med_qld   > 0 else 1.0
	idx.kappa_oz    = med_oslgd / med_zfspl if med_zfspl > 0 else 1.0
	idx.kappa_olxq  = med_oslgd / med_qld   if med_qld   > 0 else 1.0
	idx.kappa_zfbxq = med_zfspl / med_qld   if med_qld   > 0 else 1.0

	idx.blocks = make([]Posting_Block_Header, len(blocks_dyn))
	copy(idx.blocks, blocks_dyn[:])
	delete(blocks_dyn)

	idx.arena = make([]u8, len(arena_dyn))
	copy(idx.arena, arena_dyn[:])
	delete(arena_dyn)

	syve_retune_scorer(&idx, scorer)
	return idx
}
