package pharos_eyes

import "core:mem"
import "core:slice"
import "core:strings"
import "core:testing"
import sub "../../pharos-substrate/src"
import df2 "../../dragonfly-spanner/src"

@(private)
norm_string_tmp :: proc(s: string, profile: Norm_Profile) -> string {
	buf := make([dynamic]u8, 0, len(s), context.temp_allocator)
	normalize_into(transmute([]u8)s, profile, &buf)
	return string(buf[:])
}

// ── Gate E1: Normalization, Stop Words, Admission & Tight UTF-8 Offsets ──────

@(test)
test_gate_e1_alex_normalization_and_unicode_coords :: proc(t: ^testing.T) {
	// 1. Legacy dragonfly-alex normalization & possessive handling (joiners kept; ASCII-only in V1; full Unicode in V3)
	testing.expect_value(t, norm_string_tmp("Kael’s sword", .Alex_Surface_V1), "kael's sword")
	testing.expect_value(t, norm_string_tmp("jean-luc picard", .Alex_Surface_V1), "jean-luc picard")
	testing.expect_value(t, norm_string_tmp("Dr. Kai's log", .Alex_Surface_V1), "dr. kai's log")
	testing.expect_value(t, norm_string_tmp("café\u00A0beacon", .Alex_Surface_V1), "caf beacon")
	testing.expect_value(t, norm_string_tmp("Café\u00A0beacon", .Pharos_Unicode_V3), "café beacon")

	pat := make([dynamic]u8, 0, 64, context.temp_allocator)
	pk  := make([dynamic]u8, 0, 64, context.temp_allocator)

	// 2. Admission refusals under .Alex_Surface_V1
	testing.expect_value(t, admit_surface("!!! ???", .Alex_Surface_V1, &pat, &pk), Surface_Refusal.Empty)
	testing.expect_value(t, admit_surface("the king's notes", .Alex_Surface_V1, &pat, &pk), Surface_Refusal.No_Meaningful_Token)
	testing.expect_value(t, admit_surface("one two three four five", .Alex_Surface_V1, &pat, &pk), Surface_Refusal.Too_Many_Tokens)

	long_buf := make([]u8, 260, context.temp_allocator)
	for &b in long_buf do b = 'a'
	testing.expect_value(t, admit_surface(string(long_buf), .Alex_Surface_V1, &pat, &pk), Surface_Refusal.Too_Long)

	// Valid Alex surface & stop-word stripping inside phrase_key
	testing.expect_value(t, admit_surface("The Queen of the Harbor", .Alex_Surface_V1, &pat, &pk), Surface_Refusal.None)
	testing.expect_value(t, string(pat[:]), "the queen of the harbor")
	testing.expect_value(t, string(pk[:]), "harbor")

	// 3. Pharos_Unicode_V3 allows >4 meaningful tokens + full Unicode case-folding
	testing.expect_value(t, admit_surface("order of the silver twilight blade delta", .Pharos_Unicode_V3, &pat, &pk), Surface_Refusal.None)
	testing.expect_value(t, string(pk[:]), "order\x01silver\x01twilight\x01blade\x01delta")

	// 4. generate_auto_aliases parity
	ch_aliases := generate_auto_aliases("Captain Gabriel Lorca", .Character, .Alex_Surface_V1)
	testing.expect(t, slice.contains(ch_aliases[:], "lorca"), "last name alias")
	testing.expect(t, slice.contains(ch_aliases[:], "captain lorca"), "first+last alias")
	testing.expect(t, slice.contains(ch_aliases[:], "captain"), "first>=4 alias")

	org_aliases := generate_auto_aliases("United Federation Research", .Organization, .Alex_Surface_V1)
	testing.expect(t, slice.contains(org_aliases[:], "ufr"), "acronym alias")
	testing.expect(t, slice.contains(org_aliases[:], "research"), "last word org alias")

	// 5. Tight UTF-8 Half-Open Byte Offsets on Multi-Byte Scripts
	reg := registry_init(); defer registry_destroy(&reg)
	e_cafe   := registry_add_entity(&reg, Entity_Handle{authority_ns = 1, entity_id = 101, acl_mask = 1, kind = .Location})
	e_engine := registry_add_entity(&reg, Entity_Handle{authority_ns = 1, entity_id = 102, acl_mask = 1, kind = .Item})
	e_athens := registry_add_entity(&reg, Entity_Handle{authority_ns = 1, entity_id = 103, acl_mask = 1, kind = .Location})
	e_moscow := registry_add_entity(&reg, Entity_Handle{authority_ns = 1, entity_id = 104, acl_mask = 1, kind = .Location})
	e_tokyo  := registry_add_entity(&reg, Entity_Handle{authority_ns = 1, entity_id = 105, acl_mask = 1, kind = .Location})
	e_long   := registry_add_entity(&reg, Entity_Handle{authority_ns = 1, entity_id = 106, acl_mask = 1, kind = .Faction})

	testing.expect_value(t, registry_admit_surface(&reg, e_cafe, "Café", .Pharos_Unicode_V3), Surface_Refusal.None)
	testing.expect_value(t, registry_admit_surface(&reg, e_engine, "Analytical Engine", .Pharos_Unicode_V3), Surface_Refusal.None)
	testing.expect_value(t, registry_admit_surface(&reg, e_athens, "Αθήνα", .Pharos_Unicode_V3), Surface_Refusal.None)
	testing.expect_value(t, registry_admit_surface(&reg, e_moscow, "Москва", .Pharos_Unicode_V3), Surface_Refusal.None)
	testing.expect_value(t, registry_admit_surface(&reg, e_tokyo, "東京", .Pharos_Unicode_V3), Surface_Refusal.None)
	testing.expect_value(t, registry_admit_surface(&reg, e_long, "order of the silver twilight blade delta", .Pharos_Unicode_V3), Surface_Refusal.None)

	// Duplicate surface on same entity fails; alias cap & bad entity checked
	testing.expect_value(t, registry_admit_surface(&reg, e_cafe, "café", .Pharos_Unicode_V3), Surface_Refusal.Duplicate_Surface)
	testing.expect_value(t, registry_admit_surface(&reg, Entity_Slot(9999), "ghost", .Pharos_Unicode_V3), Surface_Refusal.Entity_Not_Found)

	arena := df2.pat_arena_init(); defer df2.pat_arena_destroy(&arena)
	gen, _, comp_ok := eyes_compile_or_reuse(&reg, .Pharos_Unicode_V3, nil, &arena, {}, nil, 1)
	testing.expect(t, comp_ok, "compile Pharos_Unicode_V3")
	defer generation_destroy(&gen)

	raw_doc := "In «Café—Lovelace’s Analytical\u00A0Engine» at ΑΘΉΝΑ, москва and 東京 met Order of the Silver Twilight Blade Delta."
	sc := eyes_scratch_init(); defer eyes_scratch_destroy(&sc)
	batch := evidence_batch_init(); defer evidence_batch_destroy(&batch)

	pol := DEFAULT_EYES_POLICY
	pol.mode = .Exact_Only
	eyes_scan_slice(&gen, transmute([]u8)raw_doc, 0, 1, pol, &sc, &batch)

	testing.expect_value(t, len(batch.records), 6)
	expected_slices := [6]string{
		"Café",
		"Analytical\u00A0Engine",
		"ΑΘΉΝΑ",
		"москва",
		"東京",
		"Order of the Silver Twilight Blade Delta",
	}
	for r, idx in batch.records {
		actual := raw_doc[r.raw_start:r.raw_end]
		testing.expect_value(t, actual, expected_slices[idx])
	}
}

// ── Gate E2: 256 KiB Whole vs Partitioned Bit-Exact Parity ───────────────────

@(test)
test_gate_e2_256kb_partition_vs_whole_parity :: proc(t: ^testing.T) {
	reg := registry_init(); defer registry_destroy(&reg)
	e_lorca := registry_add_entity(&reg, Entity_Handle{
		authority_ns = 1, scope_id = 0, entity_id = 2001, acl_mask = 1,
		kind = .Character, class_bit = 5,
	})
	e_beacon := registry_add_entity(&reg, Entity_Handle{
		authority_ns = 1, scope_id = 0, entity_id = 2002, acl_mask = 1,
		kind = .Location, class_bit = 6,
	})
	testing.expect_value(t, registry_admit_surface(&reg, e_lorca, "Captain Lorca", .Pharos_Unicode_V3), Surface_Refusal.None)
	testing.expect_value(t, registry_admit_surface(&reg, e_beacon, "harbor gate", .Pharos_Unicode_V3), Surface_Refusal.None)
	testing.expect_value(t, registry_add_approx_anchor(&reg, e_beacon, "harbor", .Pharos_Unicode_V3), Surface_Refusal.None)

	// Eye II rules:
	//   Rule 1: entity(class 5) .. Balanced_Skip(0..16) .. "reported" -> captures empty optional? No, capture target token + balanced skip
	//   Rule 2: entity(class 5) + cap(0, optional "signal"?) + "arrived" -> exercises empty captures!
	arena := df2.pat_arena_init(); defer df2.pat_arena_destroy(&arena)
	p_ent  := df2.pat_class(&arena, 5)
	p_skip := df2.pat_balanced_skip(&arena, 0, 12)
	p_rep  := df2.pat_literal(&arena, fnv1a_32_bytes(transmute([]u8)string("reported")))
	r1_items := [3]df2.Pat_Id{p_ent, df2.pat_capture(&arena, 0, p_skip), p_rep}
	r1_pat := df2.pat_seq(&arena, r1_items[:])

	p_sig := df2.pat_literal(&arena, fnv1a_32_bytes(transmute([]u8)string("signal")))
	p_arr := df2.pat_literal(&arena, fnv1a_32_bytes(transmute([]u8)string("arrived")))
	r2_items := [3]df2.Pat_Id{p_ent, df2.pat_capture(&arena, 0, df2.pat_optional(&arena, p_sig)), p_arr}
	r2_pat := df2.pat_seq(&arena, r2_items[:])

	rules := [2]df2.Rule{
		{id = 10, pattern = r1_pat},
		{id = 20, pattern = r2_pat},
	}
	scope_cfg := df2.Scope_Config{enabled = true, open_class = CLASS_SCOPE_OPEN, close_class = CLASS_SCOPE_CLOSE}

	gen, _, comp_ok := eyes_compile_or_reuse(&reg, .Pharos_Unicode_V3, rules[:], &arena, scope_cfg, nil, 7)
	testing.expect(t, comp_ok, "compile E2 generation")
	defer generation_destroy(&gen)

	// Build a ~270 KiB multi-byte UTF-8 document with repeated rich sentences + seam stress
	sb := strings.builder_make(0, 290_000); defer strings.builder_destroy(&sb)
	filler_idx := 0
	for strings.builder_len(sb) < 270_000 {
		switch filler_idx % 5 {
		case 0:
			strings.write_string(&sb, "At the café terrace, Captain Lorca (see bridge log [relay delta]) reported quiet seas near harbor gate.\n\n")
		case 1:
			strings.write_string(&sb, "An old scout approached harbur tower after midnight while lanterns flickered softly along stone walls.\n\n")
		case 2:
			strings.write_string(&sb, "In sector bravo, Captain Lorca arrived without delay under clear northern skies.\n\n")
		case 3:
			strings.write_string(&sb, "Engineers checked valves across deck three while gauges stayed steady throughout the evening watch.\n\n")
		case 4:
			strings.write_string(&sb, "Chronicles noted café records from Αθήνα concerning harbor gate patrols and signal relays.\n\n")
		}
		filler_idx += 1
	}
	doc_bytes := sb.buf[:]
	testing.expect(t, len(doc_bytes) >= 262_144, ">= 256 KiB")

	st := sub.source_table_init(); defer sub.source_table_destroy(&st)
	rev_id, _, put_ok := sub.source_put_revision(&st, 1, doc_bytes)
	testing.expect(t, put_ok, "put 256 KiB doc")

	sub_sc := sub.substrate_scratch_init(); defer sub.substrate_scratch_destroy(&sub_sc)
	struct_sub := sub.structural_substrate_init(); defer sub.structural_substrate_destroy(&struct_sub)
	testing.expect_value(t, sub.parse_structural_substrate(&st, rev_id, sub.DEFAULT_CHUNKER_CONFIG, &sub_sc, &struct_sub), sub.Resolve_Status.Ok)

	ps := sub.partition_set_init(); defer sub.partition_set_destroy(&ps)

	sc := eyes_scratch_init(); defer eyes_scratch_destroy(&sc)
	b_whole := evidence_batch_init(); defer evidence_batch_destroy(&b_whole)
	b_part  := evidence_batch_init(); defer evidence_batch_destroy(&b_part)

	pol := DEFAULT_EYES_POLICY
	pol.mode = .Compose
	pol.approx_radius = 1

	// Whole scan (force_partition_bytes > doc size)
	st_w := eyes_scan_document(&gen, &st, rev_id, pol, &sc, &b_whole, &struct_sub, nil, .Require_Current, false, 10_000_000)
	testing.expect_value(t, st_w, sub.Resolve_Status.Ok)
	testing.expect_value(t, b_whole.diag.partitions_scanned, u32(1))

	// Partitioned scan (core max = 65,536 B)
	st_p := eyes_scan_document(&gen, &st, rev_id, pol, &sc, &b_part, &struct_sub, &ps, .Require_Current, false, 65_536)
	testing.expect_value(t, st_p, sub.Resolve_Status.Ok)
	testing.expect(t, b_part.diag.partitions_scanned >= 4, "4+ partitions scanned across 256 KiB")

	testing.expect_value(t, b_part.diag.exact_hits_emitted, b_whole.diag.exact_hits_emitted)
	testing.expect_value(t, b_part.diag.struct_hits_emitted, b_whole.diag.struct_hits_emitted)
	testing.expect_value(t, b_part.diag.approx_hits_emitted, b_whole.diag.approx_hits_emitted)
	testing.expect_value(t, len(b_part.records), len(b_whole.records))
	testing.expect(t, b_part.diag.exact_hits_emitted > 0 && b_part.diag.struct_hits_emitted > 0 && b_part.diag.approx_hits_emitted > 0, "all 3 eyes active")

	cs_whole := evidence_batch_checksum(&b_whole)
	cs_part  := evidence_batch_checksum(&b_part)
	testing.expect_value(t, cs_part, cs_whole)
}

// ── Gate E3: PH-02 S14, Pre-Exposure ACL, Tied Approx, Zero Allocs ───────────

Counting_State :: struct {
	backing:    mem.Allocator,
	allocs:     u64,
	reallocs:   u64,
	alloc_bytes: u64,
}

counting_alloc_proc :: proc(
	allocator_data: rawptr,
	mode:           mem.Allocator_Mode,
	size:           int,
	alignment:      int,
	old_memory:     rawptr,
	old_size:       int,
	location := #caller_location,
) -> ([]byte, mem.Allocator_Error) {
	st := (^Counting_State)(allocator_data)
	switch mode {
	case .Alloc, .Alloc_Non_Zeroed:
		st.allocs += 1
		st.alloc_bytes += u64(size)
	case .Resize, .Resize_Non_Zeroed:
		st.reallocs += 1
		st.alloc_bytes += u64(size)
	case .Free, .Free_All, .Query_Features, .Query_Info:
	}
	return st.backing.procedure(st.backing.data, mode, size, alignment, old_memory, old_size, location)
}

@(test)
test_gate_e3_s14_acl_tied_approx_and_zero_steady_state_allocs :: proc(t: ^testing.T) {
	reg := registry_init(); defer registry_destroy(&reg)

	// S14: Quarantined longer phrase vs non-quarantined prefix
	e_ann_smith := registry_add_entity(&reg, Entity_Handle{authority_ns = 1, scope_id = 0, entity_id = 1, acl_mask = 0x1, kind = .Character, quarantined = true})
	e_ann       := registry_add_entity(&reg, Entity_Handle{authority_ns = 1, scope_id = 0, entity_id = 2, acl_mask = 0x1, kind = .Character, quarantined = false})

	// Pre-exposure ACL test: "secret ward" is ACL bit 0x2, "ward" is ACL bit 0x1 & scope 10
	e_secret_ward := registry_add_entity(&reg, Entity_Handle{authority_ns = 1, scope_id = 0, entity_id = 3, acl_mask = 0x2, kind = .Location})
	e_ward_s10    := registry_add_entity(&reg, Entity_Handle{authority_ns = 1, scope_id = 10, entity_id = 4, acl_mask = 0x1, kind = .Location, class_bit = 4})

	// Tied fuzzy winners in Eye III: harbor (ns=2,id=20), harbar (ns=1,id=10), harber (ns=1,id=30)
	e_harbor := registry_add_entity(&reg, Entity_Handle{authority_ns = 2, scope_id = 0, entity_id = 20, acl_mask = 0x1, kind = .Location})
	e_harbar := registry_add_entity(&reg, Entity_Handle{authority_ns = 1, scope_id = 0, entity_id = 10, acl_mask = 0x1, kind = .Location})
	e_harber := registry_add_entity(&reg, Entity_Handle{authority_ns = 1, scope_id = 0, entity_id = 30, acl_mask = 0x1, kind = .Location})
	// Unauthorized harbor variant must NOT appear in ties
	e_harbir_sec := registry_add_entity(&reg, Entity_Handle{authority_ns = 1, scope_id = 0, entity_id = 99, acl_mask = 0x4, kind = .Location})

	testing.expect_value(t, registry_admit_surface(&reg, e_ann_smith, "ann smith", .Alex_Surface_V1), Surface_Refusal.None)
	testing.expect_value(t, registry_admit_surface(&reg, e_ann, "ann", .Alex_Surface_V1), Surface_Refusal.None)
	testing.expect_value(t, registry_admit_surface(&reg, e_secret_ward, "secret ward", .Alex_Surface_V1), Surface_Refusal.None)
	testing.expect_value(t, registry_admit_surface(&reg, e_ward_s10, "ward", .Alex_Surface_V1), Surface_Refusal.None)

	testing.expect_value(t, registry_add_approx_anchor(&reg, e_ann, "ann", .Alex_Surface_V1), Surface_Refusal.None)
	testing.expect_value(t, registry_add_approx_anchor(&reg, e_harbor, "harbor", .Alex_Surface_V1), Surface_Refusal.None)
	testing.expect_value(t, registry_add_approx_anchor(&reg, e_harbar, "harbar", .Alex_Surface_V1), Surface_Refusal.None)
	testing.expect_value(t, registry_add_approx_anchor(&reg, e_harber, "harber", .Alex_Surface_V1), Surface_Refusal.None)
	testing.expect_value(t, registry_add_approx_anchor(&reg, e_harbir_sec, "harbur", .Alex_Surface_V1), Surface_Refusal.None)

	// Eye II rule over Multi-Token Bridge class_bit=4 ("ward")
	arena := df2.pat_arena_init(); defer df2.pat_arena_destroy(&arena)
	p_ward := df2.pat_class(&arena, 4)
	p_open := df2.pat_literal(&arena, fnv1a_32_bytes(transmute([]u8)string("opened")))
	seq_items := [2]df2.Pat_Id{p_ward, p_open}
	rules := [1]df2.Rule{{id = 77, pattern = df2.pat_seq(&arena, seq_items[:])}}

	gen, _, comp_ok := eyes_compile_or_reuse(&reg, .Alex_Surface_V1, rules[:], &arena, {}, nil, 3)
	testing.expect(t, comp_ok, "compile E3 generation")
	defer generation_destroy(&gen)

	sc := eyes_scratch_init(); defer eyes_scratch_destroy(&sc)
	batch := evidence_batch_init(); defer evidence_batch_destroy(&batch)

	pol := DEFAULT_EYES_POLICY
	pol.mode = .Compose
	pol.principal_acl = 0x1
	pol.scope_id = 10
	pol.legacy_alex_approx = true

	sample := "Ann Smith met Ann in the secret ward opened near harbur and supercalifragilisticexpialidociouslongtoken!"
	eyes_scan_slice(&gen, transmute([]u8)sample, 0, 1, pol, &sc, &batch)

	// Expected records:
	//  - Eye I: "Ann Smith" (.Quarantined, .Candidate), "Ann" (.Resolved_Unique, .Observation), "ward" (.Resolved_Unique, inside "secret ward" because "secret ward" filtered pre-exposure!)
	//  - Eye II: "ward opened" (.Structural_Hit)
	//  - Eye III: "harbur" (.Ambiguous_Tie, dist=1, handles sorted (1,0,10), (1,0,30), (2,0,20); unauthorized "harbur" acl=0x4 hidden!)
	//  - Oversized >32 scalar token increments diag.approx_oversized_skipped == 1!
	testing.expect_value(t, batch.diag.exact_hits_emitted, u32(3))
	testing.expect_value(t, batch.diag.struct_hits_emitted, u32(1))
	testing.expect_value(t, batch.diag.approx_hits_emitted, u32(1))
	testing.expect_value(t, batch.diag.approx_oversized_skipped, u32(1))

	testing.expect_value(t, batch.records[0].disposition, Match_Disposition.Quarantined)
	testing.expect_value(t, batch.records[0].tier, Evidence_Tier.Candidate)
	testing.expect_value(t, sample[batch.records[0].raw_start:batch.records[0].raw_end], "Ann Smith")

	testing.expect_value(t, batch.records[1].disposition, Match_Disposition.Resolved_Unique)
	testing.expect_value(t, batch.records[1].tier, Evidence_Tier.Observation)
	testing.expect_value(t, sample[batch.records[1].raw_start:batch.records[1].raw_end], "Ann")

	testing.expect_value(t, batch.records[2].disposition, Match_Disposition.Resolved_Unique)
	testing.expect_value(t, sample[batch.records[2].raw_start:batch.records[2].raw_end], "ward")

	testing.expect_value(t, batch.records[3].engine, Engine_Kind.Structural_Spanner)
	testing.expect_value(t, sample[batch.records[3].raw_start:batch.records[3].raw_end], "ward opened")

	r_fuzz := batch.records[4]
	testing.expect_value(t, r_fuzz.engine, Engine_Kind.Approx_Osa)
	testing.expect_value(t, r_fuzz.tier, Evidence_Tier.Candidate)
	testing.expect_value(t, r_fuzz.disposition, Match_Disposition.Ambiguous_Tie)
	testing.expect_value(t, r_fuzz.edit_distance, u8(1))
	testing.expect_value(t, r_fuzz.handles_len, u16(3))
	fh := batch.handle_pool[r_fuzz.handles_off : r_fuzz.handles_off + u32(r_fuzz.handles_len)]
	testing.expect_value(t, fh[0].entity_id, u64(10))
	testing.expect_value(t, fh[1].entity_id, u64(30))
	testing.expect_value(t, fh[2].entity_id, u64(20))

	// Scope isolation check: principal querying scope_id=20 MUST NOT see e_ward_s10 (scope_id=10)!
	pol_s20 := pol
	pol_s20.scope_id = 20
	eyes_scan_slice(&gen, transmute([]u8)sample, 0, 1, pol_s20, &sc, &batch)
	testing.expect_value(t, batch.diag.exact_hits_emitted, u32(2)) // only Ann Smith & Ann; ward_s10 hidden!
	testing.expect_value(t, batch.diag.struct_hits_emitted, u32(0)) // Eye II does not fire without ward class_bit!

	// Legacy alex_profile unit assertions
	testing.expect_value(t, admit_legacy_alex("a", "b").status, Legacy_Approx_Status.Rejected)
	testing.expect_value(t, admit_legacy_alex("xharbor", "harbor").status, Legacy_Approx_Status.Rejected)
	testing.expect_value(t, admit_legacy_alex("harbur", "harbor").status, Legacy_Approx_Status.Approximate)
	testing.expect_value(t, admit_legacy_alex("thirtythreecharslongidentifierwordx", "harbor").status, Legacy_Approx_Status.Unsupported)

	// Zero steady-state allocations over 10 unseen 64 KiB .Compose scans + Stale/Withdrawn propagation
	doc_64k := strings.repeat("Ann visited ward opened near harbur while winds blew softly. ", 1050)
	defer delete(doc_64k)

	st := sub.source_table_init(); defer sub.source_table_destroy(&st)
	r_old, _, _ := sub.source_put_revision(&st, 1, transmute([]u8)doc_64k)
	r_cur, _, _ := sub.source_put_revision(&st, 1, transmute([]u8)doc_64k)

	// Explicit Stale refusal check
	testing.expect_value(t, eyes_scan_document(&gen, &st, r_old, pol, &sc, &batch, nil, nil, .Require_Current), sub.Resolve_Status.Stale)
	testing.expect_value(t, batch.diag.source_status, sub.Resolve_Status.Stale)

	// Warmup 1 scan BEFORE counting allocations
	testing.expect_value(t, eyes_scan_document(&gen, &st, r_cur, pol, &sc, &batch, nil, nil, .Require_Current), sub.Resolve_Status.Ok)

	cstate := Counting_State{backing = context.allocator}
	old_alloc := context.allocator
	context.allocator = mem.Allocator{procedure = counting_alloc_proc, data = &cstate}
	for iter in 0 ..< 10 {
		_ = iter
		res := eyes_scan_document(&gen, &st, r_cur, pol, &sc, &batch, nil, nil, .Require_Current)
		testing.expect_value(t, res, sub.Resolve_Status.Ok)
	}
	context.allocator = old_alloc
	testing.expect_value(t, cstate.allocs, u64(0))
	testing.expect_value(t, cstate.reallocs, u64(0))

	// Withdrawn check
	sub.source_withdraw_revision(&st, r_cur)
	testing.expect_value(t, eyes_scan_document(&gen, &st, r_cur, pol, &sc, &batch, nil, nil, .Allow_Historical), sub.Resolve_Status.Withdrawn)
}

// ── Gate E4: Component Digest Reuse & Per-Organ Explicit Budgets ─────────────

@(test)
test_gate_e4_component_digest_reuse_and_budgets :: proc(t: ^testing.T) {
	reg := registry_init(); defer registry_destroy(&reg)
	e0 := registry_add_entity(&reg, Entity_Handle{authority_ns = 1, entity_id = 1, acl_mask = 0x1, kind = .Character, class_bit = 2})
	testing.expect_value(t, registry_admit_surface(&reg, e0, "elara", .Alex_Surface_V1), Surface_Refusal.None)
	testing.expect_value(t, registry_add_approx_anchor(&reg, e0, "elara", .Alex_Surface_V1), Surface_Refusal.None)

	arena := df2.pat_arena_init(); defer df2.pat_arena_destroy(&arena)
	p_ent := df2.pat_class(&arena, 2)
	p_saw := df2.pat_literal(&arena, fnv1a_32_bytes(transmute([]u8)string("saw")))
	s1 := [2]df2.Pat_Id{p_ent, p_saw}
	rules1 := [1]df2.Rule{{id = 1, pattern = df2.pat_seq(&arena, s1[:])}}

	gen0, st0, ok0 := eyes_compile_or_reuse(&reg, .Alex_Surface_V1, rules1[:], &arena, {}, nil, 1)
	testing.expect(t, ok0, "gen0 compiled")
	testing.expect(t, !st0.reused_eye1 && !st0.reused_eye2 && !st0.reused_eye3, "cold compile reuses nothing")

	// 1. Metadata edit -> ALL 3 ORGANS REUSED
	registry_update_entity_metadata(&reg, e0, Entity_Handle{authority_ns = 1, entity_id = 1, acl_mask = 0x3, kind = .Character, quarantined = true, class_bit = 2})
	gen1, st1, ok1 := eyes_compile_or_reuse(&reg, .Alex_Surface_V1, rules1[:], &arena, {}, &gen0, 2)
	generation_destroy(&gen0)
	testing.expect(t, ok1, "gen1 compiled")
	testing.expect(t, st1.reused_eye1 && st1.reused_eye2 && st1.reused_eye3, "metadata edit reuses Eye I, II, III")
	testing.expect(t, gen1.authority_digest != [32]u8{}, "auth digest present")

	// 2. Eye II rule edit -> Eye I & III REUSED, Eye II recompiled
	p_ran := df2.pat_literal(&arena, fnv1a_32_bytes(transmute([]u8)string("ran")))
	s2 := [2]df2.Pat_Id{p_ent, p_ran}
	rules2 := [2]df2.Rule{
		rules1[0],
		{id = 2, pattern = df2.pat_seq(&arena, s2[:])},
	}
	gen2, st2, ok2 := eyes_compile_or_reuse(&reg, .Alex_Surface_V1, rules2[:], &arena, {}, &gen1, 3)
	generation_destroy(&gen1)
	testing.expect(t, ok2, "gen2 compiled")
	testing.expect(t, st2.reused_eye1 && !st2.reused_eye2 && st2.reused_eye3, "rule edit rebuilds only Eye II")

	// 3. Lexicon edit -> Eye II & III REUSED, Eye I recompiled
	testing.expect_value(t, registry_admit_surface(&reg, e0, "captain elara", .Alex_Surface_V1), Surface_Refusal.None)
	gen3, st3, ok3 := eyes_compile_or_reuse(&reg, .Alex_Surface_V1, rules2[:], &arena, {}, &gen2, 4)
	generation_destroy(&gen2)
	testing.expect(t, ok3, "gen3 compiled")
	testing.expect(t, !st3.reused_eye1 && st3.reused_eye2 && st3.reused_eye3, "lexicon edit rebuilds only Eye I")

	// 4. Approx anchor edit -> Eye I & II REUSED, Eye III recompiled
	testing.expect_value(t, registry_add_approx_anchor(&reg, e0, "vanguard", .Alex_Surface_V1), Surface_Refusal.None)
	gen4, st4, ok4 := eyes_compile_or_reuse(&reg, .Alex_Surface_V1, rules2[:], &arena, {}, &gen3, 5)
	generation_destroy(&gen3)
	testing.expect(t, ok4, "gen4 compiled")
	testing.expect(t, st4.reused_eye1 && st4.reused_eye2 && !st4.reused_eye3, "approx edit rebuilds only Eye III")
	defer generation_destroy(&gen4)

	// Unquarantine for clean budget tests on another entity
	e1 := registry_add_entity(&reg, Entity_Handle{authority_ns = 1, entity_id = 2, acl_mask = 0x1, kind = .Location, class_bit = 2})
	testing.expect_value(t, registry_admit_surface(&reg, e1, "citadel", .Alex_Surface_V1), Surface_Refusal.None)
	gen_b, _, ok_b := eyes_compile_or_reuse(&reg, .Alex_Surface_V1, rules2[:], &arena, {}, nil, 6)
	testing.expect(t, ok_b, "budget gen compiled")
	defer generation_destroy(&gen_b)

	sc := eyes_scratch_init(); defer eyes_scratch_destroy(&sc)
	batch := evidence_batch_init(); defer evidence_batch_destroy(&batch)
	txt := "citadel saw citadel saw elera vangaard elera vangaard citadel saw"

	// Exact budget exhaustion
	p := DEFAULT_EYES_POLICY; p.max_exact_matches = 1
	eyes_scan_slice(&gen_b, transmute([]u8)txt, 0, 1, p, &sc, &batch)
	testing.expect_value(t, batch.diag.status, Batch_Status_Kind.Incomplete)
	testing.expect_value(t, batch.diag.reason, Batch_Limit_Reason.Exact_Budget)

	// Struct matches exhaustion
	p = DEFAULT_EYES_POLICY; p.max_struct_matches = 1
	eyes_scan_slice(&gen_b, transmute([]u8)txt, 0, 1, p, &sc, &batch)
	testing.expect_value(t, batch.diag.status, Batch_Status_Kind.Incomplete)
	testing.expect_value(t, batch.diag.reason, Batch_Limit_Reason.Struct_Matches)

	// Struct work exhaustion
	p = DEFAULT_EYES_POLICY; p.max_struct_work = 1
	eyes_scan_slice(&gen_b, transmute([]u8)txt, 0, 1, p, &sc, &batch)
	testing.expect_value(t, batch.diag.status, Batch_Status_Kind.Incomplete)
	testing.expect_value(t, batch.diag.reason, Batch_Limit_Reason.Struct_Work)

	// Approx queries exhaustion
	p = DEFAULT_EYES_POLICY; p.max_approx_queries = 1
	eyes_scan_slice(&gen_b, transmute([]u8)txt, 0, 1, p, &sc, &batch)
	testing.expect_value(t, batch.diag.status, Batch_Status_Kind.Incomplete)
	testing.expect_value(t, batch.diag.reason, Batch_Limit_Reason.Approx_Queries)

	// Approx results exhaustion
	p = DEFAULT_EYES_POLICY; p.max_approx_results = 1
	eyes_scan_slice(&gen_b, transmute([]u8)txt, 0, 1, p, &sc, &batch)
	testing.expect_value(t, batch.diag.status, Batch_Status_Kind.Incomplete)
	testing.expect_value(t, batch.diag.reason, Batch_Limit_Reason.Approx_Results)

	// Total evidence exhaustion
	p = DEFAULT_EYES_POLICY; p.max_total_evidence = 2
	eyes_scan_slice(&gen_b, transmute([]u8)txt, 0, 1, p, &sc, &batch)
	testing.expect_value(t, batch.diag.status, Batch_Status_Kind.Incomplete)
	testing.expect_value(t, batch.diag.reason, Batch_Limit_Reason.Total_Evidence)
}
