package syve_forge

import "core:math"
import "core:mem"
import sy "../../syve/src"
import sw "../../syve-weave/src"

flat_vocab_lookup_hash :: #force_inline proc "contextless" (
	ft: ^Flat_Term_Table,
	h:  u64,
) -> (tid: u32, ok: bool) {
	if len(ft.slots) == 0 do return INVALID_TERM_ID, false
	mask := ft.mask
	idx := h & mask
	for {
		s := &ft.slots[idx]
		if s.key_len == 0 do return INVALID_TERM_ID, false
		if s.hash64 == h do return s.term_id, true
		idx = (idx + 1) & mask
	}
}

@(private)
forge_lookup_tid :: #force_inline proc(fi: ^Forge_Index, h: u64) -> (tid: u32, ok: bool) {
	if len(fi.flat_vocab.slots) > 0 {
		return flat_vocab_lookup_hash(&fi.flat_vocab, h)
	}
	return fi.wi.ns_term_map[h]
}

@(private)
add_group_expansion_f :: proc "contextless" (g: ^sw.Concept_Group, tid: u32, qw: f32, ns: u8) {
	for i in 0 ..< int(g.exp_count) {
		if g.exps[i].term_id == tid {
			if qw > g.exps[i].q_weight {
				g.exps[i].q_weight = qw
				g.exps[i].ns = ns
			}
			return
		}
	}
	if int(g.exp_count) < sw.MAX_GROUP_EXPANSIONS {
		g.exps[g.exp_count] = sw.Group_Expansion{term_id = tid, q_weight = qw, ns = ns}
		g.exp_count += 1
	}
}

// Zero-alloc stack-resident Query_Plan compiler over Flat_Term_Table (or compat map).
// Produces 100% bit-identical Query_Plan to sw.weave_compile_query.
forge_compile_query :: proc(
	fi:         ^Forge_Index,
	query_text: string,
	cov_cfg:    sw.Coverage_Config,
) -> (plan: sw.Query_Plan) {
	if fi == nil || fi.wi.core.num_docs == 0 {
		plan.zero_visible_query = true
		return plan
	}

	low_buf:  [sw.MAX_TOK_LEN]u8
	sep_buf:  [sw.MAX_TOK_LEN]u8
	fus_buf:  [sw.MAX_TOK_LEN]u8
	stem_buf: [sw.MAX_TOK_LEN]u8
	primary_hashes: [sw.MAX_WEAVE_GROUPS]u64

	add_query_token :: proc(
		fi:             ^Forge_Index,
		raw:            string,
		tok_ord:        u32,
		plan:           ^sw.Query_Plan,
		primary_hashes: ^[sw.MAX_WEAVE_GROUPS]u64,
		low_buf, sep_buf, fus_buf, stem_buf: ^[sw.MAX_TOK_LEN]u8,
	) {
		lit_h, low_len := hash_lowered_and_write(raw, low_buf)
		if low_len == 0 do return

		for gi in 0 ..< plan.total_groups {
			if primary_hashes[gi] == lit_h {
				plan.groups[gi].q_group_mult += 1.0
				return
			}
		}
		if plan.total_groups >= sw.MAX_WEAVE_GROUPS do return

		gi := plan.total_groups
		primary_hashes[gi] = lit_h

		role := sw.Group_Role.Content
		is_comp := sw.is_compound_identifier(raw)
		if is_comp {
			role = .Identifier
		} else if sw.is_structural_cue(string(low_buf[:low_len])) {
			role = .Structural_Cue
			plan.structural_cues += 1
		}

		g := &plan.groups[gi]
		g^ = sw.Concept_Group{
			group_id     = u16(gi),
			token_pos    = tok_ord,
			role         = role,
			q_group_mult = 1.0,
		}

		if tid, ok := forge_lookup_tid(fi, lit_h); ok && fi.wi.core.terms[tid].block_count > 0 {
			add_group_expansion_f(g, tid, sw.Q_EXACT, sw.NS_LITERAL)
		}

		if fi.wi.opts.enable_compound_v02 && is_comp {
			sn_len := sw.write_sep_normalized(raw, sep_buf)
			if sn_len > 0 {
				if tid, ok := forge_lookup_tid(fi, sw.ns_hash64(sw.NS_SEP_NORM, sep_buf[:sn_len])); ok && fi.wi.core.terms[tid].block_count > 0 {
					add_group_expansion_f(g, tid, sw.Q_SEP_NORM, sw.NS_SEP_NORM)
				}
			}
			fu_len := sw.write_fused_canonical(raw, fus_buf)
			if fu_len > 0 {
				if tid, ok := forge_lookup_tid(fi, sw.ns_hash64(sw.NS_FUSED, fus_buf[:fu_len])); ok && fi.wi.core.terms[tid].block_count > 0 {
					add_group_expansion_f(g, tid, sw.Q_FUSED, sw.NS_FUSED)
				}
			}
		} else if fi.wi.opts.enable_stemming {
			if st_len, elig := sw.stem_ascii_inflection(raw, stem_buf); elig {
				if tid, ok := forge_lookup_tid(fi, sw.ns_hash64(sw.NS_STEM, stem_buf[:st_len])); ok && fi.wi.core.terms[tid].block_count > 0 {
					add_group_expansion_f(g, tid, sw.Q_STEM, sw.NS_STEM)
				}
			}
		}

		g.visible = g.exp_count > 0
		plan.total_groups += 1
	}

	pos := 0
	tok_ord: u32 = 0
	for {
		sp_s, sp_e, has_hy, _, _, _, ok := next_token_lut(query_text, &pos)
		if !ok do break
		raw := query_text[sp_s:sp_e]
		add_query_token(fi, raw, tok_ord, &plan, &primary_hashes, &low_buf, &sep_buf, &fus_buf, &stem_buf)
		tok_ord += 1

		if has_hy && fi.wi.opts.enable_alpha_hyphen_split && sw.is_pure_alpha_hyphen(raw) {
			p_start := 0
			for pi := 0; pi <= len(raw); pi += 1 {
				if pi == len(raw) || raw[pi] == '-' {
					if pi > p_start {
						add_query_token(fi, raw[p_start:pi], tok_ord, &plan, &primary_hashes, &low_buf, &sep_buf, &fus_buf, &stem_buf)
						tok_ord += 1
					}
					p_start = pi + 1
				}
			}
		}
	}

	vis_idx := 0
	for i in 0 ..< plan.total_groups {
		g := plan.groups[i]
		if !g.visible {
			plan.oov_groups += 1
			continue
		}
		max_w: f32 = 0.0
		for ei in 0 ..< int(g.exp_count) {
			e := g.exps[ei]
			tm := &fi.wi.core.terms[e.term_id]
			info := sw.term_info_mass(&fi.wi.core, tm, cov_cfg.weight_kind)
			w_e := e.q_weight * info
			if w_e > max_w do max_w = w_e
		}
		g.w_info = max_w
		g.group_id = u16(vis_idx)
		plan.groups[vis_idx] = g
		plan.total_vis_info += max_w
		plan.sum_vis_group_mult += g.q_group_mult
		vis_idx += 1
	}
	plan.visible_groups = vis_idx
	plan.zero_visible_query = (vis_idx == 0)

	i_max := f32(math.log2(2.0 * f64(fi.wi.core.num_docs + 1)))
	oov_mass := f32(plan.oov_groups) * i_max
	denom := oov_mass + plan.total_vis_info
	if denom > 0 {
		plan.u_oov = oov_mass / denom
	} else {
		plan.u_oov = 1.0 if plan.total_groups > 0 else 0.0
	}
	return plan
}

forge_search_plan :: proc(
	fi:             ^Forge_Index,
	ws:             ^sw.Weave_Workspace,
	plan:           ^sw.Query_Plan,
	query_acl_mask: u64,
	k_in:           int,
	scorer:         sy.Scorer_Kind,
	cov_cfg:        sw.Coverage_Config,
	mode:           sw.Weave_Mode,
	out:            ^[dynamic]sy.Scored_Hit,
) -> sw.Weave_Search_Stats {
	return sw.weave_search_plan(&fi.wi, ws, plan, query_acl_mask, k_in, scorer, cov_cfg, mode, out)
}

forge_search_text :: proc(
	fi:             ^Forge_Index,
	ws:             ^sw.Weave_Workspace,
	query_text:     string,
	query_acl_mask: u64,
	k_in:           int,
	scorer:         sy.Scorer_Kind,
	cov_cfg:        sw.Coverage_Config,
	mode:           sw.Weave_Mode,
	out:            ^[dynamic]sy.Scored_Hit,
) -> (plan: sw.Query_Plan, stats: sw.Weave_Search_Stats) {
	plan = forge_compile_query(fi, query_text, cov_cfg)
	stats = sw.weave_search_plan(&fi.wi, ws, &plan, query_acl_mask, k_in, scorer, cov_cfg, mode, out)
	return
}

forge_index_destroy :: proc(fi: ^Forge_Index) {
	if fi == nil do return
	if fi.backing_buf != nil {
		// Zero-copy backing buffer owns slices inside fi.wi.core & fi.flat_vocab
		delete(fi.wi.ns_term_map)
		mem.free_bytes(fi.backing_buf)
		fi^ = {}
		return
	}
	sw.weave_index_destroy(&fi.wi)
	if fi.flat_vocab.owns_mem {
		delete(fi.flat_vocab.slots)
		delete(fi.flat_vocab.key_bytes)
	}
	fi^ = {}
}

// Public entry points for B3_Compat, B4_ZeroParse, and unified dispatch
b3_build_index :: proc(
	docs:    []sw.Weave_Doc_Input,
	weights: [sy.MAX_FIELDS]f32,
	scorer:  sy.Scorer_Kind,
	workers: int = 0,
	opts:    sw.Weave_Build_Options = sw.DEFAULT_WEAVE_BUILD_OPTIONS,
) -> (fi: Forge_Index, stats: Forge_Stats) {
	return b3_build_index_core(docs, weights, scorer, opts, workers, true)
}

b4_build_index :: proc(
	docs:    []sw.Weave_Doc_Input,
	weights: [sy.MAX_FIELDS]f32,
	scorer:  sy.Scorer_Kind,
	workers: int = 0,
	opts:    sw.Weave_Build_Options = sw.DEFAULT_WEAVE_BUILD_OPTIONS,
) -> (fi: Forge_Index, stats: Forge_Stats) {
	return b3_build_index_core(docs, weights, scorer, opts, workers, false)
}

forge_build_index :: proc(
	docs:    []sw.Weave_Doc_Input,
	weights: [sy.MAX_FIELDS]f32,
	scorer:  sy.Scorer_Kind,
	opts:    Forge_Options = DEFAULT_FORGE_OPTIONS,
) -> (fi: Forge_Index, stats: Forge_Stats) {
	switch opts.mode {
	case .B1_Arena_Single:
		return b1_build_index(docs, weights, scorer, opts.weave_opts)
	case .B2_Deferred_Slabs:
		return b2_build_index(docs, weights, scorer, opts.weave_opts)
	case .B3_Parallel_Compat:
		return b3_build_index(docs, weights, scorer, opts.workers, opts.weave_opts)
	case .B4_Parallel_ZeroParse:
		return b4_build_index(docs, weights, scorer, opts.workers, opts.weave_opts)
	}
	return b4_build_index(docs, weights, scorer, opts.workers, opts.weave_opts)
}
