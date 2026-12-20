package main

import "core:fmt"
import "core:time"
import cc "chrysalis_code:src"

// Foundry-scale 500,000-symbol benchmark (25,000 files x 20 symbols/file across 64 repos/worktrees).
// Emits a single JSON line with exact timings, ACL pruning counters, arena size, and checksums.

N_FILES :: 25_000
SYMS_PER_FILE :: 20
N_SYMS :: N_FILES * SYMS_PER_FILE
RESTRICTED_BIT :: u64(1) << 7

main :: proc() {
	// Pre-generate 500k realistic qualified Rust/Python symbols outside the timed build window.
	prefixes := [?]string{
		"FastBoundary", "FoundryAuthority", "PharosGraph", "GenesisPosting",
		"ChrysalisSlab", "DragonflyWave", "OrraeaVault", "KitsuneTrace",
		"ContextWeaver", "TemporalIndex", "LivingEvidence", "MonoidRope",
		"SymbolicTransducer", "PomsetLedger", "CrystallisTensor", "ShiftedCut",
	}
	suffixes := [?]string{
		"Engine", "Resolver", "Scanner", "Builder", "Catalog", "Snapshot", "Reader", "Writer",
		"Planner", "Index", "Store", "Kernel", "Adapter", "Router", "Cache", "Manager",
	}
	mods := [?]string{
		"authority", "catalog", "retrieval", "graph", "storage", "runtime", "transport", "kernel",
	}

	// Single contiguous string arena for benchmark input strings (zero allocator overhead during build).
	inputs := make([]cc.Code_Symbol_Input, N_SYMS)
	defer delete(inputs)
	str_buf := make([dynamic]u8, 0, N_SYMS * 56)
	defer delete(str_buf)

	str_offs := make([]int, N_SYMS)
	str_lens := make([]int, N_SYMS)
	defer delete(str_offs)
	defer delete(str_lens)

	tmp: [128]u8
	for f in 0..<N_FILES {
		// ~1% of files belong to RESTRICTED_BIT (repo 7); 99% spread across other 63 repos!
		acl: u64
		if f % 100 == 37 {
			acl = RESTRICTED_BIT
		} else {
			r := u64(f % 63)
			if r >= 7 { r += 1 }
			acl = u64(1) << r
		}
		repo_id := f % 64
		mod_name := mods[(f / 7) % len(mods)]
		for j in 0..<SYMS_PER_FILE {
			idx := f * SYMS_PER_FILE + j
			p := prefixes[(f + j * 3) % len(prefixes)]
			s := suffixes[(f * 5 + j) % len(suffixes)]
			qstr := fmt.bprintf(tmp[:], "repo_%02d::%s::%s%s_%06d", repo_id, mod_name, p, s, idx)
			str_offs[idx] = len(str_buf)
			str_lens[idx] = len(qstr)
			append(&str_buf, ..transmute([]u8)qstr)
			inputs[idx] = cc.Code_Symbol_Input{
				sym_id   = u64(idx + 1),
				file_id  = u32(f),
				acl_mask = acl,
			}
		}
	}
	for i in 0..<N_SYMS {
		inputs[i].qualified = string(str_buf[str_offs[i] : str_offs[i] + str_lens[i]])
	}

	// 1. Timed 500k 1x Single-Key Build (file-scoped CoW)
	tree := cc.code_art_init()
	defer cc.code_art_destroy(&tree)

	t0 := time.now()
	tx := cc.code_tx_begin(&tree)
	for f in 0..<N_FILES {
		base := f * SYMS_PER_FILE
		cc.code_tx_replace_file(&tx, u32(f), inputs[base : base + SYMS_PER_FILE])
	}
	cc.code_tx_commit(&tx)
	build_ms := time.duration_milliseconds(time.since(t0))
	arena_mib := f64(tree.cur_arena.total_allocated) / (1024.0 * 1024.0)

	sc := cc.code_scratch_init()
	defer cc.code_scratch_destroy(&sc)

	snap := cc.code_snapshot_acquire(&tree, 0)
	defer cc.code_snapshot_release(&tree, snap)

	// 2. 100,000 Exact + snake<->camel lookups (single 1x entry!)
	exact_qs := make([]string, 1000)
	exact_buf := make([dynamic]u8, 0, 1000 * 40)
	defer delete(exact_qs)
	defer delete(exact_buf)
	e_offs := make([]int, 1000)
	e_lens := make([]int, 1000)
	defer delete(e_offs)
	defer delete(e_lens)
	for i in 0..<1000 {
		sym_idx := (i * 499) % N_SYMS
		p := prefixes[(sym_idx / SYMS_PER_FILE + (sym_idx % SYMS_PER_FILE) * 3) % len(prefixes)]
		s := suffixes[((sym_idx / SYMS_PER_FILE) * 5 + (sym_idx % SYMS_PER_FILE)) % len(suffixes)]
		q: string
		if i % 2 == 0 {
			q = fmt.bprintf(tmp[:], "%s%s_%06d", p, s, sym_idx)
		} else {
			// snake_case query matching CamelCase symbol!
			q = fmt.bprintf(tmp[:], "%s_%s_%06d", p, s, sym_idx)
		}
		e_offs[i] = len(exact_buf)
		e_lens[i] = len(q)
		append(&exact_buf, ..transmute([]u8)q)
	}
	for i in 0..<1000 { exact_qs[i] = string(exact_buf[e_offs[i] : e_offs[i] + e_lens[i]]) }

	exact_hits_total: u64 = 0
	t1 := time.now()
	for _ in 0..<100 {
		for q in exact_qs {
			hits, _ := cc.code_search(snap, q, cc.Code_Search_Opts{
				principal_acl = ~u64(0), limit = 10, max_radius = 0, allow_prefix = false, allow_hump = false,
			}, &sc)
			exact_hits_total += u64(len(hits))
		}
	}
	exact_100k_ms := time.duration_milliseconds(time.since(t1))

	// 3. 1,000 Restricted 1% Principal Top-10 Queries (Prefix + CamelHump + Qualified)
	acl_qs := [?]string{
		"FastBoundaryEngine", "FoundryAuthorityResolver", "PharosGraphBuilder", "ChrysalisSlabScanner",
		"FBE", "FAR", "PGB", "CSS",
		"authority::FastBoundaryEngine", "catalog::ChrysalisSlabScanner",
	}
	acl_hits_total: u64 = 0
	acl_pruned_total: u64 = 0
	acl_violations: u64 = 0
	t2 := time.now()
	for i in 0..<1000 {
		q := acl_qs[i % len(acl_qs)]
		hits, st := cc.code_search(snap, q, cc.Code_Search_Opts{
			principal_acl = RESTRICTED_BIT, limit = 10, max_radius = 0, allow_prefix = true, allow_hump = true,
		}, &sc)
		acl_hits_total += u64(len(hits))
		acl_pruned_total += u64(st.pruned_acl_nodes)
		for h in hits {
			if (h.acl_mask & RESTRICTED_BIT) == 0 { acl_violations += 1 }
		}
	}
	acl_1k_ms := time.duration_milliseconds(time.since(t2))

	// 4. 1,000 Acronym / CamelHump + Qualified-Segment Queries (full ACL)
	hump_qs := [?]string{
		"FBE", "FAR", "PGB", "GPW", "CSS", "DWS", "OVC", "KTR",
		"authority::FastBoundaryEngine", "graph::PharosGraphBuilder",
	}
	hump_hits_total: u64 = 0
	hump_pruned_total: u64 = 0
	t3 := time.now()
	for i in 0..<1000 {
		q := hump_qs[i % len(hump_qs)]
		hits, st := cc.code_search(snap, q, cc.Code_Search_Opts{
			principal_acl = ~u64(0), limit = 10, max_radius = 0, allow_prefix = false, allow_hump = true,
		}, &sc)
		hump_hits_total += u64(len(hits))
		hump_pruned_total += u64(st.pruned_hump_nodes)
	}
	hump_1k_ms := time.duration_milliseconds(time.since(t3))

	// 5. 200 ACL-Pruned Fuzzy OSA k=2 Queries (1% restricted principal)
	fuzzy_qs := make([]string, 200)
	fuzzy_buf := make([dynamic]u8, 0, 200 * 40)
	defer delete(fuzzy_qs)
	defer delete(fuzzy_buf)
	f_offs := make([]int, 200)
	f_lens := make([]int, 200)
	defer delete(f_offs)
	defer delete(f_lens)
	for i in 0..<200 {
		f := 37 + (i % 200) * 100
		if f >= N_FILES { f = 37 }
		idx := f * SYMS_PER_FILE + (i % SYMS_PER_FILE)
		p := prefixes[(f + (i % SYMS_PER_FILE) * 3) % len(prefixes)]
		s := suffixes[(f * 5 + (i % SYMS_PER_FILE)) % len(suffixes)]
		q := fmt.bprintf(tmp[:], "%s%s_%06d", p, s, idx)
		// Introduce 1 adjacent transposition in the middle (OSA k=1) + 1 sub (k=2)
		qbytes := transmute([]u8)q
		if len(qbytes) > 6 {
			qbytes[3], qbytes[4] = qbytes[4], qbytes[3]
			qbytes[1] = 'z'
		}
		f_offs[i] = len(fuzzy_buf)
		f_lens[i] = len(q)
		append(&fuzzy_buf, ..qbytes)
	}
	for i in 0..<200 { fuzzy_qs[i] = string(fuzzy_buf[f_offs[i] : f_offs[i] + f_lens[i]]) }

	fuzzy_hits_total: u64 = 0
	fuzzy_pruned_acl: u64 = 0
	t4 := time.now()
	for q in fuzzy_qs {
		hits, st := cc.code_search(snap, q, cc.Code_Search_Opts{
			principal_acl = RESTRICTED_BIT, limit = 10, max_radius = 2, policy = .Osa, allow_prefix = false, allow_hump = false,
		}, &sc)
		fuzzy_hits_total += u64(len(hits))
		fuzzy_pruned_acl += u64(st.pruned_acl_nodes)
	}
	fuzzy_200_ms := time.duration_milliseconds(time.since(t4))

	// Release snapshot before file-replacement timing so EBR can reclaim cleanly
	cc.code_snapshot_release(&tree, snap)

	// 6. Atomic CoW File Replacement: 12 files (240 symbols) inside live 500k index (20 transactions)
	repl_syms := make([]cc.Code_Symbol_Input, 12 * SYMS_PER_FILE)
	repl_buf := make([dynamic]u8, 0, 12 * SYMS_PER_FILE * 56)
	defer delete(repl_syms)
	defer delete(repl_buf)
	r_offs := make([]int, 12 * SYMS_PER_FILE)
	r_lens := make([]int, 12 * SYMS_PER_FILE)
	defer delete(r_offs)
	defer delete(r_lens)
	for f in 0..<12 {
		for j in 0..<SYMS_PER_FILE {
			k := f * SYMS_PER_FILE + j
			q := fmt.bprintf(tmp[:], "repo_%02d::updated::UpdatedSymbol_%04d_%02d", f, f, j)
			r_offs[k] = len(repl_buf)
			r_lens[k] = len(q)
			append(&repl_buf, ..transmute([]u8)q)
			repl_syms[k] = cc.Code_Symbol_Input{
				sym_id   = 90_000_000 + u64(k),
				file_id  = u32(f),
				acl_mask = u64(1) << u64(f % 64),
			}
		}
	}
	for k in 0..<len(repl_syms) {
		repl_syms[k].qualified = string(repl_buf[r_offs[k] : r_offs[k] + r_lens[k]])
	}

	t5 := time.now()
	for round in 0..<20 {
		txr := cc.code_tx_begin(&tree)
		for f in 0..<12 {
			target_f := u32((round * 12 + f) % N_FILES)
			base := f * SYMS_PER_FILE
			for j in 0..<SYMS_PER_FILE {
				repl_syms[base + j].sym_id = 90_000_000 + u64(round) * 1000 + u64(base + j)
				repl_syms[base + j].file_id = target_f
			}
			cc.code_tx_replace_file(&txr, target_f, repl_syms[base : base + SYMS_PER_FILE])
		}
		cc.code_tx_commit(&txr)
	}
	tx_replace_12_avg_ms := time.duration_milliseconds(time.since(t5)) / 20.0

	// Re-acquire dummy snapshot to satisfy defer release cleanly
	snap = cc.code_snapshot_acquire(&tree, 0)

	fmt.printf(
		`{{"n_syms":%d,"n_files":%d,"build_500k_ms":%.3f,"arena_mib":%.2f,"exact_100k_ms":%.3f,"exact_hits":%d,"acl_1k_ms":%.3f,"acl_hits":%d,"acl_pruned_nodes":%d,"acl_violations":%d,"hump_1k_ms":%.3f,"hump_hits":%d,"hump_pruned_nodes":%d,"fuzzy_200_ms":%.3f,"fuzzy_hits":%d,"fuzzy_pruned_acl":%d,"tx_replace_12_files_ms":%.3f,"final_symbol_count":%d}}` + "\n",
		N_SYMS, N_FILES, build_ms, arena_mib,
		exact_100k_ms, exact_hits_total,
		acl_1k_ms, acl_hits_total, acl_pruned_total, acl_violations,
		hump_1k_ms, hump_hits_total, hump_pruned_total,
		fuzzy_200_ms, fuzzy_hits_total, fuzzy_pruned_acl,
		tx_replace_12_avg_ms, tree.symbol_count,
	)
}
