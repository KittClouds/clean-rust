package syve_resolve

// Ring 4 entry points. Each arm is strictly isolated: R4-0 never runs a diagnostic,
// R4-D never changes the ranking, R4-R changes the ranking only on PARTIAL_GAP, R4-A
// only selects from a supplied ranking, and R4-Full composes them in order.

import sy "../../syve/src"
import sw "../../syve-weave/src"
import sp "../../syve-span/src"
import ph "../../pharos-substrate/src"

Resolve_Arm :: enum u8 {
	R4_0          = 0,
	R4_D          = 1,
	R4_R          = 2,
	R4_R_Always   = 3, // control: ungated RM3 on every query with hits >= 2
	R4_R_WholeDoc = 4, // control: gated, but unanchored whole-doc harvesting on long docs
	R4_Full       = 5,
}

// Frozen Ring 2 Pass 1 into ws.pass1 (top K_P).
resolve_pass1 :: proc(
	ctx:     ^Resolve_Context,
	ws:      ^Resolve_Workspace,
	plan:    ^sw.Query_Plan,
	profile: Resolve_Profile,
	acl:     u64,
) -> sw.Weave_Search_Stats {
	return sw.weave_search_plan(ctx.weave, &ws.ring2, plan, acl, R4_K_P, profile.scorer, profile.cov_cfg, profile.mode, &ws.pass1)
}

@(private)
copy_hits :: proc(dst: ^[dynamic]sy.Scored_Hit, src: []sy.Scored_Hit) {
	clear(dst)
	for h in src do append(dst, h)
}

// Ring 3 Substage 3B structural score for one document (phi_s in [0,1]).
@(private)
structural_phi :: proc(ctx: ^Resolve_Context, plan: ^sw.Query_Plan, query_text: string, ext: u32) -> (phi: f32, ok: bool) {
	if ctx.span_ctx == nil || ctx.span_ws == nil || ctx.span_ctx.sources == nil do return 0, false
	binding := sp.span_find_binding(ctx.span_ctx, ext)
	if binding == nil do return 0, false
	selected: ^sp.Quantum_Doc = nil
	qs := sp.Quantum_Score{}
	if ctx.sidecar != nil {
		qdoc, has := sp.quantum_doc_for_id(ctx.sidecar, ext)
		if has {
			selected = qdoc
			qs = sp.quantum_score_plan(plan, qdoc)
		}
	}
	if !sp.span_load_selected_text(ctx.span_ws, ctx.weave, ctx.span_ctx.sources, binding, selected, qs, plan, query_text) do return 0, false
	ss := sp.span_structural_score(ctx.span_ws)
	return clamp(f32(0.40) * ss.span_tightness + f32(0.40) * ss.role_order + f32(0.20) * ss.exact_phrase, 0, 1), true
}

@(private)
reorder_cluster :: proc(ctx: ^Resolve_Context, ws: ^Resolve_Workspace, plan: ^sw.Query_Plan, query_text: string, lo, hi: int, stats: ^Resolve_Stats) {
	n := hi - lo + 1
	for i in 0 ..< n {
		phi, ok := structural_phi(ctx, plan, query_text, ws.ranked[lo + i].doc_id)
		ws.tie_phi[i] = phi if ok else 0
		if ok do stats.tie_3b_invocations += 1
	}
	// stable insertion sort by phi_s (desc); equal phi keeps Ring order
	changed := false
	for a in 1 ..< n {
		kp := ws.tie_phi[a]
		kh := ws.ranked[lo + a]
		j := a - 1
		for j >= 0 && ws.tie_phi[j] < kp {
			ws.tie_phi[j + 1] = ws.tie_phi[j]
			ws.ranked[lo + j + 1] = ws.ranked[lo + j]
			j -= 1
			changed = true
		}
		ws.tie_phi[j + 1] = kp
		ws.ranked[lo + j + 1] = kh
	}
	if changed do stats.tie_reordered += 1
}

// Tie-triggered Ring 3 Substage 3B over ws.ranked. Fires only when structural contrast is
// required, or on a near-tie cluster |S(di) - S(di+1)| <= 1e-4 * max(1, S+(d1)) of size <= 8
// starting inside the top-10 window; larger plateaus are skipped and flagged.
tie_trigger_3b :: proc(
	ctx:        ^Resolve_Context,
	ws:         ^Resolve_Workspace,
	plan:       ^sw.Query_Plan,
	query_text: string,
	s_pos_1:    f32,
	require_structural_contrast: bool,
	stats:      ^Resolve_Stats,
) {
	n := len(ws.ranked)
	if n < 2 do return
	if require_structural_contrast {
		stats.tie_structural_contrast = true
		stats.tie_clusters += 1
		reorder_cluster(ctx, ws, plan, query_text, 0, min(n, R4_TIE_MAX) - 1, stats)
		return
	}
	eps := R4_TIE_REL * max(f32(1.0), s_pos_1)
	window := min(n, R4_TIE_WINDOW)
	i := 0
	for i < window {
		j := i
		for j + 1 < n && abs(ws.ranked[j].score - ws.ranked[j + 1].score) <= eps do j += 1
		size := j - i + 1
		if size >= 2 {
			if size > R4_TIE_MAX {
				stats.tie_trigger_suppressed_plateau = true
			} else {
				stats.tie_clusters += 1
				reorder_cluster(ctx, ws, plan, query_text, i, j, stats)
			}
		}
		i = j + 1
	}
}

// Resolve one query under `arm`. Result lives in ws.ranked (top <= K_P).
resolve_query :: proc(
	ctx:        ^Resolve_Context,
	ws:         ^Resolve_Workspace,
	plan:       ^sw.Query_Plan,
	query_text: string,
	profile:    Resolve_Profile,
	acl:        u64,
	arm:        Resolve_Arm,
	stats:      ^Resolve_Stats,
	require_structural_contrast := false,
) -> []sy.Scored_Hit {
	stats^ = {}
	_ = resolve_pass1(ctx, ws, plan, profile, acl)
	if arm == .R4_0 {
		copy_hits(&ws.ranked, ws.pass1[:])
		return ws.ranked[:]
	}
	stats.diag = resolve_diagnose(ctx, ws, plan, profile, ws.pass1[:])
	state := stats.diag.state
	hits := len(ws.pass1)

	run_rm3 := false
	whole := false
	switch arm {
	case .R4_0, .R4_D:
		run_rm3 = false
	case .R4_R, .R4_Full:
		run_rm3 = state == .Partial_Gap && hits >= 2
	case .R4_R_Always:
		run_rm3 = hits >= 2
	case .R4_R_WholeDoc:
		run_rm3 = state == .Partial_Gap && hits >= 2
		whole = true
	}
	if arm == .R4_Full && state == .Insufficient do stats.abstained = true

	used := false
	if run_rm3 {
		m := rm3_select_terms(ctx, ws, plan, stats.diag.t_q, whole, &stats.rm3)
		if m > 0 do used = rm3_pass2(ctx, ws, plan, profile, acl, &stats.rm3)
	}
	stats.pass2_used = used
	if !used do copy_hits(&ws.ranked, ws.pass1[:])

	if arm == .R4_Full {
		tie_trigger_3b(ctx, ws, plan, query_text, stats.diag.s_pos_1, require_structural_contrast, stats)
	}
	return ws.ranked[:]
}

// R4-A over a supplied ranking (menu = top K_M <= 32).
resolve_assemble :: proc(
	ctx:        ^Resolve_Context,
	ws:         ^Resolve_Workspace,
	plan:       ^sw.Query_Plan,
	query_text: string,
	profile:    Resolve_Profile,
	ranked:     []sy.Scored_Hit,
	budget:     Assembly_Budget,
	k_m:        int = R4_KM_MAX,
) -> Assembly_Result {
	prepare_query_surface(ws, query_text)
	assembly_prepare_menu(ctx, ws, plan, profile, ranked, k_m, budget)
	return assembly_run(ws, plan, budget)
}

// ── Caller-side corpus builder (runtime-observable inputs only) ─────────────
// Builds the frozen Ring 2 index and, when requested, the opt-in Ring 3 pieces
// (Pharos sources + structures, 3A quantum sidecar, 3B spanner workspace).
// Ext ids must be dense: docs[i].ext_doc_id == i.

Resolve_Corpus_Input :: struct {
	acl_mask:         u64,
	fields:           [sy.MAX_FIELDS]string, // 0=title, 1=sig/heading, 2=path/meta, 3=body
	attachment_bytes: u32,
}

Resolve_Corpus :: struct {
	span_idx:  sp.Span_Index,
	sources:   ph.Source_Table,
	subs:      []ph.Structural_Substrate,
	bindings:  []sp.Span_Source_Binding,
	span_ctx:  sp.Span_Search_Context,
	span_ws:   sp.Span_Workspace,
	meta:      []Resolve_Doc_Meta,
	body_text: []string,
	ctx:       Resolve_Context,
	ring3:     bool,
}

RESOLVE_FIELD_WEIGHTS :: [sy.MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}

resolve_corpus_build :: proc(c: ^Resolve_Corpus, docs: []Resolve_Corpus_Input, scorer: sy.Scorer_Kind, with_ring3: bool, unique: int = -1) -> bool {
	c^ = {}
	n := len(docs)
	m := n if unique < 0 else min(unique, n) // docs[m..] replicate docs[i % m] (scale fixtures)
	wdocs := make([]sw.Weave_Doc_Input, n)
	defer delete(wdocs)
	c.meta = make([]Resolve_Doc_Meta, n)
	c.body_text = make([]string, n)
	for d, i in docs {
		wdocs[i] = sw.Weave_Doc_Input{ext_doc_id = u32(i), acl_mask = d.acl_mask, fields = d.fields}
		c.body_text[i] = d.fields[sy.MAX_FIELDS - 1]
		tb: u32 = 0
		tt: u32 = 0
		if i < m {
			for f in d.fields {
				tb += u32(len(f))
				tt += sp.weave_token_count(f)
			}
			c.meta[i] = Resolve_Doc_Meta{text_bytes = tb, attachment_bytes = d.attachment_bytes, text_tokens = tt}
		} else {
			c.meta[i] = c.meta[i % m]
			c.meta[i].attachment_bytes = d.attachment_bytes
		}
	}
	c.span_idx.weave = sw.weave_build_index(wdocs, RESOLVE_FIELD_WEIGHTS, scorer)
	c.ctx = Resolve_Context{weave = &c.span_idx.weave, meta = c.meta, body_text = c.body_text}
	c.ring3 = with_ring3
	if !with_ring3 do return true

	c.sources = ph.source_table_init()
	sc := ph.substrate_scratch_init()
	defer ph.substrate_scratch_destroy(&sc)
	inputs := make([]sp.Span_Doc_Input, m)
	defer delete(inputs)
	c.subs = make([]ph.Structural_Substrate, sy.MAX_FIELDS * m)
	c.bindings = make([]sp.Span_Source_Binding, n)
	for i in 0 ..< m {
		inputs[i].index_doc = wdocs[i]
		for field, f in docs[i].fields {
			if len(field) == 0 do continue
			id := sy.MAX_FIELDS * i + f
			rev, _, ok := ph.source_put_revision(&c.sources, ph.Source_Id(id + 1), transmute([]u8)field)
			if !ok do return false
			inputs[i].fields[f] = ph.Text_Handle{rev_id = rev, start_byte = 0, end_byte = u32(len(field))}
			c.subs[id] = ph.structural_substrate_init()
			if ph.parse_structural_substrate(&c.sources, rev, ph.DEFAULT_CHUNKER_CONFIG, &sc, &c.subs[id]) != .Ok do return false
			c.bindings[i].field_structures[f] = &c.subs[id]
		}
		c.bindings[i].fields = inputs[i].fields
		c.bindings[i].ext_doc_id = u32(i)
	}
	for i in m ..< n {
		c.bindings[i] = c.bindings[i % m]
		c.bindings[i].ext_doc_id = u32(i)
	}
	if sp.quantum_sidecar_build(&c.span_idx.weave, &c.sources, inputs, &c.span_idx.quantum) != .Ok do return false
	c.span_ctx = sp.Span_Search_Context{sources = &c.sources, bindings = c.bindings}
	status: sp.Span_Init_Status
	c.span_ws, status = sp.span_workspace_init(1, 8, 16384)
	if status != .Ok do return false
	c.ctx.sidecar = &c.span_idx.quantum
	c.ctx.sources = &c.sources
	c.ctx.span_ctx = &c.span_ctx
	c.ctx.span_ws = &c.span_ws
	return true
}

resolve_corpus_retune :: proc(c: ^Resolve_Corpus, scorer: sy.Scorer_Kind) {
	sw.weave_retune_scorer(&c.span_idx.weave, scorer)
}

resolve_corpus_destroy :: proc(c: ^Resolve_Corpus) {
	if c == nil do return
	sp.span_index_destroy(&c.span_idx)
	if c.ring3 {
		sp.span_workspace_destroy(&c.span_ws)
		for &s in c.subs do ph.structural_substrate_destroy(&s)
		ph.source_table_destroy(&c.sources)
	}
	delete(c.subs)
	delete(c.bindings)
	delete(c.meta)
	delete(c.body_text)
	c^ = {}
}
