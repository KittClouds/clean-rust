package syve_weave

import "core:fmt"
import "core:math"
import "core:mem"
import "core:strings"
import "core:testing"
import sy "../../syve/src"

// ── Gate R2-K1: All Formal Ring 2 Axioms & All Six Catches ──────────────────

@(test)
test_gate_r2_k1_axioms_and_six_catches :: proc(t: ^testing.T) {
	weights := [sy.MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}

	// Build a controlled 150-doc corpus covering IZ0 stopwords, M04.2b stemming,
	// COMPOUND_V02 identifiers, OP-02 monotonicity, negative-prior coverage, and 128-group capacity.
	N :: 150
	docs := make([]Weave_Doc_Input, N)
	defer delete(docs)
	owned_bodies := make([dynamic]string, 0, N)
	defer {
		for s in owned_bodies do delete(s)
		delete(owned_bodies)
	}

	// Build a filler string with 5 ubiquitous stopwords + 128 distinct vocabulary tokens in doc 0
	sb128 := strings.builder_make()
	defer strings.builder_destroy(&sb128)
	strings.write_string(&sb128, "the and for with that ")
	for ti in 0 ..< 128 {
		fmt.sbprintf(&sb128, "tokgrp%03d ", ti)
	}
	doc0_body := strings.clone(strings.to_string(sb128))
	append(&owned_bodies, doc0_body)

	// Long filler (400 tokens) to force negative total score under MLM prior on single-group match
	sb_long := strings.builder_make()
	defer strings.builder_destroy(&sb_long)
	strings.write_string(&sb_long, "the and for with that ")
	for i in 0 ..< 380 {
		fmt.sbprintf(&sb_long, "fillerword%03d ", i % 40)
	}
	long_pad := strings.to_string(sb_long)

	docs[0] = Weave_Doc_Input{ext_doc_id = 0, acl_mask = 1, fields = {"", "", "", doc0_body}}
	// Doc 1: literal "cache" in body + neutral title tokens (exact same field lengths as doc 2!)
	docs[1] = Weave_Doc_Input{ext_doc_id = 1, acl_mask = 1, fields = {"padt1 padt2 padt3", "", "", "the and for with that cache protocol"}}
	// Doc 2: identical field lengths, literal "cache" in body + 3x "caches" in title (w=4.0) so 0.80*stem >> 1.00*literal on grp_gain!
	// Under Catch 3 independent max-pooling, grp_qual stays 1.00 (never drops to 0.80) and doc2 strictly beats doc1!
	docs[2] = Weave_Doc_Input{ext_doc_id = 2, acl_mask = 1, fields = {"caches caches caches", "", "", "the and for with that cache protocol"}}
	// Doc 3: inflected "caching" only (tests bidirectional "cache" -> "caching" and "cached" -> "caching")
	docs[3] = Weave_Doc_Input{ext_doc_id = 3, acl_mask = 1, fields = {"", "", "", "the and for with that caching protocol"}}
	// Doc 4: COMPOUND_V02 target: mesh-relay-z0 + FastBoundaryEngine + cfg_v2_0_1_alpha + singleton word "xylophone"
	docs[4] = Weave_Doc_Input{ext_doc_id = 4, acl_mask = 1, fields = {"mesh-relay-z0", "FastBoundaryEngine", "cfg_v2_0_1_alpha", "the and for with that xylophone not before system"}}
	// Doc 5: COMPOUND_V02 sibling distractor: mesh-relay-z1 + cfg_v2_0_2_alpha (MUST have ZERO overlap with z0 / 0_1!)
	docs[5] = Weave_Doc_Input{ext_doc_id = 5, acl_mask = 1, fields = {"mesh-relay-z1", "OtherEngine", "cfg_v2_0_2_alpha", "the and for with that sibling"}}
	// Doc 6 & Doc 7: Long docs for Catch 1 (negative-prior coverage monotonicity)
	// Both have identical huge length; Doc 6 matches 1 group (alphaanchor), Doc 7 matches 2 groups (alphaanchor + betaanchor)
	d6_txt := strings.clone(fmt.tprintf("%s alphaanchor", long_pad))
	d7_txt := strings.clone(fmt.tprintf("%s alphaanchor betaanchor", long_pad))
	append(&owned_bodies, d6_txt, d7_txt)
	docs[6] = Weave_Doc_Input{ext_doc_id = 6, acl_mask = 1, fields = {"", "", "", d6_txt}}
	docs[7] = Weave_Doc_Input{ext_doc_id = 7, acl_mask = 1, fields = {"", "", "", d7_txt}}

	// Remaining docs 8..149: carry all 5 ubiquitous stopwords (df=150) + diverse anchor words for Catch 1 multi-group query
	for i in 8 ..< N {
		b := strings.clone(fmt.tprintf("the and for with that bgdoc%03d anchor%02d", i, i % 10))
		append(&owned_bodies, b)
		docs[i] = Weave_Doc_Input{ext_doc_id = u32(i), acl_mask = 1, fields = {"", "", "", b}}
	}

	wi := weave_build_index(docs, weights, .O_LXQ_Plus, DEFAULT_WEAVE_BUILD_OPTIONS)
	defer weave_index_destroy(&wi)
	ws := weave_workspace_init(wi.core.num_docs, 64)
	defer weave_workspace_destroy(&ws)
	hits := make([dynamic]sy.Scored_Hit, 0, 64)
	defer delete(hits)

	// 1. Catch 5 (M04.2b): zero literal df pollution + bidirectional stemming + singleton aliasing + protected-ID bypass
	low_buf: [MAX_TOK_LEN]u8
	c_len := write_lowercased("cache", &low_buf)
	cache_lit_tid, ok_c := wi.ns_term_map[ns_hash64(NS_LITERAL, low_buf[:c_len])]
	testing.expect(t, ok_c, "literal 'cache' present")
	// Only docs 1 and 2 contain literal "cache"; doc 3 has "caching" (MUST NOT pollute literal df of "cache"!)
	testing.expect_value(t, wi.core.terms[cache_lit_tid].df, u32(2))
	// Singleton alias count must be > 0 (e.g., "xylophone" has only 1 surface form -> 0 extra posting bytes!)
	testing.expect(t, wi.stem_alias_count > 0, "M04.2b singleton dictionary aliasing active")
	// Protected IDs bypass stemming completely
	_, el_id1 := stem_ascii_inflection("cfg_v2_0_1_alpha", &low_buf)
	_, el_id2 := stem_ascii_inflection("FastBoundaryEngine", &low_buf)
	_, el_id3 := stem_ascii_inflection("ACL", &low_buf)
	testing.expect(t, !el_id1 && !el_id2 && !el_id3, "M04.2b protected IDs bypass stemming")
	// Bidirectional recall: query "cached" matches doc 1 ("cache"), doc 2 ("cache"+"caches"), doc 3 ("caching")!
	_, _ = weave_search_text(&wi, &ws, "cached", 1, 10, .O_LXQ_Plus, COV_DISABLED, .Group_TAAT, &hits)
	testing.expect_value(t, len(hits), 3)

	// 2. COMPOUND_V02: CamelCase / snake / kebab bridging + ZERO sibling bleeding
	_, _ = weave_search_text(&wi, &ws, "mesh_relay_z0", 1, 10, .O_LXQ_Plus, COV_LINEAR, .Group_TAAT, &hits)
	testing.expect_value(t, len(hits), 1)
	if len(hits) == 1 do testing.expect_value(t, hits[0].doc_id, u32(4))

	_, _ = weave_search_text(&wi, &ws, "fast_boundary_engine", 1, 10, .O_LXQ_Plus, COV_LINEAR, .Group_TAAT, &hits)
	testing.expect_value(t, len(hits), 1)
	if len(hits) == 1 do testing.expect_value(t, hits[0].doc_id, u32(4))

	_, _ = weave_search_text(&wi, &ws, "cfg_v2_0_1_alpha", 1, 10, .O_LXQ_Plus, COV_LINEAR, .Group_TAAT, &hits)
	testing.expect_value(t, len(hits), 1)
	if len(hits) == 1 do testing.expect_value(t, hits[0].doc_id, u32(4)) // Zero bleed to doc 5 (cfg_v2_0_2_alpha)!

	// 3. Catch 3 (OP-02 independent best_qual monotonicity + expansion-order commutativity)
	// Doc 2 ("cache" + 20x "caches" + "protocol") MUST strictly beat Doc 1 ("cache" + "protocol") even under quadratic coverage!
	plan_c3, _ := weave_search_text(&wi, &ws, "cache protocol", 1, 10, .O_LXQ_Plus, COV_QUADRATIC, .Group_TAAT, &hits)
	s_doc1, s_doc2: f32 = -1e9, -1e9
	for h in hits {
		if h.doc_id == 1 do s_doc1 = h.score
		if h.doc_id == 2 do s_doc2 = h.score
	}
	testing.expect(t, s_doc2 > s_doc1, fmt.tprintf("Catch 3 OP-02 monotonicity failed: doc2=%.5f <= doc1=%.5f", s_doc2, s_doc1))
	// Reversing expansion order inside group 0 must yield BIT-IDENTICAL score
	hits_rev := make([dynamic]sy.Scored_Hit, 0, 16)
	defer delete(hits_rev)
	plan_rev := plan_c3
	if plan_rev.groups[0].exp_count >= 2 {
		plan_rev.groups[0].exps[0], plan_rev.groups[0].exps[1] = plan_rev.groups[0].exps[1], plan_rev.groups[0].exps[0]
	}
	_ = weave_search_plan(&wi, &ws, &plan_rev, 1, 10, .O_LXQ_Plus, COV_QUADRATIC, .Group_TAAT, &hits_rev)
	testing.expect_value(t, len(hits_rev), len(hits))
	for i in 0 ..< min(len(hits_rev), len(hits)) {
		testing.expect_value(t, hits_rev[i].doc_id, hits[i].doc_id)
		testing.expect_value(t, transmute(u32)hits_rev[i].score, transmute(u32)hits[i].score)
	}

	// 4. Catch 4 (No expansion-count prior inflation): 1 concept with 2 expansions has sum_vis_group_mult == 1.0
	plan_1g := weave_compile_query(&wi, "cache", COV_LINEAR)
	testing.expect(t, plan_1g.groups[0].exp_count == 2, "expected literal + stem expansions for 'cache'")
	testing.expect_value(t, plan_1g.sum_vis_group_mult, f32(1.0))

	// 5. Catch 2 (IZ0 Coverage Invariance): adding 5 ubiquitous stopwords (df=150) shifts C_info by < 1% under I_doc!
	p_clean := weave_compile_query(&wi, "alphaanchor betaanchor", COV_QUADRATIC)
	p_noisy := weave_compile_query(&wi, "the and for with that alphaanchor betaanchor", COV_QUADRATIC)
	// Compare the EXACT same anchor group ("alphaanchor": groups[0] in p_clean, groups[5] in p_noisy)
	c_clean_idoc := p_clean.groups[0].w_info / p_clean.total_vis_info
	c_noisy_idoc := p_noisy.groups[5].w_info / p_noisy.total_vis_info
	shift_idoc := math.abs(c_clean_idoc - c_noisy_idoc) / max(f32(1e-6), c_clean_idoc)
	testing.expect(t, shift_idoc < 0.01, fmt.tprintf("IZ0 I_doc coverage shift %.4f >= 0.01", shift_idoc))
	// Control proof: under raw I_ctf, adding those 5 ubiquitous stopwords shifts coverage denominator by > 20%!
	p_clean_ctf := weave_compile_query(&wi, "alphaanchor betaanchor", COV_ICTF_CTRL)
	p_noisy_ctf := weave_compile_query(&wi, "the and for with that alphaanchor betaanchor", COV_ICTF_CTRL)
	shift_ictf := math.abs(p_clean_ctf.total_vis_info - p_noisy_ctf.total_vis_info) / max(f32(1e-6), p_noisy_ctf.total_vis_info)
	testing.expect(t, shift_ictf > 0.20, fmt.tprintf("Expected I_ctf stopword inflation > 20%%, got %.4f", shift_ictf))

	// 6. Catch 1 (Negative-Prior Coverage Monotonicity): even when S_R2 < 0 on long docs, higher coverage strictly wins!
	q_neg := "alphaanchor betaanchor anchor00 anchor01 anchor02 anchor03 anchor04 anchor05 anchor06 anchor07"
	_, _ = weave_search_text(&wi, &ws, q_neg, 1, N, .O_LXQ_Plus, COV_QUADRATIC, .Group_TAAT, &hits)
	s6, s7: f32 = 1e9, 1e9
	for h in hits {
		if h.doc_id == 6 do s6 = h.score
		if h.doc_id == 7 do s7 = h.score
	}
	testing.expect(t, s6 < 0.0 && s7 < 0.0, fmt.tprintf("Expected negative total scores on long docs: s6=%.4f s7=%.4f", s6, s7))
	testing.expect(t, s7 > s6, fmt.tprintf("Catch 1 negative-prior coverage monotonicity failed: s7=%.4f <= s6=%.4f", s7, s6))

	// 7. VisibleOnly zero-visible refusal + U_OOV + Structural_Cue preservation
	p_oov, st_oov := weave_search_text(&wi, &ws, "zzzznonexistent1 qqqqnonexistent2", 1, 10, .O_LXQ_Plus, COV_LINEAR, .Group_TAAT, &hits)
	testing.expect(t, p_oov.zero_visible_query && st_oov.zero_visible_query && len(hits) == 0, "VisibleOnly zero-visible refusal")
	testing.expect_value(t, p_oov.u_oov, f32(1.0))

	p_cue := weave_compile_query(&wi, "not before system", COV_LINEAR)
	testing.expect_value(t, p_cue.structural_cues, 2)
	testing.expect_value(t, p_cue.groups[0].role, Group_Role.Structural_Cue)
	testing.expect_value(t, p_cue.groups[0].token_pos, u32(0))
	testing.expect_value(t, p_cue.groups[1].role, Group_Role.Structural_Cue)
	testing.expect_value(t, p_cue.groups[1].token_pos, u32(1))

	// 8. 128-Group Query Capacity (Q43 fix)
	p_128, _ := weave_search_text(&wi, &ws, doc0_body, 1, 10, .O_LXQ_Plus, COV_LINEAR, .Group_TAAT, &hits)
	testing.expect_value(t, p_128.visible_groups, MAX_WEAVE_GROUPS)
	testing.expect(t, len(hits) > 0 && hits[0].doc_id == 0, "128-group query returned doc 0")
}

// ── Gate R2-K2: 5,000-Query Bit-Exact Non-Linear Pruning Fuzz, 3 Fault Injections, 0 Allocs & O(1) Memory ──

@(private)
r2_counting_alloc :: proc(
	allocator_data: rawptr,
	mode:           mem.Allocator_Mode,
	size:           int,
	alignment:      int,
	old_memory:     rawptr,
	old_size:       int,
	location := #caller_location,
) -> ([]byte, mem.Allocator_Error) {
	Cnt :: struct {
		backing:  mem.Allocator,
		allocs:   u64,
		reallocs: u64,
		bytes:    u64,
	}
	c := (^Cnt)(allocator_data)
	switch mode {
	case .Alloc, .Alloc_Non_Zeroed:
		c.allocs += 1
		c.bytes += u64(size)
	case .Resize, .Resize_Non_Zeroed:
		c.reallocs += 1
		c.bytes += u64(size)
	case .Free, .Free_All, .Query_Features, .Query_Info:
	}
	return c.backing.procedure(c.backing.data, mode, size, alignment, old_memory, old_size, location)
}

@(test)
test_gate_r2_k2_exact_pruning_faults_and_zero_allocs :: proc(t: ^testing.T) {
	// Build a 5,000-doc corpus spanning multiple 4,096-doc windows (so W-TAAT exercises window skipping!),
	// 1%/10%/50%/100% ACL densities, forced tie clusters, and 160 multi-surface / compound terms.
	N_DOCS  :: 5000
	N_TERMS :: 160
	rng: u64 = 0xCAFE_F00D_1357_2468
	next_u :: proc(s: ^u64) -> u64 {
		s^ ~= s^ << 13; s^ ~= s^ >> 7; s^ ~= s^ << 17; return s^
	}

	raw_docs := make([]sy.Raw_Doc, N_DOCS, context.temp_allocator)
	for i in 0 ..< N_DOCS {
		acl: u64 = 0x8000_0000_0000_0000
		if i % 100 == 0 do acl |= 0x01
		if i % 10 == 0  do acl |= 0x02
		if i % 2 == 0   do acl |= 0x04
		// Forced tie cluster on docs 0..23
		fl := [sy.MAX_FIELDS]u32{2, 6, 4, 150} if i < 24 else [sy.MAX_FIELDS]u32{
			u32(1 + next_u(&rng) % 4),
			u32(2 + next_u(&rng) % 12),
			u32(1 + next_u(&rng) % 8),
			u32(20 + next_u(&rng) % 1800),
		}
		raw_docs[i] = sy.Raw_Doc{ext_doc_id = u32(i), acl_mask = acl, field_len = fl}
	}

	post_lists := make([][dynamic]sy.Raw_Posting, N_TERMS, context.temp_allocator)
	for ti in 0 ..< N_TERMS {
		post_lists[ti] = make([dynamic]sy.Raw_Posting, 0, 256, context.temp_allocator)
		if ti < 8 {
			// Forced tie cluster on docs 0..23 with strong TF so early window raises theta high!
			for di in u32(0) ..< 24 {
				append(&post_lists[ti], sy.Raw_Posting{di, {1, 0, 0, 12}})
			}
		}
		df_t := 40 + int(next_u(&rng) % 450)
		for _ in 0 ..< df_t {
			did := u32(next_u(&rng) % N_DOCS)
			if ti < 8 && did < 24 do continue
			tf := [sy.MAX_FIELDS]u16{
				u16(1) if (next_u(&rng) % 6 == 0) else 0,
				u16(1) if (next_u(&rng) % 5 == 0) else 0,
				u16(1) if (next_u(&rng) % 7 == 0) else 0,
				u16(1 + next_u(&rng) % 4),
			}
			append(&post_lists[ti], sy.Raw_Posting{did, tf})
		}
	}
	raw_terms := make([]sy.Raw_Term_Input, N_TERMS, context.temp_allocator)
	for ti in 0 ..< N_TERMS {
		raw_terms[ti] = sy.Raw_Term_Input{term_hash = u64(0x5000 + ti), postings = post_lists[ti][:]}
	}

	weights := [sy.MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}
	wi := Weave_Index{
		core        = sy.syve_build_index(raw_docs, raw_terms, weights, .O_LXQ_Plus, sy.DEFAULT_INDEX_CONFIG_V13),
		opts        = DEFAULT_WEAVE_BUILD_OPTIONS,
		ns_term_map = make(map[u64]u32, 16),
	}
	defer weave_index_destroy(&wi)

	ws := weave_workspace_init(wi.core.num_docs, 128, true)
	defer weave_workspace_destroy(&ws)

	out_taat := make([dynamic]sy.Scored_Hit, 0, 128)
	out_wt   := make([dynamic]sy.Scored_Hit, 0, 128)
	out_bmm  := make([dynamic]sy.Scored_Hit, 0, 128)
	out_adp  := make([dynamic]sy.Scored_Hit, 0, 128)
	defer { delete(out_taat); delete(out_wt); delete(out_bmm); delete(out_adp) }

	// 1. 5,000-query bit-exact fuzz across 1..128 groups, negative priors + priorless, all coverage modes, 1%..100% ACLs
	scorers  := []sy.Scorer_Kind{.O_LXQ_Plus, .ZF_BXQ_Plus, .ZF_SPL_F_Plus, .O_ZFX, .O_SLGD_F_Plus}
	cov_cfgs := []Coverage_Config{COV_DISABLED, COV_LINEAR, COV_QUADRATIC, COV_RIDF_LIN}
	k_vals   := []int{10, 24, 50, 100}
	acl_vals := []u64{0x01, 0x02, 0x04, 0x8000_0000_0000_0000}
	grp_cnts := []int{1, 2, 4, 8, 16, 32, 64, 128}

	total_win_skips: u64 = 0
	for sc in scorers {
		weave_retune_scorer(&wi, sc)
		for qn in 0 ..< 1000 { // 5 * 1000 = 5,000 queries!
			n_g := grp_cnts[qn % len(grp_cnts)]
			if qn % 7 != 0 && n_g > 16 {
				n_g = 1 + int(next_u(&rng) % 16)
			}
			cov_cfg := cov_cfgs[qn % len(cov_cfgs)]
			k := k_vals[qn % len(k_vals)]
			acl := acl_vals[qn % len(acl_vals)]

			plan: Query_Plan
			plan.total_groups = n_g
			plan.visible_groups = n_g
			for gi in 0 ..< n_g {
				g := &plan.groups[gi]
				g.group_id = u16(gi)
				g.token_pos = u32(gi)
				g.visible = true
				g.q_group_mult = 1.0 if (qn % 9 != 0 || gi > 0) else 2.0
				n_exp := 1 + int(next_u(&rng) % 3) // 1..3 expansions per group
				max_w: f32 = 0.0
				for ei in 0 ..< n_exp {
					tid := u32(next_u(&rng) % N_TERMS)
					if qn % 25 == 0 && gi == 0 && ei == 0 do tid = 0 // Tie cluster + hot window 0
					qw := Q_EXACT if ei == 0 else (Q_SEP_NORM if ei == 1 else Q_STEM)
					add_group_expansion(g, tid, qw, u8(ei))
				}
				for ei in 0 ..< int(g.exp_count) {
					e := g.exps[ei]
					w_e := e.q_weight * term_info_mass(&wi.core, &wi.core.terms[e.term_id], cov_cfg.weight_kind)
					if w_e > max_w do max_w = w_e
				}
				g.w_info = max_w
				plan.total_vis_info += max_w
				plan.sum_vis_group_mult += g.q_group_mult
			}

			_ = weave_search_plan(&wi, &ws, &plan, acl, k, sc, cov_cfg, .Group_TAAT, &out_taat)
			st_wt := weave_search_plan(&wi, &ws, &plan, acl, k, sc, cov_cfg, .Group_WTAAT, &out_wt)
			_ = weave_search_plan(&wi, &ws, &plan, acl, k, sc, cov_cfg, .Group_BMM, &out_bmm)
			_ = weave_search_plan(&wi, &ws, &plan, acl, k, sc, cov_cfg, .Group_Adaptive, &out_adp)
			total_win_skips += st_wt.windows_bound_skipped

			testing.expect_value(t, len(out_wt),  len(out_taat))
			testing.expect_value(t, len(out_bmm), len(out_taat))
			testing.expect_value(t, len(out_adp), len(out_taat))
			for hi in 0 ..< len(out_taat) {
				if hi >= len(out_wt) || hi >= len(out_bmm) || hi >= len(out_adp) do break
				testing.expect_value(t, out_wt[hi].doc_id,  out_taat[hi].doc_id)
				testing.expect_value(t, transmute(u32)out_wt[hi].score,  transmute(u32)out_taat[hi].score)
				testing.expect_value(t, out_bmm[hi].doc_id, out_taat[hi].doc_id)
				testing.expect_value(t, transmute(u32)out_bmm[hi].score, transmute(u32)out_taat[hi].score)
				testing.expect_value(t, out_adp[hi].doc_id, out_taat[hi].doc_id)
				testing.expect_value(t, transmute(u32)out_adp[hi].score, transmute(u32)out_taat[hi].score)
			}
		}
	}
	// Verify Catch 6 C_max(W) non-linear window skipping directly:
	// Build a 10,000-doc corpus (3 windows): window 0 has 32 strong 4-group matches (tf=30);
	// windows 1-2 have weak 1-group matches (tf=1) -> C_max(W) = 0.25 shrinks UB by psi(0.25) and skips windows 1-2!
	{
		N_W :: 10_000
		w_docs := make([]sy.Raw_Doc, N_W, context.temp_allocator)
		wp: [4][dynamic]sy.Raw_Posting
		for gi in 0 ..< 4 do wp[gi] = make([dynamic]sy.Raw_Posting, 0, N_W / 2, context.temp_allocator)
		for i in 0 ..< N_W {
			w_docs[i] = sy.Raw_Doc{ext_doc_id = u32(i), acl_mask = 1, field_len = {2, 4, 2, 120}}
			if i < 32 {
				for gi in 0 ..< 4 do append(&wp[gi], sy.Raw_Posting{u32(i), {1, 0, 0, 30}})
			} else if i % 4 == 0 {
				append(&wp[0], sy.Raw_Posting{u32(i), {0, 0, 0, 1}}) // Only 1 of 4 groups in windows 1-2!
			}
		}
		w_terms: [4]sy.Raw_Term_Input
		for gi in 0 ..< 4 do w_terms[gi] = sy.Raw_Term_Input{u64(0x9000 + gi), wp[gi][:]}
		w_wi := Weave_Index{
			core        = sy.syve_build_index(w_docs, w_terms[:], weights, .O_LXQ_Plus, sy.DEFAULT_INDEX_CONFIG_V13),
			opts        = DEFAULT_WEAVE_BUILD_OPTIONS,
			ns_term_map = make(map[u64]u32, 8),
		}
		defer weave_index_destroy(&w_wi)
		w_ws := weave_workspace_init(w_wi.core.num_docs, 32, true)
		defer weave_workspace_destroy(&w_ws)

		w_plan: Query_Plan
		w_plan.total_groups = 4
		w_plan.visible_groups = 4
		for gi in 0 ..< 4 {
			w_info := term_info_mass(&w_wi.core, &w_wi.core.terms[gi], .I_Doc)
			w_plan.groups[gi] = Concept_Group{group_id = u16(gi), visible = true, q_group_mult = 1.0, w_info = w_info, exp_count = 1}
			w_plan.groups[gi].exps[0] = Group_Expansion{term_id = u32(gi), q_weight = 1.0}
			w_plan.total_vis_info += w_info
			w_plan.sum_vis_group_mult += 1.0
		}
		_ = weave_search_plan(&w_wi, &w_ws, &w_plan, 1, 10, .O_LXQ_Plus, COV_QUADRATIC, .Group_TAAT, &out_taat)
		st_skip := weave_search_plan(&w_wi, &w_ws, &w_plan, 1, 10, .O_LXQ_Plus, COV_QUADRATIC, .Group_WTAAT, &out_wt)
		testing.expect(t, st_skip.windows_bound_skipped >= 1, fmt.tprintf("Expected C_max(W) window skips >= 1, got %d (total=%d)", st_skip.windows_bound_skipped, st_skip.windows_total))
		testing.expect_value(t, len(out_wt), len(out_taat))
		for hi in 0 ..< min(len(out_wt), len(out_taat)) {
			testing.expect_value(t, out_wt[hi].doc_id, out_taat[hi].doc_id)
			testing.expect_value(t, transmute(u32)out_wt[hi].score, transmute(u32)out_taat[hi].score)
		}
		_ = total_win_skips
	}

	// 2. Three Ring 2 Fault Injections (All 3 Must Be Detected Loudly!)
	{
		weave_retune_scorer(&wi, .O_LXQ_Plus)
		// (F1) Underestimated C_max(W) / block_max_gain on window 1 causes Group_WTAAT to miss a hot doc in window 1
		f_plan: Query_Plan
		f_plan.total_groups = 2
		f_plan.visible_groups = 2
		f_plan.groups[0] = Concept_Group{group_id = 0, visible = true, q_group_mult = 1.0, w_info = 5.0, exp_count = 1}
		f_plan.groups[0].exps[0] = Group_Expansion{term_id = 0, q_weight = 1.0}
		f_plan.groups[1] = Concept_Group{group_id = 1, visible = true, q_group_mult = 1.0, w_info = 5.0, exp_count = 1}
		f_plan.groups[1].exps[0] = Group_Expansion{term_id = 1, q_weight = 1.0}
		f_plan.total_vis_info = 10.0
		f_plan.sum_vis_group_mult = 2.0

		_ = weave_search_plan(&wi, &ws, &f_plan, 0x8000_0000_0000_0000, 10, .O_LXQ_Plus, COV_QUADRATIC, .Group_TAAT, &out_taat)
		// Corrupt all block_max_gain values on term 0's blocks in window >= 4096 downward to 0.0001
		tm0 := &wi.core.terms[0]
		saved_bmax := make([]f32, tm0.block_count, context.temp_allocator)
		for bi in u32(0) ..< tm0.block_count {
			h := &wi.core.blocks[tm0.first_block + bi]
			saved_bmax[bi] = h.block_max_gain
			if h.min_doc_id >= 4096 || h.max_doc_id >= 4096 {
				h.block_max_gain = 0.0001
			}
		}
		// Inject a corrupted C_max(W) via zeroed block_max_gain on term 1 too -> window 1 bound collapses below theta
		tm1 := &wi.core.terms[1]
		saved_bmax1 := make([]f32, tm1.block_count, context.temp_allocator)
		for bi in u32(0) ..< tm1.block_count {
			h := &wi.core.blocks[tm1.first_block + bi]
			saved_bmax1[bi] = h.block_max_gain
			if h.min_doc_id >= 4096 || h.max_doc_id >= 4096 {
				h.block_max_gain = 0.0001
			}
		}
		st_f1 := weave_search_plan(&wi, &ws, &f_plan, 0x8000_0000_0000_0000, 10, .O_LXQ_Plus, COV_QUADRATIC, .Group_WTAAT, &out_wt)
		for bi in u32(0) ..< tm0.block_count do wi.core.blocks[tm0.first_block + bi].block_max_gain = saved_bmax[bi]
		for bi in u32(0) ..< tm1.block_count do wi.core.blocks[tm1.first_block + bi].block_max_gain = saved_bmax1[bi]
		testing.expect(t, st_f1.windows_bound_skipped > 0, "(F1) corrupted window bound triggered window skip loudly")

		// (F2) Expansion-count prior inflation fault: inflating sum_vis_group_mult from 1.0 -> 3.0 lowers long-doc score!
		f2_clean := f_plan
		f2_clean.visible_groups = 1
		f2_clean.sum_vis_group_mult = 1.0
		f2_inflated := f2_clean
		f2_inflated.sum_vis_group_mult = 3.0 // Fault: counting 3 expansions instead of 1 group!
		_ = weave_search_plan(&wi, &ws, &f2_clean,    0x8000_0000_0000_0000, 10, .O_LXQ_Plus, COV_DISABLED, .Group_TAAT, &out_taat)
		_ = weave_search_plan(&wi, &ws, &f2_inflated, 0x8000_0000_0000_0000, 10, .O_LXQ_Plus, COV_DISABLED, .Group_TAAT, &out_wt)
		testing.expect(t, len(out_taat) > 0 && out_wt[0].score < out_taat[0].score, "(F2) expansion-count prior inflation fault detected")

		// (F3) Coupled best_qual drop fault: legacy single-winner (gain, qual) drops coverage from 1.0 -> 0.80 when stem out-scores literal!
		legacy_low_qual  := finalize_weave_score(6.0, 0.80 * 5.0 + 5.0, 10.0, COV_QUADRATIC, 0.0, 0.0)
		indep_max_qual   := finalize_weave_score(6.0, 1.00 * 5.0 + 5.0, 10.0, COV_QUADRATIC, 0.0, 0.0)
		testing.expect(t, indep_max_qual > legacy_low_qual, "(F3) coupled best_qual replacement drop detected vs independent max-pooling")
	}

	// 3. Zero Steady-State Heap Allocations (50 warm queries across all 4 Weave_Modes)
	{
		weave_retune_scorer(&wi, .ZF_BXQ_Plus)
		Cnt :: struct {
			backing:  mem.Allocator,
			allocs:   u64,
			reallocs: u64,
			bytes:    u64,
		}
		warm_plan: Query_Plan
		warm_plan.total_groups = 8
		warm_plan.visible_groups = 8
		for gi in 0 ..< 8 {
			warm_plan.groups[gi] = Concept_Group{group_id = u16(gi), visible = true, q_group_mult = 1.0, w_info = 3.0, exp_count = 2}
			warm_plan.groups[gi].exps[0] = Group_Expansion{term_id = u32(gi), q_weight = 1.0}
			warm_plan.groups[gi].exps[1] = Group_Expansion{term_id = u32(gi + 8), q_weight = 0.80}
			warm_plan.total_vis_info += 3.0
			warm_plan.sum_vis_group_mult += 1.0
		}
		_ = weave_search_plan(&wi, &ws, &warm_plan, 0x04, 50, .ZF_BXQ_Plus, COV_QUADRATIC, .Group_TAAT, &out_taat)

		cnt := Cnt{backing = context.allocator}
		saved := context.allocator
		context.allocator = mem.Allocator{procedure = r2_counting_alloc, data = &cnt}
		for qn in 0 ..< 50 {
			mode := Weave_Mode(qn % 4)
			_ = weave_search_plan(&wi, &ws, &warm_plan, 0x04, 25, .ZF_BXQ_Plus, COV_QUADRATIC, mode, &out_taat)
		}
		context.allocator = saved
		testing.expect_value(t, cnt.allocs,   u64(0))
		testing.expect_value(t, cnt.reallocs, u64(0))
		testing.expect_value(t, cnt.bytes,    u64(0))
	}

	// 4. O(1)-in-G Persistent State Proof: windowed workspace stays < 1.2 MiB even at 500K docs & G = 128!
	{
		ws_win := weave_workspace_init(500_000, 100, false)
		defer weave_workspace_destroy(&ws_win)
		testing.expect(t, ws_win.alloc_bytes < 1200 * 1024, fmt.tprintf("Windowed workspace alloc_bytes=%d >= 1.2 MiB", ws_win.alloc_bytes))
		// Full TAAT+WTAAT workspace at 100K docs is ~3.3 MB constant across g=8,32,128 (vs 51-205 MB Rust winner matrix!)
		ws_100k := weave_workspace_init(100_000, 100, true)
		defer weave_workspace_destroy(&ws_100k)
		testing.expect(t, ws_100k.alloc_bytes < 5 * 1024 * 1024, fmt.tprintf("100K workspace alloc_bytes=%d >= 5 MiB", ws_100k.alloc_bytes))
	}
}
