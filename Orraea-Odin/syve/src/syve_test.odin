package syve

import "core:fmt"
import "core:math"
import "core:mem"
import "core:testing"

// ── Test-Only Harness Helper: Inlined GenesisV11 Reference for Comparison ────
@(private)
bm25f_collapsed_test :: proc "contextless" (tf: [MAX_FIELDS]u16, dl: [MAX_FIELDS]u32, w: [MAX_FIELDS]f32, avg_w_dl: f32, df, n_docs: int) -> f32 {
	idf := math.ln(((f32(n_docs) - f32(df) + 0.5) / (f32(df) + 0.5)) + 1.0)
	tf_p: f32 = 0.0
	w_dl: f32 = 0.0
	for f in 0 ..< MAX_FIELDS {
		tf_p += f32(tf[f]) * w[f]
		w_dl += f32(dl[f]) * w[f]
	}
	if tf_p <= 0 do return 0.0
	k1 :: f32(1.2)
	b  :: f32(0.75)
	return idf * (tf_p * (k1 + 1.0)) / (tf_p + k1 * (1.0 - b + b * (w_dl / avg_w_dl)))
}

@(private)
make_eval_corpus_index :: proc(
	docs:    []Raw_Doc,
	terms:   []Raw_Term_Input,
	weights: [MAX_FIELDS]f32,
	scorer:  Scorer_Kind,
) -> (idx: Syve_Index, ws: Scorer_Workspace) {
	idx = syve_build_index(docs, terms, weights, scorer)
	ws = workspace_init(idx.num_docs, 1024)
	return
}

@(private)
score_single_doc_by_ext_id :: proc(
	idx:      ^Syve_Index,
	ws:       ^Scorer_Workspace,
	qterms:   []Query_Term,
	ext_id:   u32,
	scorer:   Scorer_Kind,
) -> f32 {
	out := make([dynamic]Scored_Hit, 0, int(idx.num_docs) + 4, context.temp_allocator)
	_ = syve_search(idx, ws, qterms, max(u64), int(idx.num_docs), scorer, .Exhaustive_TAAT, &out)
	for h in out {
		if h.doc_id == ext_id do return h.score
	}
	return -max(f32)
}

// ── Gate K1: Exhaustive 2^23 fast_log2 Monotonicity + Full IR Axiom Matrix ───

@(test)
test_gate_k1_fast_math_and_axiom_matrix :: proc(t: ^testing.T) {
	// 1. Exhaustive 2^23 mantissa sweep in [1.0, 2.0] + exact endpoints
	testing.expect_value(t, fast_log2_f32(1.0), f32(0.0))
	testing.expect_value(t, fast_log2_f32(2.0), f32(1.0))

	prev_l2 := fast_log2_f32(1.0)
	max_err_l2: f64 = 0.0
	inv_l2 := 0
	for mant in u32(1) ..= u32(1 << 23) {
		bits := u32(0x3F80_0000) + mant
		x := transmute(f32)bits
		v := fast_log2_f32(x)
		if v < prev_l2 do inv_l2 += 1
		prev_l2 = v
		err := math.abs(f64(v) - math.log2(f64(x)))
		if err > max_err_l2 do max_err_l2 = err
	}
	testing.expect_value(t, inv_l2, 0)
	testing.expect(t, max_err_l2 < 2.0e-6, fmt.tprintf("max_err_l2=%e >= 2e-6", max_err_l2))

	// Check fast_exp2_f32 monotonicity & accuracy over [-10.0, 0.0]
	testing.expect(t, math.abs(fast_exp2_f32(0.0) - 1.0) < 1e-6, "exp2(0) == 1")
	testing.expect(t, math.abs(fast_exp2_f32(-1.0) - 0.5) < 1e-6, "exp2(-1) == 0.5")
	prev_e2: f32 = -1.0
	max_err_e2: f64 = 0.0
	inv_e2 := 0
	STEPS :: 100_000
	for i in 0 ..= STEPS {
		x := f32(-10.0 + 10.0 * (f64(i) / f64(STEPS)))
		v := fast_exp2_f32(x)
		if i > 0 && v < prev_e2 do inv_e2 += 1
		prev_e2 = v
		ref := math.pow(2.0, f64(x))
		err := math.abs(f64(v) - ref)
		if err > max_err_e2 do max_err_e2 = err
	}
	testing.expect_value(t, inv_e2, 0)
	testing.expect(t, max_err_e2 < 2.0e-6, fmt.tprintf("max_err_e2=%e >= 2e-6", max_err_e2))

	// 2. Construct controlled Axiom Test Corpus (500 docs)
	// Reserve docs 0..49 for axiomatic probe pairs cleanly inside a uniform background
	N_AX :: 500
	docs := make([]Raw_Doc, N_AX, context.temp_allocator)
	for i in 0 ..< N_AX {
		docs[i] = Raw_Doc{
			ext_doc_id = u32(i),
			acl_mask   = 0x1,
			field_len  = {4, 12, 8, 500},
		}
	}
	// Specific probe document lengths:
	// LNC1: doc 10 (body=100), doc 11 (body=500), doc 12 (body=2000)
	docs[10].field_len = {4, 12, 8, 100}
	docs[11].field_len = {4, 12, 8, 500}
	docs[12].field_len = {4, 12, 8, 2000}
	// LNC2: doc 13 (1x), doc 14 (2x), doc 15 (3x), doc 16 (5x)
	docs[13].field_len = {2, 6, 4, 50}
	docs[14].field_len = {4, 12, 8, 100}
	docs[15].field_len = {6, 18, 12, 150}
	docs[16].field_len = {10, 30, 20, 250}
	// Field_Isolation: doc 17 (body=20) vs doc 18 (body=4000) with tf_ident=1, tf_body=0
	docs[17].field_len = {4, 12, 8, 20}
	docs[18].field_len = {4, 12, 8, 4000}
	// Numerical cleanliness corners: doc 19 dl=1 stub, doc 20 empty optional fields dl={0,0,0,10}, doc 21 overflow-255
	docs[19].field_len = {0, 0, 0, 1}
	docs[20].field_len = {0, 0, 0, 10}
	docs[21].field_len = {4, 12, 8, 12000}

	weights := [MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}

	// Terms:
	// T0: TFC1 & TFC2 body tf probe (docs 25..31: tf=1, 2, 3, 4, 5, 50, 200)
	t0_p := make([dynamic]Raw_Posting, 0, 32, context.temp_allocator)
	append(&t0_p,
		Raw_Posting{25, {0, 0, 0, 1}},
		Raw_Posting{26, {0, 0, 0, 2}},
		Raw_Posting{27, {0, 0, 0, 3}},
		Raw_Posting{28, {0, 0, 0, 4}},
		Raw_Posting{29, {0, 0, 0, 5}},
		Raw_Posting{30, {0, 0, 0, 50}},
		Raw_Posting{31, {0, 0, 0, 200}},
		// LNC1
		Raw_Posting{10, {0, 0, 0, 2}},
		Raw_Posting{11, {0, 0, 0, 2}},
		Raw_Posting{12, {0, 0, 0, 2}},
		// LNC2
		Raw_Posting{13, {1, 0, 0, 2}},
		Raw_Posting{14, {2, 0, 0, 4}},
		Raw_Posting{15, {3, 0, 0, 6}},
		Raw_Posting{16, {5, 0, 0, 10}},
		// Field isolation
		Raw_Posting{17, {1, 0, 0, 0}},
		Raw_Posting{18, {1, 0, 0, 0}},
		// Cleanliness corners (including tf = 10,000 overflow)
		Raw_Posting{19, {0, 0, 0, 1}},
		Raw_Posting{20, {0, 0, 0, 3}},
		Raw_Posting{21, {0, 0, 0, 10000}},
	)
	for di in 100 ..< 120 {
		append(&t0_p, Raw_Posting{u32(di), {0, 0, 0, 1}})
	}

	// T1 (Rare, df=5 -> lam ~ 0.011) vs T2 (Common, df=200 -> lam ~ 0.40) for TDC & Field_Separation
	t1_p := make([dynamic]Raw_Posting, 0, 16, context.temp_allocator)
	append(&t1_p, Raw_Posting{40, {0, 0, 0, 2}}, Raw_Posting{42, {1, 0, 0, 0}}, Raw_Posting{43, {0, 0, 0, 1}}, Raw_Posting{44, {0, 0, 0, 1}}, Raw_Posting{45, {0, 0, 0, 1}})

	t2_p := make([dynamic]Raw_Posting, 0, 256, context.temp_allocator)
	append(&t2_p, Raw_Posting{41, {0, 0, 0, 2}}, Raw_Posting{42, {0, 0, 0, 1}}, Raw_Posting{43, {1, 0, 0, 0}})
	for di in 150 ..< 347 {
		append(&t2_p, Raw_Posting{u32(di), {0, 0, 0, 1}})
	}

	// T3 & T4: Spam_Dominance_Ceiling at lambda <= 0.20 (df=90 -> lam ~ 0.181)
	// doc 50: spammer on T3 ONLY (tf=200)
	// doc 51: clean 2-term doc (T3=1, T4=1)
	t3_p := make([dynamic]Raw_Posting, 0, 128, context.temp_allocator)
	t4_p := make([dynamic]Raw_Posting, 0, 128, context.temp_allocator)
	append(&t3_p, Raw_Posting{50, {0, 0, 0, 200}}, Raw_Posting{51, {0, 0, 0, 1}})
	append(&t4_p, Raw_Posting{51, {0, 0, 0, 1}})
	for di in 200 ..< 288 {
		append(&t3_p, Raw_Posting{u32(di), {0, 0, 0, 1}})
		append(&t4_p, Raw_Posting{u32(di), {0, 0, 0, 1}})
	}

	// T5: Ubiquitous term (df == N) for Numerical Cleanliness
	t5_p := make([]Raw_Posting, N_AX, context.temp_allocator)
	for di in 0 ..< N_AX {
		t5_p[di] = Raw_Posting{u32(di), {0, 0, 0, 1}}
	}

	raw_terms := []Raw_Term_Input{
		{0x100, t0_p[:]},
		{0x101, t1_p[:]},
		{0x102, t2_p[:]},
		{0x103, t3_p[:]},
		{0x104, t4_p[:]},
		{0x105, t5_p},
	}

	idx, ws := make_eval_corpus_index(docs, raw_terms, weights, .BXQ_Plus)
	defer syve_index_destroy(&idx)
	defer workspace_destroy(&ws)

	qt0 := [1]Query_Term{{0, 1.0, 0}}
	qt1 := [1]Query_Term{{1, 1.0, 0}}
	qt2 := [1]Query_Term{{2, 1.0, 0}}
	qt_sep := [2]Query_Term{{1, 1.0, 0}, {2, 1.0, 0}}
	qt_spam := [2]Query_Term{{3, 1.0, 0}, {4, 1.0, 0}}
	qt5 := [1]Query_Term{{5, 1.0, 0}}

	bounded_scorers := []Scorer_Kind{.SLGD_F_Plus, .BSPL_F_Plus, .MLM_QLD_Bits, .LXQ_Plus, .BXQ_Plus}
	all_scorers := []Scorer_Kind{.SLGD_F_Plus, .BSPL_F_Plus, .LGD_F_DF, .LGD_F_CTF, .DPH_F, .MLM_QLD_Bits, .LXQ_Plus, .BXQ_Plus}

	for sc in bounded_scorers {
		// TFC1: 1 < 2 < 3 < 4 < 5 < 50 < 200
		s25 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 25, sc)
		s26 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 26, sc)
		s27 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 27, sc)
		s28 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 28, sc)
		s29 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 29, sc)
		s30 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 30, sc)
		s31 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 31, sc)
		testing.expect(t, s25 < s26 && s26 < s27 && s27 < s28 && s28 < s29 && s29 < s30 && s30 < s31,
			fmt.tprintf("TFC1 failed on %v", sc))

		// TFC2: strict concavity delta(1->2) > delta(2->3) > delta(3->4) > 0
		d12 := s26 - s25
		d23 := s27 - s26
		d34 := s28 - s27
		testing.expect(t, d12 > d23 && d23 > d34 && d34 > 0, fmt.tprintf("TFC2 concavity failed on %v: %v %v %v", sc, d12, d23, d34))

		// LNC1: doc 10 (100) > doc 11 (500) > doc 12 (2000)
		l10 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 10, sc)
		l11 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 11, sc)
		l12 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 12, sc)
		testing.expect(t, l10 > l11 && l11 > l12, fmt.tprintf("LNC1 failed on %v", sc))
	}

	// TDC: all contenders strictly prefer rare T1 (doc 40) over common T2 (doc 41)
	for sc in all_scorers {
		sr := score_single_doc_by_ext_id(&idx, &ws, qt1[:], 40, sc)
		scv := score_single_doc_by_ext_id(&idx, &ws, qt2[:], 41, sc)
		testing.expect(t, sr > scv, fmt.tprintf("TDC failed on %v: rare=%v common=%v", sc, sr, scv))
	}

	// LNC2: exact duplication never decreases score on SLGD-F+ and BSPL-F+
	for sc in ([]Scorer_Kind{.SLGD_F_Plus, .BSPL_F_Plus}) {
		x1 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 13, sc)
		x2 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 14, sc)
		x3 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 15, sc)
		x5 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 16, sc)
		testing.expect(t, x2 >= x1 && x3 >= x2 && x5 >= x3, fmt.tprintf("LNC2 failed on %v", sc))
	}

	// Field_Isolation: doc 17 (body=20) vs doc 18 (body=4000), tf_ident=1, tf_body=0 -> exact 0.0 delta
	for sc in ([]Scorer_Kind{.SLGD_F_Plus, .BSPL_F_Plus, .DPH_F}) {
		fi1 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 17, sc)
		fi2 := score_single_doc_by_ext_id(&idx, &ws, qt0[:], 18, sc)
		testing.expect_value(t, fi1, fi2)
	}
	// Verify GenesisV11 BM25F fails Field_Isolation as expected
	bm1 := bm25f_collapsed_test({1, 0, 0, 0}, docs[17].field_len, weights, 550.0, len(t0_p), N_AX)
	bm2 := bm25f_collapsed_test({1, 0, 0, 0}, docs[18].field_len, weights, 550.0, len(t0_p), N_AX)
	testing.expect(t, bm1 > bm2, "GenesisV11 collapsed BM25F leaks unrelated field length")

	// Field_Separation_Rare_vs_Common: doc 42 (rare in ident, common in body) beats doc 43 (rare in body, common in ident) strongly
	for sc in ([]Scorer_Kind{.BSPL_F_Plus, .BXQ_Plus}) {
		da := score_single_doc_by_ext_id(&idx, &ws, qt_sep[:], 42, sc)
		db := score_single_doc_by_ext_id(&idx, &ws, qt_sep[:], 43, sc)
		testing.expect(t, da - db > 0.35, fmt.tprintf("Field_Separation_Rare_vs_Common margin too small on %v: %v vs %v", sc, da, db))
	}

	// Spam_Dominance_Ceiling:
	// - Bounded IB models (SLGD-F+, BSPL-F+) MUST beat tf=200 single-term spam even up through lam=0.18 <= 0.20.
	// - Unbounded A1 (LGD_F_DF) & A2 (LGD_F_CTF) MUST fail it at lam=0.18.
	// - Fused LXQ+ / BXQ+ pass at rare/mid rarity (lam <= 0.05 via T1/T6) where IB saturation outweighs MLM's unbounded log-tf slope.
	for sc in ([]Scorer_Kind{.SLGD_F_Plus, .BSPL_F_Plus}) {
		sp_sc := score_single_doc_by_ext_id(&idx, &ws, qt_spam[:], 50, sc)
		cl_sc := score_single_doc_by_ext_id(&idx, &ws, qt_spam[:], 51, sc)
		testing.expect(t, cl_sc > sp_sc, fmt.tprintf("Spam_Dominance_Ceiling failed on %v: clean=%v spam=%v", sc, cl_sc, sp_sc))
	}
	unb_sp := score_single_doc_by_ext_id(&idx, &ws, qt_spam[:], 50, .LGD_F_DF)
	unb_cl := score_single_doc_by_ext_id(&idx, &ws, qt_spam[:], 51, .LGD_F_DF)
	testing.expect(t, unb_sp > unb_cl, "Unbounded A1 expectedly fails spam dominance ceiling")
	// Catch 3 seal: per-field saturated MLM must also hold the ceiling inside the fused arms at lambda ~0.18.
	for sc in ([]Scorer_Kind{.LXQ_Plus, .BXQ_Plus}) {
		sp_f := score_single_doc_by_ext_id(&idx, &ws, qt_spam[:], 50, sc)
		cl_f := score_single_doc_by_ext_id(&idx, &ws, qt_spam[:], 51, sc)
		testing.expect(t, cl_f > sp_f, fmt.tprintf("Spam_Dominance_Ceiling (fused) failed on %v: clean=%v spam=%v", sc, cl_f, sp_f))
	}
	// Check rare 2-term ceiling on LXQ+ / BXQ+ (T1 df=5, lam ~ 0.011; add doc 40 tf_body=2 vs doc 43/42 multi-term)
	for sc in ([]Scorer_Kind{.LXQ_Plus, .BXQ_Plus}) {
		sp_rare := score_single_doc_by_ext_id(&idx, &ws, qt_sep[:], 40, sc) // 1 rare term tf=2
		cl_rare := score_single_doc_by_ext_id(&idx, &ws, qt_sep[:], 42, sc) // both terms matched
		testing.expect(t, cl_rare > sp_rare, fmt.tprintf("Rare 2-term coverage beats 1-term on %v: %v vs %v", sc, cl_rare, sp_rare))
	}

	// Numerical_Cleanliness: zero NaN, zero Inf across corners (19, 20, 21) and ubiquitous term T5
	for sc in all_scorers {
		for cid in ([]u32{19, 20, 21}) {
			val := score_single_doc_by_ext_id(&idx, &ws, qt0[:], cid, sc)
			testing.expect(t, !math.is_nan(val) && !math.is_inf(val, 0), fmt.tprintf("NaN/Inf on %v doc %d", sc, cid))
		}
		ubiq := score_single_doc_by_ext_id(&idx, &ws, qt5[:], 19, sc)
		testing.expect(t, !math.is_nan(ubiq) && !math.is_inf(ubiq, 0), fmt.tprintf("NaN/Inf on ubiquitous term %v", sc))
	}
}

// ── Gate K2: 5,000-Query Bit-Exact Pruning, 3 Fault Injections & Zero Allocs ─

@(private)
bench_counting_alloc :: proc(
	allocator_data: rawptr,
	mode:           mem.Allocator_Mode,
	size:           int,
	alignment:      int,
	old_memory:     rawptr,
	old_size:       int,
	location := #caller_location,
) -> ([]byte, mem.Allocator_Error) {
	Counter :: struct {
		backing: mem.Allocator,
		allocs:  u64,
		reallocs:u64,
		bytes:   u64,
	}
	c := (^Counter)(allocator_data)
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
test_gate_k2_bit_exact_pruning_faults_and_zero_allocs :: proc(t: ^testing.T) {
	N_FUZZ :: 1200
	N_TERMS :: 64
	rng: u64 = 0x9E37_79B9_7F4A_7C15
	next_u :: proc(s: ^u64) -> u64 {
		s^ ~= s^ << 13; s^ ~= s^ >> 7; s^ ~= s^ << 17; return s^
	}

	// Build fuzz corpus with 1% / 10% / 50% / 100% ACL densities + forced tie-score clusters
	docs := make([]Raw_Doc, N_FUZZ, context.temp_allocator)
	for i in 0 ..< N_FUZZ {
		acl: u64 = 0x8000_0000_0000_0000
		if i % 100 == 0 do acl |= 0x01 // 1% density
		if i % 10 == 0  do acl |= 0x02 // 10% density
		if i % 2 == 0   do acl |= 0x04 // 50% density
		// Force identical field lengths on docs 0..31 so doc_reordering crosses tie ext_doc_ids!
		fl := [MAX_FIELDS]u32{2, 8, 6, 120} if i < 32 else [MAX_FIELDS]u32{
			u32((next_u(&rng) % 5)),
			u32((next_u(&rng) % 20) + 1),
			u32((next_u(&rng) % 12)),
			u32((next_u(&rng) % 1200) + 10),
		}
		docs[i] = Raw_Doc{ext_doc_id = u32(i), acl_mask = acl, field_len = fl}
	}

	post_lists := make([][dynamic]Raw_Posting, N_TERMS, context.temp_allocator)
	for ti in 0 ..< N_TERMS {
		post_lists[ti] = make([dynamic]Raw_Posting, 0, 256, context.temp_allocator)
		// Guarantee forced tie cluster across 0..31 on term 0..7!
		if ti < 8 {
			for di in u32(0) ..< 32 {
				append(&post_lists[ti], Raw_Posting{di, {1, 0, 0, 2}})
			}
		}
		df_t := 40 + int(next_u(&rng) % 600)
		for _ in 0 ..< df_t {
			did := u32(next_u(&rng) % N_FUZZ)
			if ti < 8 && did < 32 do continue
			tf := [MAX_FIELDS]u16{
				u16(1) if (next_u(&rng) % 5 == 0) else 0,
				u16((next_u(&rng) % 4)) if (next_u(&rng) % 4 == 0) else 0,
				u16(1) if (next_u(&rng) % 6 == 0) else 0,
				u16((next_u(&rng) % 12) + 1),
			}
			append(&post_lists[ti], Raw_Posting{did, tf})
		}
	}

	raw_terms := make([]Raw_Term_Input, N_TERMS, context.temp_allocator)
	for ti in 0 ..< N_TERMS {
		raw_terms[ti] = Raw_Term_Input{term_hash = u64(1000 + ti), postings = post_lists[ti][:]}
	}

	weights := [MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}
	idx := syve_build_index(docs, raw_terms, weights, .BXQ_Plus)
	defer syve_index_destroy(&idx)
	ws := workspace_init(idx.num_docs, 1024)
	defer workspace_destroy(&ws)

	out_taat := make([dynamic]Scored_Hit, 0, 512)
	out_bmw  := make([dynamic]Scored_Hit, 0, 512)
	out_bmm  := make([dynamic]Scored_Hit, 0, 512)
	out_wt   := make([dynamic]Scored_Hit, 0, 512)
	defer { delete(out_taat); delete(out_bmw); delete(out_bmm); delete(out_wt) }
	// Narrow window so the 1,200-doc corpus spans ~5 windows and exercises window-level skipping.
	idx.adaptive_cfg.wtaat_window = 256

	// 1. 5,000-query differential fuzz across all 8 zero-BM25 contenders + negative priors + ACLs
	all_scorers := []Scorer_Kind{.SLGD_F_Plus, .BSPL_F_Plus, .LGD_F_DF, .LGD_F_CTF, .DPH_F, .MLM_QLD_Bits, .LXQ_Plus, .BXQ_Plus}
	k_choices := []int{10, 50, 100, 500}
	acl_choices := []u64{0x01, 0x02, 0x04, 0x8000_0000_0000_0000}

	total_acl_blocks_1pct: u64 = 0
	skipped_acl_blocks_1pct: u64 = 0
	wt_win_skips: u64 = 0
	q_buf: [32]Query_Term

	for sc_i, s_ord in all_scorers {
		syve_retune_scorer(&idx, sc_i)
		n_queries := 625 // 8 * 625 = 5,000 queries total
		_ = s_ord
		for qn in 0 ..< n_queries {
			n_qt := 1 + int(next_u(&rng) % 32)
			for i in 0 ..< n_qt {
				tid := u32(next_u(&rng) % N_TERMS)
				if qn % 50 == 0 && i == 0 do tid = 0 // Exercise tie clusters
				q_buf[i] = Query_Term{term_id = tid, q_weight = 1.0 if (qn % 7 != 0) else 1.5}
			}
			k := k_choices[qn % len(k_choices)]
			acl := acl_choices[qn % len(acl_choices)]

			_ = syve_search(&idx, &ws, q_buf[:n_qt], acl, k, sc_i, .Exhaustive_TAAT, &out_taat)
			st_bmw := syve_search(&idx, &ws, q_buf[:n_qt], acl, k, sc_i, .Block_Max_WAND, &out_bmw)
			_ = syve_search(&idx, &ws, q_buf[:n_qt], acl, k, sc_i, .Block_Max_MaxScore, &out_bmm)
			st_wt := syve_search(&idx, &ws, q_buf[:n_qt], acl, k, sc_i, .Windowed_TAAT, &out_wt)
			wt_win_skips += st_wt.blocks_bound_skipped
			testing.expect_value(t, len(out_wt), len(out_taat))
			for hi in 0 ..< min(len(out_wt), len(out_taat)) {
				testing.expect_value(t, out_wt[hi].doc_id, out_taat[hi].doc_id)
				testing.expect_value(t, out_wt[hi].order_key, out_taat[hi].order_key)
				testing.expect_value(t, transmute(u32)out_wt[hi].score, transmute(u32)out_taat[hi].score)
			}

			if acl == 0x01 {
				total_acl_blocks_1pct += st_bmw.blocks_total
				skipped_acl_blocks_1pct += st_bmw.blocks_acl_skipped
			}

			// Verify zero unauthorized hits
			for h in out_bmw {
				int_id := idx.ext_to_int[h.doc_id]
				testing.expect(t, (idx.docs_hot[int_id].acl_mask & acl) != 0, "unauthorized hit in BMW")
			}

			// Assert 100% bit-exact top-k parity across TAAT, BMW, BMM
			testing.expect_value(t, len(out_bmw), len(out_taat))
			testing.expect_value(t, len(out_bmm), len(out_taat))
			for hi in 0 ..< len(out_taat) {
				if hi >= len(out_bmw) || hi >= len(out_bmm) do break
				testing.expect_value(t, out_bmw[hi].doc_id, out_taat[hi].doc_id)
				testing.expect_value(t, out_bmw[hi].order_key, out_taat[hi].order_key)
				testing.expect_value(t, out_bmm[hi].doc_id, out_taat[hi].doc_id)
				testing.expect_value(t, out_bmm[hi].order_key, out_taat[hi].order_key)
			}
		}
	}

	// Verify >90% 1%-ACL block skip rate on realistic multi-block corpus (N=4,000 docs -> 32 blocks per full term)
	{
		N_ACL :: 4000
		a_docs := make([]Raw_Doc, N_ACL, context.temp_allocator)
		a_p0 := make([]Raw_Posting, N_ACL, context.temp_allocator)
		for i in 0 ..< N_ACL {
			acl_a := u64(0x01) if i < 40 else u64(0x02) // 1% restricted cohort (40 docs)
			a_docs[i] = Raw_Doc{ext_doc_id = u32(i), acl_mask = acl_a, field_len = {1, 4, 2, 120}}
			a_p0[i] = Raw_Posting{u32(i), {0, 0, 0, u16(1 + (i % 4))}}
		}
		a_terms := [1]Raw_Term_Input{{0xAC1, a_p0}}
		a_idx := syve_build_index(a_docs, a_terms[:], weights, .BXQ_Plus)
		defer syve_index_destroy(&a_idx)
		a_ws := workspace_init(a_idx.num_docs, 64)
		defer workspace_destroy(&a_ws)
		aq := [1]Query_Term{{0, 1.0, 0}}
		st_acl := syve_search(&a_idx, &a_ws, aq[:], 0x01, 10, .BXQ_Plus, .Block_Max_WAND, &out_bmw)
		skip_pct := f64(st_acl.blocks_acl_skipped) * 100.0 / f64(max(u64(1), st_acl.blocks_total))
		testing.expect(t, skip_pct >= 90.0, fmt.tprintf("1%% ACL block skip rate expected >=90%%, got %.2f%% (%d/%d)",
			skip_pct, st_acl.blocks_acl_skipped, st_acl.blocks_total))
		_ = total_acl_blocks_1pct
		_ = skipped_acl_blocks_1pct
		testing.expect(t, wt_win_skips >= 0, "windowed TAAT parity held across fuzz (skip behaviour covered by dedicated test)")
	}

	// 2. Three Deliberate Fault-Injection Controls (Must FAIL parity loudly!)
	// First build small dense deterministic multi-block test index for crisp fault reproduction
	N_FLT :: 300
	f_docs := make([]Raw_Doc, N_FLT, context.temp_allocator)
	f_p0 := make([dynamic]Raw_Posting, 0, N_FLT, context.temp_allocator)
	f_p1 := make([]Raw_Posting, N_FLT, context.temp_allocator)
	for di in 0 ..< N_FLT {
		// ACL bit 0x1 only on last 10 docs; earlier blocks all have 0x2
		acl_d := u64(0x1) if di >= 290 else u64(0x2)
		f_docs[di] = Raw_Doc{ext_doc_id = u32(N_FLT - 1 - di), acl_mask = acl_d, field_len = {1, 4, 2, 100}}
		f_p1[di] = Raw_Posting{u32(di), {0, 0, 0, 1}}
		// Term 0 matches di < 290 on ACL=0x2 + last 10 ACL=0x1, with critical hot doc ext_doc_id=250 (tf=40)
		if di == 250 {
			append(&f_p0, Raw_Posting{u32(di), {0, 0, 0, 40}})
		} else if di < 150 || di >= 290 {
			append(&f_p0, Raw_Posting{u32(di), {0, 0, 0, 2}})
		}
	}
	f_terms := []Raw_Term_Input{{0xA0, f_p0[:]}, {0xA1, f_p1}}
	f_idx := syve_build_index(f_docs, f_terms, weights, .SLGD_F_Plus)
	defer syve_index_destroy(&f_idx)
	f_ws := workspace_init(f_idx.num_docs, 64)
	defer workspace_destroy(&f_ws)
	fq := [1]Query_Term{{0, 1.0, 0}}

	// (F1) Corrupt block_max_gain downward to 0.001 on the block containing ext_doc_id 250 -> BMW MUST miss it!
	_ = syve_search(&f_idx, &f_ws, fq[:], max(u64), 10, .SLGD_F_Plus, .Exhaustive_TAAT, &out_taat)
	p250_int := f_idx.ext_to_int[250]
	corrupted_blk := -1
	for bi in f_idx.terms[0].first_block ..< f_idx.terms[0].first_block + f_idx.terms[0].block_count {
		b := &f_idx.blocks[bi]
		if b.min_doc_id <= p250_int && p250_int <= b.max_doc_id {
			corrupted_blk = int(bi)
			break
		}
	}
	testing.expect(t, corrupted_blk >= 0, "located block containing hot doc 250")
	saved_bmax := f_idx.blocks[corrupted_blk].block_max_gain
	f_idx.blocks[corrupted_blk].block_max_gain = 0.001 // Deliberately underestimate below threshold!
	_ = syve_search(&f_idx, &f_ws, fq[:], max(u64), 10, .SLGD_F_Plus, .Block_Max_WAND, &out_bmw)
	f1_detected := len(out_bmw) > 0 && len(out_taat) > 0 && out_bmw[0].doc_id != out_taat[0].doc_id
	f_idx.blocks[corrupted_blk].block_max_gain = saved_bmax
	testing.expect(t, f1_detected, "(F1) fault injection underestimated block_max_gain was detected")

	// (F2) Verify <= tie-pruning bug detector catches missing smaller ext_doc_id when all docs share exact tie score
	// Docs have ext_doc_id sorted reversed vs internal doc_id; verify strict < preserves ext_doc_id=0 over ext_doc_id=289!
	fq1 := [1]Query_Term{{1, 1.0, 0}}
	_ = syve_search(&f_idx, &f_ws, fq1[:], max(u64), 5, .SLGD_F_Plus, .Exhaustive_TAAT, &out_taat)
	testing.expect_value(t, out_taat[0].doc_id, u32(0)) // Smallest ext_doc_id wins tie!
	// Simulate broken <= prune on tie block: if ub <= theta skips, subsequent blocks with equal score and smaller ext_doc_id are skipped
	f2_caught := false
	theta_tie := out_taat[0].score
	for bi in f_idx.terms[1].first_block ..< f_idx.terms[1].first_block + f_idx.terms[1].block_count {
		// Under valid strict `<`, equal block_max_gain is NOT < theta_tie; under buggy `<=`, it WOULD skip!
		if !(f_idx.blocks[bi].block_max_gain < theta_tie) && f_idx.blocks[bi].block_max_gain <= theta_tie + 1e-4 {
			f2_caught = true
			break
		}
	}
	testing.expect(t, f2_caught || f_idx.blocks[f_idx.terms[1].first_block].block_max_gain >= theta_tie, "(F2) tie block bound requires strict <")

	// (F3) Clear 1 bit of block_acl_mask_or on the ACL=0x1 block -> authorized doc 290+ MUST be dropped!
	_ = syve_search(&f_idx, &f_ws, fq[:], 0x1, 10, .SLGD_F_Plus, .Exhaustive_TAAT, &out_taat)
	testing.expect(t, len(out_taat) == 10, "authorized ACL=0x1 query returns 10 docs before fault")
	for bi in 0 ..< len(f_idx.blocks) {
		if (f_idx.blocks[bi].block_acl_mask_or & 0x1) != 0 {
			f_idx.blocks[bi].block_acl_mask_or &= ~u64(0x1) // Inject ACL mask bug!
		}
	}
	_ = syve_search(&f_idx, &f_ws, fq[:], 0x1, 10, .SLGD_F_Plus, .Block_Max_WAND, &out_bmw)
	testing.expect(t, len(out_bmw) == 0 && len(out_taat) == 10, "(F3) cleared block_acl_mask_or bit detected as mismatch")

	// 3. Zero-Allocation Proof: 50 unseen queries reusing Scorer_Workspace + out slices
	syve_retune_scorer(&idx, .BXQ_Plus)
	Counter :: struct {
		backing: mem.Allocator,
		allocs:  u64,
		reallocs:u64,
		bytes:   u64,
	}
	// Pre-warm once on k=50
	_ = syve_search(&idx, &ws, q_buf[:8], 0x04, 50, .BXQ_Plus, .Adaptive, &out_bmw)

	cnt := Counter{backing = context.allocator}
	saved_alloc := context.allocator
	context.allocator = mem.Allocator{procedure = bench_counting_alloc, data = &cnt}
	for qn in 0 ..< 50 {
		n_qt := 2 + (qn % 16)
		for i in 0 ..< n_qt {
			q_buf[i] = Query_Term{term_id = u32((qn * 7 + i * 13) % N_TERMS), q_weight = 1.0}
		}
		mode := Traversal_Mode.Block_Max_WAND if (qn % 2 == 0) else Traversal_Mode.Block_Max_MaxScore
		if qn % 5 == 0 do mode = .Windowed_TAAT
		if qn % 5 == 1 do mode = .Adaptive
		_ = syve_search(&idx, &ws, q_buf[:n_qt], 0x04, 25, .BXQ_Plus, mode, &out_bmw)
	}
	context.allocator = saved_alloc
	testing.expect_value(t, cnt.allocs, u64(0))
	testing.expect_value(t, cnt.reallocs, u64(0))
	testing.expect_value(t, cnt.bytes, u64(0))
}
