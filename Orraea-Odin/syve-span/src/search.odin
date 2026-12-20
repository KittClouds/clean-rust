package syve_span

import "core:math"
import "core:slice"
import sy "../../syve/src"
import sw "../../syve-weave/src"

span_two_ulp_up :: #force_inline proc "contextless" (value: f32) -> f32 {
	out := value
	for _ in 0 ..< 2 {
		out = math.nextafter(out, f32(max(f32)))
	}
	return out
}

span_candidate_ub_beats :: #force_inline proc "contextless" (a, b: Span_Candidate) -> bool {
	ha := sy.Scored_Hit{doc_id = a.hit.doc_id, score = a.upper_3b, order_key = sy.score_order_key(a.upper_3b)}
	hb := sy.Scored_Hit{doc_id = b.hit.doc_id, score = b.upper_3b, order_key = sy.score_order_key(b.upper_3b)}
	return sy.hit_beats(ha, hb)
}

span_output_insert :: proc(ws: ^Span_Workspace, hit: sy.Scored_Hit, k: int) {
	if len(ws.output) < k {
		append(&ws.output, hit)
		return
	}
	worst := 0
	for i in 1 ..< len(ws.output) {
		if sy.hit_beats(ws.output[worst], ws.output[i]) do worst = i
	}
	if sy.hit_beats(hit, ws.output[worst]) do ws.output[worst] = hit
}

span_output_theta :: #force_inline proc "contextless" (ws: ^Span_Workspace) -> f32 {
	if len(ws.output) == 0 do return -f32(max(f32))
	worst := ws.output[0].score
	for h in ws.output[1:] do worst = min(worst, h.score)
	return worst
}

span_find_binding :: #force_inline proc "contextless" (ctx: ^Span_Search_Context, ext_doc_id: u32) -> ^Span_Source_Binding {
	if ctx == nil do return nil
	if int(ext_doc_id)<len(ctx.bindings) && ctx.bindings[ext_doc_id].ext_doc_id==ext_doc_id do return &ctx.bindings[ext_doc_id]
	for &binding in ctx.bindings {
		if binding.ext_doc_id == ext_doc_id do return &binding
	}
	return nil
}

span_candidate_id_contains :: #force_inline proc "contextless" (ids: []u32, ext_doc_id: u32) -> bool {
	for id in ids do if id == ext_doc_id do return true
	return false
}

span_search_plan :: proc(
	idx: ^Span_Index,
	ws: ^Span_Workspace,
	ctx: ^Span_Search_Context,
	plan: ^sw.Query_Plan,
	query_text: string,
	query_acl_mask: u64,
	k_in: int,
	scorer: sy.Scorer_Kind,
	cov_cfg: sw.Coverage_Config,
	mode: sw.Weave_Mode,
	ablation: Span_Ablation,
	out: ^[dynamic]sy.Scored_Hit,
oracle_depth := 0,
) -> Span_Search_Stats {
	stats := Span_Search_Stats{}
	if idx == nil || ws == nil || plan == nil || out == nil || k_in < 1 || k_in > R3_POOL_DEPTH do return stats
	clear(out)
	if idx.weave.core.num_docs == 0 || plan.zero_visible_query || query_acl_mask == 0 do return stats
	depth := max(R3_POOL_DEPTH,oracle_depth)
	if ablation == .R3_D && (ctx==nil || ctx.diagnostic==nil) { stats.unsupported_ablation=true; return stats }
	clear(&ws.output)
	clear(&ws.candidates)
	span_prepare_query(ws, &idx.weave, plan, query_text)

	// The exact TAAT oracle is used here so `doc_touched` is a complete
	// authorized posting-universe census for the corpus certificate. Requested
	// WTAAT/BMM behavior remains independently available in Ring 2 and is not
	// silently represented as a complete corpus bound in this Ring 3 route.
	_ = mode
	stats.ring2 = sw.weave_search_plan(&idx.weave, &ws.ring2, plan, query_acl_mask, depth, scorer, cov_cfg, .Group_TAAT, &ws.output)
	if len(ws.output) == 0 do return stats
	stats.candidate_pool = u16(len(ws.output))
	stats.pool_truncated = len(ws.ring2.doc_touched) > len(ws.output)
	stats.certificate.query_universe_docs = u32(len(ws.ring2.doc_touched))
	stats.certificate.pool_depth = u16(len(ws.output))

	if ablation == .R3_0 {
		for h in ws.output[:min(k_in,len(ws.output))] do append(out, h)
		stats.corpus_exact = true
		stats.certificate.scope = .Corpus_Exact
		stats.certificate.kth_score = out[min(len(out^), k_in)-1].score
		return stats
	}

	prior_coeff := sy.scorer_prior_scale(&idx.weave.core, scorer) * plan.sum_vis_group_mult
	pool_ids: [256]u32
	assert(depth<=len(pool_ids))
	pool_len := len(ws.output)
	for i in 0 ..< pool_len {
		hit := ws.output[i]
		internal, ok := idx.weave.core.ext_to_int[hit.doc_id]
		if !ok || internal >= u32(len(ws.ring2.doc_pos)) do continue
		dh := idx.weave.core.docs_hot[internal]
		positive := ws.ring2.doc_pos[internal] * sw.eval_coverage_psi(
			min(f32(1), ws.ring2.doc_cov[internal] / max(f32(1.0e-30), plan.total_vis_info)),
			cov_cfg,
		)
		prior := prior_coeff * dh.log2_beta
		candidate := Span_Candidate{hit = hit, positive = positive, prior = prior}
		qdoc, has_qdoc := quantum_doc_for_id(&idx.quantum, hit.doc_id)
		if ablation==.R3_D {qdoc,has_qdoc=quantum_doc_for_id(ctx.diagnostic,hit.doc_id)}
		if has_qdoc {
			qscore := quantum_score_plan(plan, qdoc, ablation==.R3_D)
			candidate.winners=qscore
			candidate.phi_q = qscore.phi
			stats.quantum_evaluated += 1
		}
		beta_q := R3_BETA_QUANTUM if ablation == .R3_A || ablation == .R3_C || ablation == .R3_D || ablation == .R3_P else f32(0)
		beta_s := R3_BETA_SPANNER if ablation != .R3_A && ablation != .R3_D else f32(0)
		candidate.upper_3b = span_two_ulp_up(positive*(1+beta_q*candidate.phi_q+beta_s) + prior)
		if ablation == .R3_A || ablation == .R3_D {
			candidate.upper_3b = positive*(1+beta_q*candidate.phi_q) + prior
			candidate.hit.score = candidate.upper_3b
			candidate.hit.order_key = sy.score_order_key(candidate.hit.score)
			candidate.spanner_done = true
		}
		append(&ws.candidates, candidate)
		pool_ids[i] = hit.doc_id
	}
	clear(&ws.output)
	if len(ws.candidates) == 0 do return stats
	slice.sort_by(ws.candidates[:], proc(a, b: Span_Candidate) -> bool { return span_candidate_ub_beats(a, b) })

	for &candidate in ws.candidates {
		if oracle_depth==0 && len(ws.output) >= k_in && should_stop(candidate.upper_3b,span_output_theta(ws)) {
			break // Strict inequality is required for deterministic tie safety.
		}
		if !candidate.spanner_done && ablation != .R3_A && ablation != .R3_D {
			binding := span_find_binding(ctx, candidate.hit.doc_id)
			if binding != nil && ctx.sources != nil {
				qdoc, has_qdoc := quantum_doc_for_id(&idx.quantum, candidate.hit.doc_id)
				selected_doc: ^Quantum_Doc
				if has_qdoc do selected_doc=qdoc
				qscore := candidate.winners
				loaded := span_load_selected_text(ws, &idx.weave, ctx.sources, binding, selected_doc, qscore, plan, query_text)
				if loaded {
					ss := span_structural_score(ws)
					candidate.phi_s = clamp(f32(0.40)*ss.span_tightness + f32(0.40)*ss.role_order + f32(0.20)*ss.exact_phrase, f32(0), f32(1))
					if ablation==.R3_P {candidate.phi_s=polarity_probe(ws,query_text,candidate.phi_s)}
					stats.spanner_evaluated += 1
				} else {
					stats.structural_load_failures += 1
				}
			} else {
			stats.structural_load_failures += 1
		}
			candidate.spanner_done = true
		}
		beta_q := R3_BETA_QUANTUM if ablation == .R3_A || ablation != .R3_B else f32(0)
		beta_s := R3_BETA_SPANNER if ablation != .R3_A && ablation != .R3_D else f32(0)
		candidate.hit.score = candidate.positive*(1+beta_q*candidate.phi_q+beta_s*candidate.phi_s) + candidate.prior
		candidate.hit.order_key = sy.score_order_key(candidate.hit.score)
		span_output_insert(ws, candidate.hit, k_in)
	}
	if stats.structural_load_failures>0 do return stats
	slice.sort_by(ws.output[:], proc(a, b: sy.Scored_Hit) -> bool { return sy.hit_beats(a, b) })
	for h in ws.output do append(out, h)
	if len(out^) >= k_in do stats.certificate.kth_score = out^[k_in-1].score

	// Bound the complete Ring 2 posting universe using the universal maximum
	// Ring 3 multiplier; this bound is independent of whether an omitted doc's
	// lazily acquired 3A/3B evidence is favorable.
	remaining_ub := -f32(max(f32))
	for d in ws.ring2.doc_touched {
		dh := idx.weave.core.docs_hot[d]
		if span_candidate_id_contains(pool_ids[:pool_len], dh.ext_doc_id) do continue
		positive := ws.ring2.doc_pos[d] * sw.eval_coverage_psi(
			min(f32(1), ws.ring2.doc_cov[d] / max(f32(1.0e-30), plan.total_vis_info)),
			cov_cfg,
		)
		ub := span_two_ulp_up(positive*(1+R3_BETA_QUANTUM+R3_BETA_SPANNER) + prior_coeff*dh.log2_beta)
		remaining_ub = max(remaining_ub, ub)
	}
	stats.certificate.remaining_corpus_ub = remaining_ub
	stats.certificate.spanner_evals_done = stats.spanner_evaluated
	stats.certificate.kth_score = out^[min(len(out^), k_in)-1].score
	if len(ws.ring2.doc_touched) <= pool_len || (len(out^) >= k_in && remaining_ub < stats.certificate.kth_score) {
		stats.corpus_exact = true
		stats.certificate.scope = .Corpus_Exact
	} else {
		stats.corpus_exact = false
		stats.certificate.scope = .Pool_Exact
	}
	return stats
}

should_stop :: proc "contextless" (ub, theta:f32)->bool {return ub<theta}
