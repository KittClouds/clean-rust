package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import sy "../src"

// Shared deterministic xorshift64 corpus + query generator (matched bit-for-bit in rust_bench/src/main.rs).
xorshift64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	s^ = x
	return x
}

Gen_Query :: struct {
	terms:    [32]u32,
	n_terms:  int,
	k:        int,
	acl_mask: u64,
	bucket:   int, // 0=short2-4_k10, 1=mid5-12_k10, 2=mid5-12_k100, 3=long16-32_k100, 4=acl1pct_k10
}

generate_shared_corpus :: proc(n_docs: int) -> (
	docs:      []sy.Raw_Doc,
	raw_terms: []sy.Raw_Term_Input,
	post_pool: []sy.Raw_Posting,
	queries:   []Gen_Query,
) {
	N_TERMS :: 2048
	docs = make([]sy.Raw_Doc, n_docs)
	rng: u64 = 0xCAFE_BABE_1234_5678

	for i in 0 ..< n_docs {
		// Reordered later by Syve; raw ext_doc_id == i
		acl: u64 = 0x8000_0000_0000_0000
		if i % 100 == 0 do acl |= 0x01 // 1% restricted cohort
		if i % 10 == 0  do acl |= 0x02 // 10% cohort
		fl := [sy.MAX_FIELDS]u32{
			u32(1 + (xorshift64(&rng) % 4)),
			u32(4 + (xorshift64(&rng) % 16)),
			u32(3 + (xorshift64(&rng) % 10)),
			u32(40 + (xorshift64(&rng) % 2400)),
		}
		docs[i] = sy.Raw_Doc{ext_doc_id = u32(i), acl_mask = acl, field_len = fl}
	}

	// Deterministic Zipf-shaped df distribution (ubiquitous terms 0..7 down to rare terms)
	post_counts := make([]int, N_TERMS, context.temp_allocator)
	tot_post := 0
	for ti in 0 ..< N_TERMS {
		df_t: int
		if ti < 8 {
			df_t = max(64, n_docs / 4) // Ubiquitous terms (~25% of corpus)
		} else if ti < 64 {
			df_t = max(32, n_docs / 16)
		} else if ti < 256 {
			df_t = max(16, n_docs / 64)
		} else {
			df_t = max(4, min(n_docs, 4 + (n_docs / (16 + ti))))
		}
		post_counts[ti] = df_t
		tot_post += df_t
	}

	post_pool = make([]sy.Raw_Posting, tot_post)
	raw_terms = make([]sy.Raw_Term_Input, N_TERMS)
	off := 0
	n_u64 := u64(n_docs)

	for ti in 0 ..< N_TERMS {
		df_t := post_counts[ti]
		stride := max(u64(1), n_u64 / u64(df_t))
		cur := u64((ti * 1315423911) % max(1, n_docs))
		slice_p := post_pool[off : off + df_t]
		for pi in 0 ..< df_t {
			did := u32(cur % n_u64)
			r := xorshift64(&rng)
			tf := [sy.MAX_FIELDS]u16{
				u16(1) if (r & 7 == 0) else 0,
				u16((r >> 3) & 3) if ((r >> 5) & 3 == 0) else 0,
				u16(1) if ((r >> 7) & 7 == 0) else 0,
				u16(1 + ((r >> 10) % 6)),
			}
			slice_p[pi] = sy.Raw_Posting{ext_doc_id = did, tf = tf}
			cur += stride + (xorshift64(&rng) % max(u64(1), stride / 2 + 1))
		}
		raw_terms[ti] = sy.Raw_Term_Input{term_hash = u64(ti + 1), postings = slice_p}
		off += df_t
	}

	// 160 deterministic benchmark queries across 5 workload buckets (32 each)
	N_Q :: 160
	queries = make([]Gen_Query, N_Q)
	for qi in 0 ..< N_Q {
		bucket := qi / 32
		gq: Gen_Query
		gq.bucket = bucket
		switch bucket {
		case 0: // 2-4 terms, k=10
			gq.n_terms = 2 + (qi % 3)
			gq.k = 10
			gq.acl_mask = 0x8000_0000_0000_0000
		case 1: // 5-12 terms, k=10
			gq.n_terms = 5 + (qi % 8)
			gq.k = 10
			gq.acl_mask = 0x8000_0000_0000_0000
		case 2: // 5-12 terms, k=100
			gq.n_terms = 5 + (qi % 8)
			gq.k = 100
			gq.acl_mask = 0x8000_0000_0000_0000
		case 3: // 16-32 terms, k=100 (includes ubiquitous high-df terms!)
			gq.n_terms = 16 + (qi % 17)
			gq.k = 100
			gq.acl_mask = 0x8000_0000_0000_0000
		case:   // 1% restricted ACL, 4-8 terms, k=10
			gq.n_terms = 4 + (qi % 5)
			gq.k = 10
			gq.acl_mask = 0x01
		}
		for ti in 0 ..< gq.n_terms {
			if bucket == 3 && ti < 2 {
				gq.terms[ti] = u32((qi + ti) % 8) // Ubiquitous terms
			} else {
				gq.terms[ti] = u32(8 + (xorshift64(&rng) % (N_TERMS - 8)))
			}
		}
		queries[qi] = gq
	}
	return
}

compute_p50_p95 :: proc(lat_ns: ^[dynamic]f64) -> (p50_us, p95_us: f64) {
	if len(lat_ns^) == 0 do return 0, 0
	slice.sort(lat_ns^[:])
	n := len(lat_ns^)
	p50 := lat_ns^[n / 2] / 1000.0
	p95_idx := min(n - 1, int(f64(n) * 0.95))
	p95 := lat_ns^[p95_idx] / 1000.0
	return p50, p95
}

print_k3_report :: proc() {
	regime_names := [4]string{"R1_Short_Excerpts", "R2_Long_Prose", "R3_Code_Symbols_1pctACL", "R4_Spam_Stub_Stress"}
	fmt.println("{\"k3_regimes\":[")
	for r in 0 ..< 4 {
		res := run_gate_k3_regime(r)
		fmt.printf("  {{\"regime\":\"%s\",\"weights\":[4.0,2.0,1.5,1.0],\"arms\":[", regime_names[r])
		for a in 0 ..< K3_NUM_ARMS {
			m := res[a]
			comma := "," if a < K3_NUM_ARMS - 1 else ""
			fmt.printf("{{\"arm\":\"%s\",\"ndcg10\":%.4f,\"recall10\":%.4f,\"mrr10\":%.4f,\"decoy_rate\":%.4f}}%s",
				k3_arm_name(a), m.ndcg10, m.recall10, m.mrr10, m.decoy_rate, comma)
		}
		tail := "," if r < 3 else ""
		fmt.printf("]}}%s\n", tail)
	}
	fmt.println("]}")
}

main :: proc() {
	args := os.args[1:]
	mode_str := "k4"
	n_docs := 100_000
	do_crossover := false

	for ai := 0; ai < len(args); ai += 1 {
		a := args[ai]
		if a == "--k3" {
			mode_str = "k3"
		} else if a == "--k3-real" {
			mode_str = "k3-real"
		} else if a == "--crossover" {
			do_crossover = true
		} else if a == "--docs" && ai + 1 < len(args) {
			ai += 1
			v, ok := strconv.parse_int(args[ai])
			if ok && v > 0 do n_docs = v
		}
	}

	if mode_str == "k3" {
		print_k3_report()
		return
	}
	if mode_str == "k3-real" {
		print_k3_real_report()
		return
	}

	docs, raw_terms, post_pool, queries := generate_shared_corpus(n_docs)
	defer {
		delete(docs)
		delete(raw_terms)
		delete(post_pool)
		delete(queries)
	}

	weights := [sy.MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}
	t_bld := time.tick_now()
	idx := sy.syve_build_index(docs, raw_terms, weights, .SLGD_F_Plus, sy.DEFAULT_INDEX_CONFIG_V13)
	build_ms := time.duration_milliseconds(time.tick_since(t_bld))
	defer sy.syve_index_destroy(&idx)

	ws := sy.workspace_init(idx.num_docs, 256)
	defer sy.workspace_destroy(&ws)
	hits := make([dynamic]sy.Scored_Hit, 0, 256)
	defer delete(hits)

	// Quick parity hash on first query for cross-check against Rust Opp0
	o_idx := opp_build_index(docs, raw_terms, weights)
	defer opp_index_destroy(&o_idx)
	qt_buf: [32]sy.Query_Term
	q0 := queries[0]
	for ti in 0 ..< q0.n_terms do qt_buf[ti] = sy.Query_Term{term_id = q0.terms[ti], q_weight = 1.0}
	opp_search(&o_idx, &ws, qt_buf[:q0.n_terms], q0.acl_mask, 10, .Opp_BM25F_Collapsed, &hits)
	opp0_top0 := hits[0].doc_id if len(hits) > 0 else max(u32)

	// Measure Odin Opp0 BM25F baseline sweep
	opp_lat := make([dynamic]f64, 0, len(queries))
	defer delete(opp_lat)
	// Warmup
	for q in queries[:16] {
		for ti in 0 ..< q.n_terms do qt_buf[ti] = sy.Query_Term{term_id = q.terms[ti], q_weight = 1.0}
		opp_search(&o_idx, &ws, qt_buf[:q.n_terms], q.acl_mask, q.k, .Opp_BM25F_Collapsed, &hits)
	}
	t_opp := time.tick_now()
	for q in queries {
		for ti in 0 ..< q.n_terms do qt_buf[ti] = sy.Query_Term{term_id = q.terms[ti], q_weight = 1.0}
		tq := time.tick_now()
		opp_search(&o_idx, &ws, qt_buf[:q.n_terms], q.acl_mask, q.k, .Opp_BM25F_Collapsed, &hits)
		append(&opp_lat, f64(time.duration_nanoseconds(time.tick_since(tq))))
	}
	opp_sweep_ms := time.duration_milliseconds(time.tick_since(t_opp))
	opp_p50, opp_p95 := compute_p50_p95(&opp_lat)

	run_syve_sweep :: proc(
		idx:     ^sy.Syve_Index,
		ws:      ^sy.Scorer_Workspace,
		queries: []Gen_Query,
		hits:    ^[dynamic]sy.Scored_Hit,
		sc:      sy.Scorer_Kind,
		mode:    sy.Traversal_Mode,
	) -> (sweep_ms, p50_us, p95_us, skip_acl_1pct, skip_bnd_pct: f64) {
		sy.syve_retune_scorer(idx, sc)
		qt_buf: [32]sy.Query_Term
		lats := make([dynamic]f64, 0, len(queries))
		defer delete(lats)
		// Warmup
		for q in queries[:min(16, len(queries))] {
			for ti in 0 ..< q.n_terms do qt_buf[ti] = sy.Query_Term{term_id = q.terms[ti], q_weight = 1.0}
			_ = sy.syve_search(idx, ws, qt_buf[:q.n_terms], q.acl_mask, q.k, sc, mode, hits)
		}
		tot_blk: u64 = 0
		bnd_skp: u64 = 0
		tot_blk_1pct: u64 = 0
		acl_skp_1pct: u64 = 0
		t0 := time.tick_now()
		for q in queries {
			for ti in 0 ..< q.n_terms do qt_buf[ti] = sy.Query_Term{term_id = q.terms[ti], q_weight = 1.0}
			tq := time.tick_now()
			st := sy.syve_search(idx, ws, qt_buf[:q.n_terms], q.acl_mask, q.k, sc, mode, hits)
			append(&lats, f64(time.duration_nanoseconds(time.tick_since(tq))))
			tot_blk += st.blocks_total
			bnd_skp += st.blocks_bound_skipped
			if q.acl_mask == 0x01 {
				tot_blk_1pct += st.blocks_total
				acl_skp_1pct += st.blocks_acl_skipped
			}
		}
		sweep_ms = time.duration_milliseconds(time.tick_since(t0))
		p50_us, p95_us = compute_p50_p95(&lats)
		if tot_blk_1pct > 0 {
			skip_acl_1pct = f64(acl_skp_1pct) * 100.0 / f64(tot_blk_1pct)
		}
		if tot_blk > 0 {
			skip_bnd_pct = f64(bnd_skp) * 100.0 / f64(tot_blk)
		}
		return
	}

	slgd_sw,  slgd_p50,  slgd_p95,  slgd_acl, slgd_bnd := run_syve_sweep(&idx, &ws, queries, &hits, .SLGD_F_Plus,   .Adaptive)
	bspl_sw,  bspl_p50,  bspl_p95,  _, _               := run_syve_sweep(&idx, &ws, queries, &hits, .BSPL_F_Plus,   .Adaptive)
	qld_sw,   qld_p50,   qld_p95,   _, _               := run_syve_sweep(&idx, &ws, queries, &hits, .MLM_QLD_Bits,  .Adaptive)
	lxq_sw,   lxq_p50,   lxq_p95,   _, _               := run_syve_sweep(&idx, &ws, queries, &hits, .LXQ_Plus,      .Adaptive)
	bxq_sw,   bxq_p50,   bxq_p95,   _, _               := run_syve_sweep(&idx, &ws, queries, &hits, .BXQ_Plus,      .Adaptive)
	oslgd_sw, oslgd_p50, oslgd_p95, _, _               := run_syve_sweep(&idx, &ws, queries, &hits, .O_SLGD_F_Plus, .Adaptive)
	zfspl_sw, zfspl_p50, zfspl_p95, _, _               := run_syve_sweep(&idx, &ws, queries, &hits, .ZF_SPL_F_Plus, .Adaptive)
	ozfx_sw,  ozfx_p50,  ozfx_p95,  _, _               := run_syve_sweep(&idx, &ws, queries, &hits, .O_ZFX,         .Adaptive)
	olxq_sw,  olxq_p50,  olxq_p95,  _, _               := run_syve_sweep(&idx, &ws, queries, &hits, .O_LXQ_Plus,    .Adaptive)
	zfbxq_sw, zfbxq_p50, zfbxq_p95, zfbxq_acl, _       := run_syve_sweep(&idx, &ws, queries, &hits, .ZF_BXQ_Plus,   .Adaptive)

	// Map TAAT vs W-TAAT vs BMW vs BMM vs 3-Way Adaptive crossover grid if requested (100K / 500K)
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	if do_crossover {
		sy.syve_retune_scorer(&idx, .ZF_BXQ_Plus)
		buckets := [5]string{"short_2to4_k10", "mid_5to12_k10", "mid_5to12_k100", "long_16to32_k100", "acl1pct_4to8_k10"}
		strings.write_string(&sb, "[")
		for bi in 0 ..< 5 {
			b_q := queries[bi * 32 : (bi + 1) * 32]
			taat_ms, _, _, _, _ := run_syve_sweep(&idx, &ws, b_q, &hits, .ZF_BXQ_Plus, .Exhaustive_TAAT)
			wt_ms,   _, _, _, _ := run_syve_sweep(&idx, &ws, b_q, &hits, .ZF_BXQ_Plus, .Windowed_TAAT)
			bmw_ms,  _, _, _, _ := run_syve_sweep(&idx, &ws, b_q, &hits, .ZF_BXQ_Plus, .Block_Max_WAND)
			bmm_ms,  _, _, _, _ := run_syve_sweep(&idx, &ws, b_q, &hits, .ZF_BXQ_Plus, .Block_Max_MaxScore)
			adp_ms,  _, _, _, _ := run_syve_sweep(&idx, &ws, b_q, &hits, .ZF_BXQ_Plus, .Adaptive)
			comma := "," if bi < 4 else ""
			fmt.sbprintf(&sb, "{{\"slice\":\"%s\",\"taat_ms\":%.3f,\"wtaat_ms\":%.3f,\"bmw_ms\":%.3f,\"bmm_ms\":%.3f,\"adaptive_ms\":%.3f}}%s",
				buckets[bi], taat_ms, wt_ms, bmw_ms, bmm_ms, adp_ms, comma)
		}
		strings.write_string(&sb, "]")
	} else {
		strings.write_string(&sb, "[]")
	}

	fmt.printf(
		"{{\"docs\":%d,\"queries\":%d,\"build_ms\":%.3f,\"opp0_top0\":%d,\"odin_opp0_ms\":%.3f,\"odin_opp0_p50_us\":%.2f,\"odin_opp0_p95_us\":%.2f,\"slgd_ms\":%.3f,\"slgd_p50_us\":%.2f,\"slgd_p95_us\":%.2f,\"bspl_ms\":%.3f,\"bspl_p50_us\":%.2f,\"bspl_p95_us\":%.2f,\"qld_ms\":%.3f,\"qld_p50_us\":%.2f,\"qld_p95_us\":%.2f,\"lxq_ms\":%.3f,\"lxq_p50_us\":%.2f,\"lxq_p95_us\":%.2f,\"bxq_ms\":%.3f,\"bxq_p50_us\":%.2f,\"bxq_p95_us\":%.2f,\"o_slgd_ms\":%.3f,\"o_slgd_p50_us\":%.2f,\"o_slgd_p95_us\":%.2f,\"zf_spl_ms\":%.3f,\"zf_spl_p50_us\":%.2f,\"zf_spl_p95_us\":%.2f,\"o_zfx_ms\":%.3f,\"o_zfx_p50_us\":%.2f,\"o_zfx_p95_us\":%.2f,\"o_lxq_ms\":%.3f,\"o_lxq_p50_us\":%.2f,\"o_lxq_p95_us\":%.2f,\"zf_bxq_ms\":%.3f,\"zf_bxq_p50_us\":%.2f,\"zf_bxq_p95_us\":%.2f,\"acl_skip_pct\":%.2f,\"zf_bxq_acl_skip_pct\":%.2f,\"bound_skip_pct\":%.2f,\"crossover\":%s}}\n",
		n_docs, len(queries), build_ms, opp0_top0,
		opp_sweep_ms, opp_p50, opp_p95,
		slgd_sw, slgd_p50, slgd_p95,
		bspl_sw, bspl_p50, bspl_p95,
		qld_sw, qld_p50, qld_p95,
		lxq_sw, lxq_p50, lxq_p95,
		bxq_sw, bxq_p50, bxq_p95,
		oslgd_sw, oslgd_p50, oslgd_p95,
		zfspl_sw, zfspl_p50, zfspl_p95,
		ozfx_sw, ozfx_p50, ozfx_p95,
		olxq_sw, olxq_p50, olxq_p95,
		zfbxq_sw, zfbxq_p50, zfbxq_p95,
		slgd_acl, zfbxq_acl, slgd_bnd,
		strings.to_string(sb),
	)
	_ = mem.Allocator{}
}
