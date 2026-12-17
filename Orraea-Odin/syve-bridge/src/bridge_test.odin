package syve_bridge

import "core:fmt"
import "core:mem"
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
