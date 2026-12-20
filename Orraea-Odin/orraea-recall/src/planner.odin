package orraea_recall

import "core:mem"
import "core:slice"
import "core:strings"
import om "../../orraea-memory/src"
import df "../../dragonfly-x/src"

DAY_MS :: i64(86_400_000)

// ── Lowercasing & Tokenization (No Heap Churn via Scratch / Arena) ───────────

ascii_tolower_str :: proc(s: string, alloc: mem.Allocator) -> string {
	if len(s) == 0 do return ""
	buf := make([]u8, len(s), alloc)
	#no_bounds_check for i in 0 ..< len(s) {
		c := s[i]
		buf[i] = c + 32 if (c >= 'A' && c <= 'Z') else c
	}
	return string(buf)
}

@(private)
is_tok_char :: #force_inline proc "contextless" (b: u8) -> bool {
	return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_' || b == '-'
}

@(private)
add_unique_term :: proc(terms: ^[dynamic]string, tok: string, alloc: mem.Allocator) {
	if len(tok) < 2 do return
	for existing in terms^ {
		if existing == tok do return
	}
	append(terms, strings.clone(tok, alloc))
}

tokenize_lower_into :: proc(text: string, terms: ^[dynamic]string, alloc: mem.Allocator) {
	if len(text) == 0 do return
	lower := ascii_tolower_str(text, alloc)
	n := len(lower)
	i := 0
	for i < n {
		for i < n && !is_tok_char(lower[i]) do i += 1
		if i >= n do break
		start := i
		has_sep := false
		for i < n && is_tok_char(lower[i]) {
			if lower[i] == '-' || lower[i] == '_' do has_sep = true
			i += 1
		}
		tok := lower[start:i]
		if len(tok) >= 2 {
			add_unique_term(terms, tok, alloc)
			if has_sep {
				j := 0
				for j < len(tok) {
					for j < len(tok) && (tok[j] == '-' || tok[j] == '_') do j += 1
					if j >= len(tok) do break
					sub_s := j
					for j < len(tok) && tok[j] != '-' && tok[j] != '_' do j += 1
					sub := tok[sub_s:j]
					if len(sub) >= 2 && sub != tok {
						add_unique_term(terms, sub, alloc)
					}
				}
			}
		}
	}
}

// ── Howard Hinnant Civil-to-Days (Exact Match to Rust planner.rs) ────────────

@(private)
days_from_civil :: proc "contextless" (y_in, m_in, d_in: i64) -> i64 {
	y := y_in - (1 if m_in <= 2 else 0)
	era := (y if y >= 0 else y - 399) / 400
	yoe := y - era * 400
	m_adj := m_in + (-3 if m_in > 2 else 9)
	doy := (153 * m_adj + 2) / 5 + d_in - 1
	doe := yoe * 365 + yoe / 4 - yoe / 100 + doy
	return era * 146097 + doe - 719468
}

@(private)
parse_4digits :: proc "contextless" (s: string) -> (i64, bool) {
	if len(s) != 4 do return 0, false
	val: i64 = 0
	for i in 0 ..< 4 {
		c := s[i]
		if c < '0' || c > '9' do return 0, false
		val = val * 10 + i64(c - '0')
	}
	return val, true
}

@(private)
parse_2digits :: proc "contextless" (s: string) -> (i64, bool) {
	if len(s) != 2 do return 0, false
	c0 := s[0]; c1 := s[1]
	if c0 < '0' || c0 > '9' || c1 < '0' || c1 > '9' do return 0, false
	return i64(c0 - '0') * 10 + i64(c1 - '0'), true
}

@(private)
find_first_iso_date_ms :: proc "contextless" (s: string) -> (i64, bool) {
	if len(s) < 10 do return 0, false
	for i in 0 ..= len(s) - 10 {
		sep := s[i + 4]
		if (sep != '-' && sep != '/') || s[i + 7] != sep do continue
		y, ok_y := parse_4digits(s[i : i + 4])
		m, ok_m := parse_2digits(s[i + 5 : i + 7])
		d, ok_d := parse_2digits(s[i + 8 : i + 10])
		if !ok_y || !ok_m || !ok_d do continue
		if y < 1970 || y > 2100 || m < 1 || m > 12 || d < 1 || d > 31 do continue
		return days_from_civil(y, m, d) * DAY_MS, true
	}
	return 0, false
}

// ── Epoch-Cached Dragonfly Identity Automaton ────────────────────────────────

Identity_Automaton_State :: struct {
	pat_to_entries: [dynamic][dynamic]int,
}

identity_cache_destroy :: proc(ic: ^Identity_Cache, alloc: mem.Allocator) {
	if ic == nil do return
	delete(ic.domain_id, alloc)
	delete(ic.branch_key, alloc)
	if ic.has_automaton do df.automaton_destroy(&ic.automaton)
	if ic.has_scratch do df.scratch_destroy(&ic.df_scratch)
	for &e in ic.entries {
		delete(e.canonical_label, alloc)
		delete(e.canonical_lower, alloc)
		delete(e.alias_raw, alloc)
		delete(e.alias_lower, alloc)
		delete(e.owner_id, alloc)
		if e.has_branch_id do delete(e.branch_id, alloc)
	}
	delete(ic.entries)
	ic^ = {}
}

// Rebuild Identity_Cache only when watermark changed or uninitialized.
// Reads Family.Identity revisions using System/Custodian visibility or all domain records + stores per-entry Tier/Owner for query-time ACL enforcement!
identity_cache_sync_if_needed :: proc(
	engine:    ^Recall_Engine,
	dom:       ^Domain_Recall_State,
	actor:     om.Request_Actor,
	branch_id: string,
	has_branch: bool,
	target_watermark: i64,
) {
	if dom == nil do return
	ic := &dom.identity_cache
	alloc := dom.allocator
	br_key := branch_id if has_branch else ""

	// Fast path: watermark + branch match -> ZERO SQLite calls!
	if ic.commit_watermark == target_watermark && ic.commit_watermark > 0 && ic.branch_key == br_key {
		return
	}

	// Rebuild under domain allocator (long-lived state)
	ic.sqlite_reads_total += 1
	ic.rebuilds_total += 1

	old_reads := ic.sqlite_reads_total
	old_rebuilds := ic.rebuilds_total
	saved_sc := ic.df_scratch
	had_sc := ic.has_scratch
	ic.has_scratch = false
	identity_cache_destroy(ic, alloc)

	ic^ = Identity_Cache{
		domain_id          = strings.clone(dom.domain_id, alloc),
		branch_key         = strings.clone(br_key, alloc),
		commit_watermark   = target_watermark,
		entries            = make([dynamic]Identity_Pattern_Entry, 0, 64, alloc),
		df_scratch         = saved_sc if had_sc else df.scratch_init(),
		has_scratch        = true,
		sqlite_reads_total = old_reads,
		rebuilds_total     = old_rebuilds,
	}

	// List up to 512 Identity records visible in this domain via orraea-memory
	sums, lerr := om.list_records(
		engine.store,
		actor,
		dom.domain_id,
		has_family = true,
		family     = .Identity,
		has_branch = has_branch,
		branch     = branch_id,
		limit      = 512,
		allocator  = context.temp_allocator,
	)
	if lerr != .None {
		return
	}
	defer om.record_summaries_destroy(sums, context.temp_allocator)

	// Deduplicate pattern strings (case-folded) -> unique pat_id for dragonfly-x
	seen_pat := make(map[string]u32, 128, context.temp_allocator)
	defer delete(seen_pat)
	pats := make([dynamic]df.Pattern, 0, 128, context.temp_allocator)
	defer delete(pats)

	add_alias :: proc(
		ic:        ^Identity_Cache,
		seen_pat:  ^map[string]u32,
		pats:      ^[dynamic]df.Pattern,
		canon_lbl: string,
		canon_low: string,
		alias:     string,
		tier:      om.Access_Tier,
		owner:     string,
		br:        string,
		has_br:    bool,
		rec_idx:   int,
		alloc:     mem.Allocator,
	) {
		if len(alias) == 0 do return
		al_low := ascii_tolower_str(alias, alloc)
		if len(al_low) < 2 {
			delete(al_low, alloc)
			return
		}
		append(&ic.entries, Identity_Pattern_Entry{
			canonical_label = strings.clone(canon_lbl, alloc),
			canonical_lower = strings.clone(canon_low, alloc),
			alias_raw       = strings.clone(alias, alloc),
			alias_lower     = al_low,
			access_tier     = tier,
			owner_id        = strings.clone(owner, alloc),
			branch_id       = clone_optional_str(has_br, br, alloc),
			has_branch_id   = has_br,
			record_idx      = rec_idx,
		})
		if _, exists := seen_pat^[al_low]; !exists {
			pid := u32(len(pats^))
			seen_pat^[al_low] = pid
			append(pats, df.Pattern{
				bytes = transmute([]u8)al_low,
				id    = pid,
				rule  = .None,
			})
		}
	}

	for sum, r_idx in sums {
		rec, rerr := om.read_record(engine.store, actor, om.Record_Ref{key = sum.key, revision_id = sum.revision_id}, context.temp_allocator)
		if rerr != .None do continue
		defer om.stored_record_destroy(&rec, context.temp_allocator)

		if rec.envelope.family_data.family != .Identity do continue
		canon := rec.envelope.family_data.canonical_label
		if len(canon) == 0 do continue
		canon_low := ascii_tolower_str(canon, alloc)
		defer delete(canon_low, alloc)

		add_alias(
			ic, &seen_pat, &pats, canon, canon_low, canon,
			rec.envelope.access_tier, rec.envelope.owner_principal_id,
			rec.envelope.branch_id, rec.envelope.has_branch_id, r_idx, alloc,
		)
		for al in rec.envelope.family_data.aliases {
			add_alias(
				ic, &seen_pat, &pats, canon, canon_low, al,
				rec.envelope.access_tier, rec.envelope.owner_principal_id,
				rec.envelope.branch_id, rec.envelope.has_branch_id, r_idx, alloc,
			)
		}
	}

	if len(pats) > 0 {
		aut, berr := df.build_automaton(pats[:])
		if berr.status == .Ok {
			ic.automaton = aut
			ic.has_automaton = true
		}
	}
}

@(private)
identity_entry_visible :: proc "contextless" (
	e:     Identity_Pattern_Entry,
	actor: om.Request_Actor,
	role:  om.Member_Role,
) -> bool {
	switch e.access_tier {
	case .Domain_Shared: return true
	case .Private:       return e.owner_id == actor.principal_id
	case .Sealed:        return role == .Custodian
	}
	return false
}

// ── Deterministic Query Planner ──────────────────────────────────────────────

prepare_query :: proc(
	engine:    ^Recall_Engine,
	dom:       ^Domain_Recall_State,
	actor:     om.Request_Actor,
	role:      om.Member_Role,
	req:       Recall_Request,
	id_epoch:  i64,
	ws:        ^Recall_Workspace,
	out_alloc: mem.Allocator,
) -> Prepared_Query {
	raw := req.query_text if req.has_query_text else ""
	ws_alloc := workspace_allocator(ws)

	terms := make([dynamic]string, 0, 16, ws_alloc)
	tokenize_lower_into(raw, &terms, ws_alloc)

	hints := make([dynamic]Query_Hint, 0, 8, ws_alloc)

	trimmed := strings.trim_space(raw)
	fast_path := (req.profile == .Lifeboat_Resume) ||
		(len(req.exact_refs) > 0 && len(trimmed) == 0) ||
		(len(req.exact_keys) > 0 && len(trimmed) == 0)

	// Zero-query Identity alias expansion using epoch-cached Dragonfly Aho-Corasick matcher
	identity_cache_sync_if_needed(engine, dom, actor, req.branch_id, req.has_branch_id, id_epoch)

	lower := ascii_tolower_str(raw, ws_alloc)
	if len(lower) > 0 && dom.identity_cache.has_automaton {
		Matched_State :: struct {
			ic:        ^Identity_Cache,
			lower_str: string,
			actor:     om.Request_Actor,
			role:      om.Member_Role,
			terms:     ^[dynamic]string,
			hints:     ^[dynamic]Query_Hint,
			ws_alloc:  mem.Allocator,
		}
		mst := Matched_State{
			ic        = &dom.identity_cache,
			lower_str = lower,
			actor     = actor,
			role      = role,
			terms     = &terms,
			hints     = &hints,
			ws_alloc  = ws_alloc,
		}
		on_match :: proc(m: df.Match, user: rawptr) -> df.Control {
			st := (^Matched_State)(user)
			matched_pat := st.lower_str[m.start:m.end]
			for &e in st.ic.entries {
				if e.alias_lower != matched_pat do continue
				if !identity_entry_visible(e, st.actor, st.role) do continue
				add_unique_term(st.terms, e.canonical_lower, st.ws_alloc)
				// Also expand all visible sibling aliases for same canonical identity record
				for &sib in st.ic.entries {
					if sib.record_idx == e.record_idx && identity_entry_visible(sib, st.actor, st.role) {
						add_unique_term(st.terms, sib.alias_lower, st.ws_alloc)
					}
				}
				already_hint := false
				for h in st.hints^ {
					if h.kind == "inferred_identity" && h.value == e.canonical_label {
						already_hint = true
						break
					}
				}
				if !already_hint {
					append(st.hints, Query_Hint{
						kind     = ws_clone_str(st.ws_alloc, "inferred_identity"),
						value    = ws_clone_str(st.ws_alloc, e.canonical_label),
						inferred = true,
					})
				}
			}
			return .Continue
		}
		_, _ = df.scan_overlapping_single(&dom.identity_cache.automaton, transmute([]u8)lower, df.UNLIMITED_BUDGET, on_match, &mst)
	}

	// Explicit identity terms also added cleanly
	for id_s in req.identities {
		tokenize_lower_into(id_s, &terms, ws_alloc)
	}

	// Soft family hints (never hard-filters!)
	if strings.contains(lower, "experiment") || strings.contains(lower, "negative result") {
		append(&hints, Query_Hint{kind = "preferred_family", value = om.family_str(.Scientific), inferred = true})
	}
	if strings.contains(lower, "hypothesis") || strings.contains(lower, "notebook") || strings.contains(lower, "obligation") {
		append(&hints, Query_Hint{kind = "preferred_family", value = om.family_str(.Collaborative), inferred = true})
	}
	if strings.contains(lower, "chapter") || strings.contains(lower, "character") || strings.contains(lower, "belief") {
		append(&hints, Query_Hint{kind = "preferred_family", value = om.family_str(.Narrative), inferred = true})
	}
	if strings.contains(lower, "preference") {
		append(&hints, Query_Hint{kind = "preferred_family", value = om.family_str(.Organizational), inferred = true})
	}
	if strings.contains(lower, "capsule") || strings.contains(lower, "lifeboat") {
		append(&hints, Query_Hint{kind = "preferred_family", value = om.family_str(.Continuity), inferred = true})
	}

	// Deterministic date parsing (ISO or relative time against reference_time_unix_ms)
	has_bounds := false
	bound_lo: i64 = 0
	bound_hi: i64 = 0
	if iso_ms, ok_iso := find_first_iso_date_ms(lower); ok_iso {
		has_bounds = true
		bound_lo = iso_ms - DAY_MS
		bound_hi = iso_ms + DAY_MS
		append(&hints, Query_Hint{kind = "iso_date_window", value = "parsed_iso_date", inferred = true})
	} else if strings.contains(lower, "yesterday") {
		if req.temporal.has_reference_time {
			r := req.temporal.reference_time_unix_ms
			has_bounds = true
			bound_lo = r - 2 * DAY_MS
			bound_hi = r
			append(&hints, Query_Hint{kind = "relative_time", value = "yesterday", inferred = true})
		} else {
			append(&hints, Query_Hint{
				kind          = "relative_time_unresolved",
				value         = "yesterday",
				inferred      = true,
				ambiguity     = "reference_time_unix_ms omitted",
				has_ambiguity = true,
			})
		}
	} else if strings.contains(lower, "last week") || strings.contains(lower, "past week") {
		if req.temporal.has_reference_time {
			r := req.temporal.reference_time_unix_ms
			has_bounds = true
			bound_lo = r - 10 * DAY_MS
			bound_hi = r
			append(&hints, Query_Hint{kind = "relative_time", value = "last_week", inferred = true})
		}
	} else if strings.contains(lower, "last month") || strings.contains(lower, "past month") {
		if req.temporal.has_reference_time {
			r := req.temporal.reference_time_unix_ms
			has_bounds = true
			bound_lo = r - 35 * DAY_MS
			bound_hi = r
			append(&hints, Query_Hint{kind = "relative_time", value = "last_month", inferred = true})
		}
	}

	// Temporal ordering cue expansion
	cues := [?]string{"before", "after", "first", "latest", "recent", "updated", "changed", "previously", "currently", "used to", "instead"}
	for cue in cues {
		if strings.contains(lower, cue) {
			add_unique_term(&terms, cue, ws_alloc)
		}
	}

	// Materialize into out_alloc (same as ws_alloc inside warm execute_recall, or packet_alloc)
	exp_fams := slice.clone(req.families, out_alloc)
	exp_ids := make([]string, len(req.identities), out_alloc)
	for s, idx in req.identities do exp_ids[idx] = strings.clone(s, out_alloc)

	out_hints := make([]Query_Hint, len(hints), out_alloc)
	for h, idx in hints {
		out_hints[idx] = Query_Hint{
			kind          = strings.clone(h.kind, out_alloc),
			value         = strings.clone(h.value, out_alloc),
			inferred      = h.inferred,
			ambiguity     = clone_optional_str(h.has_ambiguity, h.ambiguity, out_alloc),
			has_ambiguity = h.has_ambiguity,
		}
	}
	out_terms := make([]string, len(terms), out_alloc)
	for t, idx in terms do out_terms[idx] = strings.clone(t, out_alloc)

	return Prepared_Query{
		original_query      = strings.clone(raw, out_alloc),
		explicit_families   = exp_fams,
		explicit_identities = exp_ids,
		explicit_temporal   = Temporal_Filter{
			as_of_event_unix_ms     = req.temporal.as_of_event_unix_ms,
			has_as_of_event         = req.temporal.has_as_of_event,
			as_of_recorded_unix_ms  = req.temporal.as_of_recorded_unix_ms,
			has_as_of_recorded      = req.temporal.has_as_of_recorded,
			as_of_knowledge_unix_ms = req.temporal.as_of_knowledge_unix_ms,
			has_as_of_knowledge     = req.temporal.has_as_of_knowledge,
			valid_start_unix_ms     = req.temporal.valid_start_unix_ms,
			has_valid_start         = req.temporal.has_valid_start,
			valid_end_unix_ms       = req.temporal.valid_end_unix_ms,
			has_valid_end           = req.temporal.has_valid_end,
			max_disclosure_ordinal  = req.temporal.max_disclosure_ordinal,
			has_max_disclosure      = req.temporal.has_max_disclosure,
			holder_id               = clone_optional_str(req.temporal.has_holder_id, req.temporal.holder_id, out_alloc),
			has_holder_id           = req.temporal.has_holder_id,
			include_world_truth     = req.temporal.include_world_truth,
			reference_time_unix_ms  = req.temporal.reference_time_unix_ms,
			has_reference_time      = req.temporal.has_reference_time,
			calendar_id             = strings.clone(req.temporal.calendar_id, out_alloc),
		},
		hints               = out_hints,
		expanded_terms      = out_terms,
		parsed_date_lo      = bound_lo,
		parsed_date_hi      = bound_hi,
		has_date_bounds     = has_bounds,
		direct_fast_path    = fast_path,
	}
}
