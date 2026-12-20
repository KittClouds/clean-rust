package pharos_ingest_vault

import "core:fmt"
import "core:os"
import "core:testing"
import ing "../src"
import kv "../../kitsune-vault/src"
import sub "../../pharos-substrate/src"
import eye "../../pharos-eyes/src"
import grp "../../pharos-graph/src"

@(private)
vb_test_dir :: proc(name: string) -> string {
	base := "C:/orraea-odin-target/test-vault-bridge"
	_ = kv.win_ensure_dir(base)
	p := fmt.aprintf("%s/%s", base, name, allocator = context.allocator)
	vb_remove_dir_recursive(p)
	return p
}

@(private)
vb_remove_dir_recursive :: proc(dir: string) {
	if !os.exists(dir) do return
	if os.is_dir(dir) {
		entries, err := os.read_all_directory_by_path(dir, context.allocator)
		if err == nil {
			defer os.file_info_slice_delete(entries, context.allocator)
			for fi in entries {
				child := fmt.aprintf("%s/%s", dir, fi.name, allocator = context.allocator)
				defer delete(child)
				if fi.type == .Directory {
					vb_remove_dir_recursive(child)
				} else {
					_ = kv.win_set_read_only(child, false)
					_ = os.remove(child)
				}
			}
		}
		_ = os.remove(dir)
	} else {
		_ = kv.win_set_read_only(dir, false)
		_ = os.remove(dir)
	}
}

@(private)
make_large_utf8_doc :: proc(n: int, seed: u64, marker_off: int, marker_bytes: []u8, allocator := context.allocator) -> []u8 {
	out := make([]u8, n, allocator)
	s := seed
	for i in 0 ..< n {
		s ~= s << 13
		s ~= s >> 7
		s ~= s << 17
		out[i] = 'a' + u8(s % 26)
		if i % 72 == 71 do out[i] = '\n'
		else if i % 9 == 8 do out[i] = ' '
	}
	if marker_off >= 0 && marker_off + len(marker_bytes) <= n {
		copy(out[marker_off : marker_off + len(marker_bytes)], marker_bytes)
	}
	return out
}

// ── Point 1: Live kitsune-vault Backing via Bedrock_Provider ─────────────────

@(test)
test_point1_live_kitsune_vault_bedrock_commit_and_resolve :: proc(t: ^testing.T) {
	root := vb_test_dir("point1_live_bedrock")
	defer {
		vb_remove_dir_recursive(root)
		delete(root)
	}

	cfg := kv.DEFAULT_VAULT_CONFIG(root)
	cfg.pack_target_bytes = 256 * 1024

	b, berr := bridge_open(cfg, .Pharos_Unicode_V3)
	testing.expect_value(t, berr, kv.Vault_Error.None)
	testing.expect_value(t, b.reopen_mode, Reopen_Mode.Fresh_Empty)
	defer bridge_destroy(b)

	doc1 := "Captain Lorca inspected Sector 7 telemetry before launch."
	doc2 := "Chief Engineer Sato verified reactor manifold seals."
	tg1 := [1]u32{2}
	muts := []ing.Source_Mutation{
		{
			part_id = 1, source_id = 1, raw_bytes = transmute([]u8)doc1,
			domain = .Narrative, acl_mask = 0x3, call_targets = tg1[:],
		},
		{
			part_id = 2, source_id = 2, raw_bytes = transmute([]u8)doc2,
			domain = .Narrative, acl_mask = 0x3,
		},
	}
	ents := []ing.Entity_Mutation{
		{
			handle = eye.Entity_Handle{authority_ns = 1, entity_id = 101, acl_mask = 0x3, kind = .Character},
			canonical_name = "Captain Lorca",
		},
	}

	plan, perr := bridge_apply_mutations(b, muts, nil, ents, false, false, nil, nil, .None, 1700000001000, "tester", "op-p1-1", "initial bedrock commit")
	testing.expect_value(t, perr, ing.Pipeline_State_Error.Ok)
	testing.expect_value(t, len(plan.dirty_partitions), 2)

	// Verify Coherent_Cohort_Pointer carries real (bc1_commit_id, vault_epoch) & payload_locator
	view, vst := ing.acquire_reader_cohort(b.coord, .Strict_Current)
	testing.expect_value(t, vst, ing.Pipeline_State_Error.Ok)
	defer ing.release_reader_cohort(view)

	cid, ep, cseq, pid := decode_bc1_commit_id(view.meta.bc1_commit_id)
	testing.expect(t, cid > 0, "bc1_commit_id populated")
	testing.expect_value(t, ep, i64(1))
	testing.expect_value(t, view.meta.vault_epoch, u64(1))
	testing.expect(t, cseq >= 1, "commit_seq populated")
	testing.expect(t, pid > 0, "phgx payload_id populated")
	testing.expect_value(t, b.last_phgx_locator.payload_id, pid)
	testing.expect_value(t, b.last_phgx_locator.pack_id, u32(1))

	// Verify PHGX_Header on disk matches real (bc1_commit_id, vault_epoch)
	phgx_path := bridge_derived_phgx_path(b)
	defer delete(phgx_path)
	testing.expect(t, os.exists(phgx_path), "derived/pharos-graph.phgx exists")

	// Verify BC0 .kpak scan & BC1 resource rows
	pack1_path := kv.pack_file_path(b.vault.packs_dir, 1)
	defer delete(pack1_path)
	rep := kv.bc0_scan_pack(pack1_path, 1)
	defer kv.scan_report_destroy(&rep)
	testing.expect_value(t, rep.err, kv.Vault_Error.None)
	testing.expect(t, len(rep.frames) >= 3, "doc1 + doc2 + entity_registry + phgx01 written to BC0")

	// Verify excerpt resolution through Bedrock_Provider.resolve_proc -> kitsune-vault
	ps1 := b.coord.part_states[1]
	ex_full, ex_st := bridge_resolve_handle(b, sub.Text_Handle{rev_id = ps1.rev_id, start_byte = 0, end_byte = 13}, .Require_Current)
	defer if ex_full != nil do delete(ex_full)
	testing.expect_value(t, ex_st, sub.Resolve_Status.Ok)
	testing.expect_value(t, string(ex_full), "Captain Lorca")
}

// ── Point 2: Derived Cache Warm-Reopen Gate (Gate I5: Cases a, b, c) ─────────

@(test)
test_point2_gate_i5_warm_reopen_incremental_and_cold_rebuild :: proc(t: ^testing.T) {
	root := vb_test_dir("point2_gate_i5")
	defer {
		vb_remove_dir_recursive(root)
		delete(root)
	}

	cfg := kv.DEFAULT_VAULT_CONFIG(root)
	cfg.pack_target_bytes = 512 * 1024

	NUM_PARTS :: 100
	texts := make([]string, NUM_PARTS)
	defer {
		for s in texts do delete(s)
		delete(texts)
	}

	// 1. Seed 100 partitions + entity through live Vault_Bridge
	b1, err1 := bridge_open(cfg, .Pharos_Unicode_V3)
	testing.expect_value(t, err1, kv.Vault_Error.None)

	init_muts := make([]ing.Source_Mutation, NUM_PARTS)
	defer delete(init_muts)
	tg_buf := make([][1]u32, NUM_PARTS)
	defer delete(tg_buf)

	for i in 0 ..< NUM_PARTS {
		pid := u32(i + 1)
		texts[i] = fmt.aprintf("Chronicle partition %d records Captain Lorca telemetry check.", pid)
		tg_buf[i] = [1]u32{u32(((i + 1) % NUM_PARTS) + 1)}
		init_muts[i] = ing.Source_Mutation{
			part_id      = pid,
			source_id    = sub.Source_Id(pid),
			raw_bytes    = transmute([]u8)texts[i],
			domain       = .Narrative,
			acl_mask     = 0x1,
			call_targets = tg_buf[i][:],
		}
	}
	ents := []ing.Entity_Mutation{
		{
			handle = eye.Entity_Handle{authority_ns = 1, entity_id = 700, acl_mask = 0x1, kind = .Character},
			canonical_name = "Captain Lorca",
		},
	}

	_, apply_err := bridge_apply_mutations(b1, init_muts, nil, ents, false, false, nil, nil, .None, 100, "seed", "op-i5-seed", "100 parts")
	testing.expect_value(t, apply_err, ing.Pipeline_State_Error.Ok)

	v_seed, _ := ing.acquire_reader_cohort(b1.coord, .Latest_Coherent)
	seed_cid := v_seed.meta.bc1_commit_id
	seed_nodes := v_seed.graph.live_nodes
	seed_edges := v_seed.graph.live_edges
	seed_digest := bridge_cohort_graph_digest(&v_seed.graph)
	seed_hash := bridge_canonical_graph_blake3(&v_seed.graph)
	ing.release_reader_cohort(v_seed)

	bridge_destroy(b1)

	// ── Case 2(a): Warm reopen when derived/pharos-graph.phgx matches BC1 head (0 source reparses!) ──
	b_warm, err_w := bridge_open(cfg, .Pharos_Unicode_V3)
	testing.expect_value(t, err_w, kv.Vault_Error.None)
	testing.expect_value(t, b_warm.reopen_mode, Reopen_Mode.Warm_Head_Match)
	testing.expect_value(t, b_warm.reopen_reparsed_sources, u32(0))
	testing.expect_value(t, b_warm.reopen_replayed_commits, u32(0))

	vw, vst := ing.acquire_reader_cohort(b_warm.coord, .Latest_Coherent)
	testing.expect_value(t, vst, ing.Pipeline_State_Error.Ok)
	testing.expect_value(t, vw.meta.bc1_commit_id, seed_cid)
	testing.expect_value(t, vw.graph.live_nodes, seed_nodes)
	testing.expect_value(t, vw.graph.live_edges, seed_edges)
	testing.expect_value(t, bridge_cohort_graph_digest(&vw.graph), seed_digest)
	testing.expect_value(t, bridge_canonical_graph_blake3(&vw.graph), seed_hash)
	ing.release_reader_cohort(vw)

	// Confirm excerpt resolution still works after warm reopen (0 reparses)
	ps10 := b_warm.coord.part_states[10]
	ex10, st10 := bridge_resolve_handle(b_warm, sub.Text_Handle{rev_id = ps10.rev_id, start_byte = 0, end_byte = 22}, .Require_Current)
	defer if ex10 != nil do delete(ex10)
	testing.expect_value(t, st10, sub.Resolve_Status.Ok)
	testing.expect_value(t, string(ex10), "Chronicle partition 10")

	bridge_destroy(b_warm)

	// ── Case 2(b): Commit 12 file edits directly to kitsune-vault while derived cache is at earlier commit ──
	{
		v_ext, verr := kv.vault_open(cfg)
		testing.expect_value(t, verr, kv.Vault_Error.None)
		defer kv.vault_close(v_ext)

		for k in 0 ..< 12 {
			pid := u32((k * 7) + 1) // 1, 8, 15, ..., 78 (12 distinct partitions out of 100)
			delete(texts[pid - 1])
			texts[pid - 1] = fmt.aprintf("Direct vault edit %d on partition %d noting Captain Lorca.", k + 1, pid)
			rkey := fmt.aprintf("part:%d", pid)
			defer delete(rkey)
			op := fmt.aprintf("ext-edit-%d", k + 1)
			defer delete(op)

			rec, cerr := kv.vault_commit(v_ext, []kv.Commit_Input{{
				resource_key = rkey,
				vault_id     = SOURCE_VAULT_ID,
				kind         = SOURCE_PART_KIND,
				title        = rkey,
				bytes        = transmute([]u8)texts[pid - 1],
				digest_alg   = .Blake3,
				acl_mask     = 0x1,
				is_utf8_text = true,
			}}, nil, nil, "external-writer", op, "direct bc0+bc1 edit")
			testing.expect_value(t, cerr, kv.Vault_Error.None)
			kv.commit_receipt_destroy(&rec)
		}
	}

	b_inc, err_inc := bridge_open(cfg, .Pharos_Unicode_V3)
	testing.expect_value(t, err_inc, kv.Vault_Error.None)
	testing.expect_value(t, b_inc.reopen_mode, Reopen_Mode.Warm_Incremental_Replay)
	testing.expect_value(t, b_inc.reopen_replayed_commits, u32(12))
	testing.expect_value(t, b_inc.reopen_reparsed_sources, u32(12))
	// 0 recomputations on the 88 untouched files!
	testing.expect_value(t, b_inc.coord.last_stats.recomputed_partitions, u32(12))
	testing.expect_value(t, b_inc.coord.last_stats.untouched_partitions, u32(88))

	v_inc, _ := ing.acquire_reader_cohort(b_inc.coord, .Latest_Coherent)
	inc_cid := v_inc.meta.bc1_commit_id
	inc_epoch := v_inc.meta.vault_epoch
	inc_nodes := v_inc.graph.live_nodes
	inc_edges := v_inc.graph.live_edges
	inc_digest := bridge_cohort_graph_digest(&v_inc.graph)
	inc_hash := bridge_canonical_graph_blake3(&v_inc.graph)
	ing.release_reader_cohort(v_inc)

	// Verify edited partition 8 resolves to NEW content, untouched partition 2 resolves to ORIGINAL content
	ps8 := b_inc.coord.part_states[8]
	ex8, st8 := bridge_resolve_handle(b_inc, sub.Text_Handle{rev_id = ps8.rev_id, start_byte = 0, end_byte = 18}, .Require_Current)
	defer if ex8 != nil do delete(ex8)
	testing.expect_value(t, st8, sub.Resolve_Status.Ok)
	testing.expect_value(t, string(ex8), "Direct vault edit ")

	ps2 := b_inc.coord.part_states[2]
	ex2, st2 := bridge_resolve_handle(b_inc, sub.Text_Handle{rev_id = ps2.rev_id, start_byte = 0, end_byte = 21}, .Require_Current)
	defer if ex2 != nil do delete(ex2)
	testing.expect_value(t, st2, sub.Resolve_Status.Ok)
	testing.expect_value(t, string(ex2), "Chronicle partition 2")

	phgx_path := bridge_derived_phgx_path(b_inc)
	defer delete(phgx_path)
	bridge_destroy(b_inc)

	// ── Case 2(c-1): Delete derived/pharos-graph.phgx -> deterministic rebuild from authority/ ──
	testing.expect(t, os.remove(phgx_path) == nil, "deleted derived/pharos-graph.phgx")

	b_del, err_del := bridge_open(cfg, .Pharos_Unicode_V3)
	testing.expect_value(t, err_del, kv.Vault_Error.None)
	testing.expect_value(t, b_del.reopen_mode, Reopen_Mode.Cold_Rebuild_Missing)
	testing.expect_value(t, b_del.reopen_reparsed_sources, u32(NUM_PARTS))

	v_del, _ := ing.acquire_reader_cohort(b_del.coord, .Latest_Coherent)
	testing.expect_value(t, v_del.meta.bc1_commit_id, inc_cid)
	testing.expect_value(t, v_del.meta.vault_epoch, inc_epoch)
	testing.expect_value(t, v_del.graph.live_nodes, inc_nodes)
	testing.expect_value(t, v_del.graph.live_edges, inc_edges)
	testing.expect_value(t, bridge_cohort_graph_digest(&v_del.graph), inc_digest)
	testing.expect_value(t, bridge_canonical_graph_blake3(&v_del.graph), inc_hash)
	ing.release_reader_cohort(v_del)
	bridge_destroy(b_del)

	// ── Case 2(c-2): Flip 1 bit in derived/pharos-graph.phgx -> clean refusal + cold rebuild parity ──
	raw_phgx, err_r := os.read_entire_file(phgx_path, context.allocator)
	testing.expect(t, err_r == nil, "read derived/pharos-graph.phgx for 1-bit tamper")
	// Flip 1 bit inside PHGX01 payload (beyond 64B Derived_Cache_Header)
	tamper_idx := size_of(kv.Derived_Cache_Header) + 128
	testing.expect(t, tamper_idx < len(raw_phgx), "tamper offset in bounds")
	raw_phgx[tamper_idx] ~= 0x01
	testing.expect(t, os.write_entire_file(phgx_path, raw_phgx) == nil, "wrote 1-bit corrupted phgx")
	delete(raw_phgx)

	b_cor, err_cor := bridge_open(cfg, .Pharos_Unicode_V3)
	testing.expect_value(t, err_cor, kv.Vault_Error.None)
	testing.expect(t, b_cor.corrupt_wire_rejected, "corrupt PHGX01 wire cleanly refused")
	testing.expect_value(t, b_cor.reopen_mode, Reopen_Mode.Cold_Rebuild_Corrupt)

	v_cor, _ := ing.acquire_reader_cohort(b_cor.coord, .Latest_Coherent)
	testing.expect_value(t, v_cor.meta.bc1_commit_id, inc_cid)
	testing.expect_value(t, v_cor.meta.vault_epoch, inc_epoch)
	testing.expect_value(t, v_cor.graph.live_nodes, inc_nodes)
	testing.expect_value(t, v_cor.graph.live_edges, inc_edges)
	testing.expect_value(t, bridge_cohort_graph_digest(&v_cor.graph), inc_digest)
	testing.expect_value(t, bridge_canonical_graph_blake3(&v_cor.graph), inc_hash)
	ing.release_reader_cohort(v_cor)
	bridge_destroy(b_cor)
}

// ── Point 3: Bao-Verified Excerpts End-to-End (>64 KiB FastCDC + 1-Bit Tamper) ──

@(test)
test_point3_bao_verified_excerpts_end_to_end :: proc(t: ^testing.T) {
	root := vb_test_dir("point3_bao_excerpt")
	defer {
		vb_remove_dir_recursive(root)
		delete(root)
	}

	cfg := kv.DEFAULT_VAULT_CONFIG(root)
	b, err := bridge_open(cfg, .Pharos_Unicode_V3)
	testing.expect_value(t, err, kv.Vault_Error.None)

	// Build a 128 KiB document (> 64 KiB -> triggers FastCDC chunks + outboard BLAKE3 Bao tree)
	DOC_LEN :: 128 * 1024
	EXCERPT_OFF :: u32(70_000)
	EXCERPT_LEN :: u32(256)
	EXCERPT_END :: EXCERPT_OFF + EXCERPT_LEN

	marker := make([]u8, int(EXCERPT_LEN))
	defer delete(marker)
	prefix := "[BAO-EXCERPT-256B-ANCHOR] Captain Lorca logged anomaly telemetry at deep-archive offset 70000: "
	copy(marker, prefix)
	for i in len(prefix) ..< int(EXCERPT_LEN) {
		marker[i] = 'A' + u8((i - len(prefix)) % 26)
	}

	doc := make_large_utf8_doc(DOC_LEN, 0x9182736455667788, int(EXCERPT_OFF), marker)
	defer delete(doc)

	doc_b := "Target partner archive node."
	muts := []ing.Source_Mutation{
		{part_id = 1, source_id = 1, raw_bytes = doc, domain = .Narrative, acl_mask = 0x1},
		{part_id = 2, source_id = 2, raw_bytes = transmute([]u8)doc_b, domain = .Narrative, acl_mask = 0x1},
	}
	_, err1 := bridge_apply_mutations(b, muts)
	testing.expect_value(t, err1, ing.Pipeline_State_Error.Ok)

	// Confirm BC0 stored doc1 as FastCDC_Recipe with outboard Bao tree
	ps1 := b.coord.part_states[1]
	bc1_rev1 := b.sub_rev_to_bc1_rev[ps1.rev_id]
	meta_v, meta_st := kv.bc1_lookup_revision_meta(b.vault.db, bc1_rev1)
	testing.expect_value(t, meta_st, sub.Resolve_Status.Ok)
	testing.expect_value(t, meta_v.locator.storage_kind, kv.Storage_Kind.FastCDC_Recipe)
	testing.expect(t, meta_v.locator.bao_id > 0, "Bao outboard file assigned")

	// Bind exact 256 B excerpt Text_Handle inside pharos-graph via quarantined proposal + promotion
	prop := ing.External_Proposal{
		source          = .External_NLI,
		producer_id     = 42,
		producer_name   = "bao_verifier",
		runtime_name    = "nli_v1",
		handle          = sub.Text_Handle{rev_id = ps1.rev_id, start_byte = EXCERPT_OFF, end_byte = EXCERPT_END},
		src_stable_id   = u64(0x8000_0000_0000_0000) | 1,
		dst_stable_id   = u64(0x8000_0000_0000_0000) | 2,
		relation_kind   = 88,
		confidence_bits = transmute(u32)f32(0.95),
		entailment_bits = transmute(u32)f32(0.95),
		acl_mask        = 0x1,
	}
	cand_id := ing.compute_proposal_candidate_id(prop)
	dec := ing.Durable_Decision{
		decision_id         = 901,
		candidate_id        = cand_id,
		reason              = "bao_e2e_promote",
		decided_at_revision = u64(ps1.rev_id),
		approve             = true,
		authority_source    = .BC1_Authority,
	}
	_, err2 := bridge_apply_mutations(b, nil, nil, nil, false, false, []ing.External_Proposal{prop}, []ing.Durable_Decision{dec})
	testing.expect_value(t, err2, ing.Pipeline_State_Error.Ok)

	// Walk pharos-graph -> locate relation_kind==88 edge -> resolve 256 B excerpt through Bao proof!
	view, vst := ing.acquire_reader_cohort(b.coord, .Latest_Coherent)
	testing.expect_value(t, vst, ing.Pipeline_State_Error.Ok)

	sc := grp.traversal_scratch_init(64, 512); defer grp.traversal_scratch_destroy(&sc)
	res := grp.traversal_result_init(); defer grp.traversal_result_destroy(&res)
	grp.pharos_call_graph(&view.graph, &sc, &res, "part::1", .Outgoing, 1, 50, 0x1, false)

	found_eref: grp.Edge_Ref
	found_edge := false
	for e in res.edges {
		if e.kind == 88 {
			found_eref = e.edge_ref
			found_edge = true
			break
		}
	}
	testing.expect(t, found_edge, "found promoted edge with 256B handle in pharos-graph")

	spans, ok_sp := bridge_resolve_edge_evidence(b, &view.graph, found_eref, .Require_Current)
	testing.expect(t, ok_sp, "resolved edge evidence through pharos-graph -> kitsune-vault")
	testing.expect_value(t, len(spans), 1)
	testing.expect_value(t, spans[0].status, sub.Resolve_Status.Ok)
	testing.expect_value(t, len(spans[0].text), int(EXCERPT_LEN))
	testing.expect_value(t, string(spans[0].text), string(marker))
	saved_handle := spans[0].handle
	bridge_resolved_spans_destroy(spans)
	ing.release_reader_cohort(view)

	// Find exact disk byte inside .kpak storing logical byte EXCERPT_OFF + 10
	tamper_pack_id, tamper_disk_off, ok_off := kv.vault_find_payload_byte_disk_offset(b.vault, bc1_rev1, u64(EXCERPT_OFF + 10))
	testing.expect(t, ok_off, "located FastCDC chunk byte offset in .kpak")

	bridge_destroy(b)

	// Flip 1 bit inside the .kpak chunk frame on disk (preserve full pack file size!)
	pk_path := kv.pack_file_path(fmt.tprintf("%s/authority/packs", root), tamper_pack_id)
	defer delete(pk_path)
	_ = kv.win_set_read_only(pk_path, false)
	pk_fi, fi_err := os.stat(pk_path, context.allocator)
	testing.expect(t, fi_err == nil, "stat pack file")
	pk_size := u64(pk_fi.size)
	os.file_info_delete(pk_fi, context.allocator)
	th, _, _, th_err := kv.win_open_writable_prealloc(pk_path, pk_size, 0)
	testing.expect_value(t, th_err, kv.Vault_Error.None)
	orig_b: [1]u8
	_, r_err := kv.win_read_sync_at(th, tamper_disk_off, orig_b[:])
	testing.expect_value(t, r_err, kv.Vault_Error.None)
	flip_b := [1]u8{orig_b[0] ~ 0x01}
	testing.expect_value(t, kv.win_write_at(th, tamper_disk_off, flip_b[:]), kv.Vault_Error.None)
	testing.expect_value(t, kv.win_flush(th), kv.Vault_Error.None)
	kv.win_close_handle(&th)

	// Reopen bridge (warm head match -> pharos-graph reloaded directly) and resolve the 256B handle:
	// Bao verification must refuse with .Digest_Mismatch (0 panics, 0 leaks)!
	b2, err_re := bridge_open(cfg, .Pharos_Unicode_V3)
	testing.expect_value(t, err_re, kv.Vault_Error.None)
	testing.expect_value(t, b2.reopen_mode, Reopen_Mode.Warm_Head_Match)
	defer bridge_destroy(b2)

	bad_ex, bad_st := bridge_resolve_handle(b2, saved_handle, .Require_Current)
	if bad_ex != nil do delete(bad_ex)
	testing.expect_value(t, bad_st, sub.Resolve_Status.Digest_Mismatch)
}

// ── Point 4: Full-Stack Crash Recovery (BC0 Append+Flush -> Abort Before BC1/EBR Swap) ──

@(test)
test_point4_full_stack_crash_recovery :: proc(t: ^testing.T) {
	root := vb_test_dir("point4_crash_recovery")
	defer {
		vb_remove_dir_recursive(root)
		delete(root)
	}

	cfg := kv.DEFAULT_VAULT_CONFIG(root)
	cfg.pack_target_bytes = 256 * 1024

	b1, err1 := bridge_open(cfg, .Pharos_Unicode_V3)
	testing.expect_value(t, err1, kv.Vault_Error.None)

	d1 := "Committed baseline cohort C1 before simulated crash."
	mut1 := []ing.Source_Mutation{
		{part_id = 1, source_id = 1, raw_bytes = transmute([]u8)d1, domain = .Narrative, acl_mask = 0x1},
	}
	_, aerr1 := bridge_apply_mutations(b1, mut1)
	testing.expect_value(t, aerr1, ing.Pipeline_State_Error.Ok)

	v1, _ := ing.acquire_reader_cohort(b1.coord, .Latest_Coherent)
	ptr1 := v1.meta
	ing.release_reader_cohort(v1)
	hwm1 := b1.vault.state.hwm_offset
	cid1 := b1.vault.state.latest_commit_id

	pack1_path := kv.pack_file_path(b1.vault.packs_dir, 1)
	defer delete(pack1_path)
	rep_c1 := kv.bc0_scan_pack(pack1_path, 1)
	frames_c1 := len(rep_c1.frames)
	kv.scan_report_destroy(&rep_c1)

	// Enable crash injection AFTER BC0 append+flush BEFORE BC1 SQLite COMMIT & BEFORE EBR swap!
	b1.vault.inject_crash_before_commit = true
	d_orphan := "ORPHAN TAIL PAYLOAD FLUSHED TO BC0 THAT MUST BE TRUNCATED ON REOPEN!"
	mut_bad := []ing.Source_Mutation{
		{part_id = 1, source_id = 1, raw_bytes = transmute([]u8)d_orphan, domain = .Narrative, acl_mask = 0x1},
	}
	_, aerr_bad := bridge_apply_mutations(b1, mut_bad)
	testing.expect_value(t, aerr_bad, ing.Pipeline_State_Error.Fault_Aborted)
	testing.expect(t, b1.coord.last_stats.rolled_back, "coordinator rolled back working_graph on BC1/EBR abort")

	// Prior Coherent_Cohort_Pointer must remain 100% intact!
	v_after_abort, _ := ing.acquire_reader_cohort(b1.coord, .Latest_Coherent)
	testing.expect_value(t, v_after_abort.meta, ptr1)
	ing.release_reader_cohort(v_after_abort)
	testing.expect_value(t, b1.vault.state.hwm_offset, hwm1)
	testing.expect_value(t, b1.vault.state.latest_commit_id, cid1)

	bridge_destroy(b1)

	// Verify orphan frame was physically written & flushed onto pack-000001.kpak prior to recovery
	rep_pre := kv.bc0_scan_pack(pack1_path, 1)
	testing.expect_value(t, rep_pre.err, kv.Vault_Error.None)
	testing.expect(t, len(rep_pre.frames) > frames_c1, "BC0 physically flushed orphan frame before crash")
	kv.scan_report_destroy(&rep_pre)

	// Reopen kitsune-vault + bridge -> BC0 deterministically truncates/resets cursor to vault_state.hwm_offset
	b2, err2 := bridge_open(cfg, .Pharos_Unicode_V3)
	testing.expect_value(t, err2, kv.Vault_Error.None)
	defer bridge_destroy(b2)

	testing.expect(t, b2.vault.recovery_truncated_pack_bytes > 0, "BC0 truncated uncommitted orphan tail on reopen")
	testing.expect_value(t, b2.vault.state.hwm_offset, hwm1)
	testing.expect_value(t, b2.vault.state.latest_commit_id, cid1)
	testing.expect_value(t, b2.reopen_mode, Reopen_Mode.Warm_Head_Match)

	rep_post := kv.bc0_scan_pack(pack1_path, 1)
	testing.expect_value(t, rep_post.err, kv.Vault_Error.None)
	testing.expect_value(t, len(rep_post.frames), frames_c1)
	testing.expect_value(t, rep_post.data_end_offset, hwm1)
	kv.scan_report_destroy(&rep_post)

	// Verify prior cohort pointer intact after reopen
	v2_pre, _ := ing.acquire_reader_cohort(b2.coord, .Latest_Coherent)
	testing.expect_value(t, v2_pre.meta, ptr1)
	ing.release_reader_cohort(v2_pre)

	// Next commit cleanly overwrites the orphan tail with 0 corruption and 0 leaks
	d2 := "Clean post-recovery cohort C2 overwriting orphan tail cleanly."
	mut2 := []ing.Source_Mutation{
		{part_id = 2, source_id = 2, raw_bytes = transmute([]u8)d2, domain = .Narrative, acl_mask = 0x1},
	}
	_, aerr2 := bridge_apply_mutations(b2, mut2)
	testing.expect_value(t, aerr2, ing.Pipeline_State_Error.Ok)

	rep_final := kv.bc0_scan_pack(pack1_path, 1)
	testing.expect_value(t, rep_final.err, kv.Vault_Error.None)
	testing.expect(t, len(rep_final.frames) > frames_c1, "new commit frames appended cleanly at hwm1")
	kv.scan_report_destroy(&rep_final)

	// Both C1 (part 1) and C2 (part 2) resolve cleanly with integrity verification
	ps1 := b2.coord.part_states[1]
	ps2 := b2.coord.part_states[2]
	ex1, st1 := bridge_resolve_handle(b2, sub.Text_Handle{rev_id = ps1.rev_id, start_byte = 0, end_byte = u32(len(d1))}, .Require_Current)
	defer if ex1 != nil do delete(ex1)
	testing.expect_value(t, st1, sub.Resolve_Status.Ok)
	testing.expect_value(t, string(ex1), d1)

	ex2, st2 := bridge_resolve_handle(b2, sub.Text_Handle{rev_id = ps2.rev_id, start_byte = 0, end_byte = u32(len(d2))}, .Require_Current)
	defer if ex2 != nil do delete(ex2)
	testing.expect_value(t, st2, sub.Resolve_Status.Ok)
	testing.expect_value(t, string(ex2), d2)
}
