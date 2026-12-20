package main

// Gate K3: 4-Regime Head-to-Head Quality Shootout (Identical Unigram Tokenization & Postings).

import "core:fmt"
import "core:math"
import sy "../src"

Regime_Metrics :: struct {
	ndcg10:     f64,
	recall10:   f64,
	mrr10:      f64,
	decoy_rate: f64,
}

@(private)
compute_dcg :: proc(hits: []sy.Scored_Hit, rel_set: map[u32]f64, k: int) -> f64 {
	dcg: f64 = 0.0
	lim := min(k, len(hits))
	for i in 0 ..< lim {
		if r, ok := rel_set[hits[i].doc_id]; ok && r > 0 {
			dcg += (math.pow(2.0, r) - 1.0) / math.log2(f64(i) + 2.0)
		}
	}
	return dcg
}

@(private)
eval_ranked_list :: proc(hits: []sy.Scored_Hit, rel_set: map[u32]f64, decoy_set: map[u32]struct{}, k: int) -> (ndcg, rec, mrr, decoy: f64) {
	dcg := compute_dcg(hits, rel_set, k)
	// Ideal DCG
	rels := make([]f64, len(rel_set), context.temp_allocator)
	ri := 0
	for _, r in rel_set { rels[ri] = r; ri += 1 }
	for a in 1 ..< len(rels) {
		key := rels[a]; j := a - 1
		for j >= 0 && rels[j] < key { rels[j + 1] = rels[j]; j -= 1 }
		rels[j + 1] = key
	}
	idcg: f64 = 0.0
	ilim := min(k, len(rels))
	for i in 0 ..< ilim {
		idcg += (math.pow(2.0, rels[i]) - 1.0) / math.log2(f64(i) + 2.0)
	}
	ndcg = dcg / idcg if idcg > 0 else 0.0

	found_rel := 0
	first_rr: f64 = 0.0
	decoy_cnt := 0
	lim := min(k, len(hits))
	for i in 0 ..< lim {
		did := hits[i].doc_id
		if r, ok := rel_set[did]; ok && r > 0 {
			found_rel += 1
			if first_rr == 0.0 {
				first_rr = 1.0 / f64(i + 1)
			}
		}
		if decoy_set != nil && (did in decoy_set) {
			decoy_cnt += 1
		}
	}
	rec = f64(found_rel) / f64(max(1, len(rel_set)))
	mrr = first_rr
	decoy = f64(decoy_cnt) / f64(k)
	return
}

K3_NUM_ARMS :: 21

// Synthetic reproducible IR benchmark across 4 regimes (0: short excerpts, 1: long prose, 2: multi-field code + 1% ACL, 3: spam/stub decoys).
run_gate_k3_regime :: proc(regime: int) -> [K3_NUM_ARMS]Regime_Metrics {
	rng: u64 = u64(0x517cc1b727220a95) ~ (u64(regime + 1) * u64(0x9e3779b97f4a7c15))
	next_u :: proc(s: ^u64) -> u64 {
		s^ ~= s^ << 13; s^ ~= s^ >> 7; s^ ~= s^ << 17; return s^
	}

	N_DOCS  := 1000 if regime != 2 else 2000
	N_TERMS := 200
	N_Q     := 20

	docs := make([]sy.Raw_Doc, N_DOCS, context.temp_allocator)
	post_lists := make([][dynamic]sy.Raw_Posting, N_TERMS, context.temp_allocator)
	for ti in 0 ..< N_TERMS {
		post_lists[ti] = make([dynamic]sy.Raw_Posting, 0, 128, context.temp_allocator)
	}

	q_terms := make([][3]u32, N_Q, context.temp_allocator)
	q_lens  := make([]int, N_Q, context.temp_allocator)
	q_acls  := make([]u64, N_Q, context.temp_allocator)
	rels    := make([]map[u32]f64, N_Q)
	decoys  := make([]map[u32]struct{}, N_Q)
	defer {
		for &r in rels do delete(r)
		for &dc in decoys do delete(dc)
		delete(rels); delete(decoys)
	}

	for qi in 0 ..< N_Q {
		rels[qi] = make(map[u32]f64, 16)
		decoys[qi] = make(map[u32]struct{}, 32)
		q_terms[qi] = {u32(qi * 3), u32(qi * 3 + 1), u32(qi * 3 + 2)}
		q_lens[qi] = 2 if regime == 2 else (2 + (qi % 2))
		q_acls[qi] = 0x01 if regime == 2 else max(u64)
	}

	for i in 0 ..< N_DOCS {
		acl := u64(0x8000_0000_0000_0001) if (regime == 2 && (i % 100 == 0)) else u64(0x8000_0000_0000_0000)
		fl: [sy.MAX_FIELDS]u32
		switch regime {
		case 0: fl = {3, 8, 5, u32(40 + (next_u(&rng) % 60))}          // Short excerpts (40-100 tok)
		case 1: fl = {4, 10, 6, u32(500 + (next_u(&rng) % 3500))}       // Long multi-paragraph prose (500-4000 tok)
		case 2: fl = {u32(1 + next_u(&rng) % 3), u32(6 + next_u(&rng) % 14), 6, u32(80 + next_u(&rng) % 900)} // Code symbols
		case:   fl = {3, 8, 6, u32(120 + (next_u(&rng) % 500))}         // Spam & stub baseline
		}
		docs[i] = sy.Raw_Doc{ext_doc_id = u32(i), acl_mask = acl, field_len = fl}
	}

	// Add background zipf-like postings across terms 60..199 and common query terms
	for ti in 0 ..< N_TERMS {
		df_t := 8 + int(next_u(&rng) % 80)
		if regime == 2 && ti < 60 && (ti % 3 == 1) {
			df_t = 350 // Common second term in Foundry code queries (lambda ~ 0.18)
		}
		for _ in 0 ..< df_t {
			did := u32(next_u(&rng) % u64(N_DOCS))
			tf := [sy.MAX_FIELDS]u16{0, 0, 0, u16(1 + (next_u(&rng) % 3))}
			if regime == 2 && (ti % 3 == 1) && (next_u(&rng) % 4 == 0) {
				tf = {1, 0, 0, 0} // Common term appearing in unrelated ident!
			}
			append(&post_lists[ti], sy.Raw_Posting{did, tf})
		}
	}

	// Plant crisp regime-specific relevant documents vs distractors/decoys!
	for qi in 0 ..< N_Q {
		t0 := q_terms[qi][0]
		t1 := q_terms[qi][1]
		t2 := q_terms[qi][2]
		step_stride := 100 if regime == 2 else 1

		// 6 Relevant documents per query
		for r_k in 0 ..< 6 {
			did := u32((qi * 10 + r_k) * step_stride)
			if int(did) >= N_DOCS do did = u32((r_k * 100) % N_DOCS)
			if regime == 2 {
				// Code symbol: rare t0 defined in `ident` (+ `sig`), common t1 in `body`/`path`!
				docs[did].acl_mask |= 0x01
				docs[did].field_len = {2, 12, 6, u32(300 + r_k * 150)}
				append(&post_lists[t0], sy.Raw_Posting{did, {1, 1, 0, u16(1 + (r_k % 2))}})
				append(&post_lists[t1], sy.Raw_Posting{did, {0, 0, 1, 2}})
			} else if regime == 1 {
				// Long prose: needle in long 2800-3800 token chapter hitting ALL query concepts cleanly
				docs[did].field_len[3] = u32(2500 + r_k * 200)
				append(&post_lists[t0], sy.Raw_Posting{did, {1, 0, 0, 2}})
				append(&post_lists[t1], sy.Raw_Posting{did, {0, 1, 0, 2}})
				if q_lens[qi] == 3 do append(&post_lists[t2], sy.Raw_Posting{did, {0, 0, 0, 2}})
			} else {
				// Short excerpt / clean multi-concept
				append(&post_lists[t0], sy.Raw_Posting{did, {1, 1, 0, 1}})
				append(&post_lists[t1], sy.Raw_Posting{did, {0, 1, 0, 1}})
				if q_lens[qi] == 3 do append(&post_lists[t2], sy.Raw_Posting{did, {0, 0, 0, 2}})
			}
			rels[qi][did] = 2.0 if r_k < 2 else 1.0
		}

		// Plant regime decoys / partial distractors
		for d_k in 0 ..< 8 {
			did := u32(500 + qi * 20 + d_k)
			if regime == 2 {
				did = u32((qi * 10 + 6 + (d_k % 4)) * 100 % N_DOCS)
				docs[did].acl_mask |= 0x01
				// Decoy in code: common t1 in `ident` + rare t0 buried in huge body!
				docs[did].field_len = {2, 10, 6, 450}
				append(&post_lists[t1], sy.Raw_Posting{did, {2, 0, 0, 1}})
				append(&post_lists[t0], sy.Raw_Posting{did, {0, 0, 0, 1}})
			} else if regime == 3 {
				if d_k < 3 {
					// Single-term spammer tf=100 on common t1
					append(&post_lists[t1], sy.Raw_Posting{did, {0, 0, 0, 100}})
				} else if d_k < 6 {
					// 3-word title stub matching only t1 in ident with dl_body=0
					docs[did].field_len = {3, 0, 0, 0}
					append(&post_lists[t1], sy.Raw_Posting{did, {1, 0, 0, 0}})
				} else {
					// Unrelated short doc boosted on single term
					docs[did].field_len = {1, 0, 0, 10}
					append(&post_lists[t0], sy.Raw_Posting{did, {0, 0, 0, 4}})
				}
			} else if regime == 1 {
				// Partial short distractor matching ONLY t0 with high tf=18 in short 120-token stub
				docs[did].field_len = {2, 4, 2, 110}
				append(&post_lists[t0], sy.Raw_Posting{did, {0, 0, 0, 18}})
			} else {
				// Short excerpt partial high-TF single-concept distractor
				append(&post_lists[t0], sy.Raw_Posting{did, {0, 0, 0, 12}})
			}
			decoys[qi][did] = {}
		}
	}

	raw_terms := make([]sy.Raw_Term_Input, N_TERMS, context.temp_allocator)
	for ti in 0 ..< N_TERMS {
		raw_terms[ti] = sy.Raw_Term_Input{term_hash = u64(ti + 1), postings = post_lists[ti][:]}
	}

	weights := [sy.MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}
	s_idx_v12 := sy.syve_build_index(docs, raw_terms, weights, .BXQ_Plus, sy.DEFAULT_INDEX_CONFIG_V12)
	defer sy.syve_index_destroy(&s_idx_v12)
	s_idx_v13 := sy.syve_build_index(docs, raw_terms, weights, .ZF_BXQ_Plus, sy.DEFAULT_INDEX_CONFIG_V13)
	defer sy.syve_index_destroy(&s_idx_v13)
	o_idx := opp_build_index(docs, raw_terms, weights)
	defer opp_index_destroy(&o_idx)

	ws := sy.workspace_init(u32(N_DOCS), 64)
	defer sy.workspace_destroy(&ws)
	hits := make([dynamic]sy.Scored_Hit, 0, 32)
	defer delete(hits)

	results: [K3_NUM_ARMS]Regime_Metrics
	qb: [3]sy.Query_Term

	// Arms 0..2: BM25 opponents
	opps := [3]Opponent_Kind{.Opp_BM25F_Collapsed, .Opp_BM25F_Zaragoza, .Opp_BM25F_Plus}
	for opp, oi in opps {
		for qi in 0 ..< N_Q {
			for ti in 0 ..< q_lens[qi] do qb[ti] = sy.Query_Term{term_id = q_terms[qi][ti], q_weight = 1.0}
			opp_search(&o_idx, &ws, qb[:q_lens[qi]], q_acls[qi], 10, opp, &hits)
			nd, rc, mr, dc := eval_ranked_list(hits[:], rels[qi], decoys[qi], 10)
			results[oi].ndcg10 += nd / f64(N_Q)
			results[oi].recall10 += rc / f64(N_Q)
			results[oi].mrr10 += mr / f64(N_Q)
			results[oi].decoy_rate += dc / f64(N_Q)
		}
	}

	// Arms 3..15: all 13 zero-BM25 Syve contenders under v1.2 config (8 a016 + 5 v1.2)
	contenders := [13]sy.Scorer_Kind{
		.LGD_F_DF, .LGD_F_CTF, .SLGD_F_Plus, .BSPL_F_Plus, .DPH_F, .MLM_QLD_Bits, .LXQ_Plus, .BXQ_Plus,
		.O_SLGD_F_Plus, .ZF_SPL_F_Plus, .O_ZFX, .O_LXQ_Plus, .ZF_BXQ_Plus,
	}
	for sc, ci in contenders {
		sy.syve_retune_scorer(&s_idx_v12, sc)
		slot := 3 + ci
		for qi in 0 ..< N_Q {
			for ti in 0 ..< q_lens[qi] do qb[ti] = sy.Query_Term{term_id = q_terms[qi][ti], q_weight = 1.0}
			_ = sy.syve_search(&s_idx_v12, &ws, qb[:q_lens[qi]], q_acls[qi], 10, sc, .Block_Max_WAND, &hits)
			nd, rc, mr, dc := eval_ranked_list(hits[:], rels[qi], decoys[qi], 10)
			results[slot].ndcg10 += nd / f64(N_Q)
			results[slot].recall10 += rc / f64(N_Q)
			results[slot].mrr10 += mr / f64(N_Q)
			results[slot].decoy_rate += dc / f64(N_Q)
		}
	}

	// Arms 16..20: 5 v1.3 arms under DEFAULT_INDEX_CONFIG_V13 (ib_delta=0.10, k0=1.0, gamma_dir=1.5)
	v13_arms := [5]sy.Scorer_Kind{.O_SLGD_F_Plus, .ZF_SPL_F_Plus, .O_ZFX, .O_LXQ_Plus, .ZF_BXQ_Plus}
	for sc, ci in v13_arms {
		sy.syve_retune_scorer(&s_idx_v13, sc)
		slot := 16 + ci
		for qi in 0 ..< N_Q {
			for ti in 0 ..< q_lens[qi] do qb[ti] = sy.Query_Term{term_id = q_terms[qi][ti], q_weight = 1.0}
			_ = sy.syve_search(&s_idx_v13, &ws, qb[:q_lens[qi]], q_acls[qi], 10, sc, .Block_Max_WAND, &hits)
			nd, rc, mr, dc := eval_ranked_list(hits[:], rels[qi], decoys[qi], 10)
			results[slot].ndcg10 += nd / f64(N_Q)
			results[slot].recall10 += rc / f64(N_Q)
			results[slot].mrr10 += mr / f64(N_Q)
			results[slot].decoy_rate += dc / f64(N_Q)
		}
	}
	return results
}

@(private)
build_k3_regime_fixture :: proc(regime: int) -> (
	docs:      []sy.Raw_Doc,
	raw_terms: []sy.Raw_Term_Input,
	q_terms:   [][3]u32,
	q_lens:    []int,
	q_acls:    []u64,
	rels:      []map[u32]f64,
	decoys:    []map[u32]struct{},
) {
	rng: u64 = u64(0x517cc1b727220a95) ~ (u64(regime + 1) * u64(0x9e3779b97f4a7c15))
	next_u :: proc(s: ^u64) -> u64 {
		s^ ~= s^ << 13; s^ ~= s^ >> 7; s^ ~= s^ << 17; return s^
	}

	N_DOCS  := 1000 if regime != 2 else 2000
	N_TERMS :: 200
	N_Q     :: 20

	docs = make([]sy.Raw_Doc, N_DOCS, context.temp_allocator)
	post_lists := make([][dynamic]sy.Raw_Posting, N_TERMS, context.temp_allocator)
	for ti in 0 ..< N_TERMS {
		post_lists[ti] = make([dynamic]sy.Raw_Posting, 0, 128, context.temp_allocator)
	}

	q_terms = make([][3]u32, N_Q, context.temp_allocator)
	q_lens  = make([]int, N_Q, context.temp_allocator)
	q_acls  = make([]u64, N_Q, context.temp_allocator)
	rels    = make([]map[u32]f64, N_Q)
	decoys  = make([]map[u32]struct{}, N_Q)

	for qi in 0 ..< N_Q {
		rels[qi] = make(map[u32]f64, 16)
		decoys[qi] = make(map[u32]struct{}, 32)
		q_terms[qi] = {u32(qi * 3), u32(qi * 3 + 1), u32(qi * 3 + 2)}
		q_lens[qi] = 2 if regime == 2 else (2 + (qi % 2))
		q_acls[qi] = 0x01 if regime == 2 else max(u64)
	}

	for i in 0 ..< N_DOCS {
		acl := u64(0x8000_0000_0000_0001) if (regime == 2 && (i % 100 == 0)) else u64(0x8000_0000_0000_0000)
		fl: [sy.MAX_FIELDS]u32
		switch regime {
		case 0: fl = {3, 8, 5, u32(40 + (next_u(&rng) % 60))}
		case 1: fl = {4, 10, 6, u32(500 + (next_u(&rng) % 3500))}
		case 2: fl = {u32(1 + next_u(&rng) % 3), u32(6 + next_u(&rng) % 14), 6, u32(80 + next_u(&rng) % 900)}
		case:   fl = {3, 8, 6, u32(120 + (next_u(&rng) % 500))}
		}
		docs[i] = sy.Raw_Doc{ext_doc_id = u32(i), acl_mask = acl, field_len = fl}
	}

	for ti in 0 ..< N_TERMS {
		df_t := 8 + int(next_u(&rng) % 80)
		if regime == 2 && ti < 60 && (ti % 3 == 1) {
			df_t = 350
		}
		for _ in 0 ..< df_t {
			did := u32(next_u(&rng) % u64(N_DOCS))
			tf := [sy.MAX_FIELDS]u16{0, 0, 0, u16(1 + (next_u(&rng) % 3))}
			if regime == 2 && (ti % 3 == 1) && (next_u(&rng) % 4 == 0) {
				tf = {1, 0, 0, 0}
			}
			append(&post_lists[ti], sy.Raw_Posting{did, tf})
		}
	}

	for qi in 0 ..< N_Q {
		t0 := q_terms[qi][0]
		t1 := q_terms[qi][1]
		t2 := q_terms[qi][2]
		step_stride := 100 if regime == 2 else 1

		for r_k in 0 ..< 6 {
			did := u32((qi * 10 + r_k) * step_stride)
			if int(did) >= N_DOCS do did = u32((r_k * 100) % N_DOCS)
			if regime == 2 {
				docs[did].acl_mask |= 0x01
				docs[did].field_len = {2, 12, 6, u32(300 + r_k * 150)}
				append(&post_lists[t0], sy.Raw_Posting{did, {1, 1, 0, u16(1 + (r_k % 2))}})
				append(&post_lists[t1], sy.Raw_Posting{did, {0, 0, 1, 2}})
			} else if regime == 1 {
				docs[did].field_len[3] = u32(2500 + r_k * 200)
				append(&post_lists[t0], sy.Raw_Posting{did, {1, 0, 0, 2}})
				append(&post_lists[t1], sy.Raw_Posting{did, {0, 1, 0, 2}})
				if q_lens[qi] == 3 do append(&post_lists[t2], sy.Raw_Posting{did, {0, 0, 0, 2}})
			} else {
				append(&post_lists[t0], sy.Raw_Posting{did, {1, 1, 0, 1}})
				append(&post_lists[t1], sy.Raw_Posting{did, {0, 1, 0, 1}})
				if q_lens[qi] == 3 do append(&post_lists[t2], sy.Raw_Posting{did, {0, 0, 0, 2}})
			}
			rels[qi][did] = 2.0 if r_k < 2 else 1.0
		}

		for d_k in 0 ..< 8 {
			did := u32(500 + qi * 20 + d_k)
			if regime == 2 {
				did = u32((qi * 10 + 6 + (d_k % 4)) * 100 % N_DOCS)
				docs[did].acl_mask |= 0x01
				docs[did].field_len = {2, 10, 6, 450}
				append(&post_lists[t1], sy.Raw_Posting{did, {2, 0, 0, 1}})
				append(&post_lists[t0], sy.Raw_Posting{did, {0, 0, 0, 1}})
			} else if regime == 3 {
				if d_k < 4 {
					append(&post_lists[t0], sy.Raw_Posting{did, {0, 0, 0, 200}})
				} else {
					docs[did].field_len = {0, 0, 0, 2}
					append(&post_lists[t0], sy.Raw_Posting{did, {0, 0, 0, 1}})
				}
			} else {
				docs[did].field_len[3] = 25
				append(&post_lists[t0], sy.Raw_Posting{did, {0, 0, 0, 4}})
			}
			decoys[qi][did] = {}
		}
	}

	raw_terms = make([]sy.Raw_Term_Input, N_TERMS, context.temp_allocator)
	for ti in 0 ..< N_TERMS {
		raw_terms[ti] = sy.Raw_Term_Input{term_hash = u64(ti + 1), postings = post_lists[ti][:]}
	}
	return
}

// Quarantined diagnostic helper for a single K3-Synthetic regime using the EXACT same fixture as run_gate_k3_regime.
run_gate_k3_regime_diagnostic :: proc(regime: int, cfg: sy.Index_Config) -> [5]Regime_Metrics {
	docs, raw_terms, q_terms, q_lens, q_acls, rels, decoys := build_k3_regime_fixture(regime)
	defer {
		for &r in rels do delete(r)
		for &dc in decoys do delete(dc)
		delete(rels); delete(decoys)
	}
	N_Q := len(q_lens)
	weights := [sy.MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}
	s_idx := sy.syve_build_index(docs, raw_terms, weights, .ZF_BXQ_Plus, cfg)
	defer sy.syve_index_destroy(&s_idx)
	ws := sy.workspace_init(u32(len(docs)), 64)
	defer sy.workspace_destroy(&ws)
	hits := make([dynamic]sy.Scored_Hit, 0, 32)
	defer delete(hits)

	out: [5]Regime_Metrics
	qb: [3]sy.Query_Term
	v13_arms := [5]sy.Scorer_Kind{.O_SLGD_F_Plus, .ZF_SPL_F_Plus, .O_ZFX, .O_LXQ_Plus, .ZF_BXQ_Plus}
	for sc, ci in v13_arms {
		sy.syve_retune_scorer(&s_idx, sc)
		for qi in 0 ..< N_Q {
			for ti in 0 ..< q_lens[qi] do qb[ti] = sy.Query_Term{term_id = q_terms[qi][ti], q_weight = 1.0}
			_ = sy.syve_search(&s_idx, &ws, qb[:q_lens[qi]], q_acls[qi], 10, sc, .Block_Max_WAND, &hits)
			nd, rc, mr, dc := eval_ranked_list(hits[:], rels[qi], decoys[qi], 10)
			out[ci].ndcg10 += nd / f64(N_Q)
			out[ci].recall10 += rc / f64(N_Q)
			out[ci].mrr10 += mr / f64(N_Q)
			out[ci].decoy_rate += dc / f64(N_Q)
		}
	}
	return out
}

k3_arm_name :: proc(i: int) -> string {
	names := [K3_NUM_ARMS]string{
		"Opp0_BM25F_Collapsed",
		"Opp1_BM25F_Zaragoza",
		"Opp2_BM25F_Plus",
		"A1_LGD_F_DF",
		"A2_LGD_F_CTF",
		"A3_SLGD_F_Plus",
		"A4_BSPL_F_Plus",
		"B_DPH_F",
		"C_MLM_QLD_Bits",
		"D1_LXQ_Plus",
		"D2_BXQ_Plus",
		"V12_O_SLGD_F_Plus",
		"V12_ZF_SPL_F_Plus",
		"V12_O_ZFX",
		"V12_O_LXQ_Plus",
		"V12_ZF_BXQ_Plus",
		"V13_O_SLGD_F_Plus",
		"V13_ZF_SPL_F_Plus",
		"V13_O_ZFX",
		"V13_O_LXQ_Plus",
		"V13_ZF_BXQ_Plus",
	}
	return names[i]
}
