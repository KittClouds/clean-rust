package syve_resolve

// R4-D: 5-coordinate dimensionless RetrievalDiagnosticVector + 3-state router.
// Every coordinate is shift-invariant under the (non-positive) MLM-QLD document prior
// and bounded in [0, 1]. Inputs are runtime-observable only (Ring 2 scores, max_impact,
// df, U_OOV, q_g(d), w_info(g)).

import "core:math"
import sy "../../syve/src"
import sw "../../syve-weave/src"

resolve_workspace_init :: proc(ws: ^Resolve_Workspace, num_docs: u32) {
	ws^ = {}
	ws.ring2 = sw.weave_workspace_init(num_docs, 2 * R4_K_P, true)
	ws.r1 = sy.workspace_init(num_docs, 2 * R4_K_P)
	ws.pass1 = make([dynamic]sy.Scored_Hit, 0, 2 * R4_K_P + 8)
	ws.pass2 = make([dynamic]sy.Scored_Hit, 0, 2 * R4_K_P + 8)
	ws.cands = make([dynamic]Resolve_Candidate, 0, 2 * R4_K_P + 8)
	ws.ranked = make([dynamic]sy.Scored_Hit, 0, 2 * R4_K_P + 8)
	ws.rm3_key = make([]u32, R4_RM3_TABLE)
	ws.rm3_acc = make([]f64, R4_RM3_TABLE)
	ws.rm3_tf = make([]u32, R4_RM3_TABLE)
	ws.rm3_touched = make([dynamic]u32, 0, R4_RM3_TABLE)
	ws.rm3_doc = make([dynamic]u32, 0, R4_RM3_TABLE)
	n := u64(max(1, int(num_docs)))
	ws.alloc_bytes = ws.ring2.alloc_bytes + n * 8 + u64(4 * (2 * R4_K_P + 8)) * u64(size_of(sy.Scored_Hit)) +
		u64(R4_RM3_TABLE) * (4 + 8 + 4 + 4 + 4)
}

resolve_workspace_destroy :: proc(ws: ^Resolve_Workspace) {
	if ws == nil do return
	sw.weave_workspace_destroy(&ws.ring2)
	sy.workspace_destroy(&ws.r1)
	delete(ws.pass1)
	delete(ws.pass2)
	delete(ws.cands)
	delete(ws.ranked)
	delete(ws.rm3_key)
	delete(ws.rm3_acc)
	delete(ws.rm3_tf)
	delete(ws.rm3_touched)
	delete(ws.rm3_doc)
	ws^ = {}
}

// ── Posting-membership probe (exact, zero-alloc) ─────────────────────────────

// Locate internal doc `d` in term `tid`'s posting list; on success the decoded block
// sits in ws.probe_docs / ws.probe_tfs and `slot` indexes it.
probe_term :: proc(idx: ^sy.Syve_Index, ws: ^Resolve_Workspace, tid: u32, d: u32) -> (slot: int, active_mask: u8, found: bool) {
	if int(tid) >= len(idx.terms) do return
	tm := &idx.terms[tid]
	if tm.block_count == 0 do return
	lo := tm.first_block
	hi := tm.first_block + tm.block_count
	end := hi
	for lo < hi {
		mid := lo + (hi - lo) / 2
		if idx.blocks[mid].max_doc_id < d do lo = mid + 1
		else do hi = mid
	}
	if lo >= end do return
	hdr := &idx.blocks[lo]
	if hdr.min_doc_id > d do return
	n := sy.decode_posting_block(idx.arena, hdr, &ws.probe_docs, &ws.probe_tfs)
	pos, ok := sy.find_doc_in_decoded(ws.probe_docs[:n], 0, n, d)
	if !ok do return
	return pos, hdr.active_fields_mask, true
}

// Exact Ring 2 replica for one document: group-local max-pooling, canonical group order.
// Returns the positive part S_R2+(d) = G_pos(d) * psi(C_info(d)), the full score S_R2(d),
// and C_info(d). Optionally writes q_g(d) for every visible group.
Doc_Eval :: struct {
	s_r2:   f32,
	s_pos:  f32,
	c_info: f32,
	g_pos:  f32,
	hit:    bool,
}

eval_doc_ring2 :: proc(
	wi:      ^sw.Weave_Index,
	ws:      ^Resolve_Workspace,
	plan:    ^sw.Query_Plan,
	profile: Resolve_Profile,
	d:       u32,
	qg_out:  []f32 = nil,
	prior_weight_override: f32 = -1,
) -> (ev: Doc_Eval) {
	idx := &wi.core
	doc_pos: f32 = 0
	doc_cov: f32 = 0
	for gi in 0 ..< plan.visible_groups {
		g := &plan.groups[gi]
		best_g: f32 = 0
		best_q: f32 = 0
		hit := false
		for ei in 0 ..< int(g.exp_count) {
			e := g.exps[ei]
			slot, mask, ok := probe_term(idx, ws, e.term_id, d)
			if !ok do continue
			eff_qw := g.q_group_mult * e.q_weight
			gain := sy.score_posting(idx, d, &ws.probe_tfs, slot, mask, &idx.terms[e.term_id], profile.scorer)
			gv := eff_qw * gain
			if !hit || gv > best_g do best_g = gv
			if !hit || e.q_weight > best_q do best_q = e.q_weight
			hit = true
		}
		if qg_out != nil && gi < len(qg_out) do qg_out[gi] = best_q if hit else 0
		if hit {
			doc_pos += best_g
			doc_cov += best_q * g.w_info
			ev.hit = true
		}
	}
	prior_weight := plan.sum_vis_group_mult if prior_weight_override < 0 else prior_weight_override
	prior_coeff := sy.scorer_prior_scale(idx, profile.scorer) * prior_weight
	dh := &idx.docs_hot[d]
	cov_ratio: f32 = 1.0
	if plan.total_vis_info > 0 do cov_ratio = min(f32(1.0), doc_cov / plan.total_vis_info)
	psi := sw.eval_coverage_psi(cov_ratio, profile.cov_cfg)
	ev.g_pos = doc_pos
	ev.s_pos = doc_pos * psi
	ev.s_r2 = sw.finalize_weave_score(doc_pos, doc_cov, plan.total_vis_info, profile.cov_cfg, prior_coeff, dh.log2_beta)
	ev.c_info = 0
	if plan.total_vis_info > 0 do ev.c_info = min(f32(1.0), doc_cov / plan.total_vis_info)
	return ev
}

// ── Coordinates (pure, shift-invariant) ──────────────────────────────────────

// M_vis(q) = sum_{g in G_vis} max_{e in E_g} q_e * max_impact(e), q_e = q_group_mult * q_weight.
query_m_vis :: proc "contextless" (idx: ^sy.Syve_Index, plan: ^sw.Query_Plan) -> f32 {
	m: f32 = 0
	for gi in 0 ..< plan.visible_groups {
		g := &plan.groups[gi]
		best: f32 = 0
		for ei in 0 ..< int(g.exp_count) {
			e := g.exps[ei]
			v := g.q_group_mult * e.q_weight * idx.terms[e.term_id].max_impact
			if v > best do best = v
		}
		m += best
	}
	return m
}

// delta_12 and clarity_1 depend on Ring 2 scores only through differences S(d1) - S(di)
// and on S_R2+(d1) (prior-free), so a common prior shift leaves them unchanged.
diag_delta_clarity :: proc "contextless" (scores: []f32, s_pos_1: f32, t_q: f32) -> (delta_12: f32, clarity_1: f32) {
	hits := len(scores)
	if hits == 0 do return 0, 0
	if hits == 1 {
		delta_12 = 1
	} else {
		delta_12 = clamp((scores[0] - scores[1]) / max(R4_EPS, s_pos_1), 0, 1)
	}
	t := max(R4_EPS, t_q)
	sum: f64 = 0
	lim := min(hits, R4_CLARITY_TOPN)
	for i in 0 ..< lim {
		gap := scores[0] - scores[i]
		sum += math.exp(-f64(gap) / f64(t))
	}
	clarity_1 = f32(1.0 / sum) if sum > 0 else 0
	clarity_1 = clamp(clarity_1, 0, 1)
	return
}

route_diagnostic :: proc "contextless" (v: ^Diagnostic_Vector) {
	insufficient := v.zero_visible || v.hits == 0 ||
		(v.c_full < R4_INS_CFULL && v.s_vis_hat < R4_INS_SVIS) ||
		(v.u_oov > R4_INS_UOOV && v.u_rare > R4_INS_URARE)
	if insufficient {
		v.state = .Insufficient
		return
	}
	if v.c_full >= R4_SUF_CFULL && v.u_rare <= R4_SUF_URARE && (v.delta_12 >= R4_SUF_DELTA || v.clarity_1 >= R4_SUF_CLAR) {
		v.state = .Sufficient
		return
	}
	v.state = .Partial_Gap
}

// Compute the R4-D vector from Pass-1 hits (ext ids, descending) and route it.
resolve_diagnose :: proc(
	ctx:     ^Resolve_Context,
	ws:      ^Resolve_Workspace,
	plan:    ^sw.Query_Plan,
	profile: Resolve_Profile,
	hits:    []sy.Scored_Hit,
) -> (v: Diagnostic_Vector) {
	wi := ctx.weave
	idx := &wi.core
	v.hits = len(hits)
	v.zero_visible = plan.zero_visible_query || plan.visible_groups == 0
	v.u_oov = clamp(plan.u_oov, 0, 1)
	if v.zero_visible || idx.num_docs == 0 {
		v.u_rare = 1 if plan.oov_groups > 0 else 0 // every rare (OOV) group is unmatched
		route_diagnostic(&v)
		return v
	}
	v.m_vis = query_m_vis(idx, plan)
	v.t_q = max(R4_EPS, R4_T_FRAC * v.m_vis)

	// G_rare weights: OOV groups at I_max, visible groups with min_e df(e)/N <= 0.15 at w_info(g).
	n_f := f32(idx.num_docs)
	i_max := f32(math.log2(2.0 * f64(idx.num_docs + 1)))
	rare_w: f32 = f32(plan.oov_groups) * i_max
	rare_miss_oov := rare_w // OOV groups are never matched: q_g = 0
	v.g_rare = plan.oov_groups
	qg1: [R4_MAX_GROUPS]f32
	if len(hits) > 0 {
		d1, ok := idx.ext_to_int[hits[0].doc_id]
		if ok {
			ev := eval_doc_ring2(wi, ws, plan, profile, d1, qg1[:])
			v.s_pos_1 = ev.s_pos
			v.c_info_1 = ev.c_info
		}
	}
	rare_miss: f32 = rare_miss_oov
	for gi in 0 ..< plan.visible_groups {
		g := &plan.groups[gi]
		min_df := max(u32)
		for ei in 0 ..< int(g.exp_count) do min_df = min(min_df, idx.terms[g.exps[ei].term_id].df)
		if f32(min_df) / n_f <= R4_RARE_DF_FRAC {
			v.g_rare += 1
			rare_w += g.w_info
			rare_miss += (1 - qg1[gi]) * g.w_info
		}
	}
	if v.g_rare == 0 || rare_w <= 0 {
		v.u_rare = 0
	} else {
		v.u_rare = clamp(rare_miss / rare_w, 0, 1)
	}

	if ws.faults.f1_omit_uoov_from_cfull {
		v.c_full = clamp(v.c_info_1, 0, 1)
	} else {
		v.c_full = clamp(v.c_info_1 * (1 - v.u_oov), 0, 1)
	}
	v.s_vis_hat = clamp(v.s_pos_1 / max(R4_EPS, v.m_vis), 0, 1)

	scores: [R4_CLARITY_TOPN]f32
	lim := min(len(hits), R4_CLARITY_TOPN)
	for i in 0 ..< lim do scores[i] = hits[i].score
	v.delta_12, v.clarity_1 = diag_delta_clarity(scores[:lim], v.s_pos_1, v.t_q)
	if len(hits) >= 2 {
		d2, ok := idx.ext_to_int[hits[1].doc_id]
		if ok {
			ev2 := eval_doc_ring2(wi, ws, plan, profile, d2)
			v.top2_c_full = clamp(ev2.c_info * (1 - v.u_oov), 0, 1)
		}
	}
	route_diagnostic(&v)
	return v
}
