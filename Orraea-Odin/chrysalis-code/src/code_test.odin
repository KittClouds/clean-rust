package chrysalis_code

import "core:fmt"
import "core:slice"
import "core:sync"
import "core:testing"
import "core:thread"

// Brute-force authorized oracle for exact/prefix/hump/fuzzy verification.
Oracle_Sym :: struct {
	sym_id:    u64,
	file_id:   u32,
	acl_mask:  u64,
	qualified: string,
}

oracle_osa_dist :: proc(a, b: []u8) -> u8 {
	na := len(a)
	nb := len(b)
	if na == 0 { return u8(min(nb, 255)) }
	if nb == 0 { return u8(min(na, 255)) }
	if abs(na - nb) > 4 { return 255 }
	dp := make([]int, (na + 1) * (nb + 1))
	defer delete(dp)
	w := nb + 1
	for i in 0..=na { dp[i * w + 0] = i }
	for j in 0..=nb { dp[0 * w + j] = j }
	for i in 1..=na {
		for j in 1..=nb {
			cost := 0 if a[i - 1] == b[j - 1] else 1
			v := min(dp[(i - 1) * w + j] + 1, min(dp[i * w + (j - 1)] + 1, dp[(i - 1) * w + (j - 1)] + cost))
			if i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] {
				v = min(v, dp[(i - 2) * w + (j - 2)] + 1)
			}
			dp[i * w + j] = v
		}
	}
	return u8(min(dp[na * w + nb], 255))
}

oracle_search :: proc(
	corpus: []Oracle_Sym,
	query:  string,
	opts:   Code_Search_Opts,
	alloc   := context.allocator,
) -> [dynamic]Code_Hit {
	out := make([dynamic]Code_Hit, 0, 32, alloc)
	is_qual := has_qualifier_sep(query)
	cs_q := canonicalize_symbol(query)
	q_canon := cs_q.canon_buf[:int(cs_q.canon_len)]

	for s in corpus {
		if (s.acl_mask & opts.principal_acl) == 0 { continue }
		cs_s := canonicalize_symbol(s.qualified)
		s_canon := cs_s.canon_buf[:int(cs_s.canon_len)]

		best_found := false
		best: Code_Hit

		try_hit :: proc(best_found: ^bool, best: ^Code_Hit, cand: Code_Hit) {
			if !best_found^ {
				best_found^ = true
				best^ = cand
				return
			}
			better := cand.kind < best.kind || (cand.kind == best.kind && (cand.dist < best.dist || (cand.dist == best.dist && cand.score > best.score)))
			if better { best^ = cand }
		}

		// 1. Exact / Prefix
		if len(s_canon) >= len(q_canon) && (opts.allow_prefix || is_qual || len(s_canon) == len(q_canon)) {
			ok_p := true
			for k in 0..<len(q_canon) { if s_canon[k] != q_canon[k] { ok_p = false; break } }
			if ok_p {
				if is_qual {
					ok_q, ex_segs := match_qualified_segments(query, s.qualified)
					if ok_q {
						kind := Code_Match_Kind.Exact_Qualified if s.qualified == query else Code_Match_Kind.Qualified_Segment
						try_hit(&best_found, &best, Code_Hit{
							sym_id = s.sym_id, file_id = s.file_id, acl_mask = s.acl_mask,
							kind = kind, dist = 0, score = 1000 + u32(ex_segs) * 50, qualified = s.qualified,
						})
					}
				} else {
					kind := Code_Match_Kind.Prefix
					score := u32(500)
					if len(s_canon) == len(q_canon) {
						leaf_s := s.qualified[int(cs_s.leaf_start):]
						kind = .Exact_Leaf_Case if leaf_s == query else .Exact_Canon
						score = 1000 if kind == .Exact_Leaf_Case else 900
					}
					try_hit(&best_found, &best, Code_Hit{
						sym_id = s.sym_id, file_id = s.file_id, acl_mask = s.acl_mask,
						kind = kind, dist = 0, score = score, qualified = s.qualified,
					})
				}
			}
		}

		// 2. CamelHump / Qualified-Segment
		if opts.allow_hump {
			if is_qual {
				ok_q, ex_segs := match_qualified_segments(query, s.qualified)
				if ok_q {
					try_hit(&best_found, &best, Code_Hit{
						sym_id = s.sym_id, file_id = s.file_id, acl_mask = s.acl_mask,
						kind = .Qualified_Segment, dist = 0, score = 800 + u32(ex_segs) * 50, qualified = s.qualified,
					})
				}
			} else {
				ok_h, bh := match_camel_hump(q_canon, s_canon, cs_s.boundary_bits)
				if ok_h {
					try_hit(&best_found, &best, Code_Hit{
						sym_id = s.sym_id, file_id = s.file_id, acl_mask = s.acl_mask,
						kind = .Camel_Hump, dist = 0, score = 700 + u32(bh) * 20, qualified = s.qualified,
					})
				}
			}
		}

		// 3. Fuzzy OSA
		if !is_qual && opts.max_radius > 0 {
			d := oracle_osa_dist(q_canon, s_canon)
			if d <= opts.max_radius {
				try_hit(&best_found, &best, Code_Hit{
					sym_id = s.sym_id, file_id = s.file_id, acl_mask = s.acl_mask,
					kind = .Fuzzy_Osa, dist = d, score = u32(400 - int(d) * 100), qualified = s.qualified,
				})
			}
		}

		if best_found { append(&out, best) }
	}

	slice.sort_by(out[:], proc(a, b: Code_Hit) -> bool {
		if a.kind != b.kind { return a.kind < b.kind }
		if a.dist != b.dist { return a.dist < b.dist }
		if a.score != b.score { return a.score > b.score }
		return a.sym_id < b.sym_id
	})
	if opts.limit > 0 && len(out) > opts.limit {
		resize(&out, opts.limit)
	}
	return out
}

@(test)
test_single_entry_multimode_and_overflow :: proc(t: ^testing.T) {
	tree := code_art_init()
	defer code_art_destroy(&tree)

	sc := code_scratch_init()
	defer code_scratch_destroy(&sc)

	tx := code_tx_begin(&tree)
	base_syms := [?]Code_Symbol_Input{
		{sym_id = 1, file_id = 1, acl_mask = 0x1, qualified = "foundry::authority::FastBoundaryEngine"},
		{sym_id = 2, file_id = 1, acl_mask = 0x1, qualified = "foundry::authority::FoundryAuthorityEngine::open"},
		{sym_id = 3, file_id = 2, acl_mask = 0x1, qualified = "db::net::open"},
		{sym_id = 4, file_id = 2, acl_mask = 0x1, qualified = "crate::engine::fast_boundary_engine"},
		{sym_id = 5, file_id = 3, acl_mask = 0x1, qualified = "net::http::HTTPServerHandler"},
	}
	for s in base_syms { code_tx_insert_symbol(&tx, s) }

	// Insert 75 colliding `mod_XX::open` symbols to exercise Code_Slab_64.overflow_next chaining (>64 identical canonical leaves!)
	overflow_names := make([dynamic]string, 0, 75)
	defer {
		for s in overflow_names { delete(s) }
		delete(overflow_names)
	}
	for i in 0..<75 {
		name := fmt.aprintf("pkg_%02d::sub::open", i)
		append(&overflow_names, name)
		code_tx_insert_symbol(&tx, Code_Symbol_Input{
			sym_id    = u64(100 + i),
			file_id   = u32(10 + i),
			acl_mask  = u64(1) << u64(i % 4),
			qualified = name,
		})
	}
	code_tx_commit(&tx)

	testing.expect_value(t, tree.symbol_count, u64(80))

	snap := code_snapshot_acquire(&tree)
	defer code_snapshot_release(&tree, snap)

	// 1. Exact leaf case vs snake_case (single 1x entry finds BOTH!)
	hits, _ := code_search(snap, "FastBoundaryEngine", Code_Search_Opts{principal_acl = 0x1, limit = 10, max_radius = 2, policy = .Osa, allow_prefix = true, allow_hump = true}, &sc)
	testing.expect_value(t, len(hits), 2)
	testing.expect_value(t, hits[0].sym_id, u64(1))
	testing.expect_value(t, hits[0].kind, Code_Match_Kind.Exact_Leaf_Case)
	testing.expect_value(t, hits[1].sym_id, u64(4))
	testing.expect_value(t, hits[1].kind, Code_Match_Kind.Exact_Canon)

	// 2. Snake query finds CamelCase symbol!
	hits, _ = code_search(snap, "fast_boundary_engine", Code_Search_Opts{principal_acl = 0x1, limit = 10, max_radius = 0, allow_prefix = false, allow_hump = false}, &sc)
	testing.expect_value(t, len(hits), 2)
	testing.expect_value(t, hits[0].sym_id, u64(4))
	testing.expect_value(t, hits[0].kind, Code_Match_Kind.Exact_Leaf_Case)
	testing.expect_value(t, hits[1].sym_id, u64(1))
	testing.expect_value(t, hits[1].kind, Code_Match_Kind.Exact_Canon)

	// 3. Acronym CamelHump: "FBE", "fbe", "FastB", "HSH"
	for q in ([?]string{"FBE", "fbe", "FastB"}) {
		hits, _ = code_search(snap, q, Code_Search_Opts{principal_acl = 0x1, limit = 10, max_radius = 0, allow_prefix = true, allow_hump = true}, &sc)
		found_1 := false
		for h in hits { if h.sym_id == 1 { found_1 = true } }
		testing.expectf(t, found_1, "query %q failed to find FastBoundaryEngine", q)
	}
	hits, _ = code_search(snap, "HSH", Code_Search_Opts{principal_acl = 0x1, limit = 10, max_radius = 0, allow_prefix = false, allow_hump = true}, &sc)
	testing.expect_value(t, len(hits), 1)
	testing.expect_value(t, hits[0].sym_id, u64(5))

	// 4. Qualified-segment subsequence: "auth::open", "f::a::FBE"
	hits, _ = code_search(snap, "auth::open", Code_Search_Opts{principal_acl = 0x1, limit = 10, max_radius = 0, allow_prefix = true, allow_hump = true}, &sc)
	testing.expect_value(t, len(hits), 1)
	testing.expect_value(t, hits[0].sym_id, u64(2))

	hits, _ = code_search(snap, "f::a::FBE", Code_Search_Opts{principal_acl = 0x1, limit = 10, max_radius = 0, allow_prefix = true, allow_hump = true}, &sc)
	testing.expect_value(t, len(hits), 1)
	testing.expect_value(t, hits[0].sym_id, u64(1))

	// 5. Fuzzy OSA k=1 (deletion) & k=1 (adjacent transposition)
	hits, _ = code_search(snap, "FastBoundryEngine", Code_Search_Opts{principal_acl = 0x1, limit = 10, max_radius = 2, policy = .Osa, allow_prefix = true, allow_hump = true}, &sc)
	testing.expect(t, len(hits) >= 2 && hits[0].dist == 1, "OSA k=1 deletion failed")

	hits, _ = code_search(snap, "FastBuondaryEngine", Code_Search_Opts{principal_acl = 0x1, limit = 10, max_radius = 2, policy = .Osa, allow_prefix = true, allow_hump = true}, &sc)
	testing.expect(t, len(hits) >= 2 && hits[0].dist == 1, "OSA k=1 transposition failed")

	// 6. Overflow chain (>64 identical `open` leaves) + ACL filtering across chained slabs
	hits, _ = code_search(snap, "open", Code_Search_Opts{principal_acl = 0xF, limit = 200, max_radius = 0, allow_prefix = false, allow_hump = false}, &sc)
	testing.expect_value(t, len(hits), 77) // sym 2 + sym 3 + 75 overflow symbols

	// Principal with only bit 2 (0x4) sees only the 19 overflow symbols with i%4==2
	hits, _ = code_search(snap, "open", Code_Search_Opts{principal_acl = 0x4, limit = 200, max_radius = 0, allow_prefix = false, allow_hump = false}, &sc)
	testing.expect_value(t, len(hits), 19)
	for h in hits { testing.expect(t, (h.acl_mask & 0x4) != 0, "unauthorized hit leaked from overflow chain!") }
}

@(test)
test_acl_pruning_completeness :: proc(t: ^testing.T) {
	tree := code_art_init()
	defer code_art_destroy(&tree)

	sc := code_scratch_init()
	defer code_scratch_destroy(&sc)

	N :: 50_000
	RESTRICTED_BIT :: u64(1) << 7

	corpus := make([dynamic]Oracle_Sym, 0, N)
	owned_names := make([dynamic]string, 0, N)
	defer {
		for s in owned_names { delete(s) }
		delete(owned_names)
		delete(corpus)
	}

	prefixes := [?]string{
		"FastBoundary", "FoundryAuthority", "PharosGraph", "GenesisPosting",
		"ChrysalisSlab", "DragonflyWave", "OrraeaVault", "KitsuneTrace",
	}
	suffixes := [?]string{
		"Engine", "Resolver", "Scanner", "Builder", "Catalog", "Snapshot", "Reader", "Writer",
	}

	tx := code_tx_begin(&tree)
	for i in 0..<N {
		// ~1% accessible to RESTRICTED_BIT (repo 7), 99% spread across other 63 repos!
		repo_bit: u64
		if i % 100 == 37 {
			repo_bit = RESTRICTED_BIT
		} else {
			r := u64(i % 63)
			if r >= 7 { r += 1 }
			repo_bit = u64(1) << r
		}
		p := prefixes[i % len(prefixes)]
		s := suffixes[(i / len(prefixes)) % len(suffixes)]
		qname := fmt.aprintf("repo_%02d::mod_%03d::%s%s_%05d", i % 64, i % 512, p, s, i)
		append(&owned_names, qname)
		append(&corpus, Oracle_Sym{sym_id = u64(i + 1), file_id = u32(i / 20), acl_mask = repo_bit, qualified = qname})
		code_tx_insert_symbol(&tx, Code_Symbol_Input{
			sym_id = u64(i + 1), file_id = u32(i / 20), acl_mask = repo_bit, qualified = qname,
		})
	}
	code_tx_commit(&tx)
	testing.expect_value(t, tree.symbol_count, u64(N))

	snap := code_snapshot_acquire(&tree)
	defer code_snapshot_release(&tree, snap)

	// Test queries across Prefix, Exact, CamelHump, and Fuzzy OSA k=2 with restricted 1% principal!
	Query_Case :: struct { q: string, opts: Code_Search_Opts }
	cases := [?]Query_Case{
		{"FastBoundaryEngine", Code_Search_Opts{principal_acl = RESTRICTED_BIT, limit = 10, max_radius = 0, allow_prefix = true, allow_hump = false}},
		{"FBE",                Code_Search_Opts{principal_acl = RESTRICTED_BIT, limit = 10, max_radius = 0, allow_prefix = false, allow_hump = true}},
		{"FastBoundryEngine_00037", Code_Search_Opts{principal_acl = RESTRICTED_BIT, limit = 10, max_radius = 2, policy = .Osa, allow_prefix = false, allow_hump = false}},
		{"PharosGraphBuilder_00137", Code_Search_Opts{principal_acl = RESTRICTED_BIT, limit = 10, max_radius = 2, policy = .Osa, allow_prefix = false, allow_hump = false}},
		{"repo_37::FastBoundaryEngine_00037", Code_Search_Opts{principal_acl = RESTRICTED_BIT, limit = 10, max_radius = 0, allow_prefix = true, allow_hump = true}},
	}

	total_pruned_acl: u32 = 0
	for c in cases {
		got, st := code_search(snap, c.q, c.opts, &sc)
		exp := oracle_search(corpus[:], c.q, c.opts)
		defer delete(exp)

		total_pruned_acl += st.pruned_acl_nodes
		testing.expectf(t, len(got) == len(exp), "query %q len mismatch: got=%d exp=%d", c.q, len(got), len(exp))
		for i in 0..<min(len(got), len(exp)) {
			testing.expect(t, (got[i].acl_mask & RESTRICTED_BIT) != 0, "unauthorized hit returned!")
			testing.expectf(t, got[i].sym_id == exp[i].sym_id && got[i].kind == exp[i].kind && got[i].dist == exp[i].dist,
				"query %q hit[%d] mismatch: got=(id=%d,k=%v,d=%d) exp=(id=%d,k=%v,d=%d)",
				c.q, i, got[i].sym_id, got[i].kind, got[i].dist, exp[i].sym_id, exp[i].kind, exp[i].dist)
		}
	}
	testing.expectf(t, total_pruned_acl > 0, "expected pre-retrieval ACL pruning > 0, got %d", total_pruned_acl)
}

Reader_Ctx :: struct {
	tree:      ^Code_ART,
	slot:      int,
	acl_mask:  u64,
	stop_flag: ^bool,
	queries:   u64,
	bad_acls:  u64,
}

reader_worker :: proc(ctx_ptr: rawptr) {
	rc := (^Reader_Ctx)(ctx_ptr)
	sc := code_scratch_init()
	defer code_scratch_destroy(&sc)

	qs := [?]string{"AlphaWorker", "BetaService", "AW", "AlphaWrker_000"}
	qi := 0
	for !sync.atomic_load_explicit(rc.stop_flag, .Acquire) {
		snap := code_snapshot_acquire(rc.tree, rc.slot)
		q := qs[qi % len(qs)]
		qi += 1
		hits, _ := code_search(snap, q, Code_Search_Opts{
			principal_acl = rc.acl_mask, limit = 10, max_radius = 1, policy = .Osa, allow_prefix = true, allow_hump = true,
		}, &sc)
		for h in hits {
			if (h.acl_mask & rc.acl_mask) == 0 {
				sync.atomic_add(&rc.bad_acls, 1)
			}
		}
		code_snapshot_release(rc.tree, snap)
		rc.queries += 1
	}
}

@(test)
test_cow_file_tx_rollback_and_concurrency :: proc(t: ^testing.T) {
	tree := code_art_init()
	defer code_art_destroy(&tree)

	sc := code_scratch_init()
	defer code_scratch_destroy(&sc)

	// 1. Load 1,000 files x 20 symbols = 20,000 symbols using code_tx_replace_file
	owned_names := make([dynamic]string, 0, 25_000)
	defer {
		for s in owned_names { delete(s) }
		delete(owned_names)
	}

	batch: [20]Code_Symbol_Input
	tx := code_tx_begin(&tree)
	for f in u32(0)..<1000 {
		acl := u64(1) << u64(f % 4)
		for j in 0..<20 {
			name := fmt.aprintf("f%04d::AlphaWorker_%03d_%02d", f, f % 100, j)
			append(&owned_names, name)
			batch[j] = Code_Symbol_Input{
				sym_id    = u64(f) * 100 + u64(j) + 1,
				file_id   = f,
				acl_mask  = acl,
				qualified = name,
			}
		}
		code_tx_replace_file(&tx, f, batch[:])
	}
	code_tx_commit(&tx)
	testing.expect_value(t, tree.symbol_count, u64(20_000))

	// 2. Replace 12 files atomically in one CoW transaction
	tx2 := code_tx_begin(&tree)
	for f in u32(0)..<12 {
		acl := u64(1) << u64(f % 4)
		for j in 0..<20 {
			name := fmt.aprintf("f%04d::BetaService_%03d_%02d", f, f, j)
			append(&owned_names, name)
			batch[j] = Code_Symbol_Input{
				sym_id    = 9_000_000 + u64(f) * 100 + u64(j) + 1,
				file_id   = f,
				acl_mask  = acl,
				qualified = name,
			}
		}
		code_tx_replace_file(&tx2, f, batch[:])
	}
	code_tx_commit(&tx2)
	testing.expect_value(t, tree.symbol_count, u64(20_000))

	snap := code_snapshot_acquire(&tree)
	hits, _ := code_search(snap, "AlphaWorker_000_00", Code_Search_Opts{principal_acl = 0xF, limit = 50, allow_prefix = false, allow_hump = false}, &sc)
	for h in hits { testing.expect(t, h.file_id >= 12, "old symbol from replaced file 0..11 still visible!") }
	hits, _ = code_search(snap, "BetaService_005_03", Code_Search_Opts{principal_acl = 0xF, limit = 10, allow_prefix = false, allow_hump = false}, &sc)
	testing.expect_value(t, len(hits), 1)
	testing.expect_value(t, hits[0].file_id, u32(5))
	code_snapshot_release(&tree, snap)

	// 3. Test code_tx_rollback: 100% arena reclamation + file_index restored!
	saved_alloc := tree.cur_arena.total_allocated
	saved_count := tree.symbol_count
	tx_rb := code_tx_begin(&tree)
	for f in u32(20)..<30 {
		for j in 0..<20 {
			name := fmt.aprintf("f%04d::GammaRollback_%02d", f, j)
			append(&owned_names, name)
			batch[j] = Code_Symbol_Input{sym_id = 8_000_000 + u64(f) * 100 + u64(j), file_id = f, acl_mask = 0xF, qualified = name}
		}
		code_tx_replace_file(&tx_rb, f, batch[:])
	}
	code_tx_rollback(&tx_rb)
	testing.expect_value(t, tree.cur_arena.total_allocated, saved_alloc)
	testing.expect_value(t, tree.symbol_count, saved_count)

	snap = code_snapshot_acquire(&tree)
	hits, _ = code_search(snap, "GammaRollback", Code_Search_Opts{principal_acl = 0xF, limit = 10, allow_prefix = true, allow_hump = false}, &sc)
	testing.expect_value(t, len(hits), 0)
	code_snapshot_release(&tree, snap)

	// 4. 4 Concurrent EBR Readers + Live File-Replacing Writer!
	stop_flag := false
	ctxs: [4]Reader_Ctx
	threads: [4]^thread.Thread
	for i in 0..<4 {
		ctxs[i] = Reader_Ctx{tree = &tree, slot = i, acl_mask = u64(1) << u64(i), stop_flag = &stop_flag}
		threads[i] = thread.create_and_start_with_data(&ctxs[i], reader_worker)
	}

	for round in 0..<25 {
		txw := code_tx_begin(&tree)
		f := u32(50 + (round % 20))
		acl := u64(1) << u64(f % 4)
		for j in 0..<20 {
			name := fmt.aprintf("f%04d::BetaService_r%02d_%02d", f, round, j)
			append(&owned_names, name)
			batch[j] = Code_Symbol_Input{
				sym_id    = 7_000_000 + u64(round) * 1000 + u64(j),
				file_id   = f,
				acl_mask  = acl,
				qualified = name,
			}
		}
		code_tx_replace_file(&txw, f, batch[:])
		code_tx_commit(&txw)
	}

	sync.atomic_store_explicit(&stop_flag, true, .Release)
	total_q: u64 = 0
	for i in 0..<4 {
		thread.join(threads[i])
		thread.destroy(threads[i])
		testing.expect_value(t, ctxs[i].bad_acls, u64(0))
		total_q += ctxs[i].queries
	}
	testing.expect(t, total_q > 0, "concurrent readers executed 0 queries")
}
