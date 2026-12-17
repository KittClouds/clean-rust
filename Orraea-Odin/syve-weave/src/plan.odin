package syve_weave

// Query_Plan Compiler:
// - Extracts up to MAX_WEAVE_GROUPS (128) Concept_Groups
// - Preserves Structural_Cue tokens with original token positions for Ring 3
// - Resolves visible expansions (0x00 exact, 0x02 sep-norm, 0x03 fused, 0x01 stem) deduplicated by term_id
// - Computes group information mass w_info(g) under I_doc, I_ctf (control), or RIDF-tilted I_doc
// - Computes Shannon OOV mass U_OOV and VisibleOnly zero_visible_query flag

import "core:math"
import sy "../../syve/src"

// Compute per-term information mass in bits under the selected Coverage_Weight_Kind.
term_info_mass :: #force_inline proc "contextless" (idx: ^sy.Syve_Index, tm: ^sy.Term_Meta, kind: Coverage_Weight_Kind) -> f32 {
	switch kind {
	case .I_Doc:
		// Exact IZ0: -log2((df+0.5)/(N+1)) == log2(1 + rho_t) (already precomputed in Ring 1!)
		return tm.log2_1p_rho if tm.log2_1p_rho > 0 else 0.0
	case .I_Ctf:
		// Control (R2-D): raw token surprise -log2(ctf / |C|) = log2(inv_prob_c)
		v := sy.fast_log2_f32(tm.inv_prob_c) if tm.inv_prob_c > 1.0 else f32(0.0)
		return v if v > 0 else 0.0
	case .I_Doc_RIDF:
		// Ablation (R2-E): Church-Gale burstiness-tilted I_doc:
		// I_doc * (1 + 0.25 * max(0, RIDF)) where RIDF = log2(N / df) - (-log2(1 - exp(-ctf / N)))
		i_doc := f64(tm.log2_1p_rho)
		if i_doc <= 0 || idx.num_docs == 0 || tm.df == 0 do return 0.0
		n_f := f64(idx.num_docs)
		df_f := f64(tm.df)
		ctf_f := f64(max(tm.ctf, u64(tm.df)))
		obs_idf := math.log2(n_f / df_f)
		// Poisson expected document probability: p_pois = 1 - exp(-ctf / N) (cancellation-free for tiny lam_p)
		lam_p := ctf_f / n_f
		p_pois: f64
		if lam_p < 1.0e-5 {
			p_pois = lam_p * (1.0 - 0.5 * lam_p)
		} else if lam_p < 20.0 {
			p_pois = 1.0 - math.exp(-lam_p)
		} else {
			p_pois = 1.0
		}
		exp_idf := -math.log2(max(f64(1.0e-15), p_pois))
		ridf := obs_idf - exp_idf
		if ridf < 0.0 do ridf = 0.0
		return f32(i_doc * (1.0 + 0.25 * ridf))
	}
	return tm.log2_1p_rho
}

@(private)
add_group_expansion :: proc "contextless" (g: ^Concept_Group, tid: u32, qw: f32, ns: u8) {
	// Deduplicate by term_id, keeping max quality weight (prevents double counting & handles singleton aliases!)
	for i in 0 ..< int(g.exp_count) {
		if g.exps[i].term_id == tid {
			if qw > g.exps[i].q_weight {
				g.exps[i].q_weight = qw
				g.exps[i].ns = ns
			}
			return
		}
	}
	if int(g.exp_count) < MAX_GROUP_EXPANSIONS {
		g.exps[g.exp_count] = Group_Expansion{term_id = tid, q_weight = qw, ns = ns}
		g.exp_count += 1
	}
}

// Compile raw query text into a zero-alloc stack-resident Query_Plan (up to 128 Concept_Groups).
weave_compile_query :: proc(
	wi:         ^Weave_Index,
	query_text: string,
	cov_cfg:    Coverage_Config,
) -> (plan: Query_Plan) {
	if wi == nil || wi.core.num_docs == 0 {
		plan.zero_visible_query = true
		return plan
	}

	low_buf:  [MAX_TOK_LEN]u8
	sep_buf:  [MAX_TOK_LEN]u8
	fus_buf:  [MAX_TOK_LEN]u8
	stem_buf: [MAX_TOK_LEN]u8

	// Track primary hash per group so duplicate query tokens fold multiplicity cleanly into q_group_mult
	primary_hashes: [MAX_WEAVE_GROUPS]u64

	add_query_token :: proc(
		wi:             ^Weave_Index,
		raw:            string,
		tok_ord:        u32,
		plan:           ^Query_Plan,
		primary_hashes: ^[MAX_WEAVE_GROUPS]u64,
		low_buf:        ^[MAX_TOK_LEN]u8,
		sep_buf:        ^[MAX_TOK_LEN]u8,
		fus_buf:        ^[MAX_TOK_LEN]u8,
		stem_buf:       ^[MAX_TOK_LEN]u8,
	) {
		low_len := write_lowercased(raw, low_buf)
		if low_len == 0 do return
		lit_h := ns_hash64(NS_LITERAL, low_buf[:low_len])

		// Merge duplicate concept occurrences cleanly into existing group's multiplicity
		for gi in 0 ..< plan.total_groups {
			if primary_hashes[gi] == lit_h {
				plan.groups[gi].q_group_mult += 1.0
				return
			}
		}
		if plan.total_groups >= MAX_WEAVE_GROUPS do return

		gi := plan.total_groups
		primary_hashes[gi] = lit_h

		role := Group_Role.Content
		is_comp := is_compound_identifier(raw)
		if is_comp {
			role = .Identifier
		} else if is_structural_cue(string(low_buf[:low_len])) {
			role = .Structural_Cue
			plan.structural_cues += 1
		}

		g := &plan.groups[gi]
		g^ = Concept_Group{
			group_id     = u16(gi),
			token_pos    = tok_ord,
			role         = role,
			q_group_mult = 1.0,
		}

		// 1. Exact literal (0x00, q = 1.00)
		if tid, ok := wi.ns_term_map[lit_h]; ok && wi.core.terms[tid].block_count > 0 {
			add_group_expansion(g, tid, Q_EXACT, NS_LITERAL)
		}

		// 2. COMPOUND_V02 whole-identifier transport (0x02 q = 0.95, 0x03 q = 0.85) — zero fragment credit!
		if wi.opts.enable_compound_v02 && is_comp {
			sn_len := write_sep_normalized(raw, sep_buf)
			if sn_len > 0 {
				if tid, ok := wi.ns_term_map[ns_hash64(NS_SEP_NORM, sep_buf[:sn_len])]; ok && wi.core.terms[tid].block_count > 0 {
					add_group_expansion(g, tid, Q_SEP_NORM, NS_SEP_NORM)
				}
			}
			fu_len := write_fused_canonical(raw, fus_buf)
			if fu_len > 0 {
				if tid, ok := wi.ns_term_map[ns_hash64(NS_FUSED, fus_buf[:fu_len])]; ok && wi.core.terms[tid].block_count > 0 {
					add_group_expansion(g, tid, Q_FUSED, NS_FUSED)
				}
			}
		} else if wi.opts.enable_stemming {
			// 3. M04.2b protected-ID namespaced stem (0x01, q = 0.80); skips automatically if aliasing back to exact lit_tid!
			if st_len, elig := stem_ascii_inflection(raw, stem_buf); elig {
				if tid, ok := wi.ns_term_map[ns_hash64(NS_STEM, stem_buf[:st_len])]; ok && wi.core.terms[tid].block_count > 0 {
					add_group_expansion(g, tid, Q_STEM, NS_STEM)
				}
			}
		}

		g.visible = g.exp_count > 0
		plan.total_groups += 1
	}

	pos := 0
	tok_ord: u32 = 0
	for {
		sp, ok := next_raw_token(query_text, &pos)
		if !ok do break
		raw := query_text[sp.start:sp.end]
		add_query_token(wi, raw, tok_ord, &plan, &primary_hashes, &low_buf, &sep_buf, &fus_buf, &stem_buf)
		tok_ord += 1

		// DIAGNOSTIC_ONLY (R2-H): pure-alphabetic hyphen splitting
		if wi.opts.enable_alpha_hyphen_split && is_pure_alpha_hyphen(raw) {
			p_start := 0
			for pi := 0; pi <= len(raw); pi += 1 {
				if pi == len(raw) || raw[pi] == '-' {
					if pi > p_start {
						add_query_token(wi, raw[p_start:pi], tok_ord, &plan, &primary_hashes, &low_buf, &sep_buf, &fus_buf, &stem_buf)
						tok_ord += 1
					}
					p_start = pi + 1
				}
			}
		}
	}

	// Compact visible groups and compute information mass w_info(g) + Shannon OOV mass U_OOV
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
			tm := &wi.core.terms[e.term_id]
			info := term_info_mass(&wi.core, tm, cov_cfg.weight_kind)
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

	// Shannon OOV mass: U_OOV = (|G_OOV| * I_max) / (|G_OOV| * I_max + sum_{g in G_vis} w_info(g))
	i_max := f32(math.log2(2.0 * f64(wi.core.num_docs + 1)))
	oov_mass := f32(plan.oov_groups) * i_max
	denom := oov_mass + plan.total_vis_info
	if denom > 0 {
		plan.u_oov = oov_mass / denom
	} else {
		plan.u_oov = 1.0 if plan.total_groups > 0 else 0.0
	}
	return plan
}
