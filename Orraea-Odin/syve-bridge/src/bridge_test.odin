package syve_bridge

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:testing"

import sy "../../syve/src"
import sw "../../syve-weave/src"
import sub "../../pharos-substrate/src"
import ing "../../pharos-ingest/src"

// Synthetic vocabulary: three-letter words "q" + two letters, so queries always hit a known document set.
make_word :: proc(i: int) -> string {
	buf: [3]u8
	buf[0] = 'q'
	buf[1] = u8('a' + (i / 26) % 26)
	buf[2] = u8('a' + i % 26)
	return strings.clone(string(buf[:]))
}

// Deterministic LCG (no global RNG state), so every run builds the same corpus.
Lcg :: struct { s: u64 }
lcg_next :: proc(r: ^Lcg) -> u64 {
	r.s = r.s * 6364136223846793005 + 1442695040888963407
	return r.s >> 33
}

// Build a plain source table of n documents of `words_per_doc` synthetic words each.
// Document ACLs are random non-zero bit sets over 8 bits; `acls` receives the matching ACL per source.
build_plain_table :: proc(n: int, words_per_doc: int, vocab: []string, seed: u64) -> (st: sub.Source_Table, acls: []Bridge_Source, texts: []string) {
	st = sub.source_table_init()
	acls = make([]Bridge_Source, n)
	texts = make([]string, n)
	rng := Lcg{s = seed}
	for i in 0 ..< n {
		sb := strings.builder_make()
		for w in 0 ..< words_per_doc {
			if w > 0 do strings.write_byte(&sb, ' ')
			strings.write_string(&sb, vocab[lcg_next(&rng) % u64(len(vocab))])
		}
		texts[i] = strings.to_string(sb)
		acl := u64(lcg_next(&rng) % 255) + 1
		acls[i] = Bridge_Source{source_id = sub.Source_Id(i + 1), acl_mask = acl}
		sub.source_put_revision(&st, sub.Source_Id(i + 1), transmute([]u8)texts[i])
	}
	return
}

free_plain :: proc(st: ^sub.Source_Table, acls: []Bridge_Source, texts: []string, vocab: []string) {
	sub.source_table_destroy(st)
	delete(acls)
	for t in texts do delete(t)
	delete(texts)
	for w in vocab do delete(w)
	delete(vocab)
}

make_vocab :: proc(n: int) -> []string {
	v := make([]string, n)
	for i in 0 ..< n do v[i] = make_word(i)
	return v
}

// Gate V1: cohort acquire/release parity against the real ingest pipeline.
@(test)
test_v1_cohort_acquire_release_parity :: proc(t: ^testing.T) {
	coord := ing.ingest_init(.Pharos_Unicode_V3)
	defer ing.ingest_destroy(coord)

	vocab := make_vocab(40)
	defer { for w in vocab do delete(w); delete(vocab) }
	rng := Lcg{s = 7}
	N :: 60
	muts := make([]ing.Source_Mutation, N)
	defer delete(muts)
	texts := make([]string, N)
	defer { for s in texts do delete(s); delete(texts) }
	acls := make([]Bridge_Source, N)
	defer delete(acls)
	for i in 0 ..< N {
		sb := strings.builder_make()
		for w in 0 ..< 12 {
			if w > 0 do strings.write_byte(&sb, ' ')
			strings.write_string(&sb, vocab[lcg_next(&rng) % u64(len(vocab))])
		}
		texts[i] = strings.to_string(sb)
		acl := u64(lcg_next(&rng) % 255) + 1
		acls[i] = Bridge_Source{source_id = sub.Source_Id(i + 1), acl_mask = acl}
		muts[i] = ing.Source_Mutation{part_id = u32(i + 1), source_id = sub.Source_Id(i + 1), raw_bytes = transmute([]u8)texts[i],
			domain = .Narrative, acl_mask = acl}
	}
	_, ierr := ing.ingest_apply_mutations(coord, muts)
	testing.expect_value(t, ierr, ing.Pipeline_State_Error.Ok)
	testing.expect_value(t, ing.publish_cohort_ebr(coord), ing.Pipeline_State_Error.Ok)

	view, vst := ing.acquire_reader_cohort(coord, .Latest_Coherent)
	testing.expect_value(t, vst, ing.Pipeline_State_Error.Ok)
	testing.expect(t, view != nil, "cohort view acquired")
	if view == nil do return
	held := view.active_readers

	b := bridge_build(&coord.sources, acls, view.meta.cohort_id)
	defer bridge_index_destroy(&b)
	bws := bridge_workspace_init(len(b.docs), 10)
	defer bridge_workspace_destroy(&bws)

	// Identical index built independently from the same source table, queried without a cohort view.
	b2 := bridge_build(&coord.sources, acls, view.meta.cohort_id)
	defer bridge_index_destroy(&b2)
	bws2 := bridge_workspace_init(len(b2.docs), 10)
	defer bridge_workspace_destroy(&bws2)

	q := strings.concatenate({vocab[0], " ", vocab[1]})
	defer delete(q)
	inside := bridge_query(&b, &bws, &coord.sources, view, q, 0xFF, 10, .Require_Current)
	outside := bridge_query(&b2, &bws2, &coord.sources, nil, q, 0xFF, 10, .Require_Current)
	testing.expect(t, len(inside) > 0, "cohort query returns hits (non-vacuous)")
	testing.expect_value(t, len(inside), len(outside))
	for i in 0 ..< min(len(inside), len(outside)) {
		testing.expect_value(t, inside[i].rev_id, outside[i].rev_id)
		testing.expect_value(t, inside[i].score, outside[i].score)
	}

	// A bridge whose cohort id differs from the acquired view must fail closed.
	wrong := bridge_build(&coord.sources, acls, view.meta.cohort_id + 1)
	defer bridge_index_destroy(&wrong)
	wrong_ws := bridge_workspace_init(len(wrong.docs), 10)
	defer bridge_workspace_destroy(&wrong_ws)
	mism := bridge_query(&wrong, &wrong_ws, &coord.sources, view, q, 0xFF, 10, .Require_Current)
	testing.expect_value(t, len(mism), 1)
	if len(mism) == 1 do testing.expect_value(t, mism[0].status, Bridge_Status.Cohort_Mismatch)

	// Acquire/release must balance: release gives back exactly the reader this test took.
	ing.release_reader_cohort(view)
	testing.expect_value(t, view.active_readers, held - 1)
}

// Gate V2: stale and withdrawn revisions are excluded under Require_Current, and labelled under Allow_Historical.
@(test)
test_v2_stale_and_withdrawn_policy :: proc(t: ^testing.T) {
	vocab := make_vocab(30)
	st, acls, texts := build_plain_table(40, 14, vocab, 11)
	defer free_plain(&st, acls, texts, vocab)

	// Plant a marker term in sources 5, 7 and 9, then index.
	marker := "qzz"
	markers := [3]int{5, 7, 9}
	for i in markers {
		new_text := strings.concatenate({texts[i], " ", marker})
		sub.source_put_revision(&st, sub.Source_Id(i + 1), transmute([]u8)new_text)
		delete(new_text)
	}
	// Source 5 keeps its old text in the index only if we index before replacing it: rebuild the index on the
	// marked corpus, then supersede source 5 and withdraw source 7 to exercise both policies.
	b := bridge_build(&st, acls, 1)
	defer bridge_index_destroy(&b)
	bws := bridge_workspace_init(len(b.docs), 40)
	defer bridge_workspace_destroy(&bws)

	before := bridge_query(&b, &bws, &st, nil, marker, 0xFF, 40, .Require_Current)
	srcs_before := map[sub.Source_Id]bool{}
	defer delete(srcs_before)
	for h in before do srcs_before[h.source_id] = true
	testing.expect(t, srcs_before[sub.Source_Id(6)] && srcs_before[sub.Source_Id(8)] && srcs_before[sub.Source_Id(10)], "marked sources retrieved before change")

	// Supersede source 5 (new revision without the marker) and withdraw source 7.
	sub.source_put_revision(&st, sub.Source_Id(6), transmute([]u8)texts[5])
	withdraw_rev := st.current_by_src[sub.Source_Id(8)]
	sub.source_withdraw_revision(&st, withdraw_rev)

	strict := bridge_query(&b, &bws, &st, nil, marker, 0xFF, 40, .Require_Current)
	for h in strict {
		testing.expect_value(t, h.status, Bridge_Status.Ok)
		testing.expect(t, h.source_id != sub.Source_Id(6), "superseded revision never returned under Require_Current")
		testing.expect(t, h.source_id != sub.Source_Id(8), "withdrawn revision never returned under Require_Current")
	}

	hist := bridge_query(&b, &bws, &st, nil, marker, 0xFF, 40, .Allow_Historical)
	saw_stale, saw_withdrawn := false, false
	for h in hist {
		if h.source_id == sub.Source_Id(6) {
			saw_stale = true
			testing.expect_value(t, h.status, Bridge_Status.Stale)
		}
		testing.expect(t, h.source_id != sub.Source_Id(8), "withdrawn revision is never returned, even historically")
		if h.source_id == sub.Source_Id(8) do saw_withdrawn = true
	}
	testing.expect(t, saw_stale, "superseded revision labelled Stale under Allow_Historical")
	testing.expect(t, !saw_withdrawn, "withdrawn revision dropped under Allow_Historical")
}

// Gate V3: pre-retrieval ACL fuzz against a brute-force oracle.
// The oracle ranks every candidate under an all-admitting mask, then post-filters by the principal, which is
// the definition of an ACL gate. The bridge's pre-retrieval gate must return exactly the same prefix.
@(test)
test_v3_acl_fuzz_vs_bruteforce_oracle :: proc(t: ^testing.T) {
	vocab := make_vocab(90)
	N :: 500
	st, acls, texts := build_plain_table(N, 18, vocab, 2026)
	defer free_plain(&st, acls, texts, vocab)

	b := bridge_build(&st, acls, 1)
	defer bridge_index_destroy(&b)
	n := len(b.docs)
	testing.expect_value(t, n, N)

	bws := bridge_workspace_init(n, 10)
	defer bridge_workspace_destroy(&bws)
	oracle_ws := sw.weave_workspace_init(u32(max(1, n)), n, true)
	defer sw.weave_workspace_destroy(&oracle_ws)

	rng := Lcg{s = 99}
	leaks := 0
	mismatches := 0
	queries := 0
	nonempty_oracle := 0
	total_hits := 0
	for _ in 0 ..< 200 {
		// Query = two words taken from one random document, so the candidate set is non-empty.
		d := int(lcg_next(&rng) % u64(n))
		w1 := vocab[lcg_next(&rng) % u64(len(vocab))]
		w2 := vocab[lcg_next(&rng) % u64(len(vocab))]
		q := strings.concatenate({w1, " ", w2})
		defer delete(q)
		_ = d

		// Full, unrestricted ranking (all bits admitted) is the oracle's candidate pool.
		full: [dynamic]sy.Scored_Hit
		defer delete(full)
		_, _ = sw.weave_search_text(&b.weave, &oracle_ws, q, max(u64), n, BRIDGE_SCORER, BRIDGE_COVERAGE, BRIDGE_MODE, &full)

		principals := [6]u64{0x01, 0x02, 0x10, 0x81, 0xFE, 0xFF}
		for p in principals {
			queries += 1
			hits := bridge_query(&b, &bws, &st, nil, q, p, 10, .Require_Current)
			total_hits += len(hits)

			// Brute-force oracle: post-filter the unrestricted ranking, keep the first 10 authorised.
			want := make([dynamic]sub.Source_Id, 0, 10)
			for h in full {
				if len(want) >= 10 do break
				doc := b.docs[h.doc_id]
				if (doc.acl_mask & p) != 0 do append(&want, doc.source_id)
			}

			got := make([dynamic]sub.Source_Id, 0, 10)
			for h in hits {
				append(&got, h.source_id)
				if h.source_id != 0 {
					// Leak check: every returned document must be authorised for this principal.
					for a in acls {
						if a.source_id == h.source_id && (a.acl_mask & p) == 0 do leaks += 1
					}
				}
			}
			if len(got) != len(want) {
				mismatches += 1
			} else {
				for i in 0 ..< len(got) {
					if got[i] != want[i] do mismatches += 1
				}
			}
			if len(want) > 0 do nonempty_oracle += 1
			delete(want)
			delete(got)
		}
	}
	testing.expect_value(t, leaks, 0)
	testing.expect_value(t, mismatches, 0)
	testing.expect(t, queries == 200 * 6, "all oracle comparisons ran")
	fmt.printfln("[V3] queries=%d principals_per_query=6 nonempty_oracle=%d total_bridge_hits=%d leaks=%d mismatches=%d", 200, nonempty_oracle, total_hits, leaks, mismatches)
	testing.expect(t, nonempty_oracle > 300, "most oracle comparisons are non-empty (non-vacuous)")
	testing.expect(t, total_hits > 300, "bridge returned authorised hits, not only empty results")

	// Principal zero admits nothing at all.
	zero := bridge_query(&b, &bws, &st, nil, "qaa qab", 0, 10, .Require_Current)
	testing.expect_value(t, len(zero), 0)
}

// Gate V4: warm queries perform zero heap allocations.
@(test)
test_v4_zero_warm_query_allocations :: proc(t: ^testing.T) {
	vocab := make_vocab(50)
	st, acls, texts := build_plain_table(120, 14, vocab, 5)
	defer free_plain(&st, acls, texts, vocab)

	b := bridge_build(&st, acls, 1)
	defer bridge_index_destroy(&b)
	bws := bridge_workspace_init(len(b.docs), 10)
	defer bridge_workspace_destroy(&bws)

	q := strings.concatenate({vocab[3], " ", vocab[4]})
	defer delete(q)
	// Warm-up: let every workspace buffer reach steady state.
	warm := bridge_query(&b, &bws, &st, nil, q, 0xFF, 10, .Require_Current)
	testing.expect(t, len(warm) > 0, "measured query returns hits (non-vacuous)")

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	before := track.total_allocation_count
	for _ in 0 ..< 50 {
		_ = bridge_query(&b, &bws, &st, nil, q, 0xFF, 10, .Require_Current)
	}
	after := track.total_allocation_count
	context.allocator = prev
	testing.expect_value(t, after - before, 0)
}

// Gate V5: mutation sensitivity. If the ACL gate were inverted, the leak detector used in V3 must fire.
// Builds the same corpus with every document's ACL bit-inverted in the index only, then counts leaks against the
// true ACLs. A zero count here would mean the detector is blind.
@(test)
test_v5_mutation_detector_fires_on_inverted_gate :: proc(t: ^testing.T) {
	vocab := make_vocab(90)
	st, acls, texts := build_plain_table(300, 18, vocab, 2026)
	defer free_plain(&st, acls, texts, vocab)

	inverted := make([]Bridge_Source, len(acls))
	defer delete(inverted)
	for a, i in acls do inverted[i] = Bridge_Source{source_id = a.source_id, acl_mask = ~a.acl_mask}
	b := bridge_build(&st, inverted, 1)
	defer bridge_index_destroy(&b)
	bws := bridge_workspace_init(len(b.docs), 10)
	defer bridge_workspace_destroy(&bws)

	leaks := 0
	rng := Lcg{s = 31}
	for _ in 0 ..< 100 {
		q := strings.concatenate({vocab[lcg_next(&rng) % 90], " ", vocab[lcg_next(&rng) % 90]})
		defer delete(q)
		hits := bridge_query(&b, &bws, &st, nil, q, 0x01, 10, .Require_Current)
		for h in hits {
			for a in acls {
				if a.source_id == h.source_id && (a.acl_mask & 0x01) == 0 do leaks += 1
			}
		}
	}
	fmt.printfln("[V5] mutation: inverted-ACL leaks detected=%d over 100 queries (principal 0x01)", leaks)
	testing.expect(t, leaks > 0, "inverted ACL gate is detected by the leak check")
}

// ── v0.2: graph-node ACL cross-check ─────────────────────────────────────────

// Publish one cohort from a list of mutations (part_id = source_id, as in V1) and acquire it.
v2_publish_and_acquire :: proc(coord: ^ing.Ingest_Coordinator, muts: []ing.Source_Mutation) -> ^ing.Reader_Cohort_View {
	_, _ = ing.ingest_apply_mutations(coord, muts)
	_ = ing.publish_cohort_ebr(coord)
	view, _ := ing.acquire_reader_cohort(coord, .Latest_Coherent)
	return view
}

// Partition map for documents built by v2_mutations: part_id = source_id.
v2_partitions :: proc(n: int) -> []Source_Partition {
	parts := make([]Source_Partition, n)
	for i in 0 ..< n do parts[i] = Source_Partition{source_id = sub.Source_Id(i + 1), part_id = u32(i + 1)}
	return parts
}

// Documents with mixed public and restricted ACLs. Returns mutations, caller ACLs, and owned text.
v2_mutations :: proc(n: int, seed: u64) -> (muts: []ing.Source_Mutation, acls: []Bridge_Source, texts: []string) {
	vocab := make_vocab(40)
	defer { for w in vocab do delete(w); delete(vocab) }
	muts = make([]ing.Source_Mutation, n)
	acls = make([]Bridge_Source, n)
	texts = make([]string, n)
	rng := Lcg{s = seed}
	for i in 0 ..< n {
		sb := strings.builder_make()
		for w in 0 ..< 12 {
			if w > 0 do strings.write_byte(&sb, ' ')
			strings.write_string(&sb, vocab[lcg_next(&rng) % u64(len(vocab))])
		}
		texts[i] = strings.to_string(sb)
		// Mixed: roughly one in four documents is restricted to a single bit.
		acl: u64 = 0x01 if lcg_next(&rng) % 4 == 0 else 0xFF
		acls[i] = Bridge_Source{source_id = sub.Source_Id(i + 1), acl_mask = acl}
		muts[i] = ing.Source_Mutation{part_id = u32(i + 1), source_id = sub.Source_Id(i + 1), raw_bytes = transmute([]u8)texts[i], domain = .Narrative, acl_mask = acl}
	}
	return
}

// V6: graph-derived ACLs agree with caller ACLs on a real pharos-ingest cohort, with restricted documents present.
@(test)
test_v6_graph_acl_parity_and_heterogeneity :: proc(t: ^testing.T) {
	coord := ing.ingest_init(.Pharos_Unicode_V3)
	defer ing.ingest_destroy(coord)
	N :: 60
	muts, acls, texts := v2_mutations(N, 11)
	defer { delete(muts); delete(acls); for s in texts do delete(s); delete(texts) }
	view := v2_publish_and_acquire(coord, muts)
	testing.expect(t, view != nil, "cohort view acquired")
	if view == nil do return
	defer ing.release_reader_cohort(view)

	parts := v2_partitions(N)
	defer delete(parts)
	b, stats, err := bridge_build_checked(&coord.sources, acls, view.meta.cohort_id, Bridge_Build_Options{
		graph = &view.graph, partitions = parts, verify = .Strict_Equal, ungraphed = .Deny_Fail_Closed,
	})
	defer bridge_index_destroy(&b)
	testing.expect_value(t, err, Bridge_Build_Error.None)
	testing.expect(t, stats.verified_graph_docs > 0, "some documents verified against graph nodes")
	testing.expect_value(t, stats.verified_graph_docs, u32(N))
	testing.expect_value(t, stats.rejected_acl_mismatches, u32(0))
	testing.expect_value(t, stats.ungraphed_docs, u32(0))
	testing.expect_value(t, len(b.docs), N)
	// Exact parity: every indexed document's caller ACL equals the graph-derived mask.
	masks: map[u32]Graph_Part_Mask
	defer delete(masks)
	graph_part_masks(&view.graph, &masks)
	for doc in b.docs {
		pm, has := masks[u32(doc.source_id)]
		testing.expect(t, has && pm.count > 0, "document has graph nodes")
		testing.expect_value(t, doc.acl_mask, pm.mask)
		testing.expect(t, !pm.hetero, "projected document nodes share one ACL")
	}
}

// V7: a stale permissive caller ACL against a restricted graph must fail closed and admit no restricted document.
@(test)
test_v7_stale_caller_graph_revocation_fails_closed :: proc(t: ^testing.T) {
	coord := ing.ingest_init(.Pharos_Unicode_V3)
	defer ing.ingest_destroy(coord)
	N :: 30
	muts, acls, texts := v2_mutations(N, 23)
	defer { delete(muts); delete(acls); for s in texts do delete(s); delete(texts) }
	first := v2_publish_and_acquire(coord, muts)
	if first != nil do ing.release_reader_cohort(first)

	// Revoke: restrict document 7 in the source table and in the graph (same source, new ACL).
	REVOKED :: 7
	revoke := ing.Source_Mutation{part_id = REVOKED, source_id = sub.Source_Id(REVOKED), raw_bytes = transmute([]u8)texts[REVOKED-1],
		domain = .Narrative, acl_mask = 0x02}
	view := v2_publish_and_acquire(coord, []ing.Source_Mutation{revoke})
	testing.expect(t, view != nil, "revoked cohort acquired")
	if view == nil do return
	defer ing.release_reader_cohort(view)

	parts := v2_partitions(N)
	defer delete(parts)

	// Stale caller: every document keeps its original ACL, but the revoked document still carries the old
	// permissive grant 0xFF that the revocation removed.
	stale := make([]Bridge_Source, N)
	defer delete(stale)
	copy(stale, acls)
	stale[REVOKED-1].acl_mask = 0xFF
	b, stats, err := bridge_build_checked(&coord.sources, stale, view.meta.cohort_id, Bridge_Build_Options{
		graph = &view.graph, partitions = parts, verify = .Subset, ungraphed = .Deny_Fail_Closed,
	})
	defer bridge_index_destroy(&b)
	testing.expect_value(t, err, Bridge_Build_Error.Acl_Graph_Mismatch)
	testing.expect(t, stats.rejected_acl_mismatches >= 1, "stale grant counted as mismatch")
	testing.expect_value(t, stats.first_mismatch_source, sub.Source_Id(REVOKED))
	testing.expect_value(t, len(b.docs), 0)
	testing.expect(t, !b.built, "fail-closed build owns no index")

	// Positive control: the corrected caller ACL for the revoked document builds cleanly.
	fixed := make([]Bridge_Source, N)
	defer delete(fixed)
	copy(fixed, stale)
	fixed[REVOKED-1].acl_mask = 0x02
	b2, stats2, err2 := bridge_build_checked(&coord.sources, fixed, view.meta.cohort_id, Bridge_Build_Options{
		graph = &view.graph, partitions = parts, verify = .Subset, ungraphed = .Deny_Fail_Closed,
	})
	defer bridge_index_destroy(&b2)
	testing.expect_value(t, err2, Bridge_Build_Error.None)
	testing.expect_value(t, stats2.rejected_acl_mismatches, u32(0))
	testing.expect_value(t, len(b2.docs), N)

	// No document in the fixed index is admitted to a principal outside its graph mask.
	ws := bridge_workspace_init(len(b2.docs), 10)
	defer bridge_workspace_destroy(&ws)
	q := strings.concatenate({"qaa", " ", "qab"})
	defer delete(q)
	hits := bridge_query(&b2, &ws, &coord.sources, view, q, 0x04, 10, .Require_Current)
	for h in hits do testing.expect(t, h.source_id != sub.Source_Id(REVOKED), "revoked document invisible to a principal without its bit")
}

// V8: documents with no live graph node follow the ungraphed policy explicitly.
@(test)
test_v8_ungraphed_policy_accounting :: proc(t: ^testing.T) {
	coord := ing.ingest_init(.Pharos_Unicode_V3)
	defer ing.ingest_destroy(coord)
	N :: 20
	muts, acls, texts := v2_mutations(N, 31)
	defer { delete(muts); delete(acls); for s in texts do delete(s); delete(texts) }
	view := v2_publish_and_acquire(coord, muts)
	testing.expect(t, view != nil, "cohort view acquired")
	if view == nil do return
	defer ing.release_reader_cohort(view)

	// An extra source present in the source table but never projected into the graph.
	EXTRA :: sub.Source_Id(N + 1)
	ungraphed_text := "qaa qab qac qad qae"
	sub.source_put_revision(&coord.sources, EXTRA, transmute([]u8)ungraphed_text)
	caller := make([]Bridge_Source, N + 1)
	defer delete(caller)
	copy(caller, acls)
	caller[N] = Bridge_Source{source_id = EXTRA, acl_mask = 0xFF}

	parts := v2_partitions(N)
	defer delete(parts)

	allow, astats, aerr := bridge_build_checked(&coord.sources, caller, view.meta.cohort_id, Bridge_Build_Options{
		graph = &view.graph, partitions = parts, verify = .Subset, ungraphed = .Allow_Caller_Acl,
	})
	defer bridge_index_destroy(&allow)
	testing.expect_value(t, aerr, Bridge_Build_Error.None)
	testing.expect_value(t, astats.ungraphed_docs, u32(1))
	testing.expect_value(t, astats.rejected_ungraphed_docs, u32(0))
	testing.expect_value(t, len(allow.docs), N + 1)

	deny, dstats, derr := bridge_build_checked(&coord.sources, caller, view.meta.cohort_id, Bridge_Build_Options{
		graph = &view.graph, partitions = parts, verify = .Subset, ungraphed = .Deny_Fail_Closed,
	})
	defer bridge_index_destroy(&deny)
	testing.expect_value(t, derr, Bridge_Build_Error.None)
	testing.expect_value(t, dstats.ungraphed_docs, u32(1))
	testing.expect_value(t, dstats.rejected_ungraphed_docs, u32(1))
	testing.expect_value(t, len(deny.docs), N)
	for d in deny.docs do testing.expect(t, d.source_id != EXTRA, "ungraphed document excluded under Deny_Fail_Closed")
}

// ── v0.3: SYVF01 persistence, lifecycle admission and lazy span handles ─────

V3_TMP_DIR :: "C:/orraea-odin-target/syve-bridge-v03/test-tmp"

// Copy bytes into a fresh 64-byte-aligned buffer (what syvf_read_aligned produces from a file).
v3_aligned_copy :: proc(bytes: []u8) -> []u8 {
	buf, _ := mem.alloc_bytes_non_zeroed(len(bytes), 64)
	copy(buf, bytes)
	return buf
}

// Compare two indexes over the same table on many queries and principals. Returns hits compared.
v3_query_parity :: proc(t: ^testing.T, a, b: ^Bridge_Index, st: ^sub.Source_Table, n_vocab: int) -> int {
	vocab := make_vocab(n_vocab)
	defer { for w in vocab do delete(w); delete(vocab) }
	wa := bridge_workspace_init(len(a.docs), 10)
	defer bridge_workspace_destroy(&wa)
	wb := bridge_workspace_init(len(b.docs), 10)
	defer bridge_workspace_destroy(&wb)
	compared := 0
	principals := [3]u64{0x01, 0x02, 0xFF}
	for qi in 0 ..< 60 {
		q := strings.concatenate({vocab[qi % n_vocab], " ", vocab[(qi * 7 + 3) % n_vocab]})
		defer delete(q)
		for p in principals {
			ha := bridge_query(a, &wa, st, nil, q, p, 10, .Require_Current)
			hb := bridge_query(b, &wb, st, nil, q, p, 10, .Require_Current)
			testing.expect_value(t, len(ha), len(hb))
			for i in 0 ..< min(len(ha), len(hb)) {
				testing.expect_value(t, ha[i].source_id, hb[i].source_id)
				testing.expect_value(t, ha[i].rev_id, hb[i].rev_id)
				testing.expect_value(t, transmute(u32)ha[i].score, transmute(u32)hb[i].score)
				compared += 1
			}
		}
	}
	return compared
}

// V9: a SYVF01 round trip serves bit-identical results, and identical builds serialize to identical bytes.
@(test)
test_v9_syvf_round_trip_parity_and_determinism :: proc(t: ^testing.T) {
	coord := ing.ingest_init(.Pharos_Unicode_V3)
	defer ing.ingest_destroy(coord)
	N :: 80
	muts, acls, texts := v2_mutations(N, 41)
	defer { delete(muts); delete(acls); for s in texts do delete(s); delete(texts) }
	view := v2_publish_and_acquire(coord, muts)
	if view == nil { testing.expect(t, false, "cohort acquired"); return }
	defer ing.release_reader_cohort(view)
	parts := v2_partitions(N)
	defer delete(parts)
	opts := Bridge_Build_Options{graph = &view.graph, partitions = parts, verify = .Strict_Equal, ungraphed = .Deny_Fail_Closed}

	b, stats, err := bridge_build_checked(&coord.sources, acls, view.meta.cohort_id, opts)
	defer bridge_index_destroy(&b)
	testing.expect_value(t, err, Bridge_Build_Error.None)
	stamp := bridge_stamp_for(&coord.sources, acls, view)
	bytes := bridge_to_syvf_bytes(&b, stamp, opts, stats)
	defer delete(bytes)

	b2, s2, _ := bridge_build_checked(&coord.sources, acls, view.meta.cohort_id, opts)
	defer bridge_index_destroy(&b2)
	bytes2 := bridge_to_syvf_bytes(&b2, stamp, opts, s2)
	defer delete(bytes2)
	testing.expect(t, slice.equal(bytes, bytes2), "identical builds serialize to identical bytes")

	buf := v3_aligned_copy(bytes)
	opened, got, sc, oerr := bridge_from_syvf_checked(buf)
	testing.expect_value(t, oerr, SYVF_Error.None)
	if oerr != .None { mem.free_bytes(buf); return }
	defer bridge_index_destroy(&opened)
	testing.expect(t, got == stamp, "stamp round-trips")
	testing.expect_value(t, sc.build_stats.verified_graph_docs, u32(N))
	testing.expect_value(t, len(opened.docs), len(b.docs))

	compared := v3_query_parity(t, &b, &opened, &coord.sources, 40)
	testing.expect(t, compared > 500, "parity compared a non-trivial number of hits")
	fmt.printfln("[V9] syvf_bytes=%d hits_compared=%d", len(bytes), compared)
}

// V10: any corruption of header, descriptor table, a section, padding or length fails closed.
@(test)
test_v10_syvf_corruption_fails_closed :: proc(t: ^testing.T) {
	vocab := make_vocab(60)
	st, acls, texts := build_plain_table(150, 16, vocab, 77)
	defer free_plain(&st, acls, texts, vocab)
	b := bridge_build(&st, acls, 1)
	defer bridge_index_destroy(&b)
	bytes := bridge_to_syvf_bytes(&b, {}, {}, {})
	defer delete(bytes)

	// Sanity: the pristine copy opens.
	{
		buf := v3_aligned_copy(bytes)
		ok_idx, _, _, e := bridge_from_syvf_checked(buf)
		testing.expect_value(t, e, SYVF_Error.None)
		if e == .None {
			bridge_index_destroy(&ok_idx)
		} else {
			mem.free_bytes(buf)
		}
	}

	descs: [SYVF_SECTIONS]SYVF_Section_Desc
	mem.copy(&descs[0], &bytes[size_of(SYVF_Header)], size_of(descs))
	positions := make([dynamic]int)
	defer delete(positions)
	append(&positions, 0, 8, 16, 40, 100, size_of(SYVF_Header) - 1)                // header fields and generation hash
	append(&positions, size_of(SYVF_Header) + 10, size_of(SYVF_Header) + 64 * 5 + 40) // descriptor table
	for d in descs {
		if d.length > 0 {
			append(&positions, int(d.offset), int(d.offset + d.length / 2), int(d.offset + d.length - 1))
		}
		if d.offset > 0 do append(&positions, int(d.offset) - 1) // padding or table tail before each section
	}
	append(&positions, len(bytes) - 1)

	rejected := 0
	for pos in positions {
		buf := v3_aligned_copy(bytes)
		buf[pos] ~= 0x5A
		idx, _, _, e := bridge_from_syvf_checked(buf)
		if e == .None {
			testing.expectf(t, false, "corruption at byte %d was accepted", pos)
			bridge_index_destroy(&idx)
		} else {
			rejected += 1
			mem.free_bytes(buf)
		}
	}
	testing.expect_value(t, rejected, len(positions))

	// Truncation and misalignment.
	{
		buf := v3_aligned_copy(bytes[:len(bytes) - 64])
		_, _, _, e := bridge_from_syvf_checked(buf)
		testing.expect(t, e != .None, "truncated file rejected")
		mem.free_bytes(buf)
	}
	{
		raw, _ := mem.alloc_bytes_non_zeroed(len(bytes) + 64, 64)
		copy(raw[1:], bytes)
		_, _, _, e := bridge_from_syvf_checked(raw[1:len(bytes) + 1])
		testing.expect_value(t, e, SYVF_Error.Misaligned_Buffer)
		mem.free_bytes(raw)
	}
	fmt.printfln("[V10] corruption_positions=%d rejected=%d", len(positions), rejected)
}

// Hash a file's bytes (for "file untouched" checks).
v3_file_digest :: proc(path: string) -> [32]u8 {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil do return {}
	defer delete(data)
	return sub.blake3_hash(data)
}

// V11: lifecycle admission. Missing -> rebuild+save; same cohort -> warm open; simulated restart -> warm open;
// edit -> stale rebuild; corrupt file -> rebuild; revoked ACL with stale caller -> build refused, file untouched.
@(test)
test_v11_lifecycle_admission :: proc(t: ^testing.T) {
	_ = os.make_directory_all(V3_TMP_DIR)
	path := V3_TMP_DIR + "/v11.syvf"
	if os.exists(path) do _ = os.remove(path)
	N :: 50
	muts, acls, texts := v2_mutations(N, 53)
	defer { delete(muts); delete(acls); for s in texts do delete(s); delete(texts) }
	parts := v2_partitions(N)
	defer delete(parts)

	// Process A.
	{
		coord := ing.ingest_init(.Pharos_Unicode_V3)
		defer ing.ingest_destroy(coord)
		view := v2_publish_and_acquire(coord, muts)
		if view == nil { testing.expect(t, false, "cohort A acquired"); return }
		defer ing.release_reader_cohort(view)
		opts := Bridge_Build_Options{graph = &view.graph, partitions = parts, verify = .Strict_Equal, ungraphed = .Deny_Fail_Closed}

		b1, r1 := bridge_open_or_rebuild(path, &coord.sources, acls, view, opts)
		testing.expect_value(t, r1.admission, Bridge_Admission.Rebuilt_Missing)
		testing.expect(t, r1.saved, "first build persisted")
		bridge_index_destroy(&b1)

		b2, r2 := bridge_open_or_rebuild(path, &coord.sources, acls, view, opts)
		defer bridge_index_destroy(&b2)
		testing.expect_value(t, r2.admission, Bridge_Admission.Warm_Open)
		testing.expect(t, b2.file_buf != nil, "warm open is file-backed")
		fresh, _, _ := bridge_build_checked(&coord.sources, acls, view.meta.cohort_id, opts)
		defer bridge_index_destroy(&fresh)
		testing.expect(t, v3_query_parity(t, &fresh, &b2, &coord.sources, 40) > 300, "warm-open parity non-vacuous")
	}

	// Process B: a fresh coordinator over the same inputs (simulated restart).
	coord := ing.ingest_init(.Pharos_Unicode_V3)
	defer ing.ingest_destroy(coord)
	view := v2_publish_and_acquire(coord, muts)
	if view == nil { testing.expect(t, false, "cohort B acquired"); return }
	opts := Bridge_Build_Options{graph = &view.graph, partitions = parts, verify = .Strict_Equal, ungraphed = .Deny_Fail_Closed}
	{
		b3, r3 := bridge_open_or_rebuild(path, &coord.sources, acls, view, opts)
		defer bridge_index_destroy(&b3)
		testing.expect_value(t, r3.admission, Bridge_Admission.Warm_Open)
		fresh, _, _ := bridge_build_checked(&coord.sources, acls, view.meta.cohort_id, opts)
		defer bridge_index_destroy(&fresh)
		testing.expect(t, v3_query_parity(t, &fresh, &b3, &coord.sources, 40) > 300, "restart parity non-vacuous")
	}
	ing.release_reader_cohort(view)

	// Edit one document: new cohort, new revision -> the persisted file is stale.
	edit_text := "qaa qab qac edited body for the lifecycle test"
	edit := ing.Source_Mutation{part_id = 9, source_id = sub.Source_Id(9), raw_bytes = transmute([]u8)edit_text, domain = .Narrative, acl_mask = acls[8].acl_mask}
	view = v2_publish_and_acquire(coord, []ing.Source_Mutation{edit})
	if view == nil { testing.expect(t, false, "edited cohort acquired"); return }
	opts.graph = &view.graph
	{
		b4, r4 := bridge_open_or_rebuild(path, &coord.sources, acls, view, opts)
		defer bridge_index_destroy(&b4)
		testing.expect_value(t, r4.admission, Bridge_Admission.Rebuilt_Stale)
		testing.expect(t, r4.saved, "stale rebuild persisted")
	}

	// Corrupt the file on disk -> rebuild.
	{
		data, _ := os.read_entire_file(path, context.allocator)
		data[len(data) / 2] ~= 0xFF
		_ = os.write_entire_file(path, data)
		delete(data)
		b5, r5 := bridge_open_or_rebuild(path, &coord.sources, acls, view, opts)
		defer bridge_index_destroy(&b5)
		testing.expect_value(t, r5.admission, Bridge_Admission.Rebuilt_Corrupt)
		testing.expect(t, r5.load_error != .None, "corruption reported")
	}
	ing.release_reader_cohort(view)

	// Revoke document 5 in the graph; the caller still passes its old ACL -> refused, no index, file untouched.
	before := v3_file_digest(path)
	revoke := ing.Source_Mutation{part_id = 5, source_id = sub.Source_Id(5), raw_bytes = transmute([]u8)texts[4], domain = .Narrative, acl_mask = 0x02}
	view = v2_publish_and_acquire(coord, []ing.Source_Mutation{revoke})
	if view == nil { testing.expect(t, false, "revoked cohort acquired"); return }
	defer ing.release_reader_cohort(view)
	opts.graph = &view.graph
	b6, r6 := bridge_open_or_rebuild(path, &coord.sources, acls, view, opts)
	defer bridge_index_destroy(&b6)
	testing.expect_value(t, r6.admission, Bridge_Admission.Build_Failed)
	testing.expect_value(t, r6.build_error, Bridge_Build_Error.Acl_Graph_Mismatch)
	testing.expect(t, !b6.built && len(b6.docs) == 0, "no index served after refusal")
	testing.expect(t, v3_file_digest(path) == before, "persisted file untouched by a refused build")
	_ = os.remove(path)
}

// Plain table whose documents have three paragraphs; the target words sit in paragraph `2` or `3`.
v3_paragraph_table :: proc(n: int, vocab: []string) -> (st: sub.Source_Table, acls: []Bridge_Source, texts: []string) {
	st = sub.source_table_init()
	acls = make([]Bridge_Source, n)
	texts = make([]string, n)
	rng := Lcg{s = 99}
	filler :: proc(sb: ^strings.Builder, rng: ^Lcg, vocab: []string, words: int) {
		for w in 0 ..< words {
			if w > 0 do strings.write_byte(sb, ' ')
			strings.write_string(sb, vocab[lcg_next(rng) % u64(len(vocab))])
		}
		strings.write_string(sb, ".")
	}
	for i in 0 ..< n {
		sb := strings.builder_make()
		target_para := 1 + i % 2
		for p in 0 ..< 3 {
			if p > 0 do strings.write_string(&sb, "\n\n")
			filler(&sb, &rng, vocab, 20)
			if p == target_para && i % 3 != 0 do strings.write_string(&sb, " zebrafish quantumleap appear here.")
		}
		texts[i] = strings.to_string(sb)
		acls[i] = Bridge_Source{source_id = sub.Source_Id(i + 1), acl_mask = 0xFF}
		sub.source_put_revision(&st, sub.Source_Id(i + 1), transmute([]u8)texts[i])
	}
	return
}

// V12: span refinement returns the paragraph that holds the query terms, inside the document, without changing ranking.
@(test)
test_v12_lazy_span_handles :: proc(t: ^testing.T) {
	vocab := make_vocab(60)
	st, acls, texts := v3_paragraph_table(60, vocab)
	defer free_plain(&st, acls, texts, vocab)
	b := bridge_build(&st, acls, 1)
	defer bridge_index_destroy(&b)
	ws_doc := bridge_workspace_init(len(b.docs), 10)
	defer bridge_workspace_destroy(&ws_doc)
	ws_span := bridge_workspace_init(len(b.docs), 10)
	defer bridge_workspace_destroy(&ws_span)

	q := "zebrafish quantumleap"
	doc_hits := bridge_query(&b, &ws_doc, &st, nil, q, 0xFF, 10, .Require_Current)
	span_hits := bridge_query_spans(&b, &ws_span, &st, nil, q, 0xFF, 10, .Require_Current)
	testing.expect(t, len(span_hits) == 10, "query returns a full page")
	testing.expect_value(t, len(span_hits), len(doc_hits))
	refined := 0
	for i in 0 ..< min(len(span_hits), len(doc_hits)) {
		h := span_hits[i]
		testing.expect_value(t, h.rev_id, doc_hits[i].rev_id)
		testing.expect_value(t, transmute(u32)h.score, transmute(u32)doc_hits[i].score)
		testing.expect(t, h.span.rev_id == h.rev_id && h.span.start_byte <= h.span.end_byte && h.span.end_byte <= h.handle.end_byte, "span inside its document")
		if h.span_kind == .Paragraph {
			refined += 1
			text := texts[int(h.source_id) - 1][h.span.start_byte:h.span.end_byte]
			testing.expect(t, strings.contains(text, "zebrafish") && strings.contains(text, "quantumleap"), "refined span holds both query terms")
			testing.expect(t, h.span.end_byte - h.span.start_byte < h.handle.end_byte, "refined span is narrower than the document")
			testing.expect_value(t, h.span_groups, u16(2))
		}
	}
	testing.expect_value(t, refined, len(span_hits))
	fmt.printfln("[V12] hits=%d refined_to_paragraph=%d", len(span_hits), refined)
}

// V13: warm span queries perform zero heap allocations.
@(test)
test_v13_zero_warm_span_query_allocations :: proc(t: ^testing.T) {
	vocab := make_vocab(60)
	st, acls, texts := v3_paragraph_table(80, vocab)
	defer free_plain(&st, acls, texts, vocab)
	b := bridge_build(&st, acls, 1)
	defer bridge_index_destroy(&b)
	bws := bridge_workspace_init(len(b.docs), 10)
	defer bridge_workspace_destroy(&bws)
	q := "zebrafish quantumleap"
	warm := bridge_query_spans(&b, &bws, &st, nil, q, 0xFF, 10, .Require_Current)
	testing.expect(t, len(warm) > 0, "measured span query returns hits (non-vacuous)")

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	before := track.total_allocation_count
	for _ in 0 ..< 50 {
		_ = bridge_query_spans(&b, &bws, &st, nil, q, 0xFF, 10, .Require_Current)
	}
	after := track.total_allocation_count
	context.allocator = prev
	testing.expect_value(t, after - before, 0)
}

// V14: experimental delta tier safety. Tombstones hide base copies (ACL-only revocation included), edits are
// searchable, a stale caller fails closed, merged output stays score-ordered, and the merge ratio forces a full merge.
@(test)
test_v14_tiered_delta_safety :: proc(t: ^testing.T) {
	coord := ing.ingest_init(.Pharos_Unicode_V3)
	defer ing.ingest_destroy(coord)
	N :: 40
	muts, acls, texts := v2_mutations(N, 61)
	defer { delete(muts); delete(acls); for s in texts do delete(s); delete(texts) }
	parts := v2_partitions(N)
	defer delete(parts)
	view := v2_publish_and_acquire(coord, muts)
	if view == nil { testing.expect(t, false, "cohort acquired"); return }
	opts := Bridge_Build_Options{graph = &view.graph, partitions = parts, verify = .Strict_Equal, ungraphed = .Deny_Fail_Closed}
	base, _, berr := bridge_build_checked(&coord.sources, acls, view.meta.cohort_id, opts)
	testing.expect_value(t, berr, Bridge_Build_Error.None)
	ti := tiered_init(base, 10, 0.25, view.meta.permission_epoch)
	defer tiered_destroy(ti)
	ing.release_reader_cohort(view)

	cur := make([]Bridge_Source, N)
	defer delete(cur)
	copy(cur, acls)

	// 1. ACL-only revocation of source 5 (same bytes, ACL 0x02).
	cur[4].acl_mask = 0x02
	view = v2_publish_and_acquire(coord, []ing.Source_Mutation{{part_id = 5, source_id = 5, raw_bytes = transmute([]u8)texts[4], domain = .Narrative, acl_mask = 0x02}})
	opts.graph = &view.graph
	r1, _ := tiered_apply_edits(ti, &coord.sources, cur, []sub.Source_Id{5}, view, opts)
	testing.expect_value(t, r1, Tiered_Edit_Result.Delta_Rebuilt)
	words := strings.fields(texts[4])
	defer delete(words)
	q5 := strings.concatenate({words[0], " ", words[1], " ", words[2]})
	defer delete(q5)
	seen_with_bit := false
	for p in ([3]u64{0x01, 0xFD, 0x02}) {
		hits := tiered_query(ti, &coord.sources, view, q5, p, 10, .Require_Current)
		for h in hits {
			if h.source_id == 5 {
				testing.expect(t, p & 0x02 != 0, "revoked document visible only to principals holding its new bit")
				if p == 0x02 do seen_with_bit = true
			}
		}
		for i in 1 ..< len(hits) do testing.expect(t, hits[i - 1].score >= hits[i].score, "merged output score-ordered")
	}
	testing.expect(t, seen_with_bit, "revoked document still reachable with its new bit (non-vacuous)")
	ing.release_reader_cohort(view)

	// 2. Content edit of source 9: the new body is searchable and current.
	new9 := "zebrafish quantumleap appear in the edited body"
	view = v2_publish_and_acquire(coord, []ing.Source_Mutation{{part_id = 9, source_id = 9, raw_bytes = transmute([]u8)new9, domain = .Narrative, acl_mask = cur[8].acl_mask}})
	opts.graph = &view.graph
	r2, _ := tiered_apply_edits(ti, &coord.sources, cur, []sub.Source_Id{9}, view, opts)
	testing.expect_value(t, r2, Tiered_Edit_Result.Delta_Rebuilt)
	h2 := tiered_query(ti, &coord.sources, view, "zebrafish", 0xFF, 10, .Require_Current)
	found9 := false
	for h in h2 do if h.source_id == 9 && h.status == .Ok && h.rev_id == coord.sources.current_by_src[9] do found9 = true
	testing.expect(t, found9, "edited body found at its current revision")
	ing.release_reader_cohort(view)

	// 3. Stale caller: graph restricts source 12, caller still grants 0xFF -> refused; source 12 is hidden, not stale.
	view = v2_publish_and_acquire(coord, []ing.Source_Mutation{{part_id = 12, source_id = 12, raw_bytes = transmute([]u8)texts[11], domain = .Narrative, acl_mask = 0x02}})
	opts.graph = &view.graph
	stale := make([]Bridge_Source, N)
	defer delete(stale)
	copy(stale, cur)
	stale[11].acl_mask = 0xFF
	r3, _ := tiered_apply_edits(ti, &coord.sources, stale, []sub.Source_Id{12}, view, opts)
	testing.expect_value(t, r3, Tiered_Edit_Result.Build_Failed)
	w12 := strings.fields(texts[11])
	defer delete(w12)
	q12 := strings.concatenate({w12[0], " ", w12[1], " ", w12[2]})
	defer delete(q12)
	for h in tiered_query(ti, &coord.sources, view, q12, 0xFF, 10, .Require_Current) {
		testing.expect(t, h.source_id != 12, "refused source is not served from the base")
	}
	ing.release_reader_cohort(view)

	// 4. Exceed the merge ratio (cap = 0.25 * 40 = 10 sources) -> full merge with the corrected ACLs.
	cur[11].acl_mask = 0x02
	edits := make([dynamic]ing.Source_Mutation)
	defer delete(edits)
	changed := make([dynamic]sub.Source_Id)
	defer delete(changed)
	for i in 20 ..< 28 {
		append(&edits, ing.Source_Mutation{part_id = u32(i + 1), source_id = sub.Source_Id(i + 1), raw_bytes = transmute([]u8)texts[(i + 3) % N], domain = .Narrative, acl_mask = cur[i].acl_mask})
		append(&changed, sub.Source_Id(i + 1))
	}
	view = v2_publish_and_acquire(coord, edits[:])
	defer ing.release_reader_cohort(view)
	opts.graph = &view.graph
	r4, _ := tiered_apply_edits(ti, &coord.sources, cur, changed[:], view, opts)
	testing.expect_value(t, r4, Tiered_Edit_Result.Full_Merge)
	testing.expect_value(t, len(ti.delta_src), 0)
	testing.expect_value(t, ti.full_merges, u32(1))
	fmt.printfln("[V14] delta_rebuilds=%d full_merges=%d", ti.delta_rebuilds, ti.full_merges)
}
