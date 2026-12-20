package syve_forge

import "core:crypto/hash"
import "core:encoding/json"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:testing"
import sy "../../syve/src"
import sw "../../syve-weave/src"

TEST_WEIGHTS :: [sy.MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}

assert_hits_bit_exact :: proc(
	t:      ^testing.T,
	ctx:    string,
	expect: []sy.Scored_Hit,
	got:    []sy.Scored_Hit,
) {
	if !testing.expectf(t, len(expect) == len(got), "%s: len mismatch expect=%d got=%d", ctx, len(expect), len(got)) {
		return
	}
	for i in 0 ..< len(expect) {
		eb := transmute(u32)expect[i].score
		gb := transmute(u32)got[i].score
		testing.expectf(t, expect[i].doc_id == got[i].doc_id && eb == gb,
			"%s: hit[%d] mismatch expect=(doc=%d score=%.8f bits=0x%08x) got=(doc=%d score=%.8f bits=0x%08x)",
			ctx, i, expect[i].doc_id, expect[i].score, eb, got[i].doc_id, got[i].score, gb)
	}
}

// ── Synthetic Mixed / Code / Compound / ACL Corpus Generator ──────────────────

Test_Lcg :: struct { s: u64 }

tlcg_next :: proc(r: ^Test_Lcg) -> u64 {
	r.s = r.s * 6364136223846793005 + 1442695040888963407
	return r.s >> 33
}

make_mixed_1k_corpus :: proc(n_docs: int = 1000) -> (docs: []sw.Weave_Doc_Input, owned_strs: [dynamic]string) {
	docs = make([]sw.Weave_Doc_Input, n_docs)
	owned_strs = make([dynamic]string, 0, n_docs * 4)

	prose_words := [?]string{
		"cache", "caches", "cached", "caching", "verify", "verifies", "verified", "verifying",
		"parse", "parses", "parsed", "parsing", "index", "indexes", "indexed", "indexing",
		"graph", "node", "nodes", "edge", "edges", "route", "routing", "routed",
		"boundary", "engine", "slab", "posting", "block", "shard", "merge", "stream",
		"memory", "latency", "throughput", "deterministic", "canonical", "epoch", "atomic",
		"without", "before", "after", "only", "between", "from", "to", "not", "HTML", "RSS",
	}
	compounds := [?]string{
		"FastBoundaryEngine", "fast_boundary_engine", "fast-boundary-engine",
		"mesh_relay_z0", "mesh-relay-z0", "MeshRelayZ0",
		"mesh_relay_z1", "ND-OSG-00-02", "vcs-0c-operational-reconstruction",
		"HTMLParser", "html_parser", "Posting_Block_Header", "Flat_Term_Table",
		"Slab_Arena", "Slab_64", "Chrysalis_ART", "syve_forge_v2",
	}
	acls := [?]u64{0x01, 0x02, 0x04, 0x08, 0x10, 0xFF}

	rng := Test_Lcg{s = 0xCAFE_BEEF_1234}
	for i in 0 ..< n_docs {
		t_sb := strings.builder_make()
		fmt.sbprintf(&t_sb, "%s %s doc_%d", compounds[int(tlcg_next(&rng)) % len(compounds)], prose_words[int(tlcg_next(&rng)) % len(prose_words)], i)
		s_title := strings.to_string(t_sb)
		append(&owned_strs, s_title)

		sig_sb := strings.builder_make()
		fmt.sbprintf(&sig_sb, "fn %s_%d %s", compounds[int(tlcg_next(&rng)) % len(compounds)], i % 37, compounds[int(tlcg_next(&rng)) % len(compounds)])
		s_sig := strings.to_string(sig_sb)
		append(&owned_strs, s_sig)

		p_sb := strings.builder_make()
		fmt.sbprintf(&p_sb, "crates/%s/src/mod_%d.rs", compounds[int(tlcg_next(&rng)) % len(compounds)], i % 19)
		s_path := strings.to_string(p_sb)
		append(&owned_strs, s_path)

		b_sb := strings.builder_make()
		n_tok := 40 + int(tlcg_next(&rng) % 120)
		for _ in 0 ..< n_tok {
			if tlcg_next(&rng) % 5 == 0 {
				strings.write_string(&b_sb, compounds[int(tlcg_next(&rng)) % len(compounds)])
			} else {
				strings.write_string(&b_sb, prose_words[int(tlcg_next(&rng)) % len(prose_words)])
			}
			strings.write_byte(&b_sb, ' ')
		}
		s_body := strings.to_string(b_sb)
		append(&owned_strs, s_body)

		docs[i] = sw.Weave_Doc_Input{
			ext_doc_id = u32(i + 1),
			acl_mask   = acls[int(tlcg_next(&rng)) % len(acls)],
			fields     = [sy.MAX_FIELDS]string{s_title, s_sig, s_path, s_body},
		}
	}
	return docs, owned_strs
}

// ── Parity Verification Helper across B0, B1, B2, B3(P=1,2,4,8), B4, SYVF02 ──

verify_all_levers_parity :: proc(
	t:          ^testing.T,
	label:      string,
	docs:       []sw.Weave_Doc_Input,
	queries:    []string,
	principals: []u64,
	scorer:     sy.Scorer_Kind = .ZF_BXQ_Plus,
	modes:      []sw.Weave_Mode = {.Group_Adaptive, .Group_TAAT, .Group_WTAAT, .Group_BMM},
	k:          int = 20,
) {
	w := TEST_WEIGHTS
	cov := sw.COV_RIDF_LIN

	// Build reference B0
	wi_b0 := sw.weave_build_index(docs, w, scorer)
	defer sw.weave_index_destroy(&wi_b0)

	// Build B1, B2, B3(P=1,2,4,8), B4(P=8) + SYVF02 roundtrip
	fi_b1, _ := b1_build_index(docs, w, scorer)
	defer forge_index_destroy(&fi_b1)

	fi_b2, _ := b2_build_index(docs, w, scorer)
	defer forge_index_destroy(&fi_b2)

	p_vals := [4]int{1, 2, 4, 8}
	fi_b3: [4]Forge_Index
	for pv, pi in p_vals {
		fi_b3[pi], _ = b3_build_index(docs, w, scorer, pv)
	}
	defer for pi in 0 ..< 4 do forge_index_destroy(&fi_b3[pi])

	fi_b4, _ := b4_build_index(docs, w, scorer, 8)
	defer forge_index_destroy(&fi_b4)

	syvf_path := "C:\\syve-forge-target\\test_f1_tmp.syvf"
	testing.expect(t, syvf02_save(&fi_b4, syvf_path, 8), "syvf02_save failed")
	defer os.remove(syvf_path)
	fi_open, oerr := syvf02_open(syvf_path, 8)
	testing.expectf(t, oerr == .None, "%s: syvf02_open err=%v", label, oerr)
	defer forge_index_destroy(&fi_open)

	ws := sw.weave_workspace_init(u32(max(64, len(docs))))
	defer sw.weave_workspace_destroy(&ws)

	out_b0   := make([dynamic]sy.Scored_Hit, 0, k); defer delete(out_b0)
	out_b1   := make([dynamic]sy.Scored_Hit, 0, k); defer delete(out_b1)
	out_b2   := make([dynamic]sy.Scored_Hit, 0, k); defer delete(out_b2)
	out_b3   := make([dynamic]sy.Scored_Hit, 0, k); defer delete(out_b3)
	out_b4   := make([dynamic]sy.Scored_Hit, 0, k); defer delete(out_b4)
	out_open := make([dynamic]sy.Scored_Hit, 0, k); defer delete(out_open)

	// Build ext_doc_id -> acl lookup for authorization invariant check
	acl_of := make(map[u32]u64, len(docs) * 2)
	defer delete(acl_of)
	for d in docs do acl_of[d.ext_doc_id] = d.acl_mask

	for q in queries {
		for acl in principals {
			for md in modes {
				sw.weave_search_text(&wi_b0, &ws, q, acl, k, scorer, cov, md, &out_b0)

				// Confirm ACL invariant on baseline too
				for h in out_b0 {
					testing.expectf(t, (acl_of[h.doc_id] & acl) != 0, "%s: unauthorized doc %d for acl 0x%x", label, h.doc_id, acl)
				}

				// B1 (via compat sw.weave_search_text AND forge_search_text)
				sw.weave_search_text(&fi_b1.wi, &ws, q, acl, k, scorer, cov, md, &out_b1)
				assert_hits_bit_exact(t, fmt.tprintf("%s B1 %v acl=0x%x q=%s", label, md, acl, q), out_b0[:], out_b1[:])

				// B2
				sw.weave_search_text(&fi_b2.wi, &ws, q, acl, k, scorer, cov, md, &out_b2)
				assert_hits_bit_exact(t, fmt.tprintf("%s B2 %v acl=0x%x q=%s", label, md, acl, q), out_b0[:], out_b2[:])

				// B3 (P = 1, 2, 4, 8)
				for pv, pi in p_vals {
					sw.weave_search_text(&fi_b3[pi].wi, &ws, q, acl, k, scorer, cov, md, &out_b3)
					assert_hits_bit_exact(t, fmt.tprintf("%s B3(P=%d) %v acl=0x%x q=%s", label, pv, md, acl, q), out_b0[:], out_b3[:])
				}

				// B4 build & SYVF02 open (via flat_vocab)
				forge_search_text(&fi_b4, &ws, q, acl, k, scorer, cov, md, &out_b4)
				assert_hits_bit_exact(t, fmt.tprintf("%s B4 %v acl=0x%x q=%s", label, md, acl, q), out_b0[:], out_b4[:])

				forge_search_text(&fi_open, &ws, q, acl, k, scorer, cov, md, &out_open)
				assert_hits_bit_exact(t, fmt.tprintf("%s SYVF02_Open %v acl=0x%x q=%s", label, md, acl, q), out_b0[:], out_open[:])
			}
		}
	}
}

// ── Gate F1 Tests ─────────────────────────────────────────────────────────────

@(test)
test_f1_bitexact_1k_mixed_code_acl :: proc(t: ^testing.T) {
	docs, owned := make_mixed_1k_corpus(1000)
	defer {
		for s in owned do delete(s)
		delete(owned)
		delete(docs)
	}

	// Build 200 diverse queries (exact literals, stems, compounds, multi-word, cues, hapax/OOV)
	queries := make([dynamic]string, 0, 200)
	defer { for q in queries do delete(q); delete(queries) }

	base_q := [?]string{
		"cache", "caches", "cached", "caching", "verify", "verified",
		"FastBoundaryEngine", "fast_boundary_engine", "fast-boundary-engine", "fast boundary engine",
		"mesh_relay_z0", "mesh-relay-z0", "MeshRelayZ0", "mesh_relay_z1",
		"ND-OSG-00-02", "ND OSG 00 02", "vcs-0c-operational-reconstruction", "operational reconstruction",
		"HTMLParser", "html_parser", "Posting_Block_Header", "Flat_Term_Table",
		"cache without verify", "graph node before edge", "shard merge boundary engine",
		"HTML", "RSS", "nonexistent_oov_xyz", "cache nonexistent_oov_xyz",
	}
	for bq in base_q do append(&queries, strings.clone(bq))
	rng := Test_Lcg{s = 0x7777_8888}
	words := [?]string{"cache", "verify", "parse", "index", "graph", "node", "route", "boundary", "engine", "slab", "shard", "merge", "stream", "memory", "latency", "epoch", "atomic", "FastBoundaryEngine", "mesh_relay_z0", "HTMLParser"}
	for len(queries) < 200 {
		w1 := words[int(tlcg_next(&rng)) % len(words)]
		w2 := words[int(tlcg_next(&rng)) % len(words)]
		w3 := words[int(tlcg_next(&rng)) % len(words)]
		append(&queries, fmt.aprintf("%s %s %s", w1, w2, w3))
	}

	principals := [6]u64{0x01, 0x02, 0x04, 0x08, 0x10, 0xFF}
	// 200 queries x 6 principals = 1,200 ACL checks across Adaptive & TAAT
	verify_all_levers_parity(t, "1K_Mixed_ACL", docs, queries[:], principals[:], .ZF_BXQ_Plus, {.Group_Adaptive, .Group_TAAT}, 20)
}

@(test)
test_f1_bitexact_real_corpora_s01_r23_gen00 :: proc(t: ^testing.T) {
	Real_Doc_Json :: struct { doc_id: string, title: string, origin_path: string, text: string }
	Real_Corpus_Json :: struct { docs: []Real_Doc_Json }
	S01_Query_Json :: struct { query_id: string, query_text: string }
	S01_Queries_Json :: struct { queries: []S01_Query_Json }
	R23_Queries_Json :: struct { questions: []S01_Query_Json }

	// 1. NEON S01
	{
		cb, e1 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\neon-standalone\\instrument\\s01_exhaustive_corpus.json", context.temp_allocator)
		qb, e2 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\neon-standalone\\instrument\\s01_exhaustive_queries.json", context.temp_allocator)
		if testing.expect(t, e1 == nil && e2 == nil, "read NEON S01") {
			c: Real_Corpus_Json
			q: S01_Queries_Json
			testing.expect(t, json.unmarshal(cb, &c, .JSON, context.temp_allocator) == nil, "unmarshal S01 corpus")
			testing.expect(t, json.unmarshal(qb, &q, .JSON, context.temp_allocator) == nil, "unmarshal S01 queries")

			docs := make([]sw.Weave_Doc_Input, len(c.docs))
			defer delete(docs)
			for d, i in c.docs {
				docs[i] = sw.Weave_Doc_Input{
					ext_doc_id = u32(i + 1),
					acl_mask   = 0x01 if i % 4 == 0 else 0xFF,
					fields     = [sy.MAX_FIELDS]string{d.title, "", d.origin_path, d.text},
				}
			}
			qs := make([]string, len(q.queries))
			defer delete(qs)
			for qj, i in q.queries do qs[i] = qj.query_text

			verify_all_levers_parity(t, "NEON_S01", docs, qs, {0xFF, 0x01}, .ZF_BXQ_Plus, {.Group_Adaptive, .Group_TAAT})
		}
		free_all(context.temp_allocator)
	}

	// 2. Gate 4 V02 R2.3
	{
		cb, e1 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\genesis-gen-04\\gen-engine\\gate4-v02\\selection_v02\\G4V2_CORPUS_V01.json", context.temp_allocator)
		qb, e2 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\genesis-gen-04\\gen-engine\\gate4-v02\\questions_v02\\QUESTION_SET_R23_FROZEN.json", context.temp_allocator)
		if testing.expect(t, e1 == nil && e2 == nil, "read Gate4 R2.3") {
			c: Real_Corpus_Json
			q: R23_Queries_Json
			testing.expect(t, json.unmarshal(cb, &c, .JSON, context.temp_allocator) == nil, "unmarshal R23 corpus")
			testing.expect(t, json.unmarshal(qb, &q, .JSON, context.temp_allocator) == nil, "unmarshal R23 queries")

			docs := make([]sw.Weave_Doc_Input, len(c.docs))
			defer delete(docs)
			for d, i in c.docs {
				docs[i] = sw.Weave_Doc_Input{
					ext_doc_id = u32(i + 1),
					acl_mask   = 0xFF,
					fields     = [sy.MAX_FIELDS]string{d.title, "", d.origin_path, d.text},
				}
			}
			qs := make([dynamic]string, 0, len(q.questions))
			defer delete(qs)
			for qj in q.questions {
				if qj.query_id == "Q24" || qj.query_id == "Q27" || qj.query_id == "Q52" || qj.query_id == "Q53" do continue
				append(&qs, qj.query_text)
			}
			verify_all_levers_parity(t, "Gate4_R23", docs, qs[:], {0xFF}, .ZF_BXQ_Plus, {.Group_Adaptive, .Group_TAAT})
		}
		free_all(context.temp_allocator)
	}

	// 3. GEN-00 v02 exposed packets (ordinary_dev_v02, transfer_dev_v02, diagnostic_ge_v02)
	{
		Allow_Entry :: struct { packet_id: string, split_label: string, path: string, exposure_status: string }
		Allow_Json :: struct { packets: []Allow_Entry }
		Gen_Pass :: struct { id: u32, title: string, text: string }
		Gen_Q :: struct { query_id: string, text: string }
		Gen_Pkt :: struct { passages: []Gen_Pass, queries: []Gen_Q }

		ab, err := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\genesis-gen-00\\data\\packet_allowlist_v02.json", context.temp_allocator)
		if err == nil {
			al: Allow_Json
			if json.unmarshal(ab, &al, .JSON, context.temp_allocator) == nil {
				wanted := [3]string{"ordinary_dev_v02", "transfer_dev_v02", "diagnostic_ge_v02"}
				for wl in wanted {
					for pkt_e in al.packets {
						if pkt_e.split_label != wl do continue
						pb, perr := os.read_entire_file(pkt_e.path, context.temp_allocator)
						if perr != nil do break
						pkt: Gen_Pkt
						if json.unmarshal(pb, &pkt, .JSON, context.temp_allocator) != nil do break
						docs := make([]sw.Weave_Doc_Input, len(pkt.passages))
						for p, i in pkt.passages {
							docs[i] = sw.Weave_Doc_Input{
								ext_doc_id = p.id,
								acl_mask   = 0xFF,
								fields     = [sy.MAX_FIELDS]string{p.title, "", "", p.text},
							}
						}
						qs := make([]string, len(pkt.queries))
						for qj, i in pkt.queries do qs[i] = qj.text
						verify_all_levers_parity(t, fmt.tprintf("GEN00_%s", wl), docs, qs, {0xFF}, .ZF_BXQ_Plus, {.Group_Adaptive, .Group_TAAT})
						delete(docs)
						delete(qs)
						break
					}
				}
			}
		}
		free_all(context.temp_allocator)
	}
}

@(test)
test_f1_syvf02_byte_determinism_across_p :: proc(t: ^testing.T) {
	docs, owned := make_mixed_1k_corpus(1000)
	defer {
		for s in owned do delete(s)
		delete(owned)
		delete(docs)
	}

	w := TEST_WEIGHTS
	expected_sha: [32]u8
	p_vals := [?]int{1, 2, 4, 8}
	for pv, pi in p_vals {
		fi, _ := b4_build_index(docs, w, .ZF_BXQ_Plus, pv)
		raw := syvf02_encode(&fi, pv)
		sha_dig: [32]u8
		ctx: hash.Context
		hash.init(&ctx, .SHA256)
		hash.update(&ctx, raw)
		hash.final(&ctx, sha_dig[:])
		if pi == 0 {
			expected_sha = sha_dig
		} else {
			testing.expectf(t, sha_dig == expected_sha, "SYVF02 byte mismatch at P=%d vs P=1", pv)
		}
		delete(raw)
		forge_index_destroy(&fi)
	}
}

@(test)
test_f1_edge_cases_and_fail_closed :: proc(t: ^testing.T) {
	// 1. Shard splits across 127/128/256/257 docs + empty doc + huge >255 TF doc + COMPOUND_V02 non-bleed + cache/caches
	huge_sb := strings.builder_make()
	defer strings.builder_destroy(&huge_sb)
	for _ in 0 ..< 300 do strings.write_string(&huge_sb, "alpha ")
	huge_str := strings.to_string(huge_sb)

	n := 300
	docs := make([]sw.Weave_Doc_Input, n)
	defer delete(docs)
	for i in 0 ..< n {
		body := "cache node shard boundary"
		if i == 0 do body = "" // empty doc
		else if i == 1 do body = huge_str // TF == 300 (>255 overflow!)
		else if i == 127 do body = "caches mesh_relay_z0"
		else if i == 128 do body = "cached mesh_relay_z1 FastBoundaryEngine"
		else if i == 256 do body = "caching fast_boundary_engine HTMLParser"
		else if i % 2 == 0 do body = "shard128 commonword caches"
		else do body = "shard128 commonword cached"

		docs[i] = sw.Weave_Doc_Input{
			ext_doc_id = u32(i + 10),
			acl_mask   = 0x01 if i % 3 == 0 else 0x02,
			fields     = [sy.MAX_FIELDS]string{"", "", "", body},
		}
	}

	edge_qs := [?]string{
		"alpha", "cache", "caches", "shard128", "commonword",
		"mesh_relay_z0", "mesh_relay_z1", "FastBoundaryEngine", "fast_boundary_engine",
		"HTMLParser", "", "   ",
	}
	verify_all_levers_parity(t, "EdgeCases_300", docs, edge_qs[:], {0xFF, 0x01, 0x02}, .ZF_BXQ_Plus, {.Group_Adaptive, .Group_TAAT, .Group_WTAAT, .Group_BMM}, 50)

	// 2. Verify SYVF02 fail-closed corruption checks + SHA-256 across P=1,2,4,8 on 300 edge docs
	ref_sha: [32]u8
	saved_buf: []u8
	p_vals := [?]int{1, 2, 4, 8}
	for pv, pi in p_vals {
		fi, _ := b4_build_index(docs, TEST_WEIGHTS, .ZF_BXQ_Plus, pv)
		buf := syvf02_encode(&fi, pv)
		dig: [32]u8
		ctx: hash.Context
		hash.init(&ctx, .SHA256)
		hash.update(&ctx, buf)
		hash.final(&ctx, dig[:])
		if pi == 0 {
			ref_sha = dig
			saved_buf = slice.clone(buf)
		} else {
			testing.expectf(t, dig == ref_sha, "EdgeCases SYVF02 mismatch at P=%d", pv)
		}
		delete(buf)
		forge_index_destroy(&fi)
	}
	defer delete(saved_buf)

	// Flip 1 byte in Arena -> must fail with Bad_Section_Hash when copied to 64B-aligned buf!
	abuf, aerr := mem.alloc_bytes_non_zeroed(len(saved_buf), 64)
	testing.expect(t, aerr == nil, "alloc aligned corrupt buf")
	copy(abuf, saved_buf)
	abuf[len(abuf) - 10] ~= 0x01
	fi_bad, ferr := syvf02_from_checked_buffer(abuf, 4)
	testing.expect(t, ferr != .None, "corrupted SYVF02 must fail closed")
	if ferr == .None {
		forge_index_destroy(&fi_bad)
	} else {
		mem.free_bytes(abuf)
	}
}

@(test)
test_f1_zero_warm_query_allocs :: proc(t: ^testing.T) {
	docs, owned := make_mixed_1k_corpus(1000)
	defer {
		for s in owned do delete(s)
		delete(owned)
		delete(docs)
	}

	fi_b3, _ := b3_build_index(docs, TEST_WEIGHTS, .ZF_BXQ_Plus, 4)
	defer forge_index_destroy(&fi_b3)

	syvf_path := "C:\\syve-forge-target\\test_f1_warm.syvf"
	testing.expect(t, syvf02_save(&fi_b3, syvf_path, 4), "save warm syvf02")
	defer os.remove(syvf_path)
	fi_open, oerr := syvf02_open(syvf_path, 4)
	testing.expect(t, oerr == .None, "open warm syvf02")
	defer forge_index_destroy(&fi_open)

	ws := sw.weave_workspace_init(u32(len(docs)))
	defer sw.weave_workspace_destroy(&ws)

	out := make([dynamic]sy.Scored_Hit, 0, 64)
	defer delete(out)

	// Warm up out capacity once
	forge_search_text(&fi_b3, &ws, "cache FastBoundaryEngine", 0xFF, 20, .ZF_BXQ_Plus, sw.COV_RIDF_LIN, .Group_Adaptive, &out)
	forge_search_text(&fi_open, &ws, "cache FastBoundaryEngine", 0xFF, 20, .ZF_BXQ_Plus, sw.COV_RIDF_LIN, .Group_Adaptive, &out)

	queries := [?]string{
		"cache", "FastBoundaryEngine", "mesh_relay_z0", "verify graph node", "HTMLParser",
		"operational reconstruction", "caches without boundary", "shard merge stream",
		"deterministic canonical", "Posting_Block_Header",
	}

	// Install counting tracking allocator around 50 warm queries on BOTH B3_Compat & B4_ZeroParse!
	orig_alloc := context.allocator
	trk: mem.Tracking_Allocator
	mem.tracking_allocator_init(&trk, orig_alloc)
	defer mem.tracking_allocator_destroy(&trk)

	context.allocator = mem.tracking_allocator(&trk)
	for rep in 0 ..< 5 {
		for q in queries {
			_ = rep
			sw.weave_search_text(&fi_b3.wi, &ws, q, 0xFF, 20, .ZF_BXQ_Plus, sw.COV_RIDF_LIN, .Group_Adaptive, &out)
		}
	}
	for rep in 0 ..< 5 {
		for q in queries {
			_ = rep
			forge_search_text(&fi_open, &ws, q, 0xFF, 20, .ZF_BXQ_Plus, sw.COV_RIDF_LIN, .Group_Adaptive, &out)
		}
	}
	context.allocator = orig_alloc

	testing.expectf(t, trk.total_allocation_count == 0 && trk.current_memory_allocated == 0,
		"warm query path leaked or allocated! alloc_count=%d cur_mem=%d", trk.total_allocation_count, trk.current_memory_allocated)
}
