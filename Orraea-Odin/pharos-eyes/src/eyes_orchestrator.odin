package pharos_eyes

import "core:slice"
import "core:unicode/utf8"
import sub "../../pharos-substrate/src"
import df1 "../../dragonfly-x/src"
import df2 "../../dragonfly-spanner/src"
import cx  "../../chrysalis-x/src"

// ── Scratch & Batch Lifecycle (Zero Steady-State Allocations) ────────────────

eyes_scratch_init :: proc() -> Eyes_Scratch {
	return Eyes_Scratch{
		prep         = prepared_source_init(),
		df1_scratch  = df1.scratch_init(),
		df1_matches  = make([dynamic]df1.Match, 0, 256),
		df1_filtered = make([dynamic]df1.Match, 0, 256),
		df2_scratch  = df2.scratch_init(),
		df2_matches  = df2.matches_init(),
		cx_matches   = make([dynamic]cx.SC_Match, 0, 64),
		query_runes  = make([dynamic]rune, 0, 64),
		cand_runes   = make([dynamic]rune, 0, 64),
		auth_handles = make([dynamic]Entity_Handle, 0, 32),
		cue_near_tok = make([dynamic]bool, 0, 2048),
		seam_seen    = make(map[Seam_Key]u32, 512),
		seam_stamp   = 0,
	}
}

eyes_scratch_destroy :: proc(sc: ^Eyes_Scratch) {
	if sc == nil do return
	prepared_source_destroy(&sc.prep)
	df1.scratch_destroy(&sc.df1_scratch)
	delete(sc.df1_matches)
	delete(sc.df1_filtered)
	df2.scratch_destroy(&sc.df2_scratch)
	df2.matches_destroy(&sc.df2_matches)
	delete(sc.cx_matches)
	delete(sc.query_runes)
	delete(sc.cand_runes)
	delete(sc.auth_handles)
	delete(sc.cue_near_tok)
	delete(sc.seam_seen)
	sc^ = {}
}

evidence_batch_init :: proc() -> Evidence_Batch {
	return Evidence_Batch{
		records     = make([dynamic]Evidence_Record, 0, 256),
		handle_pool = make([dynamic]Entity_Handle, 0, 512),
		cap_pool    = make([dynamic]Evidence_Capture, 0, 256),
	}
}

evidence_batch_clear :: proc(b: ^Evidence_Batch) {
	if b == nil do return
	clear(&b.records)
	clear(&b.handle_pool)
	clear(&b.cap_pool)
	b.diag = {}
}

evidence_batch_destroy :: proc(b: ^Evidence_Batch) {
	if b == nil do return
	delete(b.records)
	delete(b.handle_pool)
	delete(b.cap_pool)
	b^ = {}
}

// Canonical source-coordinate checksum (partition-invariant for Gate E2 bit-exact parity).
evidence_batch_checksum :: proc "contextless" (b: ^Evidence_Batch) -> u64 {
	mix :: #force_inline proc "contextless" (h: u64, v: u64) -> u64 {
		x := h ~ v
		x *= 1099511628211
		return x
	}
	h: u64 = 14695981039346656037
	h = mix(h, u64(len(b.records)))
	h = mix(h, u64(b.diag.status))
	h = mix(h, u64(b.diag.reason))
	for r in b.records {
		h = mix(h, u64(r.engine))
		h = mix(h, u64(r.tier))
		h = mix(h, u64(r.disposition))
		h = mix(h, u64(r.edit_distance))
		h = mix(h, u64(r.rev_id))
		h = mix(h, r.generation_id)
		h = mix(h, u64(r.rule_or_pat_id))
		h = mix(h, u64(r.raw_start))
		h = mix(h, u64(r.raw_end))
		h = mix(h, u64(r.handles_len))
		h = mix(h, u64(r.caps_len))
		if r.handles_len > 0 {
			for eh in b.handle_pool[r.handles_off : r.handles_off + u32(r.handles_len)] {
				h = mix(h, u64(eh.authority_ns))
				h = mix(h, u64(eh.scope_id))
				h = mix(h, eh.entity_id)
				h = mix(h, eh.acl_mask)
				h = mix(h, u64(eh.kind))
				h = mix(h, u64(1 if eh.quarantined else 0))
				h = mix(h, u64(eh.class_bit))
			}
		}
		if r.caps_len > 0 {
			for ec in b.cap_pool[r.caps_off : r.caps_off + u32(r.caps_len)] {
				h = mix(h, u64(1 if ec.has_value else 0))
				if ec.has_value {
					h = mix(h, u64(ec.raw_start))
					h = mix(h, u64(ec.raw_end))
				}
			}
		}
	}
	return h
}

// ── Legacy dragonfly-lev::alex_profile Admission Gate ────────────────────────

@(private)
osa_distance_small :: proc "contextless" (a, b: []rune) -> u8 {
	m := len(a)
	n := len(b)
	if m == 0 do return u8(n)
	if n == 0 do return u8(m)
	// Bounded <= 32 scalars -> fixed stack table (zero alloc)
	dp: [35][35]u8
	for i in 0 ..= m {
		dp[i][0] = u8(i)
	}
	for j in 0 ..= n {
		dp[0][j] = u8(j)
	}
	for i in 1 ..= m {
		for j in 1 ..= n {
			cost := u8(0 if a[i - 1] == b[j - 1] else 1)
			del_c := dp[i - 1][j] + 1
			ins_c := dp[i][j - 1] + 1
			sub_c := dp[i - 1][j - 1] + cost
			best := del_c if del_c < ins_c else ins_c
			if sub_c < best do best = sub_c
			if i >= 2 && j >= 2 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] {
				tr_c := dp[i - 2][j - 2] + 1
				if tr_c < best do best = tr_c
			}
			dp[i][j] = best
		}
	}
	return dp[m][n]
}

@(private)
decode_runes_into :: proc(bytes: []u8, out: ^[dynamic]rune) {
	clear(out)
	i := 0
	n := len(bytes)
	for i < n {
		if bytes[i] < 0x80 {
			append(out, rune(bytes[i]))
			i += 1
		} else {
			r, w := utf8.decode_rune_in_bytes(bytes[i:])
			if w <= 0 {
				r = 0xFFFD
				w = 1
			}
			append(out, r)
			i += w
		}
	}
}

admit_legacy_alex :: proc(query: string, candidate: string) -> Legacy_Approx_Verdict {
	if query == candidate {
		return Legacy_Approx_Verdict{status = .Exact, distance = 0, radius = 0}
	}
	q_buf: [MAX_APPROX_SCALARS + 2]rune
	c_buf: [MAX_APPROX_SCALARS + 2]rune
	q_len := 0
	for r in query {
		if q_len > MAX_APPROX_SCALARS {
			return Legacy_Approx_Verdict{status = .Unsupported, distance = 255, radius = 0}
		}
		q_buf[q_len] = r
		q_len += 1
	}
	c_len := 0
	for r in candidate {
		if c_len > MAX_APPROX_SCALARS {
			return Legacy_Approx_Verdict{status = .Unsupported, distance = 255, radius = 0}
		}
		c_buf[c_len] = r
		c_len += 1
	}
	if len(query) < 4 || len(candidate) < 4 {
		return Legacy_Approx_Verdict{status = .Rejected, distance = 255, radius = 0}
	}
	rad: u8 = 1 if (q_len <= 5 && c_len <= 5) else 2
	if q_buf[0] != c_buf[0] {
		return Legacy_Approx_Verdict{status = .Rejected, distance = 255, radius = rad}
	}
	dist := osa_distance_small(q_buf[:q_len], c_buf[:c_len])
	if dist <= rad {
		return Legacy_Approx_Verdict{status = .Approximate, distance = dist, radius = rad}
	}
	return Legacy_Approx_Verdict{status = .Rejected, distance = dist, radius = rad}
}

// ── Internal Helpers (Zero Allocations) ──────────────────────────────────────

@(private)
Eye1_CB_Ctx :: struct {
	gen:      ^Compiled_Generation,
	policy:   Eyes_Policy,
	filtered: ^[dynamic]df1.Match,
}

@(private)
handle_eligible :: #force_inline proc "contextless" (h: Entity_Handle, policy: Eyes_Policy) -> bool {
	if (h.acl_mask & policy.principal_acl) == 0 do return false
	if h.scope_id != 0 && policy.scope_id != 0 && h.scope_id != policy.scope_id do return false
	// Strictly isolate private scopes when principal queries a non-matching scope
	if h.scope_id != 0 && policy.scope_id == 0 do return false
	return true
}

@(private)
eye1_collect_authorized :: proc(m: df1.Match, user: rawptr) -> df1.Control {
	ctx := (^Eye1_CB_Ctx)(user)
	if int(m.id) >= len(ctx.gen.eye1_buckets) do return .Continue
	b := ctx.gen.eye1_buckets[m.id]
	slots := ctx.gen.eye1_slot_pool[b.off : b.off + b.len]
	authorized := false
	for slot in slots {
		if handle_eligible(ctx.gen.entities[slot], ctx.policy) {
			authorized = true
			break
		}
	}
	if authorized {
		append(ctx.filtered, m)
	}
	return .Continue
}

@(private)
sort_df1_matches :: proc(matches: []df1.Match) {
	slice.sort_by(matches, proc(a, b: df1.Match) -> bool {
		if a.start != b.start do return a.start < b.start
		la := a.end - a.start
		lb := b.end - b.start
		if la != lb do return la > lb
		return a.id < b.id
	})
}

@(private)
sort_handles_for_eye1 :: proc(handles: []Entity_Handle) {
	slice.sort_by(handles, proc(a, b: Entity_Handle) -> bool {
		if a.scope_id != b.scope_id do return a.scope_id < b.scope_id
		if a.authority_ns != b.authority_ns do return a.authority_ns < b.authority_ns
		return a.entity_id < b.entity_id
	})
}

@(private)
sort_handles_for_eye3 :: proc(handles: []Entity_Handle) {
	slice.sort_by(handles, proc(a, b: Entity_Handle) -> bool {
		if a.authority_ns != b.authority_ns do return a.authority_ns < b.authority_ns
		if a.scope_id != b.scope_id do return a.scope_id < b.scope_id
		return a.entity_id < b.entity_id
	})
}

// Binary search token range [lo, hi) whose normalized span overlaps [n_s, n_e).
@(private)
tok_range_for_norm :: proc "contextless" (p: ^Prepared_Source, n_s, n_e: u32) -> (lo, hi: int) {
	nt := len(p.tokens)
	if nt == 0 || n_s >= n_e do return 0, 0

	// First token with norm_end > n_s
	l := 0
	r := nt
	for l < r {
		mid := int(uint(l + r) >> 1)
		if p.tokens[mid].norm_end <= n_s {
			l = mid + 1
		} else {
			r = mid
		}
	}
	lo = l
	hi = lo
	for hi < nt && p.tokens[hi].norm_start < n_e {
		hi += 1
	}
	return lo, hi
}

// ── Selective Three-Eyes Orchestrator ────────────────────────────────────────

eyes_scan_slice :: proc(
	gen:       ^Compiled_Generation,
	raw_slice: []u8,
	base_raw:  u32,
	rev_id:    sub.Rev_Id,
	policy:    Eyes_Policy,
	sc:        ^Eyes_Scratch,
	out:       ^Evidence_Batch,
	sub_opt:   ^sub.Structural_Substrate = nil,
	core_lo:   u32 = 0,
	core_hi:   u32 = max(u32),
	clear_out: bool = true,
) {
	if clear_out {
		evidence_batch_clear(out)
	}
	out.diag.source_status = .Ok
	if gen == nil do return

	prepare_source(&sc.prep, rev_id, base_raw, raw_slice, gen.profile, sub_opt, core_lo, core_hi)
	nt := len(sc.prep.tokens)
	if len(sc.prep.norm_bytes) == 0 && nt == 0 do return

	// Prepare cue proximity mask for Eye III (approx_on_cue_only)
	if len(sc.cue_near_tok) < nt {
		resize(&sc.cue_near_tok, nt)
	}
	for i in 0 ..< nt {
		sc.cue_near_tok[i] = false
	}

	// ── Stage 1: Eye I (Exact Lexical & Entity Multi-Token Projection) ───
	run_eye1 := (policy.mode == .Exact_Only || policy.mode == .Compose || policy.mode == .Diagnostic_All) &&
		len(gen.eye1_buckets) > 0 && len(sc.prep.norm_bytes) > 0 && out.diag.status == .Complete

	if run_eye1 {
		out.diag.exact_scanned_bytes += u64(len(sc.prep.norm_bytes))
		clear(&sc.df1_filtered)

		cb_ctx := Eye1_CB_Ctx{
			gen      = gen,
			policy   = policy,
			filtered = &sc.df1_filtered,
		}
		if gen.eye1.pattern_count > 0 {
			df1.scan_overlapping_single(&gen.eye1, sc.prep.norm_bytes[:], df1.UNLIMITED_BUDGET, eye1_collect_authorized, &cb_ctx)
		}
		if gen.eye1_delta != nil {
			for ti in 0 ..< df1.DYN_MAX_TIERS {
				t := &gen.eye1_delta.tiers[ti]
				if t.active && t.auto.pattern_count > 0 {
					df1.scan_overlapping_single(&t.auto, sc.prep.norm_bytes[:], df1.UNLIMITED_BUDGET, eye1_collect_authorized, &cb_ctx)
				}
			}
		}

		if len(sc.df1_filtered) > 0 {
			sort_df1_matches(sc.df1_filtered[:])

			occupied_until: u32 = 0
			for m in sc.df1_filtered {
				// PH-02 S14 leftmost-longest over authorized candidates
				if m.start < occupied_until do continue
				occupied_until = m.end

				clear(&sc.auth_handles)
				b := gen.eye1_buckets[m.id]
				slots := gen.eye1_slot_pool[b.off : b.off + b.len]
				any_quarantined := false
				all_quarantined := true
				for slot in slots {
					h := gen.entities[slot]
					if !handle_eligible(h, policy) do continue
					append(&sc.auth_handles, h)
					if h.quarantined {
						any_quarantined = true
					} else {
						all_quarantined = false
					}
				}
				if len(sc.auth_handles) == 0 do continue
				if len(sc.auth_handles) > 1 {
					sort_handles_for_eye1(sc.auth_handles[:])
				}

				// Multi-Token Bridge: mark covered tokens & project semantic class_bit onto df2_tokens
				t_lo, t_hi := tok_range_for_norm(&sc.prep, m.start, m.end)
				for ti in t_lo ..< t_hi {
					sc.prep.tokens[ti].covered_by_exact = true
					for h in sc.auth_handles {
						if h.class_bit < 60 {
							sc.prep.df2_tokens[ti].classes |= u64(1) << h.class_bit
						}
					}
				}

				raw_s, raw_e := map_norm_span_to_raw(&sc.prep, m.start, m.end)
				// Filter core ownership AFTER leftmost-longest + token coverage updates
				if raw_s < core_lo || raw_s >= core_hi {
					continue
				}

				if out.diag.exact_hits_emitted >= policy.max_exact_matches {
					out.diag.status = .Incomplete
					out.diag.reason = .Exact_Budget
					break
				}
				if u32(len(out.records)) >= policy.max_total_evidence {
					out.diag.status = .Incomplete
					out.diag.reason = .Total_Evidence
					break
				}

				disp: Match_Disposition
				tier: Evidence_Tier
				if len(sc.auth_handles) == 1 {
					if any_quarantined {
						disp = .Quarantined
						tier = .Candidate
					} else {
						disp = .Resolved_Unique
						tier = .Observation
					}
				} else {
					disp = .Quarantined if all_quarantined else .Ambiguous_Tie
					tier = .Candidate
				}

				h_off := u32(len(out.handle_pool))
				append(&out.handle_pool, ..sc.auth_handles[:])
				h_len := u16(len(sc.auth_handles))

				append(&out.records, Evidence_Record{
					engine         = .Exact_Aho,
					tier           = tier,
					disposition    = disp,
					edit_distance  = 0,
					rev_id         = rev_id,
					generation_id  = gen.generation_id,
					rule_or_pat_id = m.id,
					raw_start      = raw_s,
					raw_end        = raw_e,
					tok_start      = u32(t_lo),
					tok_end        = u32(t_hi),
					handles_off    = h_off,
					handles_len    = h_len,
				})
				out.diag.exact_hits_emitted += 1
			}
		}
	}

	// ── Stage 2: Eye II (Dragonfly-II-X Nested-Word Spanner) ─────────────
	run_eye2 := (policy.mode == .Structural_Only || policy.mode == .Compose || policy.mode == .Diagnostic_All) &&
		len(gen.eye2.rules) > 0 && len(sc.prep.df2_tokens) > 0 && out.diag.status == .Complete

	if run_eye2 {
		inp := df2.Prepared_Input{
			tokens        = sc.prep.df2_tokens[:],
			regions       = sc.prep.df2_regions[:],
			normalization = u32(gen.profile),
			generation    = gen.generation_id,
		}
		limits := df2.DEFAULT_SCAN_LIMITS
		limits.max_work = policy.max_struct_work
		limits.max_matches = int(policy.max_struct_matches)

		serr := df2.scan(&gen.eye2, &inp, &sc.df2_scratch, &sc.df2_matches, limits)
		if serr.status == .Ok {
			nm := df2.matches_len(&sc.df2_matches)
			for mi in 0 ..< nm {
				mv := df2.matches_get(&sc.df2_matches, mi)

				// Populate cue proximity mask across the slice even if core filter skips emission
				c_lo := int(mv.token_start) - 2
				if c_lo < 0 do c_lo = 0
				c_hi := int(mv.token_end) + 2
				if c_hi > nt do c_hi = nt
				for ci in c_lo ..< c_hi {
					sc.cue_near_tok[ci] = true
				}

				if mv.byte_start < core_lo || mv.byte_start >= core_hi {
					continue
				}
				if u32(len(out.records)) >= policy.max_total_evidence {
					out.diag.status = .Incomplete
					out.diag.reason = .Total_Evidence
					break
				}

				cap_off := u32(len(out.cap_pool))
				for c in mv.captures {
					append(&out.cap_pool, Evidence_Capture{
						has_value   = c.has_value,
						token_start = c.token_start,
						token_end   = c.token_end,
						raw_start   = c.byte_start,
						raw_end     = c.byte_end,
					})
				}

				append(&out.records, Evidence_Record{
					engine         = .Structural_Spanner,
					tier           = .Observation,
					disposition    = .Structural_Hit,
					edit_distance  = 0,
					rev_id         = rev_id,
					generation_id  = gen.generation_id,
					rule_or_pat_id = mv.rule,
					raw_start      = mv.byte_start,
					raw_end        = mv.byte_end,
					tok_start      = mv.token_start,
					tok_end        = mv.token_end,
					caps_off       = cap_off,
					caps_len       = u8(len(mv.captures)),
				})
				out.diag.struct_hits_emitted += 1
			}

			if out.diag.status == .Complete && sc.df2_matches.status.kind == .Incomplete {
				out.diag.status = .Incomplete
				switch sc.df2_matches.status.reason {
				case .Active_Configurations: out.diag.reason = .Struct_Active
				case .Work:                  out.diag.reason = .Struct_Work
				case .Matches:               out.diag.reason = .Struct_Matches
				}
			}
		}
	}

	// ── Stage 3: Selective Eye III (Chrysalis-X Shifted-Cut OSA) ─────────
	run_eye3 := (policy.mode == .Approx_Only || policy.mode == .Compose || policy.mode == .Diagnostic_All) &&
		len(gen.eye3_buckets) > 0 && nt > 0 && out.diag.status == .Complete

	if run_eye3 {
		for ti in 0 ..< nt {
			pt := sc.prep.tokens[ti]
			if pt.is_stop_word do continue
			if pt.tok.start < core_lo || pt.tok.start >= core_hi do continue

			if policy.mode == .Compose {
				if pt.covered_by_exact do continue
				if policy.approx_on_cue_only && !sc.cue_near_tok[ti] do continue
			} else if policy.mode == .Approx_Only {
				if policy.approx_on_cue_only && !sc.cue_near_tok[ti] do continue
			}

			tok_norm := sc.prep.norm_bytes[pt.norm_start : pt.norm_end]
			if policy.legacy_alex_approx && len(tok_norm) < 4 {
				continue
			}

			decode_runes_into(tok_norm, &sc.query_runes)
			q_len := len(sc.query_runes)
			if q_len == 0 do continue
			if q_len > MAX_APPROX_SCALARS {
				out.diag.approx_oversized_skipped += 1
				continue
			}

			if out.diag.approx_queries_run >= policy.max_approx_queries {
				out.diag.status = .Incomplete
				out.diag.reason = .Approx_Queries
				break
			}

			q_rad: u8
			if policy.legacy_alex_approx {
				q_rad = 1 if q_len <= 5 else 2
			} else {
				q_rad = policy.approx_radius if policy.approx_radius <= 2 else 2
			}

			out.diag.approx_queries_run += 1
			clear(&sc.cx_matches)
			cx.sc_query(&gen.eye3, sc.query_runes[:], q_rad, .Osa, &sc.cx_matches)
			if len(sc.cx_matches) == 0 do continue

			// Pass 1: find best_dist among eligible authorized candidates
			best_dist: u8 = 255
			for cm in sc.cx_matches {
				b_idx := int(cm.value)
				if b_idx >= len(gen.eye3_buckets) do continue

				if policy.legacy_alex_approx {
					c_off := gen.eye3_str_off[b_idx]
					c_len_b := u32(gen.eye3_str_len[b_idx])
					if c_len_b < 4 do continue
					cand_bytes := gen.eye3_str_arena[c_off : c_off + c_len_b]
					decode_runes_into(cand_bytes, &sc.cand_runes)
					cl := len(sc.cand_runes)
					if cl == 0 || cl > MAX_APPROX_SCALARS do continue
					if sc.cand_runes[0] != sc.query_runes[0] do continue
					eff_rad: u8 = 1 if (q_len <= 5 && cl <= 5) else 2
					if cm.dist > eff_rad do continue
				}

				b := gen.eye3_buckets[b_idx]
				slots := gen.eye3_slot_pool[b.off : b.off + b.len]
				has_auth := false
				for slot in slots {
					if handle_eligible(gen.entities[slot], policy) {
						has_auth = true
						break
					}
				}
				if has_auth && cm.dist < best_dist {
					best_dist = cm.dist
				}
			}
			if best_dist == 255 do continue

			// Pass 2: collect ALL eligible authorized entities at best_dist (never hide ties)
			clear(&sc.auth_handles)
			for cm in sc.cx_matches {
				if cm.dist != best_dist do continue
				b_idx := int(cm.value)
				if b_idx >= len(gen.eye3_buckets) do continue

				if policy.legacy_alex_approx {
					c_off := gen.eye3_str_off[b_idx]
					c_len_b := u32(gen.eye3_str_len[b_idx])
					if c_len_b < 4 do continue
					cand_bytes := gen.eye3_str_arena[c_off : c_off + c_len_b]
					decode_runes_into(cand_bytes, &sc.cand_runes)
					cl := len(sc.cand_runes)
					if cl == 0 || cl > MAX_APPROX_SCALARS do continue
					if sc.cand_runes[0] != sc.query_runes[0] do continue
					eff_rad: u8 = 1 if (q_len <= 5 && cl <= 5) else 2
					if cm.dist > eff_rad do continue
				}

				b := gen.eye3_buckets[b_idx]
				slots := gen.eye3_slot_pool[b.off : b.off + b.len]
				for slot in slots {
					h := gen.entities[slot]
					if !handle_eligible(h, policy) do continue
					dup := false
					for existing in sc.auth_handles {
						if existing.authority_ns == h.authority_ns &&
						   existing.scope_id == h.scope_id &&
						   existing.entity_id == h.entity_id {
							dup = true
							break
						}
					}
					if !dup {
						append(&sc.auth_handles, h)
					}
				}
			}
			if len(sc.auth_handles) == 0 do continue
			if len(sc.auth_handles) > 1 {
				sort_handles_for_eye3(sc.auth_handles[:])
			}

			if out.diag.approx_hits_emitted >= policy.max_approx_results {
				out.diag.status = .Incomplete
				out.diag.reason = .Approx_Results
				break
			}
			if u32(len(out.records)) >= policy.max_total_evidence {
				out.diag.status = .Incomplete
				out.diag.reason = .Total_Evidence
				break
			}

			all_quarantined := true
			for h in sc.auth_handles {
				if !h.quarantined {
					all_quarantined = false
					break
				}
			}
			disp: Match_Disposition
			if all_quarantined {
				disp = .Quarantined
			} else if len(sc.auth_handles) > 1 {
				disp = .Ambiguous_Tie
			} else {
				disp = .Resolved_Unique
			}

			h_off := u32(len(out.handle_pool))
			append(&out.handle_pool, ..sc.auth_handles[:])

			append(&out.records, Evidence_Record{
				engine         = .Approx_Osa,
				tier           = .Candidate, // Approximate matches remain Candidate tier
				disposition    = disp,
				edit_distance  = best_dist,
				rev_id         = rev_id,
				generation_id  = gen.generation_id,
				rule_or_pat_id = pt.tok.id,
				raw_start      = pt.tok.start,
				raw_end        = pt.tok.end,
				tok_start      = u32(ti),
				tok_end        = u32(ti + 1),
				handles_off    = h_off,
				handles_len    = u16(len(sc.auth_handles)),
			})
			out.diag.approx_hits_emitted += 1
		}
	}
}

sort_evidence_batch_records :: proc(out: ^Evidence_Batch) {
	if out == nil || len(out.records) <= 1 do return
	slice.sort_by(out.records[:], proc(a, b: Evidence_Record) -> bool {
		if a.engine != b.engine do return u8(a.engine) < u8(b.engine)
		if a.raw_start != b.raw_start do return a.raw_start < b.raw_start
		if a.raw_end != b.raw_end do return a.raw_end < b.raw_end
		return a.rule_or_pat_id < b.rule_or_pat_id
	})
}
