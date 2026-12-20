package orraea_recall

import "core:fmt"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"
import om "../../orraea-memory/src"

// ── UTF-8 Safe Boundary Helpers ──────────────────────────────────────────────

@(private)
clamp_utf8_floor :: proc "contextless" (s: string, max_b: int) -> int {
	if max_b >= len(s) do return len(s)
	if max_b <= 0 do return 0
	i := max_b
	for i > 0 && (s[i] & 0xC0) == 0x80 {
		i -= 1
	}
	return i
}

@(private)
clamp_utf8_ceil :: proc "contextless" (s: string, min_b: int) -> int {
	if min_b <= 0 do return 0
	if min_b >= len(s) do return len(s)
	i := min_b
	for i < len(s) && (s[i] & 0xC0) == 0x80 {
		i += 1
	}
	return i
}

estimate_tokens :: proc "contextless" (text: string) -> int {
	if len(text) == 0 do return 0
	words := 0
	in_ws := true
	#no_bounds_check for i in 0 ..< len(text) {
		c := text[i]
		is_sp := (c == ' ' || c == '\t' || c == '\n' || c == '\r')
		if is_sp {
			in_ws = true
		} else if in_ws {
			words += 1
			in_ws = false
		}
	}
	char_est := (len(text) + 3) / 4
	return max(words, char_est)
}

@(private)
merge_spans_within_gap :: proc(spans: []Byte_Span, gap: u64, alloc: mem.Allocator) -> []Byte_Span {
	if len(spans) == 0 do return nil
	sorted := make([]Byte_Span, len(spans), alloc)
	copy(sorted, spans)
	slice.sort_by(sorted, proc(a, b: Byte_Span) -> bool {
		if a.start != b.start do return a.start < b.start
		return a.end < b.end
	})
	out := make([dynamic]Byte_Span, 0, len(sorted), alloc)
	cur := sorted[0]
	for i in 1 ..< len(sorted) {
		nxt := sorted[i]
		if nxt.start <= cur.end + gap {
			if nxt.end > cur.end do cur.end = nxt.end
		} else {
			append(&out, cur)
			cur = nxt
		}
	}
	append(&out, cur)
	return out[:]
}

@(private)
clamp_spans_to_budget :: proc(spans: []Byte_Span, text: string, budget: int, alloc: mem.Allocator) -> []Byte_Span {
	out := make([dynamic]Byte_Span, 0, len(spans), alloc)
	rem := budget
	for sp in spans {
		if rem < 120 && len(out) > 0 do break
		lo := clamp_utf8_floor(text, int(sp.start))
		hi := clamp_utf8_floor(text, int(sp.end))
		if hi <= lo do continue
		take := min(hi - lo, max(120, rem))
		adj_hi := clamp_utf8_floor(text, lo + take)
		if adj_hi <= lo do adj_hi = min(hi, clamp_utf8_ceil(text, lo + 1))
		append(&out, Byte_Span{start = u64(lo), end = u64(adj_hi)})
		rem -= (adj_hi - lo)
		if rem <= 0 do break
	}
	return out[:]
}

@(private)
select_query_aligned_spans :: proc(
	text:        string,
	terms:       []string,
	soft_budget: int,
	alloc:       mem.Allocator,
) -> []Byte_Span {
	// Split into paragraph byte spans by "\n\n"
	Para :: struct {
		idx:   int,
		start: int,
		end:   int,
		hits:  int,
	}
	paras := make([dynamic]Para, 0, 16, alloc)
	pos := 0
	p_idx := 0
	for pos < len(text) {
		sep := strings.index(text[pos:], "\n\n")
		p_end := len(text) if sep < 0 else pos + sep
		if p_end > pos {
			sub := text[pos:p_end]
			low := ascii_tolower_str(sub, alloc)
			hits := 0
			for t in terms {
				if len(t) > 0 && strings.contains(low, t) do hits += 1
			}
			append(&paras, Para{idx = p_idx, start = pos, end = p_end, hits = hits})
			p_idx += 1
		}
		if sep < 0 do break
		pos = p_end + 2
	}

	if len(paras) <= 1 {
		lead_b := min(len(text), max(160, (soft_budget * 6) / 10))
		l_hi := clamp_utf8_floor(text, lead_b)
		spans := make([dynamic]Byte_Span, 0, 2, alloc)
		if l_hi > 0 do append(&spans, Byte_Span{start = 0, end = u64(l_hi)})
		rem := soft_budget - l_hi
		if rem >= 160 && l_hi + rem < len(text) {
			t_lo := clamp_utf8_ceil(text, len(text) - rem)
			if t_lo > l_hi + 32 {
				append(&spans, Byte_Span{start = u64(t_lo), end = u64(len(text))})
			}
		}
		return spans[:]
	}

	chosen := make([dynamic]Para, 0, 8, alloc)
	// Always anchor first paragraph (up to 220 B)
	p0 := paras[0]
	p0_end := min(p0.end, p0.start + 220)
	p0.end = clamp_utf8_floor(text, p0_end)
	if p0.end > p0.start do append(&chosen, p0)
	rem := soft_budget - (p0.end - p0.start)

	// Collect hit paragraphs
	hit_paras := make([dynamic]Para, 0, len(paras), alloc)
	for i in 1 ..< len(paras) {
		if paras[i].hits > 0 do append(&hit_paras, paras[i])
	}
	if len(hit_paras) > 0 {
		slice.sort_by(hit_paras[:], proc(a, b: Para) -> bool {
			if a.hits != b.hits do return a.hits > b.hits
			return a.idx < b.idx
		})
		for hp in hit_paras {
			if rem < 120 do break
			take := min(hp.end - hp.start, rem)
			adj := clamp_utf8_floor(text, hp.start + take)
			if adj > hp.start {
				append(&chosen, Para{idx = hp.idx, start = hp.start, end = adj, hits = hp.hits})
				rem -= (adj - hp.start)
			}
		}
	} else if len(paras) >= 2 && rem >= 120 {
		half := max(120, rem / 2)
		p1 := paras[1]
		p1_hi := clamp_utf8_floor(text, min(p1.end, p1.start + half))
		if p1_hi > p1.start {
			append(&chosen, Para{idx = p1.idx, start = p1.start, end = p1_hi})
		}
		last := paras[len(paras) - 1]
		if last.idx != p1.idx {
			l_hi := clamp_utf8_floor(text, min(last.end, last.start + half))
			if l_hi > last.start {
				append(&chosen, Para{idx = last.idx, start = last.start, end = l_hi})
			}
		}
	}

	raw_spans := make([]Byte_Span, len(chosen), alloc)
	for c, i in chosen {
		raw_spans[i] = Byte_Span{start = u64(c.start), end = u64(c.end)}
	}
	return merge_spans_within_gap(raw_spans, 32, alloc)
}

// ── KnowledgeView Helper via Direct SQLite / orraea-memory ───────────────────

@(private)
phys_key_str :: proc(k: om.Record_Key, alloc: mem.Allocator) -> string {
	return fmt.aprintf("%s::%s", k.domain_id, k.local_id, allocator = alloc)
}

// ── Main Context Weaver ──────────────────────────────────────────────────────

weave_context :: proc(
	engine:       ^Recall_Engine,
	actor:        om.Request_Actor,
	req:          Recall_Request,
	prepared:     Prepared_Query,
	ranked:       []Recall_Candidate,
	capsule_opt:  om.Stored_Capsule,
	has_capsule:  bool,
	discovered:   int,
	exposed:      int,
	trace:        []Organ_Trace_Entry,
	warnings_in:  []string,
	lex_gen_id:   string,
	has_lex_gen:  bool,
	num_gen_id:   string,
	has_num_gen:  bool,
	ws:           ^Recall_Workspace,
	out_alloc:    mem.Allocator,
) -> Recall_Packet {
	ws_alloc := workspace_allocator(ws)

	offset := req.continuation.cursor_offset if req.has_continuation else 0
	if offset > len(ranked) do offset = len(ranked)
	ordered := ranked[offset:]

	// Group by (domain_id, local_id, revision_id) preserving first-seen rank order
	Source_Group :: struct {
		key:         om.Record_Key,
		revision_id: string,
		is_current:  bool,
		family:      om.Family,
		first_pos:   int,
		last_pos:    int,
		fused_score: f64,
		speaker:     string,
		has_speaker: bool,
		tmin:        i64,
		has_tmin:    bool,
		tmax:        i64,
		has_tmax:    bool,
		resolution:  Resolution_Kind,
		intervals:   [dynamic]Byte_Span,
		organs:      [dynamic]Acquisition_Organ,
		rels:        [dynamic]string,
	}

	groups := make([dynamic]Source_Group, 0, min(len(ordered), 64), ws_alloc)
	grp_lookup := make(map[string]int, 64, ws_alloc)
	fam_counts := make(map[om.Family]int, 16, ws_alloc)
	per_src_lim := max(1, req.output_budget.per_source_limit)

	for cand, ord_pos in ordered {
		gk := fmt.aprintf("%s::%s::%s", cand.key.domain_id, cand.key.local_id, cand.revision_id, allocator = ws_alloc)
		if gidx, ok := grp_lookup[gk]; ok {
			g := &groups[gidx]
			g.last_pos = ord_pos
			if cand.has_span && len(g.intervals) < per_src_lim {
				append(&g.intervals, cand.span)
			}
			for oc in cand.contributing_organs {
				has_o := false
				for po in g.organs {
					if po == oc.organ { has_o = true; break }
				}
				if !has_o do append(&g.organs, oc.organ)
			}
			for r in cand.relationships {
				has_r := false
				for pr in g.rels {
					if pr == r { has_r = true; break }
				}
				if !has_r do append(&g.rels, r)
			}
			continue
		}

		// Enforce per_family_limit on distinct sources
		if req.output_budget.has_per_family_limit {
			fc := fam_counts[cand.family]
			if fc >= req.output_budget.per_family_limit do continue
			fam_counts[cand.family] = fc + 1
		}

		g := Source_Group{
			key         = cand.key,
			revision_id = cand.revision_id,
			is_current  = cand.is_current,
			family      = cand.family,
			first_pos   = ord_pos,
			last_pos    = ord_pos,
			fused_score = cand.fused_rrf_score,
			speaker     = cand.speaker_or_author,
			has_speaker = cand.has_speaker,
			tmin        = cand.temporal_min,
			has_tmin    = cand.has_temporal_min,
			tmax        = cand.temporal_max,
			has_tmax    = cand.has_temporal_max,
			resolution  = cand.resolution,
			intervals   = make([dynamic]Byte_Span, 0, per_src_lim, ws_alloc),
			organs      = make([dynamic]Acquisition_Organ, 0, 4, ws_alloc),
			rels        = make([dynamic]string, 0, 4, ws_alloc),
		}
		if cand.has_span do append(&g.intervals, cand.span)
		for oc in cand.contributing_organs {
			has_o := false
			for po in g.organs {
				if po == oc.organ { has_o = true; break }
			}
			if !has_o do append(&g.organs, oc.organ)
		}
		for r in cand.relationships do append(&g.rels, r)

		idx := len(groups)
		grp_lookup[gk] = idx
		append(&groups, g)
	}

	max_items := max(1, req.output_budget.max_items)
	max_bytes := max(512, req.output_budget.max_bytes)
	has_tok_b := req.output_budget.has_max_tokens
	tok_budget := req.output_budget.max_estimated_tokens
	tok_byte_cap := tok_budget * 4 if has_tok_b else max(int)
	eff_budget_bytes := max(512, min(max_bytes, tok_byte_cap))
	target_items := clamp(len(groups), 1, max_items)
	soft_per_block := clamp(max(0, eff_budget_bytes - target_items * 220) / target_items, 480, 4096)

	kept_blocks := make([dynamic]Context_Block, 0, min(len(groups), max_items), out_alloc)
	handles := make([dynamic]Source_Handle, 0, min(len(groups), max_items), out_alloc)
	struct_recs := make([dynamic]om.Stored_Record, 0, 16, out_alloc)
	covered_by_view := make(map[string]struct{}, 32, ws_alloc)

	keep_structured := req.profile == .Structured_Environment || req.profile == .Inspection || req.profile == .Library_Evidence
	used_bytes := 0
	used_tokens := 0
	constructed := 0
	dropped_for_budget := 0
	budget_exhausted := false
	has_last_pos := false
	last_kept_ord_pos := 0

	warnings_dyn := make([dynamic]string, 0, len(warnings_in) + 4, out_alloc)
	for w in warnings_in do append(&warnings_dyn, strings.clone(w, out_alloc))

	for &g in groups {
		rref := om.Record_Ref{key = g.key, revision_id = g.revision_id}
		member_k := phys_key_str(g.key, ws_alloc)

		if budget_exhausted || len(kept_blocks) >= max_items {
			budget_exhausted = true
			// Revalidate ACL + currentness + view coverage without materializing payload
			if head_rev, ok_h := om.resource_head_rev(engine.store, g.key, ws_alloc); !ok_h {
				continue
			} else if req.access_policy == .Current_Only && head_rev != g.revision_id {
				continue
			}
			// Verify ACL read eligibility
			chk_rec, cerr := om.read_record(engine.store, actor, rref, ws_alloc)
			if cerr != .None do continue
			if req.access_policy == .Current_Only && chk_rec.envelope.lifecycle == .Withdrawn {
				continue
			}
			if req.profile != .Inspection {
				if _, cov := covered_by_view[member_k]; cov do continue
			}
			if req.access_policy == .Current_Only && g.family == .Organizational && chk_rec.schema_id == "orraea/knowledge-view/v1" {
				ak := fmt.aprintf("view:%s", g.key.local_id, allocator = ws_alloc)
				m_art, ok_m, merr := om.read_maintained_artifact(engine.store, actor, g.key.domain_id, ak, ws_alloc)
				if merr != .None || !ok_m || m_art.maintenance_state != .Current || m_art.revision_id != chk_rec.revision_id {
					continue
				}
			}
			constructed += 1
			dropped_for_budget += 1
			continue
		}

		stored, rerr := om.read_record(engine.store, actor, rref, ws_alloc)
		if rerr != .None do continue

		head_rev, ok_h := om.resource_head_rev(engine.store, g.key, ws_alloc)
		is_cur := ok_h && head_rev == stored.revision_id
		if req.access_policy == .Current_Only && !is_cur {
			continue
		}
		if req.access_policy == .Current_Only && stored.envelope.lifecycle == .Withdrawn {
			continue
		}
		if req.profile != .Inspection {
			if _, cov := covered_by_view[member_k]; cov do continue
		}

		// Maintained KnowledgeView checks
		view_flag := ""
		if stored.schema_id == "orraea/knowledge-view/v1" {
			ak := fmt.aprintf("view:%s", g.key.local_id, allocator = ws_alloc)
			m_art, ok_m, merr := om.read_maintained_artifact(engine.store, actor, g.key.domain_id, ak, ws_alloc)
			is_cur_view := (merr == .None && ok_m && m_art.maintenance_state == .Current && m_art.revision_id == stored.revision_id)
			if !is_cur_view {
				if req.access_policy == .Current_Only do continue
				st_s := om.maintenance_state_str(m_art.maintenance_state) if ok_m else "unregistered"
				view_flag = fmt.aprintf("maintained_view:%s", st_s, allocator = ws_alloc)
			} else {
				view_flag = "maintained_view:current"
				for mk in stored.envelope.family_data.members {
					covered_by_view[phys_key_str(mk.key, ws_alloc)] = {}
				}
			}
		}

		constructed += 1

		// Select & merge byte spans
		payload_str := string(stored.payload)
		payload_len := u64(len(stored.payload))
		valid_spans := make([dynamic]Byte_Span, 0, len(g.intervals), ws_alloc)
		focused_spans := make([dynamic]Byte_Span, 0, len(g.intervals), ws_alloc)
		for sp in g.intervals {
			if sp.end > sp.start && sp.end <= payload_len {
				append(&valid_spans, sp)
				if !(sp.start == 0 && sp.end == payload_len) {
					append(&focused_spans, sp)
				}
			}
		}

		chosen_spans: []Byte_Span
		if len(focused_spans) > 0 {
			merged := merge_spans_within_gap(focused_spans[:], 64, ws_alloc)
			if stored.format_id == "text/utf-8" && len(merged) > 0 {
				nl := strings.index_byte(payload_str, '\n')
				h1 := clamp_utf8_floor(payload_str, min(180, nl if nl >= 0 else min(180, len(payload_str))))
				if h1 > 0 && merged[0].start > u64(h1) {
					with_hdr := make([dynamic]Byte_Span, 0, len(merged) + 1, ws_alloc)
					append(&with_hdr, Byte_Span{start = 0, end = u64(h1)})
					for ms in merged do append(&with_hdr, ms)
					chosen_spans = clamp_spans_to_budget(with_hdr[:], payload_str, soft_per_block, ws_alloc)
				} else {
					chosen_spans = clamp_spans_to_budget(merged, payload_str, soft_per_block, ws_alloc)
				}
			} else {
				chosen_spans = clamp_spans_to_budget(merged, payload_str, soft_per_block, ws_alloc)
			}
		} else if stored.format_id == "text/utf-8" && len(payload_str) > soft_per_block {
			chosen_spans = select_query_aligned_spans(payload_str, prepared.expanded_terms, soft_per_block, ws_alloc)
		} else if len(valid_spans) == 0 && len(stored.payload) > 0 {
			hi := clamp_utf8_floor(payload_str, min(len(payload_str), soft_per_block))
			one := make([]Byte_Span, 1, ws_alloc)
			one[0] = Byte_Span{start = 0, end = u64(hi)}
			chosen_spans = one
		} else {
			chosen_spans = merge_spans_within_gap(valid_spans[:], 64, ws_alloc)
		}

		// Render excerpt
		ex_sb := strings.builder_make(ws_alloc)
		for sp, s_i in chosen_spans {
			if s_i > 0 do strings.write_string(&ex_sb, "\n...\n")
			lo := clamp_utf8_floor(payload_str, int(sp.start))
			hi := clamp_utf8_floor(payload_str, int(sp.end))
			if hi > lo && utf8.valid_string(payload_str[lo:hi]) {
				strings.write_string(&ex_sb, payload_str[lo:hi])
			} else if hi > lo {
				fmt.sbprintf(&ex_sb, "[binary_bytes:%d..%d]", lo, hi)
			}
		}
		if len(chosen_spans) == 0 && len(stored.payload) > 0 {
			hi := clamp_utf8_floor(payload_str, min(len(payload_str), soft_per_block))
			if utf8.valid_string(payload_str[:hi]) {
				strings.write_string(&ex_sb, payload_str[:hi])
			}
		}
		excerpt := strings.to_string(ex_sb)

		// Flags
		flags := make([dynamic]string, 0, 4, out_alloc)
		if stored.envelope.lifecycle == .Withdrawn || stored.envelope.lifecycle == .Superseded || stored.envelope.lifecycle == .Rejected {
			append(&flags, fmt.aprintf("lifecycle:%s", om.lifecycle_str(stored.envelope.lifecycle), allocator = out_alloc))
		}
		if !is_cur {
			append(&flags, strings.clone("historical_revision_not_current", out_alloc))
		}
		if len(view_flag) > 0 {
			append(&flags, strings.clone(view_flag, out_alloc))
		}
		low_ex := ascii_tolower_str(excerpt, ws_alloc)
		qual_cues := [?]string{"not ", "never ", "no longer", "retracted", "superseded", "if ", "unless "}
		for qc in qual_cues {
			if strings.contains(low_ex, qc) {
				append(&flags, fmt.aprintf("qualifier:%s", strings.trim_space(qc), allocator = out_alloc))
			}
		}

		// Temporal label from coordinate bounds
		temp_lbl := ""
		has_tlbl := false
		if g.has_tmin || g.has_tmax {
			temp_lbl = fmt.aprintf("[%d..%d]", g.tmin, g.tmax, allocator = out_alloc)
			has_tlbl = true
		}

		// Metadata byte overhead estimate (matches serialized ContextBlock JSON closely)
		meta_overhead := 220 + len(stored.envelope.title) + len(g.key.local_id) + len(stored.revision_id)
		approx_b := meta_overhead + len(excerpt)
		approx_tok := estimate_tokens(excerpt) + 16

		over_b := used_bytes + approx_b > max_bytes
		over_t := has_tok_b && (used_tokens + approx_tok > tok_budget)
		if (over_b || over_t) && len(kept_blocks) > 0 {
			rem_b := max(0, max_bytes - used_bytes - max(220, meta_overhead))
			rem_t_b := (max(0, tok_budget - used_tokens - 16) * 3) if has_tok_b else max(int)
			allowed_b := min(rem_b, rem_t_b)
			if allowed_b >= 320 {
				trunc_hi := clamp_utf8_floor(excerpt, allowed_b)
				excerpt = fmt.aprintf("%s ...", excerpt[:trunc_hi], allocator = ws_alloc)
				approx_b = meta_overhead + len(excerpt)
				approx_tok = estimate_tokens(excerpt) + 16
			} else {
				dropped_for_budget += 1
				budget_exhausted = true
				continue
			}
		}

		used_bytes += approx_b
		used_tokens += approx_tok

		iv_out := make([]Byte_Span, len(chosen_spans), out_alloc)
		copy(iv_out, chosen_spans)
		org_out := make([]Acquisition_Organ, len(g.organs), out_alloc)
		copy(org_out, g.organs[:])
		keys_out := make([]string, len(g.rels), out_alloc)
		for rl, ri in g.rels do keys_out[ri] = strings.clone(rl, out_alloc)

		append(&kept_blocks, Context_Block{
			key                          = om.Record_Key{domain_id = strings.clone(g.key.domain_id, out_alloc), local_id = strings.clone(g.key.local_id, out_alloc)},
			revision_id                  = strings.clone(stored.revision_id, out_alloc),
			title                        = strings.clone(stored.envelope.title, out_alloc),
			family                       = stored.envelope.family_data.family,
			lifecycle                    = stored.envelope.lifecycle,
			is_current                   = is_cur,
			resolution                   = g.resolution,
			intervals                    = iv_out,
			speaker_or_author            = clone_optional_str(g.has_speaker, g.speaker, out_alloc),
			has_speaker                  = g.has_speaker,
			temporal_label               = temp_lbl,
			has_temporal_label           = has_tlbl,
			negation_or_correction_flags = flags[:],
			derived_context_keys         = keys_out,
			source_excerpt               = strings.clone(excerpt, out_alloc),
			provenance_organs            = org_out,
			fused_score                  = g.fused_score,
		})

		iv_h := make([]Byte_Span, len(chosen_spans), out_alloc)
		copy(iv_h, chosen_spans)
		append(&handles, Source_Handle{
			handle_id   = fmt.aprintf("h%d", len(handles) + 1, allocator = out_alloc),
			reference   = om.Record_Ref{
				key         = om.Record_Key{domain_id = strings.clone(g.key.domain_id, out_alloc), local_id = strings.clone(g.key.local_id, out_alloc)},
				revision_id = strings.clone(stored.revision_id, out_alloc),
			},
			byte_ranges     = iv_h,
			total_bytes     = payload_len,
			has_total_bytes = true,
		})

		if keep_structured {
			// Re-read into out_alloc for caller ownership
			sr_owned, sr_err := om.read_record(engine.store, actor, rref, out_alloc)
			if sr_err == .None {
				append(&struct_recs, sr_owned)
			}
		}

		has_last_pos = true
		last_kept_ord_pos = g.last_pos
	}

	// Completeness precedence
	has_stale_fb := false
	has_unavail := false
	for tr in trace {
		if tr.status == .Degraded_Stale || tr.status == .Fallback_Raw do has_stale_fb = true
		if tr.status == .Unavailable do has_unavail = true
	}

	completeness := Recall_Completeness.Complete
	if dropped_for_budget > 0 {
		completeness = .Partial_Budget_Exhausted
	} else if has_stale_fb {
		completeness = .Partial_Stale_Fallback
	} else if has_unavail {
		if len(kept_blocks) == 0 && !has_capsule {
			completeness = .Empty_Authorized_Population
		} else {
			completeness = .Partial_Organ_Unavailable
		}
	} else if len(kept_blocks) == 0 && !has_capsule {
		completeness = .Empty_Authorized_Population
	}

	has_cont := false
	cont := Continuation_Token{}
	if dropped_for_budget > 0 {
		step := (last_kept_ord_pos + 1) if has_last_pos else max(1, len(kept_blocks))
		next_cursor := offset + step
		if next_cursor < len(ranked) {
			has_cont = true
			cont = Continuation_Token{
				cursor_offset           = next_cursor,
				domain_id               = strings.clone(req.domain_id, out_alloc),
				request_digest          = fmt.aprintf("cursor:%d", next_cursor, allocator = out_alloc),
				lexical_generation_id   = clone_optional_str(has_lex_gen, lex_gen_id, out_alloc),
				has_lexical_gen         = has_lex_gen,
				numerical_generation_id = clone_optional_str(has_num_gen, num_gen_id, out_alloc),
				has_numerical_gen       = has_num_gen,
			}
		}
	}

	out_trace := make([]Organ_Trace_Entry, len(trace), out_alloc)
	for tr, ti in trace {
		out_trace[ti] = Organ_Trace_Entry{
			organ           = tr.organ,
			status          = tr.status,
			candidate_count = tr.candidate_count,
			elapsed_micros  = tr.elapsed_micros,
			detail          = strings.clone(tr.detail, out_alloc),
		}
	}

	out_ranked := make([]Recall_Candidate, len(ranked), out_alloc)
	for rc, ri in ranked {
		out_ranked[ri] = clone_recall_candidate(rc, out_alloc)
	}

	return Recall_Packet{
		contract           = strings.clone(RECALL_PACKET_CONTRACT, out_alloc),
		profile            = req.profile,
		prepared_query     = prepared,
		has_prepared_query = true,
		ranked_candidates  = out_ranked,
		context_blocks     = kept_blocks[:],
		source_handles     = handles[:],
		structured_records = struct_recs[:],
		capsule_resume     = capsule_opt,
		has_capsule_resume = has_capsule,
		stage_metrics      = Stage_Loss_Metrics{
			discovered                = discovered,
			exposed_after_eligibility = exposed,
			ranked_after_fusion_dedup = len(ranked),
			context_constructed       = constructed,
			context_fit_before_budget = constructed - dropped_for_budget,
			final_delivered           = len(kept_blocks),
		},
		acquisition_trace = out_trace,
		warnings          = warnings_dyn[:],
		rendered_bytes    = used_bytes,
		estimated_tokens  = used_tokens,
		tokenizer_kind    = strings.clone(DEFAULT_TOKENIZER_KIND, out_alloc),
		completeness      = completeness,
		continuation      = cont,
		has_continuation  = has_cont,
	}
}
