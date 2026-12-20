package syve_span

import sw "../../syve-weave/src"
import df "../../dragonfly-spanner/src"
import ph "../../pharos-substrate/src"

span_set_group :: #force_inline proc "contextless" (s: ^Span_Token_Groups, group: int) {
	if group < 64 {
		s.lo |= u64(1) << u8(group)
	} else if group < MAX_SPAN_GROUPS {
		s.hi |= u64(1) << u8(group - 64)
	}
}

span_has_group :: #force_inline proc "contextless" (s: Span_Token_Groups, group: int) -> bool {
	if group < 64 do return (s.lo & (u64(1) << u8(group))) != 0
	if group < MAX_SPAN_GROUPS do return (s.hi & (u64(1) << u8(group - 64))) != 0
	return false
}

span_group_count :: #force_inline proc "contextless" (s: Span_Token_Groups) -> int {
	n := 0
	for i in 0 ..< 64 {
		if (s.lo & (u64(1) << u8(i))) != 0 do n += 1
		if (s.hi & (u64(1) << u8(i))) != 0 do n += 1
	}
	return n
}

span_lower_is :: proc "contextless" (raw: string, expected: string) -> bool {
	if len(raw) != len(expected) do return false
	for i in 0 ..< len(raw) {
		b := raw[i]
		if b >= 'A' && b <= 'Z' do b += 32
		if b != expected[i] do return false
	}
	return true
}

span_is_auxiliary :: proc "contextless" (raw: string) -> bool {
	return span_lower_is(raw, "is") || span_lower_is(raw, "are") ||
		span_lower_is(raw, "was") || span_lower_is(raw, "were") ||
		span_lower_is(raw, "be") || span_lower_is(raw, "been") ||
		span_lower_is(raw, "being") || span_lower_is(raw, "gets") ||
		span_lower_is(raw, "got")
}

span_is_clause_word :: proc "contextless" (raw: string) -> bool {
	return span_lower_is(raw, "but") || span_lower_is(raw, "while") ||
		span_lower_is(raw, "although") || span_lower_is(raw, "whereas") ||
		span_lower_is(raw, "and")
}

span_prepare_query :: proc(
	ws: ^Span_Workspace,
	wi: ^sw.Weave_Index,
	plan: ^sw.Query_Plan,
	query_text: string,
) {
	if ws == nil || wi == nil || plan == nil do return
	ws.query_term_count = 0
	ws.query_order_count = 0
	ws.agent_group = 0
	ws.patient_group = 0
	ws.query_is_passive = false

	seen_aux := false
	pos := 0
	for {
		sp, ok := sw.next_raw_token(query_text, &pos)
		if !ok do break
		raw := query_text[sp.start:sp.end]
		if span_is_auxiliary(raw) do seen_aux = true
		if seen_aux && span_lower_is(raw, "by") do ws.query_is_passive = true
	}

	for gi in 0 ..< plan.visible_groups {
		g := plan.groups[gi]
		if !g.visible || g.role != .Content do continue
		if ws.query_order_count >= MAX_SPAN_GROUPS do break
		ws.query_order[ws.query_order_count] = u8(gi)
		ws.query_order_count += 1
		for ei in 0 ..< int(g.exp_count) {
			if ws.query_term_count >= MAX_SPAN_GROUPS*MAX_SPAN_EXPS do break
			ws.query_terms[ws.query_term_count] = Span_Query_Term{term_id = g.exps[ei].term_id, group_id = u8(gi)}
			ws.query_term_count += 1
		}
	}
	if ws.query_order_count == 0 do return
	first := int(ws.query_order[0])
	last := int(ws.query_order[ws.query_order_count - 1])
	if ws.query_is_passive {
		ws.agent_group = u8(last)
		ws.patient_group = u8(first)
	} else {
		ws.agent_group = u8(first)
		ws.patient_group = u8(last)
	}
}

span_load_selected_text :: proc(
	ws: ^Span_Workspace,
	wi: ^sw.Weave_Index,
	st: ^ph.Source_Table,
	binding: ^Span_Source_Binding,
	qdoc: ^Quantum_Doc,
	qscore: Quantum_Score,
	plan: ^sw.Query_Plan,
	query_text: string,
) -> bool {
	if ws == nil || wi == nil || st == nil || binding == nil || plan == nil do return false
	ws.negated={}
	clear(&ws.tokens)
	clear(&ws.regions)
	clear(&ws.token_groups)
	span_prepare_query(ws, wi, plan, query_text)

	for field in 0 ..< len(binding.fields) {
		handle := binding.fields[field]
		if handle.rev_id == 0 || handle.start_byte == handle.end_byte do continue
		sub := binding.field_structures[field]
		if sub == nil && field == BODY_FIELD do sub = binding.structure
		if sub == nil do return false
		for si in 0 ..< len(sub.sentences) {
			sentence := sub.sentences[si]
			if sentence.handle.rev_id != handle.rev_id || sentence.handle.start_byte < handle.start_byte || sentence.handle.end_byte > handle.end_byte do continue
			selected := qdoc == nil
			if qdoc != nil {
				for span in qdoc.spans {
					if int(span.field) != field do continue
					if span.quantum != qscore.winner_first && span.quantum != qscore.winner_second do continue
					if span.handle.rev_id == sentence.handle.rev_id && sentence.handle.start_byte >= span.handle.start_byte && sentence.handle.end_byte <= span.handle.end_byte {
						selected = true
						break
					}
				}
			}
			if !selected do continue
			if !span_append_sentence(ws, wi, st, sentence.handle) do return false
		}
	}
	return len(ws.tokens) == len(ws.token_groups)
}

span_append_sentence :: proc(
	ws: ^Span_Workspace,
	wi: ^sw.Weave_Index,
	st: ^ph.Source_Table,
	handle: ph.Text_Handle,
) -> bool {
	text, ok := text_for_handle(st, handle)
	if !ok do return false
	bytes := transmute([]u8)text
	region_first := len(ws.tokens)
	cursor := 0
	negative := false
	previous := 0
	for {
		sp, has_token := sw.next_raw_token(text, &cursor)
		if !has_token do break
		// Preserve comma/semicolon boundaries as explicit zero-content tokens;
		// otherwise the raw tokenizer would erase the clause edge the guard uses.
		for gap_i in previous ..< sp.start {
			if bytes[gap_i] == ',' || bytes[gap_i] == ';' {
				if len(ws.tokens) >= cap(ws.tokens) || len(ws.token_groups) >= cap(ws.token_groups) do return false
				at := handle.start_byte + u32(gap_i)
				append(&ws.tokens, df.Token{id = max(u32), start = at, end = at + 1, classes = u64(1) << SPAN_CLASS_BREAK})
				append(&ws.token_groups, Span_Token_Groups{})
			}
		}
		raw := text[sp.start:sp.end]
		tid, groups := span_query_groups_for_token(wi, ws, raw)
		classes := span_classes_for_token(raw, groups, ws)
		if polarity_boundary(raw) do negative=false
		if is_negative(raw) do negative=true
		else if negative {ws.negated.lo |= groups.lo; ws.negated.hi |= groups.hi}
		if len(ws.tokens) >= cap(ws.tokens) || len(ws.token_groups) >= cap(ws.token_groups) do return false
		append(&ws.tokens, df.Token{id = tid, start = handle.start_byte + u32(sp.start), end = handle.start_byte + u32(sp.end), classes = classes})
		append(&ws.token_groups, groups)
		previous = sp.end
	}
	for gap_i in previous ..< len(text) {
		if bytes[gap_i] == ',' || bytes[gap_i] == ';' {
			if len(ws.tokens) >= cap(ws.tokens) || len(ws.token_groups) >= cap(ws.token_groups) do return false
			at := handle.start_byte + u32(gap_i)
			append(&ws.tokens, df.Token{id = max(u32), start = at, end = at + 1, classes = u64(1) << SPAN_CLASS_BREAK})
			append(&ws.token_groups, Span_Token_Groups{})
		}
	}
	if len(ws.tokens) > region_first {
		if len(ws.regions) >= cap(ws.regions) do return false
		append(&ws.regions, df.Region{first = u32(region_first), end = u32(len(ws.tokens))})
	}
	return true
}

span_query_groups_for_token :: proc(
	wi: ^sw.Weave_Index,
	ws: ^Span_Workspace,
	raw: string,
) -> (token_id: u32, groups: Span_Token_Groups) {
	if wi == nil || ws == nil || len(raw) == 0 do return
	low: [sw.MAX_TOK_LEN]u8
	sep: [sw.MAX_TOK_LEN]u8
	fused: [sw.MAX_TOK_LEN]u8
	stem: [sw.MAX_TOK_LEN]u8
	ids: [MAX_SPAN_EXPS]u32
	id_count := 0
	add_id :: proc(ids: ^[MAX_SPAN_EXPS]u32, count: ^int, id: u32) {
		for i in 0 ..< count^ {
			if ids[i] == id do return
		}
		if count^ < MAX_SPAN_EXPS {
			ids[count^] = id
			count^ += 1
		}
	}

	low_len := sw.write_lowercased(raw, &low)
	if id, ok := wi.ns_term_map[sw.ns_hash64(sw.NS_LITERAL, low[:low_len])]; ok {
		token_id = id
		add_id(&ids, &id_count, id)
	}
	if wi.opts.enable_compound_v02 && sw.is_compound_identifier(raw) {
		if n := sw.write_sep_normalized(raw, &sep); n > 0 {
			if id, ok := wi.ns_term_map[sw.ns_hash64(sw.NS_SEP_NORM, sep[:n])]; ok {
				if id_count == 0 do token_id = id
				add_id(&ids, &id_count, id)
			}
		}
		if n := sw.write_fused_canonical(raw, &fused); n > 0 {
			if id, ok := wi.ns_term_map[sw.ns_hash64(sw.NS_FUSED, fused[:n])]; ok {
				if id_count == 0 do token_id = id
				add_id(&ids, &id_count, id)
			}
		}
	} else if wi.opts.enable_stemming {
		if n, eligible := sw.stem_ascii_inflection(raw, &stem); eligible {
			if id, ok := wi.ns_term_map[sw.ns_hash64(sw.NS_STEM, stem[:n])]; ok {
				if id_count == 0 do token_id = id
				add_id(&ids, &id_count, id)
			}
		}
	}
	for qi in 0 ..< int(ws.query_term_count) {
		qt := ws.query_terms[qi]
		for ii in 0 ..< id_count {
			if qt.term_id == ids[ii] {
				span_set_group(&groups, int(qt.group_id))
				break
			}
		}
	}
	return
}

span_classes_for_token :: proc "contextless" (raw: string, groups: Span_Token_Groups, ws: ^Span_Workspace) -> u64 {
	classes: u64 = 0
	if span_lower_is(raw, "by") do classes |= u64(1) << SPAN_CLASS_BY
	if span_is_auxiliary(raw) do classes |= u64(1) << SPAN_CLASS_AUX
	if span_is_clause_word(raw) do classes |= u64(1) << SPAN_CLASS_BREAK
	if ws == nil do return classes
	if span_has_group(groups, int(ws.agent_group)) do classes |= u64(1) << SPAN_CLASS_AGENT
	if span_has_group(groups, int(ws.patient_group)) do classes |= u64(1) << SPAN_CLASS_PATIENT
	for qi in 1 ..< max(1, int(ws.query_order_count)-1) {
		g := int(ws.query_order[qi])
		if span_has_group(groups, g) do classes |= u64(1) << SPAN_CLASS_VERB
	}
	return classes
}

is_negative :: proc(raw:string)->bool {
	for cue in ([]string{"not","no","never","without","cannot","don't","doesn't","didn't","neither","nor","don","doesn","didn"}) do if span_lower_is(raw,cue) do return true
	return false
}
polarity_boundary :: proc(raw:string)->bool {
	return span_is_clause_word(raw)||span_lower_is(raw,"except")||span_lower_is(raw,"however")
}
polarity_probe :: proc(ws:^Span_Workspace,query:string,base:f32)->f32 {
	p:=0
	negative:=false
	for {
		sp,ok:=sw.next_raw_token(query,&p)
		if !ok do break
		raw:=query[sp.start:sp.end]
		if polarity_boundary(raw) do negative=false
		if is_negative(raw) {negative=true; continue}
		if negative && (ws.negated.lo!=0 || ws.negated.hi!=0) do return 0.9*base+0.1
	}
	return base
}
span_structural_score :: proc(ws: ^Span_Workspace) -> Span_Structural_Score {
	out := Span_Structural_Score{}
	if ws == nil || ws.query_order_count == 0 || len(ws.tokens) == 0 do return out

	// Document and sentence-level distinct query-group support.
	doc_seen: [MAX_SPAN_GROUPS]bool
	doc_count := 0
	for tg in ws.token_groups {
		for gi in 0 ..< MAX_SPAN_GROUPS {
			if !doc_seen[gi] && span_has_group(tg, gi) {
				doc_seen[gi] = true
				doc_count += 1
			}
		}
	}
	out.matched_groups = u16(doc_count)
	if doc_count < 2 do return out

	// For each sentence, find the largest group set and its shortest covering
	// token window using a bounded sliding window (linear in tokens * groups).
	best_groups := 0
	best_width := max(int)
	for reg in ws.regions {
		if reg.first >= reg.end || int(reg.end) > len(ws.tokens) do continue
		sentence_seen: [MAX_SPAN_GROUPS]bool
		sentence_count := 0
		for ti in reg.first ..< reg.end {
			tg := ws.token_groups[ti]
			for gi in 0 ..< MAX_SPAN_GROUPS {
				if !sentence_seen[gi] && span_has_group(tg, gi) {
					sentence_seen[gi] = true
					sentence_count += 1
				}
			}
		}
		if sentence_count < 2 do continue
		counts: [MAX_SPAN_GROUPS]int
		left := int(reg.first)
		unique := 0
		shortest := max(int)
		for right := int(reg.first); right < int(reg.end); right += 1 {
			tg := ws.token_groups[right]
			for gi in 0 ..< MAX_SPAN_GROUPS {
				if span_has_group(tg, gi) {
					if counts[gi] == 0 do unique += 1
					counts[gi] += 1
				}
			}
			for unique == sentence_count && left <= right {
				shortest = min(shortest, right-left+1)
				ltg := ws.token_groups[left]
				for gi in 0 ..< MAX_SPAN_GROUPS {
					if span_has_group(ltg, gi) {
						counts[gi] -= 1
						if counts[gi] == 0 do unique -= 1
					}
				}
				left += 1
			}
		}
		if sentence_count > best_groups {
			best_groups = sentence_count
			best_width = shortest
		} else if sentence_count == best_groups {
			best_width = min(best_width, shortest)
		}
	}
	if best_groups >= 2 && best_width < max(int) {
		excess := max(0, best_width-best_groups)
		out.span_tightness = f32(best_groups) / f32(doc_count) * (1.0 / (1.0 + f32(excess)/f32(best_groups)))
	}

	// Exact phrase counts only adjacent query-order group pairs in one sentence.
	pairs := max(0, int(ws.query_order_count)-1)
	if pairs > 0 {
		phrase_hits := 0
		for qi in 0 ..< pairs {
			a := int(ws.query_order[qi])
			b := int(ws.query_order[qi+1])
			found := false
			for reg in ws.regions {
				for ti := int(reg.first); ti+1 < int(reg.end); ti += 1 {
					if span_has_group(ws.token_groups[ti], a) && span_has_group(ws.token_groups[ti+1], b) {
						found = true
						break
					}
				}
				if found do break
			}
			if found do phrase_hits += 1
		}
		out.exact_phrase = f32(phrase_hits) / f32(pairs)
	}

	prepared := df.Prepared_Input{tokens = ws.tokens[:], regions = ws.regions[:], normalization = 1, generation = 1}
	serr := df.scan(&ws.spanner, &prepared, &ws.spanner_scratch, &ws.spanner_matches)
	if serr.status == .Ok && ws.spanner_matches.status.kind == .Complete && df.matches_len(&ws.spanner_matches) > 0 {
		out.passive_found = true
		out.role_order = 1
		return out
	}

	// Agentive active order is the symmetric counterpart of the passive bank.
	// If neither exact role pattern is present, retain the declared ordered
	// adjacent-group score for ordinary multi-term queries.
	active_found := false
	if ws.query_order_count >= 3 {
		for reg in ws.regions {
			for ai := int(reg.first); ai < int(reg.end) && !active_found; ai += 1 {
				if (ws.tokens[ai].classes & (u64(1) << SPAN_CLASS_AGENT)) == 0 do continue
				for vi in ai+1 ..< int(reg.end) {
					if ws.tokens[vi].classes & (1<<SPAN_CLASS_BREAK)!=0 do break
					if (ws.tokens[vi].classes & (u64(1) << SPAN_CLASS_VERB)) == 0 do continue
					for pi in vi+1 ..< int(reg.end) {
						if ws.tokens[pi].classes & (1<<SPAN_CLASS_BREAK)!=0 do break
						if (ws.tokens[pi].classes & (u64(1) << SPAN_CLASS_PATIENT)) != 0 {
							active_found = true
							break
						}
					}
					if active_found do break
				}
			}
		}
	}
	if active_found {
		out.role_order = 1
	} else if pairs > 0 {
		ordered_hits := 0
		for qi in 0 ..< pairs {
			a := int(ws.query_order[qi])
			b := int(ws.query_order[qi+1])
			found := false
			for reg in ws.regions {
				for ti := int(reg.first); ti < int(reg.end) && !found; ti += 1 {
					if !span_has_group(ws.token_groups[ti], a) do continue
					for tj in ti+1 ..< int(reg.end) {
						if ws.tokens[tj].classes & (1<<SPAN_CLASS_BREAK)!=0 do break
						if span_has_group(ws.token_groups[tj], b) {
							found = true
							break
						}
					}
				}
				if found do break
			}
			if found do ordered_hits += 1
		}
		out.role_order = f32(ordered_hits) / f32(pairs)
	}
	return out
}
