package pharos_ingest

import "core:fmt"
import "core:slice"
import "core:strings"
import "core:sync"
import kt  "../../kitsune-trace/src"
import sub "../../pharos-substrate/src"
import eye "../../pharos-eyes/src"
import grp "../../pharos-graph/src"
import df2 "../../dragonfly-spanner/src"

REGISTRY_PART_ID :: u32(0)

@(private)
part_root_stable_id :: #force_inline proc "contextless" (part_id: u32) -> u64 {
	return u64(0x8000_0000_0000_0000) | u64(part_id)
}

@(private)
entity_node_stable_id :: #force_inline proc "contextless" (entity_id: u64) -> u64 {
	return u64(0x4000_0000_0000_0000) | (entity_id & u64(0x3FFF_FFFF_FFFF_FFFF))
}

@(private)
export_def_stable_id :: proc(part_id: u32, export_name: string, tmp: ^[dynamic]u8) -> u64 {
	h := hash_norm_name(export_name, tmp)
	buf: [12]u8
	for s in 0 ..< 4 do buf[s] = u8(part_id >> u32(s * 8))
	for s in 0 ..< 8 do buf[4 + s] = u8(h >> u32(s * 8))
	d := fnv1a64_raw(14695981039346656037, buf[:])
	// Preserve high bit 0x2000... namespace so it never collides with part_root or registry entities
	return u64(0x2000_0000_0000_0000) | (d & u64(0x1FFF_FFFF_FFFF_FFFF))
}

@(private)
clone_string_list :: proc(src: []string) -> [dynamic]string {
	out := make([dynamic]string, 0, len(src))
	for s in src {
		buf := make([]u8, len(s))
		copy(buf, s)
		append(&out, string(buf))
	}
	return out
}

@(private)
destroy_string_list :: proc(arr: ^[dynamic]string) {
	for s in arr^ {
		if len(s) > 0 do delete(s)
	}
	delete(arr^)
}

@(private)
part_state_destroy :: proc(ps: ^Partition_Input_State) {
	destroy_string_list(&ps.export_keys)
	destroy_string_list(&ps.ref_keys)
	delete(ps.outgoing_targets)
	if ps.has_substrate {
		sub.structural_substrate_destroy(&ps.struct_sub)
		sub.lens_result_destroy(&ps.lenses)
		sub.partition_set_destroy(&ps.parts)
	}
	ps^ = {}
}

// ── Coordinator Lifecycle ────────────────────────────────────────────────────

ingest_init :: proc(
	profile:   eye.Norm_Profile = .Pharos_Unicode_V3,
	rules:     []df2.Rule = nil,
	arena:     ^df2.Pattern_Arena = nil,
	scope_cfg: df2.Scope_Config = {},
	bedrock:   Bedrock_Provider = {},
) -> ^Ingest_Coordinator {
	c := new(Ingest_Coordinator)
	c.sources = sub.source_table_init()
	c.registry = eye.registry_init()
	c.profile = profile
	c.scope_cfg = scope_cfg
	c.bedrock = bedrock

	c.rule_arena = df2.pat_arena_init()
	if arena != nil && len(rules) > 0 {
		// Copy AST arena & rules cleanly so coordinator owns its rules
		append(&c.rule_arena.nodes, ..arena.nodes[:])
		append(&c.rule_arena.lists, ..arena.lists[:])
		append(&c.rules, ..rules)
	}

	c.part_states = make(map[u32]Partition_Input_State, 128)
	c.fingerprints = make(map[u32]Partition_Fingerprint, 128)
	c.deps = dep_index_init()
	c.ordered_parts = make([dynamic]u32, 0, 128)
	c.working_graph = grp.graph_init(1)
	c.ebr_slots[0].graph = grp.graph_init(1)
	c.ebr_slots[1].graph = grp.graph_init(1)
	c.ebr_slots[0].pending_parts = make([dynamic]u32, 0, 32)
	c.ebr_slots[1].pending_parts = make([dynamic]u32, 0, 32)
	c.pinned_history = make([dynamic]Coherent_Cohort_Pointer, 0, 64)
	c.retired_slots = make([dynamic]^Reader_Cohort_View, 0, 16)
	c.candidates = make(map[[32]u8]Stored_Candidate, 64)
	c.decisions = make([dynamic]Durable_Decision, 0, 32)

	c.prev_diff_nodes = make(map[u64]Diff_Snap_Node, 256)
	c.cur_diff_nodes = make(map[u64]Diff_Snap_Node, 256)
	c.prev_diff_edges = make(map[u64]Diff_Snap_Edge, 512)
	c.cur_diff_edges = make(map[u64]Diff_Snap_Edge, 512)
	c.prev_part_nodes = make(map[u32][dynamic]u64, 128)
	c.prev_part_edges = make(map[u32][dynamic]u64, 128)
	c.last_diff.entries = make([dynamic]Certified_Diff_Entry, 0, 128)

	c.plan = Invalidation_Plan{
		directly_changed = make([dynamic]u32, 0, 64),
		dirty_partitions = make([dynamic]u32, 0, 64),
		tiers            = make([dynamic]Change_Tier, 0, 64),
	}
	c.direct_t_digs = make([dynamic][32]u8, 0, 64)
	c.direct_blooms = make([dynamic][4]u64, 0, 64)
	c.dirty_set_tmp = make(map[u32]struct{}, 128)
	c.sub_scratch = sub.substrate_scratch_init()
	c.lens_dfa = sub.lens_automaton_init()
	c.eyes_scratch = eye.eyes_scratch_init()
	c.eyes_batch = eye.evidence_batch_init()
	c.prep_tmp = eye.prepared_source_init()

	c.proj_nodes = make([dynamic]grp.Partition_Input_Node, 0, 64)
	c.proj_edges = make([dynamic]grp.Partition_Input_Edge, 0, 128)
	c.proj_binds = make([dynamic]grp.Partition_Input_Binding, 0, 128)
	c.proj_ev_pool = make([dynamic]u32, 0, 128)
	c.proj_ev_lens = make([dynamic]int, 0, 128)
	c.proj_mentions = make([dynamic]sub.External_Mention, 0, 64)
	c.proj_cues = make([dynamic]sub.External_Cue, 0, 64)
	c.proj_str_buf = make([dynamic]u8, 0, 2048)
	c.norm_tmp_buf = make([dynamic]u8, 0, 256)
	c.proj_str_ranges = make([dynamic][2]int, 0, 128)

	// Compile initial generation (epoch 1)
	gen, _, ok := eye.eyes_compile_or_reuse(&c.registry, c.profile, c.rules[:], &c.rule_arena, c.scope_cfg, nil, 1)
	if ok {
		c.eyes_gen = gen
		c.has_eyes_gen = true
		c.eyes_gen_id = 1
	}
	c.permission_epoch = 1
	c.cohort_seq = 0
	return c
}

ingest_destroy :: proc(c: ^Ingest_Coordinator) {
	if c == nil do return

	for _, &ps in c.part_states {
		part_state_destroy(&ps)
	}
	delete(c.part_states)
	for _, &fp in c.fingerprints {
		kt.footprint_destroy(&fp.footprint)
	}
	delete(c.fingerprints)
	dep_index_destroy(&c.deps)
	delete(c.ordered_parts)

	grp.graph_destroy(&c.working_graph)
	grp.graph_destroy(&c.ebr_slots[0].graph)
	grp.graph_destroy(&c.ebr_slots[1].graph)
	delete(c.ebr_slots[0].pending_parts)
	delete(c.ebr_slots[1].pending_parts)
	delete(c.pinned_history)
	for rs in c.retired_slots {
		grp.graph_destroy(&rs.graph)
		delete(rs.pending_parts)
		free(rs)
	}
	delete(c.retired_slots)

	delete(c.candidates)
	delete(c.decisions)

	delete(c.prev_diff_nodes)
	delete(c.cur_diff_nodes)
	delete(c.prev_diff_edges)
	delete(c.cur_diff_edges)
	for _, arr in c.prev_part_nodes do delete(arr)
	delete(c.prev_part_nodes)
	for _, arr in c.prev_part_edges do delete(arr)
	delete(c.prev_part_edges)
	delete(c.last_diff.entries)

	delete(c.plan.directly_changed)
	delete(c.plan.dirty_partitions)
	delete(c.plan.tiers)
	delete(c.direct_t_digs)
	delete(c.direct_blooms)
	delete(c.dirty_set_tmp)

	sub.substrate_scratch_destroy(&c.sub_scratch)
	sub.lens_automaton_destroy(&c.lens_dfa)
	eye.eyes_scratch_destroy(&c.eyes_scratch)
	eye.evidence_batch_destroy(&c.eyes_batch)
	eye.prepared_source_destroy(&c.prep_tmp)

	delete(c.proj_nodes)
	delete(c.proj_edges)
	delete(c.proj_binds)
	delete(c.proj_ev_pool)
	delete(c.proj_ev_lens)
	delete(c.proj_mentions)
	delete(c.proj_cues)
	delete(c.proj_str_buf)
	delete(c.norm_tmp_buf)
	delete(c.proj_str_ranges)

	if c.has_eyes_gen do eye.generation_destroy(&c.eyes_gen)
	eye.registry_destroy(&c.registry)
	df2.pat_arena_destroy(&c.rule_arena)
	delete(c.rules)
	sub.source_table_destroy(&c.sources)

	free(c)
}

// ── Shared Entity Partition Projection (owner_part = 0) ──────────────────────

@(private)
sync_registry_entities_to_graph :: proc(c: ^Ingest_Coordinator) {
	clear(&c.proj_nodes)
	clear(&c.proj_str_buf)
	clear(&c.proj_str_ranges)

	sb := strings.Builder{buf = c.proj_str_buf}
	for h in c.registry.entities {
		s0 := strings.builder_len(sb)
		fmt.sbprintf(&sb, "ent_%d", h.entity_id)
		s1 := strings.builder_len(sb)
		append(&c.proj_str_ranges, [2]int{s0, s1})
	}
	c.proj_str_buf = sb.buf

	for h, si in c.registry.entities {
		rng := c.proj_str_ranges[si]
		lbl := string(c.proj_str_buf[rng[0]:rng[1]])
		flags: u8 = grp.NODE_FLAG_QUARANTINED if h.quarantined else grp.NODE_FLAG_ACCEPTED
		append(&c.proj_nodes, grp.Partition_Input_Node{
			stable_id = entity_node_stable_id(h.entity_id),
			acl_mask  = h.acl_mask,
			name      = lbl,
			qualified = lbl,
			kind      = u16(h.kind),
			domain    = .Narrative,
			flags     = flags,
		})
	}
	grp.pharos_replace_partition(&c.working_graph, REGISTRY_PART_ID, c.proj_nodes[:], nil, nil)
}

// ── Single Partition Incremental Recompute & Projection ──────────────────────

@(private)
project_partition_to_graph :: proc(c: ^Ingest_Coordinator, pid: u32, is_whitespace_only: bool) {
	ps, ok := &c.part_states[pid]
	if !ok do return

	rev, rev_ok := sub.source_get_revision(&c.sources, ps.rev_id)
	if !rev_ok do return

	// 1. Substrate: structural convergence (or whitespace refresh) + Core/Halo partition
	if !ps.has_substrate {
		ps.struct_sub = sub.structural_substrate_init()
		ps.lenses = sub.lens_result_init()
		ps.parts = sub.partition_set_init()
		ps.has_substrate = true
		_ = sub.parse_structural_substrate(&c.sources, ps.rev_id, sub.DEFAULT_CHUNKER_CONFIG, &c.sub_scratch, &ps.struct_sub)
	} else if !is_whitespace_only && ps.has_edit_hint {
		next_sub := sub.structural_substrate_init()
		_, pref, suff := sub.local_edit_converge(
			&c.sources, &ps.struct_sub, ps.rev_id,
			ps.edit_start, ps.edit_old_end, ps.edit_new_len,
			sub.DEFAULT_CHUNKER_CONFIG, &c.sub_scratch, &next_sub,
		)
		sub.structural_substrate_destroy(&ps.struct_sub)
		ps.struct_sub = next_sub
		c.last_stats.reused_prefix_sentences += pref
		c.last_stats.reused_suffix_sentences += suff
	} else {
		_ = sub.parse_structural_substrate(&c.sources, ps.rev_id, sub.DEFAULT_CHUNKER_CONFIG, &c.sub_scratch, &ps.struct_sub)
	}
	ps.has_edit_hint = false

	if rev.byte_len > sub.DEFAULT_CORE_MAX_BYTES {
		_ = sub.partition_document_core_halo(&c.sources, ps.rev_id, &ps.struct_sub, sub.DEFAULT_PARTITION_CONFIG, &ps.parts)
	} else {
		sub.partition_set_clear(&ps.parts)
	}

	// 2. Pharos-Eyes Three-Eyes Scan
	pol := eye.DEFAULT_EYES_POLICY
	pol.mode = .Compose
	pol.scope_id = ps.scope_id
	pol.principal_acl = max(u64) // Capture full entity/edge ACLs onto graph; query ACL enforces visibility
	pol.approx_radius = 1

	ps_opt := &ps.parts if len(ps.parts.partitions) > 0 else nil
	_ = eye.eyes_scan_document(&c.eyes_gen, &c.sources, ps.rev_id, pol, &c.eyes_scratch, &c.eyes_batch, &ps.struct_sub, ps_opt, .Require_Current, false)

	// Bridge Eye hits into 8-Lens Chunker
	clear(&c.proj_mentions)
	clear(&c.proj_cues)
	for r in c.eyes_batch.records {
		if r.engine == .Structural_Spanner {
			append(&c.proj_cues, sub.External_Cue{
				cue_id     = r.rule_or_pat_id,
				kind       = .Relation_Cue,
				start_byte = r.raw_start,
				end_byte   = r.raw_end,
			})
		} else if r.handles_len > 0 {
			h0 := c.eyes_batch.handle_pool[r.handles_off]
			append(&c.proj_mentions, sub.External_Mention{
				mention_id = h0.entity_id,
				norm_hash  = h0.entity_id,
				start_byte = r.raw_start,
				end_byte   = r.raw_end,
			})
		}
	}
	_ = sub.build_lens_chunks(
		&c.lens_dfa, &c.sources, &ps.struct_sub,
		c.proj_mentions[:], c.proj_cues[:], nil, nil,
		sub.DEFAULT_LENS_CONFIG, &c.sub_scratch, &ps.lenses,
	)

	// Update had_zero_hits flag inside fingerprint
	if fp, fpok := &c.fingerprints[pid]; fpok {
		fp.had_zero_hits = (c.eyes_batch.diag.exact_hits_emitted == 0 &&
		                    c.eyes_batch.diag.struct_hits_emitted == 0 &&
		                    c.eyes_batch.diag.approx_hits_emitted == 0 &&
		                    len(ps.export_keys) == 0 && len(ps.ref_keys) == 0)
	}

	// 3. Project to Pharos-Graph Partition (preserving stable_id & snippet-free Evidence_Bindings)
	clear(&c.proj_nodes)
	clear(&c.proj_edges)
	clear(&c.proj_binds)
	clear(&c.proj_ev_pool)
	clear(&c.proj_ev_lens)
	clear(&c.proj_str_buf)
	clear(&c.proj_str_ranges)

	add_tmp_str :: proc(sb: ^strings.Builder, ranges: ^[dynamic][2]int, fmt_str: string, arg: u32) -> int {
		s0 := strings.builder_len(sb^)
		fmt.sbprintf(sb, fmt_str, arg)
		s1 := strings.builder_len(sb^)
		idx := len(ranges^)
		append(ranges, [2]int{s0, s1})
		return idx
	}

	sb := strings.Builder{buf = c.proj_str_buf}
	p_name_i := add_tmp_str(&sb, &c.proj_str_ranges, "part_%d", pid)
	p_qual_i := add_tmp_str(&sb, &c.proj_str_ranges, "part::%d", pid)
	c.proj_str_buf = sb.buf

	// Root partition node binding
	append(&c.proj_binds, grp.Partition_Input_Binding{
		binding_id = c.next_ev_id + 1,
		handle     = sub.Text_Handle{rev_id = ps.rev_id, start_byte = 0, end_byte = rev.byte_len},
		confidence = 1.0,
		role       = .Provenance,
	})
	c.next_ev_id += 1

	root_ev_off := len(c.proj_ev_pool)
	append(&c.proj_ev_pool, u32(0))
	root_sid := part_root_stable_id(pid)
	append(&c.proj_nodes, grp.Partition_Input_Node{
		stable_id  = root_sid,
		acl_mask   = ps.acl_mask,
		kind       = 1,
		domain     = ps.domain,
		flags      = grp.NODE_FLAG_ACCEPTED,
		ev_indices = c.proj_ev_pool[root_ev_off : root_ev_off + 1],
	})

	// Exported symbol/entity nodes owned by this partition
	for exp_name in ps.export_keys {
		def_sid := export_def_stable_id(pid, exp_name, &c.norm_tmp_buf)
		append(&c.proj_nodes, grp.Partition_Input_Node{
			stable_id  = def_sid,
			acl_mask   = ps.acl_mask,
			name       = exp_name,
			qualified  = exp_name,
			kind       = 2,
			domain     = ps.domain,
			flags      = grp.NODE_FLAG_ACCEPTED,
			ev_indices = c.proj_ev_pool[root_ev_off : root_ev_off + 1],
		})
		append(&c.proj_edges, grp.Partition_Input_Edge{
			src_stable_id = root_sid,
			dst_stable_id = def_sid,
			acl_mask      = ps.acl_mask,
			kind          = 1,
			certainty     = .Compiler_Resolved,
			flags         = grp.EDGE_FLAG_ACCEPTED,
		})
		append(&c.proj_ev_lens, 0)
	}

	// Patch string views on root node cleanly after proj_str_buf finalized
	c.proj_nodes[0].name      = string(c.proj_str_buf[c.proj_str_ranges[p_name_i][0]:c.proj_str_ranges[p_name_i][1]])
	c.proj_nodes[0].qualified = string(c.proj_str_buf[c.proj_str_ranges[p_qual_i][0]:c.proj_str_ranges[p_qual_i][1]])

	// Note: edge ev indices start AFTER root_ev_off slot inside proj_ev_pool!
	edge_ev_start := len(c.proj_ev_pool)

	// Explicit positive call targets
	for tgt_pid in ps.outgoing_targets {
		if tgt_st, tok := c.part_states[tgt_pid]; tok {
			b_i := u32(len(c.proj_binds))
			c.next_ev_id += 1
			append(&c.proj_binds, grp.Partition_Input_Binding{
				binding_id = c.next_ev_id,
				handle     = sub.Text_Handle{rev_id = ps.rev_id, start_byte = 0, end_byte = min(u32(16), rev.byte_len)},
				confidence = 1.0,
				role       = .Call_Site,
			})
			append(&c.proj_ev_pool, b_i)
			append(&c.proj_ev_lens, 1)
			append(&c.proj_edges, grp.Partition_Input_Edge{
				src_stable_id = root_sid,
				dst_stable_id = part_root_stable_id(tgt_pid),
				acl_mask      = ps.acl_mask & tgt_st.acl_mask,
				kind          = 2,
				certainty     = .Compiler_Resolved,
				flags         = grp.EDGE_FLAG_ACCEPTED,
			})
		}
	}

	// Resolved vs Competing reference resolution (upgrades/downgrades deterministically!)
	for rname in ps.ref_keys {
		nh := hash_norm_name(rname, &c.norm_tmp_buf)
		owners, has_own := c.deps.export_def_owners[nh]
		if !has_own || len(owners) == 0 do continue

		is_unique := len(owners) == 1
		for owner_pid in owners {
			ost, ook := c.part_states[owner_pid]
			if !ook do continue
			def_sid := export_def_stable_id(owner_pid, rname, &c.norm_tmp_buf)
			b_i := u32(len(c.proj_binds))
			c.next_ev_id += 1
			append(&c.proj_binds, grp.Partition_Input_Binding{
				binding_id = c.next_ev_id,
				handle     = sub.Text_Handle{rev_id = ps.rev_id, start_byte = 0, end_byte = min(u32(32), rev.byte_len)},
				confidence = 1.0 if is_unique else 0.5,
				role       = .Reference,
			})
			append(&c.proj_ev_pool, b_i)
			append(&c.proj_ev_lens, 1)
			append(&c.proj_edges, grp.Partition_Input_Edge{
				src_stable_id = root_sid,
				dst_stable_id = def_sid,
				acl_mask      = ps.acl_mask & ost.acl_mask,
				kind          = 3,
				certainty     = .Compiler_Resolved if is_unique else .Candidate,
				flags         = grp.EDGE_FLAG_ACCEPTED if is_unique else grp.EDGE_FLAG_CANDIDATE,
			})
		}
	}

	// Eye I & Eye III entity recognition edges from this document (with exact raw UTF-8 span bindings!)
	for r in c.eyes_batch.records {
		if r.engine == .Structural_Spanner do continue
		if r.handles_len == 0 do continue
		is_unique := r.disposition == .Resolved_Unique && r.engine == .Exact_Aho
		handles := c.eyes_batch.handle_pool[r.handles_off : r.handles_off + u32(r.handles_len)]
		for h in handles {
			b_i := u32(len(c.proj_binds))
			c.next_ev_id += 1
			append(&c.proj_binds, grp.Partition_Input_Binding{
				binding_id = c.next_ev_id,
				handle     = sub.Text_Handle{rev_id = ps.rev_id, start_byte = r.raw_start, end_byte = r.raw_end},
				confidence = 1.0 if is_unique else 0.75,
				role       = .Mention if r.engine == .Exact_Aho else .Cue_Span,
			})
			append(&c.proj_ev_pool, b_i)
			append(&c.proj_ev_lens, 1)
			append(&c.proj_edges, grp.Partition_Input_Edge{
				src_stable_id = root_sid,
				dst_stable_id = entity_node_stable_id(h.entity_id),
				acl_mask      = ps.acl_mask & h.acl_mask,
				kind          = 4,
				certainty     = .Compiler_Resolved if is_unique else .Candidate,
				flags         = grp.EDGE_FLAG_ACCEPTED if is_unique else grp.EDGE_FLAG_CANDIDATE,
			})
		}
	}

	// Attach ev_indices slices to proj_edges (starting from edge_ev_start!)
	ev_cur := edge_ev_start
	for &pe, ei in c.proj_edges {
		cnt := c.proj_ev_lens[ei]
		if cnt > 0 {
			pe.ev_indices = c.proj_ev_pool[ev_cur : ev_cur + cnt]
			ev_cur += cnt
		}
	}

	grp.pharos_replace_partition(&c.working_graph, pid, c.proj_nodes[:], c.proj_edges[:], c.proj_binds[:])
}

// ── Public Reactive Entry Point ──────────────────────────────────────────────

ingest_apply_mutations :: proc(
	c:            ^Ingest_Coordinator,
	src_muts:     []Source_Mutation = nil,
	alias_muts:   []Alias_Mutation = nil,
	entity_muts:  []Entity_Mutation = nil,
	env_changed:  bool = false,
	perm_bump:    bool = false,
	proposals:    []External_Proposal = nil,
	decisions:    []Durable_Decision = nil,
	fault:        Publication_Fault = .None,
	published_ms: u64 = 0,
) -> (plan_copy: Invalidation_Plan, err: Pipeline_State_Error) {
	sync.mutex_guard(&c.ebr_write_lock)

	c.last_stats = {}
	compute_invalidation_plan(c, src_muts, alias_muts, entity_muts, env_changed)

	has_work := len(c.plan.dirty_partitions) > 0 || len(alias_muts) > 0 || len(entity_muts) > 0 ||
	            env_changed || perm_bump || len(proposals) > 0 || len(decisions) > 0
	if !has_work && fault == .None {
		c.last_stats.noop_partitions = c.plan.noop_skipped
		c.last_stats.untouched_partitions = u32(len(c.part_states))
		return c.plan, .Ok
	}

	// Save prior cohort pointer cleanly; if staged fault occurs BEFORE EBR swap, restore working_graph!
	rollback_if_needed :: proc(c: ^Ingest_Coordinator, status: Pipeline_State_Error) {
		if status != .Fault_Aborted && status != .Manifest_Corrupted do return
		cur_slot := sync.atomic_load(&c.active_ebr_slot)
		grp.graph_destroy(&c.working_graph)
		c.working_graph = graph_clone(&c.ebr_slots[cur_slot].graph)
		c.ebr_slots[0].needs_full_sync = true
		c.ebr_slots[1].needs_full_sync = true
		clear(&c.ebr_slots[0].pending_parts)
		clear(&c.ebr_slots[1].pending_parts)
	}

	// 1. Update Authority_Registry if entities/aliases mutated
	lex_dirty := false
	for em in entity_muts {
		slot := eye.registry_add_entity(&c.registry, em.handle)
		if len(em.canonical_name) > 0 {
			_ = eye.registry_admit_surface(&c.registry, slot, em.canonical_name, c.profile)
			if em.add_approx {
				_ = eye.registry_add_approx_anchor(&c.registry, slot, em.canonical_name, c.profile)
			}
		}
		for al in em.aliases {
			_ = eye.registry_admit_surface(&c.registry, slot, al, c.profile)
			if em.add_approx {
				_ = eye.registry_add_approx_anchor(&c.registry, slot, al, c.profile)
			}
		}
		lex_dirty = true
	}
	for am in alias_muts {
		_ = eye.registry_admit_surface(&c.registry, am.slot, am.surface, c.profile)
		if am.add_approx {
			_ = eye.registry_add_approx_anchor(&c.registry, am.slot, am.surface, c.profile)
		}
		lex_dirty = true
	}
	if lex_dirty || env_changed || perm_bump {
		c.eyes_gen_id += 1
		if perm_bump do c.permission_epoch += 1
		prev_ptr := &c.eyes_gen if c.has_eyes_gen else nil
		next_gen, reuse_st, ok := eye.eyes_compile_or_reuse(&c.registry, c.profile, c.rules[:], &c.rule_arena, c.scope_cfg, prev_ptr, c.eyes_gen_id)
		if ok {
			if c.has_eyes_gen do eye.generation_destroy(&c.eyes_gen)
			c.eyes_gen = next_gen
			c.has_eyes_gen = true
			c.last_stats.eye1_reused = reuse_st.reused_eye1
			c.last_stats.eye2_reused = reuse_st.reused_eye2
			c.last_stats.eye3_reused = reuse_st.reused_eye3
		}
		if len(entity_muts) > 0 || env_changed || perm_bump {
			sync_registry_entities_to_graph(c)
		}
	}

	// 2. Commit new Source_Mutations cleanly into Source_Table, Fingerprints & Dependency_Index
	ws_map := make(map[u32]Change_Tier, max(8, len(c.plan.directly_changed)), context.temp_allocator)
	idx_map := make(map[u32]int, max(8, len(c.plan.directly_changed)), context.temp_allocator)
	for pid, i in c.plan.directly_changed {
		ws_map[pid] = c.plan.tiers[i]
		idx_map[pid] = i
	}

	for sm in src_muts {
		tier, is_direct := ws_map[sm.part_id]
		if !is_direct do continue // No_Op!

		rev_id, c_dig, put_ok := sub.source_put_revision(&c.sources, sm.source_id, sm.raw_bytes)
		if !put_ok do continue
		c.source_gen += 1
		c.substrate_gen += 1

		t_dig: [32]u8
		doc_bloom: [4]u64
		if d_i, ok_d := idx_map[sm.part_id]; ok_d && d_i < len(c.direct_t_digs) && d_i < len(c.direct_blooms) {
			t_dig = c.direct_t_digs[d_i]
			doc_bloom = c.direct_blooms[d_i]
		} else {
			eye.prepare_source(&c.prep_tmp, rev_id, 0, sm.raw_bytes, c.profile, nil)
			t_dig, doc_bloom = compute_tokens_digest_and_bloom(&c.prep_tmp, &c.proj_str_buf)
		}
		e_dig := compute_exports_digest(sm.export_names, sm.acl_mask, sm.scope_id, u8(sm.domain), &c.proj_str_buf)

		// Extract Footprint resource IDs (resource = source_id + call targets)
		fp_old, fp_exists := c.fingerprints[sm.part_id]
		if fp_exists do kt.footprint_destroy(&fp_old.footprint)

		ext_r := make([dynamic]u64, 0, len(sm.call_targets), context.temp_allocator)
		for tgt in sm.call_targets do append(&ext_r, u64(64 + tgt))
		w_mask := u64(1) << (u64(sm.part_id) & 63)
		new_fp := Partition_Fingerprint{
			part_id        = sm.part_id,
			rev_id         = rev_id,
			content_blake3 = c_dig,
			token_blake3   = t_dig,
			export_blake3  = e_dig,
			footprint      = kt.footprint_make(0, w_mask, ext_r[:], nil),
		}
		c.fingerprints[sm.part_id] = new_fp

		old_exports_slice: []string = nil
		ps, ps_exists := &c.part_states[sm.part_id]
		if !ps_exists {
			append(&c.ordered_parts, sm.part_id)
			slice.sort(c.ordered_parts[:])
			c.part_states[sm.part_id] = Partition_Input_State{
				part_id          = sm.part_id,
				source_id        = sm.source_id,
				rev_id           = rev_id,
				domain           = sm.domain,
				acl_mask         = sm.acl_mask,
				scope_id         = sm.scope_id,
				export_keys      = clone_string_list(sm.export_names),
				ref_keys         = clone_string_list(sm.ref_names),
				outgoing_targets = make([dynamic]u32, 0, len(sm.call_targets)),
				has_edit_hint    = sm.has_edit_hint,
				edit_start       = sm.edit_start,
				edit_old_end     = sm.edit_old_end,
				edit_new_len     = sm.edit_new_len,
			}
			ps = &c.part_states[sm.part_id]
			append(&ps.outgoing_targets, ..sm.call_targets)
		} else {
			old_exports_slice = clone_string_list(ps.export_keys[:])[:]
			ps.source_id = sm.source_id
			ps.rev_id = rev_id
			ps.domain = sm.domain
			ps.acl_mask = sm.acl_mask
			ps.scope_id = sm.scope_id
			destroy_string_list(&ps.export_keys); ps.export_keys = clone_string_list(sm.export_names)
			destroy_string_list(&ps.ref_keys);    ps.ref_keys = clone_string_list(sm.ref_names)
			clear(&ps.outgoing_targets);          append(&ps.outgoing_targets, ..sm.call_targets)
			ps.has_edit_hint = sm.has_edit_hint
			ps.edit_start    = sm.edit_start
			ps.edit_old_end  = sm.edit_old_end
			ps.edit_new_len  = sm.edit_new_len
		}

		dep_update_partition_watchers(
			&c.deps, sm.part_id, sm.call_targets, sm.ref_names,
			sm.export_names, old_exports_slice, sm.scope_id, doc_bloom,
		)
		if old_exports_slice != nil {
			for oe in old_exports_slice do if len(oe) > 0 do delete(oe)
			delete(old_exports_slice)
		}

		switch tier {
		case .No_Op:
		case .Whitespace_Offset_Only: c.last_stats.whitespace_only_parts += 1
		case .Body_Local:             c.last_stats.body_local_parts += 1
		case .Export_Or_Alias, .Env_Changed: c.last_stats.export_alias_parts += 1
		}
	}

	// 3. Pre-register root & export nodes for multi-partition batches so cross-partition edges never depend on pid order
	if len(c.plan.dirty_partitions) > 1 {
		for pid in c.plan.dirty_partitions {
			ps, pok := &c.part_states[pid]
			if !pok do continue
			clear(&c.proj_nodes)
			clear(&c.proj_str_buf)
			clear(&c.proj_str_ranges)

			sb := strings.Builder{buf = c.proj_str_buf}
			s0 := strings.builder_len(sb)
			fmt.sbprintf(&sb, "part_%d", pid)
			s1 := strings.builder_len(sb)
			s2 := s1
			fmt.sbprintf(&sb, "part::%d", pid)
			s3 := strings.builder_len(sb)
			c.proj_str_buf = sb.buf

			append(&c.proj_nodes, grp.Partition_Input_Node{
				stable_id = part_root_stable_id(pid),
				acl_mask  = ps.acl_mask,
				name      = string(c.proj_str_buf[s0:s1]),
				qualified = string(c.proj_str_buf[s2:s3]),
				kind      = 1,
				domain    = ps.domain,
				flags     = grp.NODE_FLAG_ACCEPTED,
			})
			for exp_name in ps.export_keys {
				append(&c.proj_nodes, grp.Partition_Input_Node{
					stable_id = export_def_stable_id(pid, exp_name, &c.norm_tmp_buf),
					acl_mask  = ps.acl_mask,
					name      = exp_name,
					qualified = exp_name,
					kind      = 2,
					domain    = ps.domain,
					flags     = grp.NODE_FLAG_ACCEPTED,
				})
			}
			grp.pharos_replace_partition(&c.working_graph, pid, c.proj_nodes[:], nil, nil)
		}
	}

	// 3b. Recompute ONLY dirty partitions (0 recomputations on untouched_partitions!)
	for pid in c.plan.dirty_partitions {
		tier, is_dir := ws_map[pid]
		is_ws := is_dir && tier == .Whitespace_Offset_Only
		project_partition_to_graph(c, pid, is_ws)
		c.last_stats.recomputed_partitions += 1
	}

	c.last_stats.noop_partitions = c.plan.noop_skipped
	c.last_stats.untouched_partitions = c.plan.untouched_partitions
	c.last_stats.empty_doc_wakeups = c.plan.empty_doc_alias_wakeups

	// 4. External proposals (quarantined) & explicit durable decisions
	for prop in proposals {
		_, _ = ingest_external_proposal(c, prop)
	}
	for dec in decisions {
		_ = apply_durable_decision(c, dec)
	}

	// 5. Queue dirty partitions onto both EBR ping-pong slots, then publish atomically
	force_full_ebr := len(entity_muts) > 0 || env_changed || perm_bump || len(proposals) > 0 || len(decisions) > 0
	for si in 0 ..< 2 {
		if force_full_ebr {
			c.ebr_slots[si].needs_full_sync = true
			clear(&c.ebr_slots[si].pending_parts)
		} else {
			for pid in c.plan.dirty_partitions {
				exists := false
				for ep in c.ebr_slots[si].pending_parts {
					if ep == pid { exists = true; break }
				}
				if !exists do append(&c.ebr_slots[si].pending_parts, pid)
			}
		}
	}

	err = publish_cohort_ebr(c, fault, published_ms, c.plan.dirty_partitions[:], force_full_ebr)
	rollback_if_needed(c, err)
	return c.plan, err
}

// Reconstruct an identical fresh coordinator from scratch over current sources & registry (Gate I1/I4 parity oracle).
ingest_cold_build :: proc(c: ^Ingest_Coordinator) -> ^Ingest_Coordinator {
	cold := ingest_init(c.profile, c.rules[:], &c.rule_arena, c.scope_cfg, {})
	cold.env_digest = c.env_digest
	cold.permission_epoch = c.permission_epoch

	// Copy entity registry in deterministic slot order & compile generation
	if len(c.registry.entities) > 0 {
		ordered_ents := make([]eye.Entity_Handle, len(c.registry.entities), context.temp_allocator)
		for h, slot in c.registry.entities {
			if int(slot) < len(ordered_ents) {
				ordered_ents[slot] = h
			}
		}
		for h in ordered_ents {
			_ = eye.registry_add_entity(&cold.registry, h)
		}
	}
	for s in c.registry.surfaces {
		_ = eye.registry_admit_surface(&cold.registry, s.entity_slot, string(s.pattern), c.profile)
	}
	for a in c.registry.approx_anchors {
		slot := c.registry.anchor_slots[a.slot_off]
		key := string(c.registry.surface_arena[a.key_off : a.key_off + a.key_len])
		_ = eye.registry_add_approx_anchor(&cold.registry, slot, key, c.profile)
	}

	// Collect all current partition specs in deterministic order
	muts := make([dynamic]Source_Mutation, 0, len(c.ordered_parts), context.temp_allocator)
	for pid in c.ordered_parts {
		ps, ok := c.part_states[pid]
		if !ok do continue
		raw, rok := sub.source_get_bytes(&c.sources, ps.rev_id)
		if !rok do continue
		append(&muts, Source_Mutation{
			part_id      = pid,
			source_id    = ps.source_id,
			raw_bytes    = raw,
			domain       = ps.domain,
			acl_mask     = ps.acl_mask,
			scope_id     = ps.scope_id,
			export_names = ps.export_keys[:],
			ref_names    = ps.ref_keys[:],
			call_targets = ps.outgoing_targets[:],
		})
	}

	// Compile Eyes & populate partitions cleanly via standard batch path
	next_gen, _, ok := eye.eyes_compile_or_reuse(&cold.registry, cold.profile, cold.rules[:], &cold.rule_arena, cold.scope_cfg, nil, 1)
	if ok {
		if cold.has_eyes_gen do eye.generation_destroy(&cold.eyes_gen)
		cold.eyes_gen = next_gen
		cold.has_eyes_gen = true
	}
	sync_registry_entities_to_graph(cold)
	_, _ = ingest_apply_mutations(cold, muts[:], nil, nil, false, false, nil, nil, .None, 0)
	return cold
}
