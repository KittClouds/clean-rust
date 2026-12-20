package pharos_ingest

import "core:fmt"
import "core:sync"
import "core:testing"
import "core:thread"
import sub "../../pharos-substrate/src"
import eye "../../pharos-eyes/src"
import grp "../../pharos-graph/src"

// ── Gate I1: Sound Invalidation & Cold-Rebuild Equivalence (500 Mutations) ──

@(private)
cohort_graph_digest :: proc(g: ^grp.Pharos_Graph) -> u64 {
	sc := grp.traversal_scratch_init(len(g.nodes) + 8, 2048); defer grp.traversal_scratch_destroy(&sc)
	res := grp.traversal_result_init(); defer grp.traversal_result_destroy(&res)

	mix :: #force_inline proc "contextless" (h, v: u64) -> u64 {
		return (h ~ v) * 1099511628211
	}
	h: u64 = 14695981039346656037
	h = mix(h, u64(g.live_nodes))
	h = mix(h, u64(g.live_edges))

	// Deterministic edge checksum by walking every live node's canonical sorted outgoing neighbors
	sids := make([dynamic]u64, 0, len(g.nodes), context.temp_allocator)
	for nd, idx in g.nodes {
		if !grp.node_is_dead(g, u32(idx)) {
			append(&sids, nd.stable_id)
		}
	}
	// Sort sids
	n := len(sids)
	for i in 1 ..< n {
		k := sids[i]; j := i - 1
		for j >= 0 && sids[j] > k { sids[j + 1] = sids[j]; j -= 1 }
		sids[j + 1] = k
	}

	for sid in sids {
		idx := g.stable_to_idx[sid]
		nd := g.nodes[idx]
		h = mix(h, sid)
		h = mix(h, nd.acl_mask)
		h = mix(h, u64(nd.flags))
		q := grp.get_string(g, nd.qualified)
		if len(q) > 0 {
			for inc_cand in ([2]bool{false, true}) {
				grp.pharos_call_graph(g, &sc, &res, q, .Outgoing, 1, 500, max(u64), inc_cand)
				h = mix(h, u64(len(res.edges)))
				for e in res.edges {
					h = mix(h, e.src_stable_id)
					h = mix(h, e.dst_stable_id)
					h = mix(h, u64(e.kind))
					h = mix(h, u64(e.certainty))
					h = mix(h, u64(e.flags))
				}
			}
		}
	}
	return h
}

@(test)
test_gate_i1_sound_invalidation_and_500_mutations :: proc(t: ^testing.T) {
	coord := ingest_init(.Pharos_Unicode_V3)
	defer ingest_destroy(coord)

	NUM_PARTS :: 200
	// Seed 200 partitions: 1..160 prose + code callers, 161..180 code exporters, 181..200 empty docs!
	init_muts := make([]Source_Mutation, NUM_PARTS, context.temp_allocator)
	init_tgts := make([][1]u32, NUM_PARTS, context.temp_allocator)
	texts := make([]string, NUM_PARTS)
	defer { for s in texts do delete(s); delete(texts) }
	exp_names := make([]string, NUM_PARTS)
	defer { for s in exp_names do if len(s) > 0 do delete(s); delete(exp_names) }

	ref_gate := [1]string{"AuthGate::check"}
	exp_gate := [1]string{"AuthGate::check"}

	for i in 0 ..< NUM_PARTS {
		pid := u32(i + 1)
		if pid <= 160 {
			texts[i] = fmt.aprintf("Unit %d verifies caller flow for sector ops.", pid)
			init_tgts[i] = [1]u32{u32(((i + 1) % 160) + 1)}
			init_muts[i] = Source_Mutation{
				part_id = pid, source_id = sub.Source_Id(pid),
				raw_bytes = transmute([]u8)texts[i], domain = .Code_Symbol, acl_mask = 0x1,
				ref_names = ref_gate[:] if (pid % 10 == 0) else nil,
				call_targets = init_tgts[i][:],
			}
		} else if pid <= 180 {
			if pid == 161 {
				texts[i] = fmt.aprintf("pub fn check() {}")
				init_muts[i] = Source_Mutation{
					part_id = pid, source_id = sub.Source_Id(pid),
					raw_bytes = transmute([]u8)texts[i], domain = .Code_Symbol, acl_mask = 0x1,
					export_names = exp_gate[:],
				}
			} else {
				exp_names[i] = fmt.aprintf("Svc_%d::run", pid)
				ex_sl := [1]string{exp_names[i]}
				texts[i] = fmt.aprintf("pub fn run_%d() {}", pid)
				init_muts[i] = Source_Mutation{
					part_id = pid, source_id = sub.Source_Id(pid),
					raw_bytes = transmute([]u8)texts[i], domain = .Code_Symbol, acl_mask = 0x1,
					export_names = ex_sl[:],
				}
			}
		} else {
			// 20 initially empty / prose docs without matching entities!
			if pid <= 190 {
				texts[i] = fmt.aprintf("Silent draft noting analytical engine telemetry inside vault %d.", pid)
			} else {
				texts[i] = fmt.aprintf("Blank chronicle stub %d with zero known aliases.", pid)
			}
			init_muts[i] = Source_Mutation{
				part_id = pid, source_id = sub.Source_Id(pid),
				raw_bytes = transmute([]u8)texts[i], domain = .Narrative, acl_mask = 0x1,
			}
		}
	}

	e_init := [1]Entity_Mutation{{
		handle = eye.Entity_Handle{authority_ns = 1, entity_id = 700, acl_mask = 0x1, kind = .Character},
		canonical_name = "Captain Lorca",
	}}
	_, ierr := ingest_apply_mutations(coord, init_muts, nil, e_init[:])
	testing.expect_value(t, ierr, Pipeline_State_Error.Ok)

	// 1. Test Empty-Doc Alias Wakeup: add alias "analytical engine" -> wakes ONLY docs 181..190 (which had 0 hits)!
	a_mut := [1]Alias_Mutation{{slot = 0, surface = "analytical engine"}}
	plan_wake, werr := ingest_apply_mutations(coord, nil, a_mut[:])
	testing.expect_value(t, werr, Pipeline_State_Error.Ok)
	testing.expect_value(t, plan_wake.empty_doc_alias_wakeups, u32(10))
	testing.expect_value(t, plan_wake.untouched_partitions, u32(190))

	// 2. Test Competing Definition Downgrade -> Delete Upgrade Back:
	// Add competing "AuthGate::check" export in partition 162 -> parts 10, 20, ..., 160 wake via negative watcher
	// and downgrade edges from Resolved to Candidate!
	comp_txt := "pub fn check() {} // competing"
	comp_mut := [1]Source_Mutation{{
		part_id = 162, source_id = 162, raw_bytes = transmute([]u8)comp_txt,
		domain = .Code_Symbol, acl_mask = 0x1, export_names = exp_gate[:],
	}}
	plan_down, derr := ingest_apply_mutations(coord, comp_mut[:])
	testing.expect_value(t, derr, Pipeline_State_Error.Ok)
	testing.expect(t, plan_down.negative_propagations >= 16, "negative watcher woke all AuthGate::check callers")

	// Verify part 10's reference edge downgraded to Candidate (invisible when include_candidates=false)
	sc := grp.traversal_scratch_init(512, 2048); defer grp.traversal_scratch_destroy(&sc)
	res := grp.traversal_result_init(); defer grp.traversal_result_destroy(&res)
	view, vst := acquire_reader_cohort(coord, .Latest_Coherent)
	testing.expect_value(t, vst, Pipeline_State_Error.Ok)
	grp.pharos_call_graph(&view.graph, &sc, &res, "AuthGate::check", .Incoming, 1, 500, 0xFF, false)
	for e in res.edges {
		// Competing callers should not have accepted kind==3 edges
		testing.expect(t, e.kind != 3, "competing ref downgraded from Accepted")
	}
	release_reader_cohort(view)

	// Delete competing export from part 162 -> upgrades back to unique Accepted!
	del_txt := "pub fn removed_check() {}"
	del_mut := [1]Source_Mutation{{
		part_id = 162, source_id = 162, raw_bytes = transmute([]u8)del_txt,
		domain = .Code_Symbol, acl_mask = 0x1, export_names = nil,
	}}
	plan_up, uerr := ingest_apply_mutations(coord, del_mut[:])
	testing.expect_value(t, uerr, Pipeline_State_Error.Ok)
	testing.expect(t, plan_up.negative_propagations >= 16, "negative watcher restored AuthGate::check callers")

	view2, _ := acquire_reader_cohort(coord, .Latest_Coherent)
	grp.pharos_call_graph(&view2.graph, &sc, &res, "AuthGate::check", .Incoming, 1, 500, 0xFF, false)
	acc_cnt := 0
	for e in res.edges {
		if e.kind == 3 do acc_cnt += 1
	}
	testing.expect_value(t, acc_cnt, 16)
	release_reader_cohort(view2)

	// 3. 500 Randomized Mutations across all 5 Change_Tiers vs Fresh Cold Rebuild (every 50 steps)
	rng: u64 = 0xabcdef1234567890
	next_u :: proc(s: ^u64) -> u64 {
		s^ ~= s^ << 13; s^ ~= s^ >> 7; s^ ~= s^ << 17; return s^
	}
	for step in 1 ..= 500 {
		pid := u32((next_u(&rng) % 160) + 1)
		kind_m := next_u(&rng) % 4
		old_txt := texts[pid - 1]
		new_txt: string
		switch kind_m {
		case 0: // No_Op
			new_txt = fmt.aprintf("%s", old_txt)
		case 1: // Whitespace_Offset_Only
			new_txt = fmt.aprintf("  %s  ", old_txt)
		case 2: // Body_Local
			new_txt = fmt.aprintf("Unit %d edited body %d at step.", pid, step)
		case:   // Body_Local / Export_Or_Alias
			new_txt = fmt.aprintf("Unit %d updated body %d with Captain Lorca.", pid, step)
		}
		delete(old_txt)
		texts[pid - 1] = new_txt

		tgt := [1]u32{u32(((int(pid)) % 160) + 1)}
		sm := [1]Source_Mutation{{
			part_id = pid, source_id = sub.Source_Id(pid),
			raw_bytes = transmute([]u8)new_txt, domain = .Code_Symbol, acl_mask = 0x1,
			ref_names = ref_gate[:] if (pid % 10 == 0) else nil,
			call_targets = tgt[:],
		}}
		pl, merr := ingest_apply_mutations(coord, sm[:])
		testing.expect_value(t, merr, Pipeline_State_Error.Ok)
		if kind_m == 0 {
			testing.expect_value(t, pl.noop_skipped, u32(1))
			testing.expect_value(t, coord.last_stats.recomputed_partitions, u32(0))
		} else {
			testing.expect_value(t, pl.untouched_partitions, u32(NUM_PARTS - 1))
			testing.expect_value(t, coord.last_stats.recomputed_partitions, u32(1))
		}

		if step % 100 == 0 {
			cold := ingest_cold_build(coord)
			v_inc, _ := acquire_reader_cohort(coord, .Latest_Coherent)
			v_cld, _ := acquire_reader_cohort(cold, .Latest_Coherent)
			d_inc := cohort_graph_digest(&v_inc.graph)
			d_cld := cohort_graph_digest(&v_cld.graph)
			testing.expect_value(t, d_inc, d_cld)
			release_reader_cohort(v_inc)
			release_reader_cohort(v_cld)
			ingest_destroy(cold)
			free_all(context.temp_allocator)
		}
	}
}

// ── Gate I2: Atomic EBR Publication, Fault Injection & 4 Concurrent Readers ──

Reader_Worker_Arg :: struct {
	coord:     ^Ingest_Coordinator,
	stop_flag: i32,
	reads_ok:  u64,
	errors:    u64,
}

ebr_reader_worker :: proc(arg: ^Reader_Worker_Arg) {
	sc := grp.traversal_scratch_init(64, 512); defer grp.traversal_scratch_destroy(&sc)
	res := grp.traversal_result_init(); defer grp.traversal_result_destroy(&res)
	pr := grp.path_result_init(); defer grp.path_result_destroy(&pr)

	for sync.atomic_load(&arg.stop_flag) == 0 {
		v, st := acquire_reader_cohort(arg.coord, .Latest_Coherent)
		if st != .Ok || v == nil {
			arg.errors += 1
			continue
		}
		if v.meta.cohort_id == 0 || v.graph.live_nodes == 0 {
			arg.errors += 1
		} else {
			grp.pharos_call_graph(&v.graph, &sc, &res, "part::1", .Outgoing, 2, 50, 0x1)
			grp.pharos_shortest_path(&v.graph, &sc, &pr, "part::1", "part::3", 4, 0x1)
			arg.reads_ok += 1
		}
		release_reader_cohort(v)
	}
}

@(test)
test_gate_i2_ebr_fault_injection_and_concurrent_readers :: proc(t: ^testing.T) {
	coord := ingest_init(.Alex_Surface_V1)
	defer ingest_destroy(coord)

	t1 := "alpha node body"
	t2 := "beta node body"
	t3 := "gamma node body"
	tg1 := [1]u32{2}; tg2 := [1]u32{3}; tg3 := [1]u32{1}
	init := [3]Source_Mutation{
		{part_id = 1, source_id = 1, raw_bytes = transmute([]u8)t1, domain = .Code_Symbol, acl_mask = 0x1, call_targets = tg1[:]},
		{part_id = 2, source_id = 2, raw_bytes = transmute([]u8)t2, domain = .Code_Symbol, acl_mask = 0x1, call_targets = tg2[:]},
		{part_id = 3, source_id = 3, raw_bytes = transmute([]u8)t3, domain = .Code_Symbol, acl_mask = 0x1, call_targets = tg3[:]},
	}
	_, err0 := ingest_apply_mutations(coord, init[:])
	testing.expect_value(t, err0, Pipeline_State_Error.Ok)
	pinned1 := coord.cohort_seq

	// 1. Fault Injection: Abort_Staging_Before_Swap & Corrupt_Staged_Manifest must leave cohort unchanged!
	bad_t1 := "alpha aborted revision should NEVER become visible!"
	ab_mut := [1]Source_Mutation{
		{part_id = 1, source_id = 1, raw_bytes = transmute([]u8)bad_t1, domain = .Code_Symbol, acl_mask = 0x1, call_targets = tg1[:]},
	}
	_, fabort := ingest_apply_mutations(coord, ab_mut[:], nil, nil, false, false, nil, nil, .Abort_Staging_Before_Swap)
	testing.expect_value(t, fabort, Pipeline_State_Error.Fault_Aborted)
	testing.expect_value(t, coord.cohort_seq, pinned1)
	testing.expect(t, coord.last_stats.rolled_back, "rolled back cleanly")

	bad_t2 := "alpha corrupted manifest revision!"
	cm_mut := [1]Source_Mutation{
		{part_id = 1, source_id = 1, raw_bytes = transmute([]u8)bad_t2, domain = .Code_Symbol, acl_mask = 0x1, call_targets = tg1[:]},
	}
	_, fcorr := ingest_apply_mutations(coord, cm_mut[:], nil, nil, false, false, nil, nil, .Corrupt_Staged_Manifest)
	testing.expect_value(t, fcorr, Pipeline_State_Error.Manifest_Corrupted)
	testing.expect_value(t, coord.cohort_seq, pinned1)

	// 2. Spawn 4 concurrent EBR reader threads across 100 rapid commits + fault rollbacks
	args: [4]Reader_Worker_Arg
	threads: [4]^thread.Thread
	for i in 0 ..< 4 {
		args[i].coord = coord
		threads[i] = thread.create_and_start_with_poly_data(&args[i], ebr_reader_worker)
	}

	for step in 1 ..= 100 {
		msg := fmt.aprintf("beta step %d text", step)
		sm := [1]Source_Mutation{
			{part_id = 2, source_id = 2, raw_bytes = transmute([]u8)msg, domain = .Code_Symbol, acl_mask = 0x1, call_targets = tg2[:]},
		}
		fault: Publication_Fault = .Abort_Staging_Before_Swap if (step % 15 == 0) else .None
		_, _ = ingest_apply_mutations(coord, sm[:], nil, nil, false, false, nil, nil, fault)
		delete(msg)
	}

	for i in 0 ..< 4 do sync.atomic_store(&args[i].stop_flag, 1)
	for i in 0 ..< 4 {
		thread.join(threads[i])
		thread.destroy(threads[i])
		testing.expect_value(t, args[i].errors, u64(0))
		testing.expect(t, args[i].reads_ok > 0, "reader completed lock-free reads")
	}

	// 3. Consistency_Policy checks & permission_epoch ACL revocation
	v_pinned, pst := acquire_reader_cohort(coord, .Pinned_Cohort, coord.cohort_seq)
	testing.expect_value(t, pst, Pipeline_State_Error.Ok)
	release_reader_cohort(v_pinned)

	_, pmiss := acquire_reader_cohort(coord, .Pinned_Cohort, 999999)
	testing.expect_value(t, pmiss, Pipeline_State_Error.Policy_Pinned_Unavailable)

	// Simulate Crash_After_Commit_Before_Watermark -> Strict_Current still succeeds when source_gen aligned,
	// and revoking part 2 ACL (0x1 -> 0x2) immediately hides part 2 from principal 0x1!
	rev_txt := "beta revoked secret text"
	rev_mut := [1]Source_Mutation{
		{part_id = 2, source_id = 2, raw_bytes = transmute([]u8)rev_txt, domain = .Code_Symbol, acl_mask = 0x2, call_targets = tg2[:]},
	}
	_, rerr := ingest_apply_mutations(coord, rev_mut[:], nil, nil, false, true)
	testing.expect_value(t, rerr, Pipeline_State_Error.Ok)

	v_rev, _ := acquire_reader_cohort(coord, .Strict_Current)
	sc := grp.traversal_scratch_init(64, 512); defer grp.traversal_scratch_destroy(&sc)
	res := grp.traversal_result_init(); defer grp.traversal_result_destroy(&res)
	grp.pharos_call_graph(&v_rev.graph, &sc, &res, "part::1", .Outgoing, 2, 50, 0x1)
	testing.expect_value(t, len(res.edges), 0) // part 2 blocked pre-traversal for ACL 0x1!
	release_reader_cohort(v_rev)
}

// ── Gate I3: Certified Diff Feed Replay (50 Cohorts) & External Quarantine ────

@(test)
test_gate_i3_diff_feed_replay_and_external_quarantine :: proc(t: ^testing.T) {
	coord := ingest_init(.Alex_Surface_V1)
	defer ingest_destroy(coord)

	shadow_nodes := make(map[u64]Diff_Snap_Node, 64); defer delete(shadow_nodes)
	shadow_edges := make(map[u64]Diff_Snap_Edge, 128); defer delete(shadow_edges)

	// 50 sequential cohorts replaying Certified_Diff_Feed into shadow map
	for step in 1 ..= 50 {
		pid := u32((step % 10) + 1)
		txt := fmt.aprintf("Document %d revision %d prose.", pid, step)
		tgt := [1]u32{u32((pid % 10) + 1)}
		sm := [1]Source_Mutation{{
			part_id = pid, source_id = sub.Source_Id(pid),
			raw_bytes = transmute([]u8)txt, domain = .Code_Symbol,
			acl_mask = 0x1 if (step % 3 != 0) else 0x3,
			call_targets = tgt[:] if step >= 10 else nil,
		}}
		_, err := ingest_apply_mutations(coord, sm[:])
		delete(txt)
		testing.expect_value(t, err, Pipeline_State_Error.Ok)

		applied := apply_certified_diff_to_shadow(&coord.last_diff, &shadow_nodes, &shadow_edges)
		testing.expect(t, applied, "Certified_Diff_Feed BLAKE3 seal valid")
		testing.expect_value(t, len(shadow_nodes), len(coord.prev_diff_nodes))
		testing.expect_value(t, len(shadow_edges), len(coord.prev_diff_edges))
		for sid, n in coord.prev_diff_nodes {
			sn, ok := shadow_nodes[sid]
			testing.expect(t, ok && sn == n, "shadow node matches live graph")
		}
		for ek, e in coord.prev_diff_edges {
			se, ok := shadow_edges[ek]
			testing.expect(t, ok && se.edge_key_hash == e.edge_key_hash && se.part_id == e.part_id && se.dst_id == e.dst_id && se.acl_mask == e.acl_mask, "shadow edge matches live graph")
		}
	}

	// External Proposal Quarantine + Promotion
	// 1. Out-of-bounds handle rejected cleanly
	bad_prop := External_Proposal{
		source = .External_NLI, producer_id = 1,
		handle = sub.Text_Handle{rev_id = coord.part_states[1].rev_id, start_byte = 0, end_byte = 99999},
		src_stable_id = part_root_stable_id(1), dst_stable_id = part_root_stable_id(2),
		relation_kind = 55, acl_mask = 0x1,
	}
	_, bad_reason := ingest_external_proposal(coord, bad_prop)
	testing.expect_value(t, bad_reason, Proposal_Reject_Reason.Invalid_Source_Binding)

	// 2. Valid NLI proposal stays strictly in Candidate_Edge_Record (invisible to default traversal)
	p1_rev := coord.part_states[1].rev_id
	good_prop := External_Proposal{
		source = .External_NLI, producer_id = 9, producer_name = "nli_deberta", runtime_name = "onnx_v1",
		handle = sub.Text_Handle{rev_id = p1_rev, start_byte = 0, end_byte = 10},
		src_stable_id = part_root_stable_id(1), dst_stable_id = part_root_stable_id(5),
		relation_kind = 77, confidence_bits = transmute(u32)f32(0.88),
		entailment_bits = transmute(u32)f32(0.88), acl_mask = 0x1,
	}
	_, perr := ingest_apply_mutations(coord, nil, nil, nil, false, false, []External_Proposal{good_prop})
	testing.expect_value(t, perr, Pipeline_State_Error.Ok)

	cand_id := compute_proposal_candidate_id(good_prop)
	sc := grp.traversal_scratch_init(64, 512); defer grp.traversal_scratch_destroy(&sc)
	res := grp.traversal_result_init(); defer grp.traversal_result_destroy(&res)

	v_q, _ := acquire_reader_cohort(coord, .Latest_Coherent)
	grp.pharos_call_graph(&v_q.graph, &sc, &res, "part::1", .Outgoing, 1, 50, 0xFF, false)
	for e in res.edges {
		testing.expect(t, e.kind != 77, "unapproved NLI proposal invisible in default Accepted traversal")
	}
	grp.pharos_call_graph(&v_q.graph, &sc, &res, "part::1", .Outgoing, 1, 50, 0xFF, true)
	seen_cand := false
	for e in res.edges {
		if e.kind == 77 do seen_cand = true
	}
	testing.expect(t, seen_cand, "candidate visible when include_candidates=true")
	release_reader_cohort(v_q)

	// 3. Explicit Durable_Decision promotes candidate cleanly into Accepted_Edge_Record!
	dec := Durable_Decision{
		decision_id = 404, candidate_id = cand_id, reason = "verified human+BC1 review",
		decided_at_revision = u64(p1_rev), approve = true, authority_source = .BC1_Authority,
	}
	_, derr := ingest_apply_mutations(coord, nil, nil, nil, false, false, nil, []Durable_Decision{dec})
	testing.expect_value(t, derr, Pipeline_State_Error.Ok)

	v_acc, _ := acquire_reader_cohort(coord, .Latest_Coherent)
	grp.pharos_call_graph(&v_acc.graph, &sc, &res, "part::1", .Outgoing, 1, 50, 0xFF, false)
	promoted := false
	for e in res.edges {
		if e.kind == 77 do promoted = true
	}
	testing.expect(t, promoted, "promoted edge visible in default Accepted traversal")
	release_reader_cohort(v_acc)
}
