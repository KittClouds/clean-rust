package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:sys/windows"
import "core:time"
import om "../../orraea-memory/src"
import orc "../src"
import bj "../../bionic-jina/src"
import bq "../../bionic-quant/src"

REPS :: 5
N_RECORDS :: 5000
N_IDENTITIES :: 250
N_CAPSULES :: 50
N_FOXGLOVE :: 1000
N_SLICES :: 1000

Stats :: struct {
	samples_ms: [dynamic]f64,
	p50_ms:     f64,
	p95_ms:     f64,
	min_ms:     f64,
	max_ms:     f64,
	peak_rss_b: u64,
	vram_delta: u64,
	sqlite_b:   u64,
	bc0_b:      u64,
	total_db_b: u64,
	parity_ok:  bool,
	items_cnt:  int,
}

foreign import psapi "system:Psapi.lib"

PROCESS_MEMORY_COUNTERS :: struct {
	cb:                         windows.DWORD,
	PageFaultCount:             windows.DWORD,
	PeakWorkingSetSize:         uint,
	WorkingSetSize:             uint,
	QuotaPeakPagedPoolUsage:    uint,
	QuotaPagedPoolUsage:        uint,
	QuotaPeakNonPagedPoolUsage: uint,
	QuotaNonPagedPoolUsage:     uint,
	PagefileUsage:              uint,
	PeakPagefileUsage:          uint,
}

@(default_calling_convention = "system")
foreign psapi {
	GetProcessMemoryInfo :: proc(Process: windows.HANDLE, ppsmemCounters: ^PROCESS_MEMORY_COUNTERS, cb: windows.DWORD) -> windows.BOOL ---
}

peak_rss_bytes :: proc() -> u64 {
	pmc: PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(PROCESS_MEMORY_COUNTERS)
	if GetProcessMemoryInfo(windows.GetCurrentProcess(), &pmc, pmc.cb) {
		return u64(pmc.PeakWorkingSetSize)
	}
	return 0
}

dir_size_bytes :: proc(root: string) -> (sqlite_b: u64, bc0_b: u64, total_b: u64) {
	walk :: proc(p: string, sq: ^u64, bc: ^u64, tot: ^u64) {
		d, err := os.open(p)
		if err != nil do return
		defer os.close(d)
		fis, rerr := os.read_dir(d, -1, context.allocator)
		if rerr != nil do return
		defer os.file_info_slice_delete(fis, context.allocator)
		for fi in fis {
			if fi.type == .Directory {
				walk(fi.fullpath, sq, bc, tot)
			} else {
				sz := u64(fi.size)
				tot^ += sz
				if strings.contains(fi.name, ".sqlite") {
					sq^ += sz
				} else if strings.has_suffix(fi.name, ".kpak") || strings.has_suffix(fi.name, ".kbao") {
					bc^ += sz
				}
			}
		}
	}
	walk(root, &sqlite_b, &bc0_b, &total_b)
	return sqlite_b, bc0_b, total_b
}

finalize_stats :: proc(st: ^Stats) {
	if len(st.samples_ms) == 0 do return
	sorted := make([]f64, len(st.samples_ms), context.allocator)
	defer delete(sorted)
	copy(sorted, st.samples_ms[:])
	slice.sort(sorted)
	n := len(sorted)
	st.min_ms = sorted[0]
	st.max_ms = sorted[n - 1]
	st.p50_ms = sorted[n / 2]
	p95_idx := int(f64(n - 1) * 0.95)
	if p95_idx >= n do p95_idx = n - 1
	st.p95_ms = sorted[p95_idx]
}

setup_domain_and_corpus :: proc(
	store:    ^om.Memory_Store,
	dom_id:   string,
	kind:     om.Domain_Kind,
	owner_id: string,
	n_docs:   int,
	n_ids:    int,
	n_caps:   int,
	n_fox:    int,
) -> (cap_refs: []om.Record_Ref, slice_refs: []om.Record_Ref) {
	dom_c := fmt.tprintf("c-dom-%s", dom_id)
	_, derr := om.create_domain(store, om.Domain_Definition{
		domain_id          = dom_id,
		kind               = kind,
		display_name       = "R6 Paired Bench Domain",
		isolation          = .Shared_Database,
		policy_version     = 1,
		owner_principal_id = owner_id,
		owner_kind         = .Human,
		idempotency_key    = dom_c,
		commit_id          = dom_c,
	})
	if derr != .None do panic("create_domain failed")

	actor := om.Request_Actor{principal_id = owner_id, domain_id = dom_id}
	all_sc := [1]string{"*"}
	_, _ = om.change_membership(store, actor, om.Membership_Change{
		event_id        = fmt.tprintf("ev-%s-other", dom_id),
		domain_id       = dom_id,
		principal_id    = "other_owner",
		principal_kind  = .Human,
		role            = .Editor,
		scopes          = all_sc[:],
		active          = true,
		idempotency_key = fmt.tprintf("c-mem-%s-other", dom_id),
		commit_id       = fmt.tprintf("c-mem-%s-other", dom_id),
	})

	// Publish in chunks of 500 records per Typed_Change_Set (keeps WAL/fsync realistic & matches Rust)
	batch_size :: 500
	caps_out := make([dynamic]om.Record_Ref, 0, n_caps, context.allocator)
	sl_out := make([dynamic]om.Record_Ref, 0, n_docs, context.allocator)

	// 1. Main documents + Identity records (alternating < 512 B inline claims and > 512 B BC0 docs)
	muts := make([dynamic]om.Record_Mutation, 0, batch_size, context.temp_allocator)
	small_body := "Short telemetry claim about interferometer port 9090 and turbine valve state."
	large_body := strings.repeat("Long observational telemetry transcript detailing optical interferometer bank alignments, gyroscope stability margins, quartz thermal curves, and coolant flow verification across experimental cycles. \n\n", 4, context.temp_allocator)

	batch_idx := 0
	flush_muts :: proc(store: ^om.Memory_Store, actor: om.Request_Actor, muts: ^[dynamic]om.Record_Mutation, bidx: ^int) {
		if len(muts^) == 0 do return
		cid := fmt.tprintf("c-r6-%d", bidx^)
		bidx^ += 1
		rc, err := om.publish(store, actor, om.Typed_Change_Set{commit_id = cid, idempotency_key = cid, records = muts^[:]})
		if err != .None do panic(fmt.tprintf("publish batch failed: %v", err))
		om.commit_receipt_destroy(&rc)
		clear(muts)
	}

	for i in 0 ..< n_docs {
		lid := fmt.tprintf("doc-%05d", i)
		rev := fmt.tprintf("r-%05d-1", i)
		is_large := (i % 3 == 0)
		body := fmt.tprintf("Document %d telemetry topic-%d %s", i, i % 50, large_body if is_large else small_body)
		append(&sl_out, om.Record_Ref{
			key         = om.Record_Key{domain_id = strings.clone(dom_id), local_id = strings.clone(lid)},
			revision_id = strings.clone(rev),
		})
		append(&muts, om.Record_Mutation{
			key         = om.Record_Key{domain_id = dom_id, local_id = lid},
			revision_id = rev,
			format_id   = "text/utf-8",
			schema_id   = "orraea/bench/v1",
			payload     = transmute([]u8)body,
			envelope    = om.Record_Envelope{
				schema_version     = 1,
				lifecycle          = .Proposed,
				access_tier        = .Private if (i % 10 == 9) else .Domain_Shared,
				owner_principal_id = owner_id if (i % 10 != 9) else "other_owner",
				title              = fmt.tprintf("Doc %d Interferometer Topic %d", i, i % 50),
				family_data        = om.Family_Data{family = .Scientific, kind_label = "experiment"},
			},
		})
		if len(muts) >= batch_size do flush_muts(store, actor, &muts, &batch_idx)
	}
	flush_muts(store, actor, &muts, &batch_idx)

	for i in 0 ..< n_ids {
		lid := fmt.tprintf("ident-%04d", i)
		rev := fmt.tprintf("id-%04d-1", i)
		canon := fmt.tprintf("Agent Kestrel %d", i)
		al1 := fmt.tprintf("kestrel_alias_%d", i)
		append(&muts, om.Record_Mutation{
			key         = om.Record_Key{domain_id = dom_id, local_id = lid},
			revision_id = rev,
			format_id   = "text/utf-8",
			schema_id   = "orraea/identity/v1",
			payload     = transmute([]u8)canon,
			envelope    = om.Record_Envelope{
				schema_version     = 1,
				lifecycle          = .Proposed,
				access_tier        = .Domain_Shared,
				owner_principal_id = owner_id,
				title              = canon,
				family_data        = om.Family_Data{
					family          = .Identity,
					kind_label      = "actor",
					canonical_label = canon,
					namespace       = "bench",
					aliases         = []string{al1},
				},
			},
		})
		if len(muts) >= batch_size do flush_muts(store, actor, &muts, &batch_idx)
	}
	flush_muts(store, actor, &muts, &batch_idx)

	for i in 0 ..< n_caps {
		lid := fmt.tprintf("cap-%04d", i)
		rev := fmt.tprintf("cap-%04d-r1", i)
		ref0 := sl_out[(i * 7) % len(sl_out)]
		ref1 := sl_out[(i * 7 + 1) % len(sl_out)]
		items := [1]om.Continuity_Item{{
			item_id          = "it-0",
			category         = .Decision,
			epistemic_status = .Observed_Fact,
			retention_class  = .Core,
			protected        = true,
			summary          = "Pinned telemetry decision",
			references       = []om.Record_Ref{ref0, ref1},
		}}
		cid := fmt.tprintf("c-cap-%d", i)
		cr, cerr := om.capsule_create(store, actor, om.Capsule_Create_Request{
			key             = om.Record_Key{domain_id = dom_id, local_id = lid},
			revision_id     = rev,
			access_tier     = .Domain_Shared,
			title           = lid,
			commit_id       = cid,
			idempotency_key = cid,
			document        = om.Capsule_Document{
				schema_version       = 1,
				capsule_id           = lid,
				project_id           = "bench",
				curator_principal_id = owner_id,
				status               = .Active,
				persona_profile      = om.Persona_Profile{agent_role = "researcher", working_identity = owner_id},
				items                = items[:],
			},
		})
		if cerr != .None do panic("capsule_create failed")
		om.capsule_write_receipt_destroy(&cr)
		append(&caps_out, om.Record_Ref{
			key         = om.Record_Key{domain_id = strings.clone(dom_id), local_id = strings.clone(lid)},
			revision_id = strings.clone(rev),
		})
	}

	_ = n_fox
	return caps_out[:], sl_out[:]
}

setup_foxglove_domain :: proc(store: ^om.Memory_Store, dom_id: string, owner_id: string, n_fox: int) {
	dom_c := fmt.tprintf("c-dom-%s", dom_id)
	_, derr := om.create_domain(store, om.Domain_Definition{
		domain_id          = dom_id,
		kind               = .Foxglove,
		display_name       = "R6 Foxglove Bench",
		isolation          = .Shared_Database,
		policy_version     = 1,
		owner_principal_id = owner_id,
		owner_kind         = .Human,
		idempotency_key    = dom_c,
		commit_id          = dom_c,
	})
	if derr != .None do panic("foxglove create_domain failed")

	actor := om.Request_Actor{principal_id = owner_id, domain_id = dom_id}
	all_sc := [1]string{"*"}
	_, _ = om.change_membership(store, actor, om.Membership_Change{
		event_id        = fmt.tprintf("ev-%s-other", dom_id),
		domain_id       = dom_id,
		principal_id    = "other_owner",
		principal_kind  = .Human,
		role            = .Editor,
		scopes          = all_sc[:],
		active          = true,
		idempotency_key = fmt.tprintf("c-mem-%s-other", dom_id),
		commit_id       = fmt.tprintf("c-mem-%s-other", dom_id),
	})
	muts := make([dynamic]om.Record_Mutation, 0, 500, context.temp_allocator)
	bidx := 0
	for i in 0 ..< n_fox {
		ch := u64((i % 5) + 1)
		br := "canon" if (i % 2 == 0) else "alt"
		is_wt := (i % 4 == 0)
		lid := fmt.tprintf("fox-%05d", i)
		rev := fmt.tprintf("f-%05d-1", i)
		tc := [1]om.Temporal_Coordinate{{
			coordinate_id      = fmt.tprintf("tc-%d", i),
			axis               = .Disclosure,
			calendar_id        = "story",
			precision          = .Chapter,
			disclosure_ordinal = ch,
			has_disclosure_ord = true,
			branch_id          = br,
			has_branch_id      = true,
		}}
		append(&muts, om.Record_Mutation{
			key                  = om.Record_Key{domain_id = dom_id, local_id = lid},
			revision_id          = rev,
			format_id            = "text/utf-8",
			schema_id            = "orraea/fox/v1",
			payload              = transmute([]u8)string("lantern harbor fog northern pier scene narrative entry"),
			temporal_coordinates = slice.clone(tc[:], context.temp_allocator),
			envelope             = om.Record_Envelope{
				schema_version     = 1,
				lifecycle          = .Proposed,
				access_tier        = .Domain_Shared,
				owner_principal_id = owner_id,
				branch_id          = br,
				has_branch_id      = true,
				title              = lid,
				family_data        = om.Family_Data{
					family             = .Epistemic if is_wt else .Narrative,
					kind_label         = "world_truth" if is_wt else "character_belief",
					epistemic_layer    = "world_truth" if is_wt else "character_belief",
					holder             = "pov_alice",
					has_holder         = !is_wt,
					disclosure_ordinal = ch,
					has_disclosure_ord = true,
				},
			},
		})
		if len(muts) >= 500 || i + 1 == n_fox {
			cid := fmt.tprintf("c-fx-%d", bidx)
			bidx += 1
			rc, err := om.publish(store, actor, om.Typed_Change_Set{commit_id = cid, idempotency_key = cid, records = muts[:]})
			if err != .None do panic("foxglove publish failed")
			om.commit_receipt_destroy(&rc)
			clear(&muts)
		}
	}
}

run_bench :: proc() {
	b1 := Stats{samples_ms = make([dynamic]f64, 0, REPS), parity_ok = true, items_cnt = N_RECORDS}
	b2 := Stats{samples_ms = make([dynamic]f64, 0, REPS), parity_ok = true, items_cnt = 20}
	b3 := Stats{samples_ms = make([dynamic]f64, 0, REPS), parity_ok = true, items_cnt = 150}
	b4 := Stats{samples_ms = make([dynamic]f64, 0, REPS), parity_ok = true, items_cnt = 1}
	b5 := Stats{samples_ms = make([dynamic]f64, 0, REPS), parity_ok = true, items_cnt = N_SLICES}
	defer {
		delete(b1.samples_ms); delete(b2.samples_ms); delete(b3.samples_ms)
		delete(b4.samples_ms); delete(b5.samples_ms)
	}

	// Open real in-process bionic-jina GPU crystal ONCE (zero named pipes, reused across reps!)
	c_jina: bj.Crystal
	gpu_jina: bj.Gpu_Engine
	bpe_jina: bj.Bpe_Tokenizer
	has_live_gpu := false
	q8_path := "C:\\bionic-jina-target\\jina-v5-c6b-q8v.bjin01"
	if os.exists(q8_path) {
		ok_c: bool
		c_jina, ok_c = bj.crystal_open(q8_path, false, false)
		if ok_c {
			if bj.gpu_engine_init(&gpu_jina, &c_jina, 24, 2048, true) {
				if bj.bpe_tokenizer_init(&bpe_jina, c_jina.bpe_raw) {
					has_live_gpu = true
				}
			}
		}
	}
	defer {
		if has_live_gpu {
			bj.bpe_tokenizer_destroy(&bpe_jina)
			bj.gpu_engine_destroy(&gpu_jina)
			bj.crystal_destroy(&c_jina)
		}
	}

	plug := orc.Numerical_Plug_Provider{
		available     = true,
		space_id_hex  = "bionic_jina_q8v_d768_v1",
		producer_id   = "bionic_jina/g5-q8v",
		dimension     = bq.DIMENSION,
		config_sha256 = "q8v-768",
		crystal       = &c_jina if has_live_gpu else nil,
		bpe           = &bpe_jina if has_live_gpu else nil,
		gpu           = &gpu_jina if has_live_gpu else nil,
		has_gpu       = has_live_gpu,
	}
	if has_live_gpu {
		bj.bpe_scratch_init(&plug.bpe_scratch)
		b1.vram_delta = gpu_jina.telemetry.vram_delta_bytes
		b2.vram_delta = gpu_jina.telemetry.vram_delta_bytes
	} else {
		// Fallback deterministic embedder if no GPU crystal on machine
		plug.embed_proc = proc(ud: rawptr, text: string, out: []f32) -> bool {
			_ = ud; _ = text
			for &v in out do v = 0.0
			out[0] = 1.0
			return true
		}
	}

	pkt_buf := make([]u8, 4 * 1024 * 1024)
	defer delete(pkt_buf)
	pkt_arena: mem.Arena
	mem.arena_init(&pkt_arena, pkt_buf)
	pkt_alloc := mem.arena_allocator(&pkt_arena)

	for rep in 0 ..< REPS {
		root := fmt.aprintf("C:\\orraea-recall-target\\bench-odin-r%d", rep)
		if os.exists(root) do _ = os.remove_all(root)
		_ = os.make_directory_all(root)

		cfg := orc.recommended_recall_memory_config(root) // inline_threshold_bytes=512, sync=.Full!
		store, serr := om.memory_open(cfg)
		if serr != .None do panic("memory_open failed")

		caps, sls := setup_domain_and_corpus(store, "bench", .Scientific_Library, "alice", N_RECORDS, N_IDENTITIES, N_CAPSULES, N_FOXGLOVE)
		setup_foxglove_domain(store, "fox", "alice", N_FOXGLOVE)

		eng := orc.recall_engine_init(store)
		eng.plug = &plug
		alice := om.Request_Actor{principal_id = "alice", domain_id = "bench"}
		fox_actor := om.Request_Actor{principal_id = "alice", domain_id = "fox"}

		// Build representations ONCE per rep (lexical-only or full hybrid with GPU crystal)
		// For fast B2 measurement, index 1000 docs via GPU or full 5000 docs! Let's index FULL 5000 docs!
		if orc.build_domain_representations(eng, alice, "bench", "rg1") != .None do panic("build bench reps failed")
		if orc.build_domain_representations(eng, fox_actor, "fox", "fg1") != .None do panic("build fox reps failed")

		ws := orc.workspace_init()
		defer orc.workspace_destroy(&ws)

		// Warm 1 query to compile Identity_Cache Dragonfly automaton
		wreq := orc.simple_recall_request("bench", "interferometer kestrel_alias_12")
		wreq.budgets.enable_numerical = false
		_, _ = orc.execute_recall(eng, alice, wreq, &ws, pkt_alloc)
		mem.arena_free_all(&pkt_arena)

		// B1: 100 warm Identity_Cache + syve-weave queries
		t0 := time.tick_now()
		for qi in 0 ..< 100 {
			qtxt := fmt.tprintf("interferometer kestrel_alias_%d", (qi * 3) % N_IDENTITIES)
			q := orc.simple_recall_request("bench", qtxt)
			q.budgets.enable_numerical = false
			q.budgets.enable_graph = false
			q.budgets.enable_temporal = false
			pkt, qerr := orc.execute_recall(eng, alice, q, &ws, pkt_alloc)
			if qerr != .None || len(pkt.context_blocks) == 0 do b1.parity_ok = false
			mem.arena_free_all(&pkt_arena)
		}
		append(&b1.samples_ms, f64(time.duration_nanoseconds(time.tick_since(t0))) / 1_000_000.0)

		// B2: 20 Hybrid Lexical (syve-weave) + Vector (bionic-jina GPU + bionic-quant Cow_Directory) queries
		// Warm 1 CUDA graph query first so CUDA graph capture is warmed
		hq0 := orc.simple_recall_request("bench", "optical interferometer gyroscope stability")
		hq0.budgets.enable_graph = false; hq0.budgets.enable_temporal = false
		_, _ = orc.execute_recall(eng, alice, hq0, &ws, pkt_alloc)
		mem.arena_free_all(&pkt_arena)

		t1 := time.tick_now()
		for qi in 0 ..< 20 {
			qtxt := fmt.tprintf("optical interferometer gyroscope topic-%d", qi % 50)
			hq := orc.simple_recall_request("bench", qtxt)
			hq.budgets.enable_graph = false
			hq.budgets.enable_temporal = false
			pkt, qerr := orc.execute_recall(eng, alice, hq, &ws, pkt_alloc)
			if qerr != .None || len(pkt.ranked_candidates) == 0 do b2.parity_ok = false
			mem.arena_free_all(&pkt_arena)
		}
		append(&b2.samples_ms, f64(time.duration_nanoseconds(time.tick_since(t1))) / 1_000_000.0)

		// B3: 100 Foxglove_Perspective + 50 budgeted Lifeboat_Resume queries
		t2 := time.tick_now()
		for _ in 0 ..< 100 {
			fq := orc.simple_recall_request("fox", "lantern northern pier")
			fq.profile = .Foxglove_Perspective
			fq.branch_id = "canon"; fq.has_branch_id = true
			fq.temporal.holder_id = "pov_alice"; fq.temporal.has_holder_id = true
			fq.temporal.max_disclosure_ordinal = 3; fq.temporal.has_max_disclosure = true
			fq.temporal.include_world_truth = false
			fq.budgets.enable_numerical = false; fq.budgets.enable_graph = false
			pkt, qerr := orc.execute_recall(eng, fox_actor, fq, &ws, pkt_alloc)
			if qerr != .None || len(pkt.context_blocks) == 0 do b3.parity_ok = false
			mem.arena_free_all(&pkt_arena)
		}
		for ci in 0 ..< len(caps) {
			lq := orc.simple_recall_request("bench", "")
			lq.profile = .Lifeboat_Resume
			lq.capsule_ref = caps[ci]
			lq.output_budget = orc.Output_Budget{max_items = 12, max_bytes = 8192, per_source_limit = 4}
			pkt, qerr := orc.execute_recall(eng, alice, lq, &ws, pkt_alloc)
			if qerr != .None || !pkt.has_capsule_resume do b3.parity_ok = false
			mem.arena_free_all(&pkt_arena)
		}
		append(&b3.samples_ms, f64(time.duration_nanoseconds(time.tick_since(t2))) / 1_000_000.0)

		// B4: 1-doc mutation + incremental sync_domain_deltas
		delta_rev := "doc-00001-r2"
		mut := om.Record_Mutation{
			key                          = om.Record_Key{domain_id = "bench", local_id = "doc-00001"},
			revision_id                  = delta_rev,
			expected_current_revision_id = "r-00001-1",
			has_expected_current         = true,
			format_id                    = "text/utf-8",
			schema_id                    = "orraea/bench/v1",
			payload                      = transmute([]u8)string("CRYOGENIC_DELTA_MARKER superconducting flux resonator calibration."),
			envelope                     = om.Record_Envelope{
				schema_version     = 1,
				lifecycle          = .Proposed,
				access_tier        = .Domain_Shared,
				owner_principal_id = "alice",
				title              = "Doc 1 Delta Update",
				family_data        = om.Family_Data{family = .Scientific, kind_label = "experiment"},
			},
		}
		muts := [1]om.Record_Mutation{mut}
		rc_d, perr := om.publish(store, alice, om.Typed_Change_Set{commit_id = "c-delta-1", idempotency_key = "c-delta-1", records = muts[:]})
		if perr != .None do panic("delta publish failed")
		om.commit_receipt_destroy(&rc_d)

		t3 := time.tick_now()
		synced, derr := orc.sync_domain_deltas(eng, alice, "bench")
		dt4 := f64(time.duration_nanoseconds(time.tick_since(t3))) / 1_000_000.0
		if derr != .None || synced != 1 do b4.parity_ok = false
		append(&b4.samples_ms, dt4)

		// Verify delta reflected immediately
		dvreq := orc.simple_recall_request("bench", "CRYOGENIC_DELTA_MARKER superconducting")
		dvreq.budgets.enable_numerical = false
		dpkt, dverr := orc.execute_recall(eng, alice, dvreq, &ws, pkt_alloc)
		if dverr != .None || len(dpkt.context_blocks) == 0 || dpkt.context_blocks[0].revision_id != delta_rev {
			b4.parity_ok = false
		}
		mem.arena_free_all(&pkt_arena)

		// B5: 1,000 ACL-checked Context_Environment.slice_utf8 calls (mixed inline <= 512 B & BC0 > 512 B)
		cenv := orc.context_env_init(eng, alice, "bench")
		t4 := time.tick_now()
		for si in 0 ..< N_SLICES {
			ref := sls[(si * 13) % len(sls)]
			if ref.key.local_id == "doc-00001" do ref = sls[0] // avoid superseded rev
			if ((si * 13) % len(sls)) % 10 == 9 do ref = sls[0] // avoid non-alice Private test record
			sl, slerr := orc.env_slice_utf8(&cenv, ref, 0, 24, pkt_alloc, &ws)
			if slerr != .None || len(sl) != 24 do b5.parity_ok = false
			mem.arena_free_all(&pkt_arena)
		}
		append(&b5.samples_ms, f64(time.duration_nanoseconds(time.tick_since(t4))) / 1_000_000.0)

		free_all(context.temp_allocator)
		sq, bc, tot := dir_size_bytes(root)
		b1.sqlite_b = sq; b1.bc0_b = bc; b1.total_db_b = tot

		for &c in caps do om.record_ref_destroy(&c)
		delete(caps)
		for &s in sls do om.record_ref_destroy(&s)
		delete(sls)
		orc.recall_engine_destroy(eng)
		om.memory_close(store)
		_ = os.remove_all(root)
		delete(root)
	}

	rss := peak_rss_bytes()
	finalize_stats(&b1); finalize_stats(&b2); finalize_stats(&b3); finalize_stats(&b4); finalize_stats(&b5)
	for st in ([]^Stats{&b1, &b2, &b3, &b4, &b5}) do st.peak_rss_b = rss

	fmt.printf("\n=== Odin orraea-recall Gate R6 Results (%d reps, gpu_jina=%v) ===\n", REPS, has_live_gpu)
	fmt.printf("B1_plan_and_lexical_recall     p50=%.3f ms  p95=%.3f ms  parity=%v\n", b1.p50_ms, b1.p95_ms, b1.parity_ok)
	fmt.printf("B2_hybrid_lex_plus_vector      p50=%.3f ms  p95=%.3f ms  parity=%v\n", b2.p50_ms, b2.p95_ms, b2.parity_ok)
	fmt.printf("B3_foxglove_and_lifeboat_weave p50=%.3f ms  p95=%.3f ms  parity=%v\n", b3.p50_ms, b3.p95_ms, b3.parity_ok)
	fmt.printf("B4_incremental_1doc_delta_sync p50=%.3f ms  p95=%.3f ms  parity=%v\n", b4.p50_ms, b4.p95_ms, b4.parity_ok)
	fmt.printf("B5_context_env_1000_slices     p50=%.3f ms  p95=%.3f ms  parity=%v\n", b5.p50_ms, b5.p95_ms, b5.parity_ok)
	fmt.printf("SQLite=%d B  BC0=%d B  Peak RSS: %.2f MiB  VRAM Delta: %.2f MiB\n", b1.sqlite_b, b1.bc0_b, f64(rss) / (1024.0 * 1024.0), f64(b1.vram_delta) / (1024.0 * 1024.0))

	json_str := fmt.tprintf(
		"{{\n" +
		"  \"gpu_jina_enabled\": %v,\n" +
		"  \"vram_delta_bytes\": %d,\n" +
		"  \"peak_rss_bytes\": %d,\n" +
		"  \"sqlite_bytes\": %d,\n" +
		"  \"bc0_bytes\": %d,\n" +
		"  \"B1_plan_and_lexical_recall\": {{ \"p50_ms\": %.3f, \"p95_ms\": %.3f, \"min_ms\": %.3f, \"max_ms\": %.3f, \"parity_ok\": %v }},\n" +
		"  \"B2_hybrid_lex_plus_vector_recall\": {{ \"p50_ms\": %.3f, \"p95_ms\": %.3f, \"min_ms\": %.3f, \"max_ms\": %.3f, \"parity_ok\": %v }},\n" +
		"  \"B3_foxglove_and_lifeboat_weave\": {{ \"p50_ms\": %.3f, \"p95_ms\": %.3f, \"min_ms\": %.3f, \"max_ms\": %.3f, \"parity_ok\": %v }},\n" +
		"  \"B4_incremental_1doc_delta_sync\": {{ \"p50_ms\": %.3f, \"p95_ms\": %.3f, \"min_ms\": %.3f, \"max_ms\": %.3f, \"parity_ok\": %v }},\n" +
		"  \"B5_context_env_1000_slices\": {{ \"p50_ms\": %.3f, \"p95_ms\": %.3f, \"min_ms\": %.3f, \"max_ms\": %.3f, \"parity_ok\": %v }}\n" +
		"}}\n",
		has_live_gpu, b1.vram_delta, rss, b1.sqlite_b, b1.bc0_b,
		b1.p50_ms, b1.p95_ms, b1.min_ms, b1.max_ms, b1.parity_ok,
		b2.p50_ms, b2.p95_ms, b2.min_ms, b2.max_ms, b2.parity_ok,
		b3.p50_ms, b3.p95_ms, b3.min_ms, b3.max_ms, b3.parity_ok,
		b4.p50_ms, b4.p95_ms, b4.min_ms, b4.max_ms, b4.parity_ok,
		b5.p50_ms, b5.p95_ms, b5.min_ms, b5.max_ms, b5.parity_ok,
	)
	_ = os.write_entire_file("C:\\orraea-recall-target\\odin-r6-result.json", transmute([]u8)json_str)
}

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	run_bench()
	free_all(context.temp_allocator)
	fmt.printf("Benchmark Tracking Allocator Leaks: %d\n", len(track.allocation_map))
	for _, leak in track.allocation_map {
		fmt.printf("  LEAK %d B at %v\n", leak.size, leak.location)
	}
	leaks := len(track.allocation_map)
	mem.tracking_allocator_destroy(&track)
	if leaks > 0 do os.exit(1)
}
