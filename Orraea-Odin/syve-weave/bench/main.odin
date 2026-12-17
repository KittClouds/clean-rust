package main

// Gate R2-K3 + Gate R2-K4 Bench Entry Point for Orraea-Odin/syve-weave.
// Supports:
//   --k3-real      : Full Ring 2 causal ablation ladder (R2-0, A, B, C, D, E + R2-H diag) on S01, R2.3, GEN-00 v02
//   --k4 --docs N  : 10K / 100K / 500K scale & O(1)-in-G memory bench at g = 8, 32, 128

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import sy "../../syve/src"
import sw "../src"

xorshift64 :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	s^ = x
	return x
}

run_r2_k4_scale :: proc(n_docs: int) {
	N_TERMS :: 2048
	docs := make([]sy.Raw_Doc, n_docs)
	defer delete(docs)
	rng: u64 = 0xCAFE_BABE_1234_5678

	for i in 0 ..< n_docs {
		acl: u64 = 0x8000_0000_0000_0000
		if i % 100 == 0 do acl |= 0x01
		if i % 10 == 0  do acl |= 0x02
		fl := [sy.MAX_FIELDS]u32{
			u32(1 + (xorshift64(&rng) % 4)),
			u32(4 + (xorshift64(&rng) % 16)),
			u32(3 + (xorshift64(&rng) % 10)),
			u32(40 + (xorshift64(&rng) % 2400)),
		}
		docs[i] = sy.Raw_Doc{ext_doc_id = u32(i), acl_mask = acl, field_len = fl}
	}

	post_counts := make([]int, N_TERMS, context.temp_allocator)
	tot_post := 0
	for ti in 0 ..< N_TERMS {
		df_t: int
		if ti < 8 do df_t = max(64, n_docs / 4)
		else if ti < 64 do df_t = max(32, n_docs / 16)
		else if ti < 256 do df_t = max(16, n_docs / 64)
		else do df_t = max(4, min(n_docs, 4 + (n_docs / (16 + ti))))
		post_counts[ti] = df_t
		tot_post += df_t
	}
	post_pool := make([]sy.Raw_Posting, tot_post)
	raw_terms := make([]sy.Raw_Term_Input, N_TERMS)
	defer { delete(post_pool); delete(raw_terms) }

	off := 0
	n_u64 := u64(n_docs)
	for ti in 0 ..< N_TERMS {
		df_t := post_counts[ti]
		stride := max(u64(1), n_u64 / u64(df_t))
		cur := u64((ti * 1315423911) % max(1, n_docs))
		sp := post_pool[off : off + df_t]
		for pi in 0 ..< df_t {
			did := u32(cur % n_u64)
			r := xorshift64(&rng)
			tf := [sy.MAX_FIELDS]u16{
				u16(1) if (r & 7 == 0) else 0,
				u16((r >> 3) & 3) if ((r >> 5) & 3 == 0) else 0,
				u16(1) if ((r >> 7) & 7 == 0) else 0,
				u16(1 + ((r >> 10) % 6)),
			}
			sp[pi] = sy.Raw_Posting{ext_doc_id = did, tf = tf}
			cur += stride + (xorshift64(&rng) % max(u64(1), stride / 2 + 1))
		}
		raw_terms[ti] = sy.Raw_Term_Input{term_hash = u64(ti + 1), postings = sp}
		off += df_t
	}

	weights := [sy.MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}
	wi := sw.Weave_Index{
		core        = sy.syve_build_index(docs, raw_terms, weights, .O_LXQ_Plus, sy.DEFAULT_INDEX_CONFIG_V13),
		opts        = sw.DEFAULT_WEAVE_BUILD_OPTIONS,
		ns_term_map = make(map[u64]u32, 16),
	}
	defer sw.weave_index_destroy(&wi)

	ws_full := sw.weave_workspace_init(wi.core.num_docs, 100, true)
	defer sw.weave_workspace_destroy(&ws_full)
	ws_win := sw.weave_workspace_init(wi.core.num_docs, 100, false)
	defer sw.weave_workspace_destroy(&ws_win)
	hits := make([dynamic]sy.Scored_Hit, 0, 128)
	defer delete(hits)

	build_plans :: proc(wi: ^sw.Weave_Index, n_g: int, n_q: int, cov: sw.Coverage_Config, rng_in: u64) -> []sw.Query_Plan {
		plans := make([]sw.Query_Plan, n_q)
		s := rng_in
		for qi in 0 ..< n_q {
			p: sw.Query_Plan
			p.total_groups = n_g
			p.visible_groups = n_g
			for gi in 0 ..< n_g {
				g := &p.groups[gi]
				g.group_id = u16(gi)
				g.token_pos = u32(gi)
				g.visible = true
				g.q_group_mult = 1.0
				// 2 expansions per group (exact 1.00 + stem 0.80)
				t0 := u32(8 + (xorshift64(&s) % (N_TERMS - 8)))
				t1 := u32(8 + (xorshift64(&s) % (N_TERMS - 8)))
				if gi < 2 && n_g >= 32 do t0 = u32((qi + gi) % 8) // Include ubiquitous terms in large queries
				g.exps[0] = sw.Group_Expansion{term_id = t0, q_weight = sw.Q_EXACT, ns = sw.NS_LITERAL}
				g.exp_count = 1
				if t1 != t0 {
					g.exps[1] = sw.Group_Expansion{term_id = t1, q_weight = sw.Q_STEM, ns = sw.NS_STEM}
					g.exp_count = 2
				}
				mw: f32 = 0.0
				for ei in 0 ..< int(g.exp_count) {
					e := g.exps[ei]
					w_e := e.q_weight * sw.term_info_mass(&wi.core, &wi.core.terms[e.term_id], cov.weight_kind)
					if w_e > mw do mw = w_e
				}
				g.w_info = mw
				p.total_vis_info += mw
				p.sum_vis_group_mult += 1.0
			}
			plans[qi] = p
		}
		return plans
	}

	run_sweep :: proc(wi: ^sw.Weave_Index, ws: ^sw.Weave_Workspace, plans: []sw.Query_Plan, acl: u64, k: int, sc: sy.Scorer_Kind, cov: sw.Coverage_Config, mode: sw.Weave_Mode, hits: ^[dynamic]sy.Scored_Hit) -> (ms: f64, win_skips: u64, acl_pct: f64) {
		for qi in 0 ..< min(4, len(plans)) {
			_ = sw.weave_search_plan(wi, ws, &plans[qi], acl, k, sc, cov, mode, hits)
		}
		tot_b, acl_b: u64 = 0, 0
		t0 := time.tick_now()
		for qi in 0 ..< len(plans) {
			st := sw.weave_search_plan(wi, ws, &plans[qi], acl, k, sc, cov, mode, hits)
			win_skips += st.windows_bound_skipped
			tot_b += st.blocks_total
			acl_b += st.blocks_acl_skipped
		}
		ms = time.duration_milliseconds(time.tick_since(t0))
		if tot_b > 0 do acl_pct = f64(acl_b) * 100.0 / f64(tot_b)
		return
	}

	g_sizes := [3]int{8, 32, 128}
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "[")
	for g_sz, gi in g_sizes {
		plans_lin  := build_plans(&wi, g_sz, 32, sw.COV_LINEAR,    0x1111_2222 + u64(g_sz))
		plans_quad := build_plans(&wi, g_sz, 32, sw.COV_QUADRATIC, 0x1111_2222 + u64(g_sz))
		defer { delete(plans_lin); delete(plans_quad) }

		sw.weave_retune_scorer(&wi, .O_LXQ_Plus)
		taat_ms, _, _       := run_sweep(&wi, &ws_full, plans_lin,  0x8000_0000_0000_0000, 10, .O_LXQ_Plus, sw.COV_LINEAR,    .Group_TAAT,     &hits)
		wt_lin_ms, ws_l, _  := run_sweep(&wi, &ws_win,  plans_lin,  0x8000_0000_0000_0000, 10, .O_LXQ_Plus, sw.COV_LINEAR,    .Group_WTAAT,    &hits)
		wt_q_ms,   ws_q, _  := run_sweep(&wi, &ws_win,  plans_quad, 0x8000_0000_0000_0000, 10, .O_LXQ_Plus, sw.COV_QUADRATIC, .Group_WTAAT,    &hits)
		adp_ms, _, _        := run_sweep(&wi, &ws_full, plans_lin,  0x8000_0000_0000_0000, 10, .O_LXQ_Plus, sw.COV_LINEAR,    .Group_Adaptive, &hits)
		acl_ms, _, acl_pct  := run_sweep(&wi, &ws_full, plans_lin,  0x01,                  10, .O_LXQ_Plus, sw.COV_LINEAR,    .Group_Adaptive, &hits)

		sw.weave_retune_scorer(&wi, .ZF_BXQ_Plus)
		zfbxq_ms, _, _      := run_sweep(&wi, &ws_win,  plans_lin,  0x8000_0000_0000_0000, 10, .ZF_BXQ_Plus, sw.COV_LINEAR,   .Group_WTAAT,    &hits)

		comma := "," if gi < 2 else ""
		fmt.sbprintf(&sb,
			"{{\"groups\":%d,\"queries\":32,\"taat_lin_ms\":%.3f,\"wtaat_lin_ms\":%.3f,\"wtaat_quad_ms\":%.3f,\"adaptive_lin_ms\":%.3f,\"zfbxq_wtaat_ms\":%.3f,\"acl1pct_ms\":%.3f,\"acl1pct_skip_pct\":%.2f,\"win_skips_lin\":%d,\"win_skips_quad\":%d,\"ws_windowed_bytes\":%d,\"ws_full_bytes\":%d}}%s",
			g_sz, taat_ms, wt_lin_ms, wt_q_ms, adp_ms, zfbxq_ms, acl_ms, acl_pct, ws_l, ws_q, ws_win.alloc_bytes, ws_full.alloc_bytes, comma)
	}
	strings.write_string(&sb, "]")
	fmt.printf("{{\"docs\":%d,\"ws_windowed_kib\":%.1f,\"ws_full_mib\":%.2f,\"slices\":%s}}\n",
		n_docs, f64(ws_win.alloc_bytes) / 1024.0, f64(ws_full.alloc_bytes) / (1024.0 * 1024.0), strings.to_string(sb))
}

main :: proc() {
	args := os.args[1:]
	mode := "k3-real"
	n_docs := 100_000
	for i := 0; i < len(args); i += 1 {
		if args[i] == "--k3-real" do mode = "k3-real"
		else if args[i] == "--k4" do mode = "k4"
		else if args[i] == "--docs" && i + 1 < len(args) {
			i += 1
			if v, ok := strconv.parse_int(args[i]); ok && v > 0 do n_docs = v
		}
	}
	if mode == "k3-real" {
		print_r2_k3_real_report()
	} else {
		run_r2_k4_scale(n_docs)
	}
}
