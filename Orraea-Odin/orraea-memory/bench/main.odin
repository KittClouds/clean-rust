package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:sys/windows"
import "core:time"
import om "../src"

Stats :: struct {
	samples_ms: [dynamic]f64,
	p50_ms:     f64,
	p95_ms:     f64,
	min_ms:     f64,
	max_ms:     f64,
	peak_rss_b: u64,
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
	idx95 := min(n - 1, int(f64(n - 1) * 0.95 + 0.5))
	st.p95_ms = sorted[idx95]
}

fresh_bench_store :: proc(tag: string, dk := om.Domain_Kind.Agent_Memory, iso := om.Isolation_Mode.Shared_Database) -> (string, ^om.Memory_Store, om.Request_Actor) {
	dir := fmt.aprintf("C:\\orraea-memory-target\\bench-%s", tag, allocator = context.allocator)
	if os.exists(dir) do _ = os.remove_all(dir)
	_ = os.make_directory_all(dir)

	cfg := om.DEFAULT_MEMORY_CONFIG(dir)
	cfg.inline_threshold_bytes = 0 // All non-empty payloads stored via kitsune-vault BC0!
	cfg.sync_mode = .Full          // Strict parity with Rust PRAGMA synchronous=FULL
	s, err := om.memory_open(cfg)
	assert(err == .None, "memory_open failed")

	_, derr := om.create_domain(s, om.Domain_Definition{
		domain_id = "bench-dom", kind = dk, display_name = "Bench",
		isolation = iso, policy_version = 1, owner_principal_id = "alice",
		owner_kind = .Human, commit_id = "init", idempotency_key = "init",
	})
	assert(derr == .None, "create_domain failed")
	return dir, s, om.Request_Actor{principal_id = "alice", domain_id = "bench-dom"}
}

close_bench_store :: proc(dir: string, s: ^om.Memory_Store) {
	om.memory_close(s)
	_ = os.remove_all(dir)
	delete(dir)
}

bench_b1_b2 :: proc(reps: int, num_records: int) -> (b1: Stats, b2: Stats) {
	b1.parity_ok = true
	b2.parity_ok = true
	b1.items_cnt = num_records
	b2.items_cnt = 1000

	// 2 KiB realistic UTF-8 payload
	base_text := strings.repeat("ORRÆNIX cognitive memory substrate UTF-8 segment payload — ", 32, context.allocator)
	defer delete(base_text)

	BATCH_SZ :: 100
	batches := num_records / BATCH_SZ

	for rep in 0 ..< reps {
		tag := fmt.aprintf("b12-r%d", rep, allocator = context.allocator)
		dir, s, actor := fresh_bench_store(tag)
		delete(tag)

		t0 := time.tick_now()
		muts := make([]om.Record_Mutation, BATCH_SZ, context.allocator)
		revs := make([]string, BATCH_SZ, context.allocator)
		lids := make([]string, BATCH_SZ, context.allocator)
		pays := make([]string, BATCH_SZ, context.allocator)

		for b in 0 ..< batches {
			for i in 0 ..< BATCH_SZ {
				idx := b * BATCH_SZ + i
				lids[i] = fmt.aprintf("rec-%05d", idx, allocator = context.allocator)
				revs[i] = fmt.aprintf("rev-%05d-1", idx, allocator = context.allocator)
				// Distinct content per index (testing real unique BC0 frames + compression/dedup)
				pays[i] = fmt.aprintf("%05d:%s", idx, base_text, allocator = context.allocator)
				muts[i] = om.Record_Mutation{
					key         = om.Record_Key{"bench-dom", lids[i]},
					revision_id = revs[i],
					format_id   = "text/utf-8",
					schema_id   = "orraea/source-v1",
					payload     = transmute([]u8)pays[i],
					envelope = om.Record_Envelope{
						schema_version = 1, lifecycle = .Proposed, access_tier = .Domain_Shared,
						owner_principal_id = "alice", title = lids[i],
						family_data = om.Family_Data{family = .Source, kind_label = "document"},
					},
				}
			}
			cid := fmt.aprintf("cm-b%d", b, allocator = context.allocator)
			crec, cerr := om.publish(s, actor, om.Typed_Change_Set{commit_id = cid, idempotency_key = cid, records = muts})
			if cerr != .None do b1.parity_ok = false
			om.commit_receipt_destroy(&crec)
			delete(cid)
			for i in 0 ..< BATCH_SZ {
				delete(lids[i]); delete(revs[i]); delete(pays[i])
			}
		}
		delete(muts); delete(revs); delete(lids); delete(pays)
		ms1 := f64(time.duration_microseconds(time.tick_since(t0))) / 1000.0
		append(&b1.samples_ms, ms1)
		sq, bc, tot := dir_size_bytes(dir)
		b1.sqlite_b = sq; b1.bc0_b = bc; b1.total_db_b = tot

		// B2: 1,000 exact UTF-8 byte-span reads across stored records
		t1 := time.tick_now()
		for q in 0 ..< 1000 {
			idx := (q * 97) % num_records
			lid := fmt.aprintf("rec-%05d", idx, allocator = context.allocator)
			rev := fmt.aprintf("rev-%05d-1", idx, allocator = context.allocator)
			sp, serr := om.source_read(s, actor, om.Record_Ref{om.Record_Key{"bench-dom", lid}, rev}, 6, 64, true, true, context.allocator)
			if serr != .None || len(sp) != 64 do b2.parity_ok = false
			delete(sp); delete(lid); delete(rev)
		}
		ms2 := f64(time.duration_microseconds(time.tick_since(t1))) / 1000.0
		append(&b2.samples_ms, ms2)
		b2.sqlite_b = sq; b2.bc0_b = bc; b2.total_db_b = tot

		close_bench_store(dir, s)
	}
	b1.peak_rss_b = peak_rss_bytes()
	b2.peak_rss_b = b1.peak_rss_b
	finalize_stats(&b1)
	finalize_stats(&b2)
	return b1, b2
}

bench_b3_capsules :: proc(reps: int, num_capsules: int) -> Stats {
	st := Stats{parity_ok = true, items_cnt = num_capsules}
	for rep in 0 ..< reps {
		tag := fmt.aprintf("b3-r%d", rep, allocator = context.allocator)
		dir, s, actor := fresh_bench_store(tag)
		delete(tag)

		// Publish 2 reference documents
		for k in 0 ..< 2 {
			lid := fmt.aprintf("ref-%d", k, allocator = context.allocator)
			rev := fmt.aprintf("ref-r-%d", k, allocator = context.allocator)
			mut := om.Record_Mutation{
				key = om.Record_Key{"bench-dom", lid}, revision_id = rev, format_id = "text/utf-8",
				schema_id = "orraea/source-v1", payload = transmute([]u8)string("Reference note content for capsule resume expansion test."),
				envelope = om.Record_Envelope{
					schema_version = 1, lifecycle = .Proposed, access_tier = .Domain_Shared,
					owner_principal_id = "alice", title = lid,
					family_data = om.Family_Data{family = .Source, kind_label = "document"},
				},
			}
			muts := [1]om.Record_Mutation{mut}
			cr, _ := om.publish(s, actor, om.Typed_Change_Set{commit_id = rev, idempotency_key = rev, records = muts[:]})
			om.commit_receipt_destroy(&cr)
			delete(lid); delete(rev)
		}

		// Create 50 capsules x 20 items each
		items := make([]om.Continuity_Item, 20, context.allocator)
		refs0 := [1]om.Record_Ref{{om.Record_Key{"bench-dom", "ref-0"}, "ref-r-0"}}
		refs1 := [1]om.Record_Ref{{om.Record_Key{"bench-dom", "ref-1"}, "ref-r-1"}}
		for j in 0 ..< 20 {
			items[j] = om.Continuity_Item{
				item_id = fmt.aprintf("item-%02d", j, allocator = context.allocator),
				category = .Decision if j < 4 else .Active_Hypothesis,
				epistemic_status = .Observed_Fact,
				retention_class = .Core if j < 4 else (.Active if j < 14 else .Transient),
				protected = (j < 2),
				summary = "Continuity item summary string for Lifeboat benchmark.",
				detail = "Detailed reasoning context preserved for capsule resume budgeting.",
				has_detail = true,
				references = refs0[:] if (j % 2 == 0) else refs1[:],
			}
		}

		t0 := time.tick_now()
		for c in 0 ..< num_capsules {
			cid := fmt.aprintf("cap-%03d", c, allocator = context.allocator)
			crev := fmt.aprintf("cap-%03d-r1", c, allocator = context.allocator)
			rec, cerr := om.capsule_create(s, actor, om.Capsule_Create_Request{
				key = om.Record_Key{"bench-dom", cid}, revision_id = crev, access_tier = .Domain_Shared, title = cid,
				document = om.Capsule_Document{
					schema_version = 1, capsule_id = cid, project_id = "proj-bench", curator_principal_id = "alice",
					status = .Active, project_orientation = "Bench orientation",
					retention_policy = om.Capsule_Retention_Policy{protect_unresolved_obligations = true, protect_core_items = true},
					items = items,
				},
				commit_id = crev, idempotency_key = crev,
			})
			if cerr != .None do st.parity_ok = false
			om.capsule_write_receipt_destroy(&rec)
			delete(cid); delete(crev)
		}

		lst, lerr := om.capsule_list(s, actor, om.Capsule_List_Request{domain_id = "bench-dom", project_id = "proj-bench", has_project_id = true, limit = 100})
		if lerr != .None || len(lst) != num_capsules do st.parity_ok = false
		om.capsule_summaries_destroy(lst)

		for c in 0 ..< num_capsules {
			cid := fmt.aprintf("cap-%03d", c, allocator = context.allocator)
			crev := fmt.aprintf("cap-%03d-r1", c, allocator = context.allocator)
			pkg, rerr := om.capsule_resume(s, actor, om.Capsule_Resume_Request{
				capsule = om.Record_Ref{om.Record_Key{"bench-dom", cid}, crev},
				max_bytes = 4096, has_max_bytes = true,
				expand_references = true, reference_excerpt_bytes = 48,
			})
			if rerr != .None do st.parity_ok = false
			om.resume_package_destroy(&pkg)
			delete(cid); delete(crev)
		}
		ms := f64(time.duration_microseconds(time.tick_since(t0))) / 1000.0
		append(&st.samples_ms, ms)
		sq, bc, tot := dir_size_bytes(dir)
		st.sqlite_b = sq; st.bc0_b = bc; st.total_db_b = tot

		for j in 0 ..< 20 do delete(items[j].item_id)
		delete(items)
		close_bench_store(dir, s)
	}
	st.peak_rss_b = peak_rss_bytes()
	finalize_stats(&st)
	return st
}

bench_b4_foxglove :: proc(reps: int) -> Stats {
	st := Stats{parity_ok = true, items_cnt = 100}
	for rep in 0 ..< reps {
		tag := fmt.aprintf("b4-r%d", rep, allocator = context.allocator)
		dir, s, owner := fresh_bench_store(tag, .Foxglove, .Dedicated_Database)
		delete(tag)

		_, _ = om.change_membership(s, owner, om.Membership_Change{
			event_id = "m-r", domain_id = "bench-dom", principal_id = "reader",
			principal_kind = .Human, role = .Reader, scopes = []string{"*"},
			active = true, commit_id = "mr", idempotency_key = "mr",
		})
		reader := om.Request_Actor{"reader", "bench-dom"}

		// Publish 1,000 Foxglove scenes across branches, layers, holders, and chapters
		BATCH :: 100
		muts := make([]om.Record_Mutation, BATCH, context.allocator)
		lids := make([]string, BATCH, context.allocator)
		revs := make([]string, BATCH, context.allocator)
		for b in 0 ..< 10 {
			for i in 0 ..< BATCH {
				idx := b * BATCH + i
				lids[i] = fmt.aprintf("fg-%04d", idx, allocator = context.allocator)
				revs[i] = fmt.aprintf("fg-r-%04d", idx, allocator = context.allocator)
				br := "canon" if (idx % 5 != 0) else "what_if"
				lay := "reader_disclosed"
				hold := ""
				if idx % 4 == 1 { lay = "holder_knowledge"; hold = "lara" }
				else if idx % 4 == 2 { lay = "world_truth" }
				ch := u64((idx % 10) + 1)
				muts[i] = om.Record_Mutation{
					key = om.Record_Key{"bench-dom", lids[i]}, revision_id = revs[i],
					format_id = "text/plain", schema_id = "orraea/narrative-v1", payload = transmute([]u8)lids[i],
					envelope = om.Record_Envelope{
						schema_version = 1, lifecycle = .Proposed, access_tier = .Domain_Shared,
						owner_principal_id = "alice", branch_id = br, has_branch_id = true, title = lids[i],
						family_data = om.Family_Data{
							family = .Narrative, kind_label = "scene", world_id = "w1",
							epistemic_layer = lay, holder = hold, has_holder = len(hold) > 0,
							branch_id = br, has_branch_id = true, disclosure_ordinal = ch, has_disclosure_ord = true,
						},
					},
				}
			}
			cid := fmt.aprintf("fgb-%d", b, allocator = context.allocator)
			cr, _ := om.publish(s, owner, om.Typed_Change_Set{commit_id = cid, idempotency_key = cid, records = muts})
			om.commit_receipt_destroy(&cr)
			delete(cid)
			for i in 0 ..< BATCH { delete(lids[i]); delete(revs[i]) }
		}
		delete(muts); delete(lids); delete(revs)

		t0 := time.tick_now()
		for q in 0 ..< 100 {
			switch q % 3 {
			case 0:
				res, err := om.foxglove_perspective(s, reader, om.Foxglove_Perspective_Query{
					domain_id = "bench-dom", branch_id = "canon", max_chapter = 5, has_max_chapter = true, limit = 1000,
				})
				if err != .None || len(res) == 0 do st.parity_ok = false
				om.record_summaries_destroy(res)
			case 1:
				res, err := om.foxglove_perspective(s, reader, om.Foxglove_Perspective_Query{
					domain_id = "bench-dom", branch_id = "canon", holder_id = "lara", has_holder_id = true, max_chapter = 5, has_max_chapter = true, limit = 1000,
				})
				if err != .None || len(res) == 0 do st.parity_ok = false
				om.record_summaries_destroy(res)
			case 2:
				res, err := om.foxglove_perspective(s, owner, om.Foxglove_Perspective_Query{
					domain_id = "bench-dom", branch_id = "canon", include_world_truth = true, max_chapter = 5, has_max_chapter = true, limit = 1000,
				})
				if err != .None || len(res) == 0 do st.parity_ok = false
				om.record_summaries_destroy(res)
			}
		}
		ms := f64(time.duration_microseconds(time.tick_since(t0))) / 1000.0
		append(&st.samples_ms, ms)
		sq, bc, tot := dir_size_bytes(dir)
		st.sqlite_b = sq; st.bc0_b = bc; st.total_db_b = tot
		close_bench_store(dir, s)
	}
	st.peak_rss_b = peak_rss_bytes()
	finalize_stats(&st)
	return st
}

bench_b5_retraction_cascade :: proc(reps: int, num_claims: int) -> Stats {
	st := Stats{parity_ok = true, items_cnt = num_claims}
	for rep in 0 ..< reps {
		tag := fmt.aprintf("b5-r%d", rep, allocator = context.allocator)
		dir, s, actor := fresh_bench_store(tag)
		delete(tag)

		// Root premise leaf + unrelated leaf
		lmut := om.Record_Mutation{
			key = om.Record_Key{"bench-dom", "leaf-root"}, revision_id = "leaf-root-r1", format_id = "text/plain",
			schema_id = "orraea/obs-v1", payload = transmute([]u8)string("root premise evidence"),
			envelope = om.Record_Envelope{
				schema_version = 1, lifecycle = .Proposed, access_tier = .Domain_Shared,
				owner_principal_id = "alice", title = "Leaf Root",
				family_data = om.Family_Data{family = .Observation, kind_label = "witness"},
			},
		}
		lmuts := [1]om.Record_Mutation{lmut}
		cr, _ := om.publish(s, actor, om.Typed_Change_Set{commit_id = "lroot", idempotency_key = "lroot", records = lmuts[:]})
		om.commit_receipt_destroy(&cr)

		c0, _ := om.publish_claim(s, actor, "bench-dom", "claim-0", "claim-0-r1", "Claim 0", "Base claim 0", "positive", "established", .Domain_Shared, "", false, "pc-0", "pc-0")
		rep0, _ := om.evidence_attach(s, actor, c0, om.Justification_Group_Input{
			justification_local_id = "just-0", polarity = .Supports, access_tier = .Domain_Shared, title = "J0",
			premises = []om.Premise_Binding_Input{{target = om.Record_Ref{om.Record_Key{"bench-dom", "leaf-root"}, "leaf-root-r1"}, role = .Required, pin_mode = .Current_Head}},
		}, "jg-0", "jg-0")
		om.claim_eval_report_destroy(&rep0)
		om.record_ref_destroy(&c0)

		for i in 1 ..< num_claims {
			lid := fmt.aprintf("claim-%d", i, allocator = context.allocator)
			crev := fmt.aprintf("claim-%d-r1", i, allocator = context.allocator)
			pcid := fmt.aprintf("pc-%d", i, allocator = context.allocator)
			ci, _ := om.publish_claim(s, actor, "bench-dom", lid, crev, lid, lid, "positive", "established", .Domain_Shared, "", false, pcid, pcid)
			prev := fmt.aprintf("claim-%d", i / 2, allocator = context.allocator)
			prev_r := fmt.aprintf("claim-%d-r1", i / 2, allocator = context.allocator)
			jlid := fmt.aprintf("just-%d", i, allocator = context.allocator)
			jgid := fmt.aprintf("jg-%d", i, allocator = context.allocator)
			ri, _ := om.evidence_attach(s, actor, ci, om.Justification_Group_Input{
				justification_local_id = jlid, polarity = .Supports, access_tier = .Domain_Shared, title = jlid,
				cited_claims = []om.Record_Ref{{om.Record_Key{"bench-dom", prev}, prev_r}},
			}, jgid, jgid)
			om.claim_eval_report_destroy(&ri)
			om.record_ref_destroy(&ci)
			delete(lid); delete(crev); delete(pcid); delete(prev); delete(prev_r); delete(jlid); delete(jgid)
		}

		t0 := time.tick_now()
		rrec, rerr := om.retract_evidence(s, actor, om.Record_Ref{om.Record_Key{"bench-dom", "leaf-root"}, "leaf-root-r1"}, "bench retract", "ret-bench", "ret-bench", false)
		ms := f64(time.duration_microseconds(time.tick_since(t0))) / 1000.0
		if rerr != .None || len(rrec.recomputed_claims) != num_claims do st.parity_ok = false
		om.revalidation_receipt_destroy(&rrec)
		append(&st.samples_ms, ms)

		sq, bc, tot := dir_size_bytes(dir)
		st.sqlite_b = sq; st.bc0_b = bc; st.total_db_b = tot
		close_bench_store(dir, s)
	}
	st.peak_rss_b = peak_rss_bytes()
	finalize_stats(&st)
	return st
}

run_all_benchmarks :: proc() {
	reps := 5
	out_path := "C:\\orraea-memory-target\\odin-bench-result.json"

	b1, b2 := bench_b1_b2(reps, 10000)
	b3 := bench_b3_capsules(reps, 50)
	b4 := bench_b4_foxglove(reps)
	b5 := bench_b5_retraction_cascade(reps, 200)
	defer {
		delete(b1.samples_ms); delete(b2.samples_ms); delete(b3.samples_ms)
		delete(b4.samples_ms); delete(b5.samples_ms)
	}

	fmt.printfln("=== Odin orraea-memory Gate M6 Results (%d reps) ===", reps)
	fmt.printfln("B1_publish_batch         p50=%.3f ms  p95=%.3f ms  SQLite=%d B  BC0=%d B  Total=%d B  parity=%v", b1.p50_ms, b1.p95_ms, b1.sqlite_b, b1.bc0_b, b1.total_db_b, b1.parity_ok)
	fmt.printfln("B2_source_span_read      p50=%.3f ms  p95=%.3f ms  parity=%v", b2.p50_ms, b2.p95_ms, b2.parity_ok)
	fmt.printfln("B3_capsule_resume_list   p50=%.3f ms  p95=%.3f ms  SQLite=%d B  BC0=%d B  parity=%v", b3.p50_ms, b3.p95_ms, b3.sqlite_b, b3.bc0_b, b3.parity_ok)
	fmt.printfln("B4_foxglove_perspective  p50=%.3f ms  p95=%.3f ms  parity=%v", b4.p50_ms, b4.p95_ms, b4.parity_ok)
	fmt.printfln("B5_retraction_cascade    p50=%.3f ms  p95=%.3f ms  SQLite=%d B  BC0=%d B  parity=%v", b5.p50_ms, b5.p95_ms, b5.sqlite_b, b5.bc0_b, b5.parity_ok)
	fmt.printfln("Peak RSS: %.2f MiB", f64(b5.peak_rss_b) / (1024.0 * 1024.0))

	// Write JSON receipt cleanly without braces inside fmt.sbprintf
	jb := strings.builder_make(0, 2048, context.allocator)
	defer strings.builder_destroy(&jb)
	write_stat :: proc(b: ^strings.Builder, name: string, s: Stats, comma: bool) {
		strings.write_string(b, `  "`)
		strings.write_string(b, name)
		strings.write_string(b, `": { `)
		fmt.sbprintf(b, `"p50_ms": %.3f, "p95_ms": %.3f, "min_ms": %.3f, "max_ms": %.3f, "sqlite_bytes": %d, "bc0_bytes": %d, "total_db_bytes": %d, "peak_rss_bytes": %d, "parity_ok": %s, "items": %d `,
			s.p50_ms, s.p95_ms, s.min_ms, s.max_ms, s.sqlite_b, s.bc0_b, s.total_db_b, s.peak_rss_b, "true" if s.parity_ok else "false", s.items_cnt)
		strings.write_byte(b, '}')
		if comma do strings.write_byte(b, ',')
		strings.write_byte(b, '\n')
	}
	strings.write_string(&jb, "{\n")
	write_stat(&jb, "B1_publish_batch", b1, true)
	write_stat(&jb, "B2_source_span_read", b2, true)
	write_stat(&jb, "B3_capsule_resume_and_list", b3, true)
	write_stat(&jb, "B4_foxglove_perspective", b4, true)
	write_stat(&jb, "B5_retraction_cascade", b5, false)
	strings.write_string(&jb, "}\n")

	werr := os.write_entire_file(out_path, jb.buf[:])
	assert(werr == nil, "failed writing odin-bench-result.json")
}

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	context.allocator = mem.tracking_allocator(&track)
	defer {
		if len(track.allocation_map) > 0 {
			fmt.eprintfln("LEAKS DETECTED: %d allocations", len(track.allocation_map))
			for _, v in track.allocation_map {
				fmt.eprintfln("  leak %d B at %v", v.size, v.location)
			}
			os.exit(2)
		}
		mem.tracking_allocator_destroy(&track)
	}

	run_all_benchmarks()
	fmt.printfln("Benchmark Tracking Allocator Leaks: %d", len(track.allocation_map))
}
