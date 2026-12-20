package syve_bridge_bench

// v0.2 cohort rebuild benchmark.
//   syve-bridge-bench.exe <docs>        scale arm: full cohort rebuild cost for <docs> documents
//   syve-bridge-bench.exe round-trip    incremental round trip on a 1,000-document vault (1-doc and 12-doc edits)
//
// Phase timings replicate the bridge's own steps (source extraction, graph cross-check, weave build) so each
// phase can be timed separately. total_* numbers are measured through the production bridge entry points.

import "core:fmt"
import "core:math"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import "core:sys/windows"

import br "../src"
import sy "../../syve/src"
import sw "../../syve-weave/src"
import sub "../../pharos-substrate/src"
import ing "../../pharos-ingest/src"
import grp "../../pharos-graph/src"

OUT_DIR :: "D:/genesis-odin-syve-bridge-v02"
REPS    :: 5

Lcg :: struct { s: u64 }

lcg_next :: proc(r: ^Lcg) -> u64 {
	r.s = r.s * 6364136223846793005 + 1442695040888963407
	return r.s >> 33
}

make_word :: proc(i: int) -> string {
	buf: [3]u8
	buf[0] = 'q'
	buf[1] = u8('a' + (i / 26) % 26)
	buf[2] = u8('a' + i % 26)
	return strings.clone(string(buf[:]))
}

// Mixed text/code body of at least `target` bytes, drawn from a 2,000-word vocabulary with code punctuation.
make_body :: proc(rng: ^Lcg, vocab: []string, target: int) -> string {
	sb := strings.builder_make()
	for strings.builder_len(sb) < target {
		strings.write_string(&sb, vocab[lcg_next(rng) % u64(len(vocab))])
		switch lcg_next(rng) % 9 {
		case 0: strings.write_string(&sb, "(x) { ")
		case 1: strings.write_string(&sb, "; ")
		case 2: strings.write_string(&sb, "\n")
		case:   strings.write_byte(&sb, ' ')
		}
	}
	return strings.to_string(sb)
}

Corpus :: struct {
	texts: []string,
	acls:  []br.Bridge_Source,
	parts: []br.Source_Partition,
	muts:  []ing.Source_Mutation,
	bytes: u64,
}

build_corpus :: proc(n: int, vocab: []string, seed: u64) -> Corpus {
	c: Corpus
	c.texts = make([]string, n)
	c.acls = make([]br.Bridge_Source, n)
	c.parts = make([]br.Source_Partition, n)
	c.muts = make([]ing.Source_Mutation, n)
	rng := Lcg{s = seed}
	for i in 0 ..< n {
		size := 1024 + int(lcg_next(&rng) % 3073) // 1-4 KiB
		c.texts[i] = make_body(&rng, vocab, size)
		c.bytes += u64(len(c.texts[i]))
		acl: u64 = 0x01 if lcg_next(&rng) % 4 == 0 else 0xFF // one in four restricted
		sid := sub.Source_Id(i + 1)
		c.acls[i] = br.Bridge_Source{source_id = sid, acl_mask = acl}
		c.parts[i] = br.Source_Partition{source_id = sid, part_id = u32(i + 1)}
		c.muts[i] = ing.Source_Mutation{part_id = u32(i + 1), source_id = sid, raw_bytes = transmute([]u8)c.texts[i], domain = .Narrative, acl_mask = acl}
	}
	return c
}

corpus_destroy :: proc(c: ^Corpus) {
	for s in c.texts do delete(s)
	delete(c.texts)
	delete(c.acls)
	delete(c.parts)
	delete(c.muts)
}

ms :: proc(d: time.Duration) -> f64 { return time.duration_milliseconds(d) }

// Nearest-rank percentile.
pct :: proc(xs: []f64, p: f64) -> f64 {
	if len(xs) == 0 do return 0
	s := slice.clone(xs)
	defer delete(s)
	slice.sort(s)
	idx := int(math.ceil(p * f64(len(s)))) - 1
	return s[max(0, min(idx, len(s) - 1))]
}

peak_working_set_mib :: proc() -> f64 {
	pmc: windows.PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(windows.PROCESS_MEMORY_COUNTERS)
	if !windows.GetProcessMemoryInfo(windows.GetCurrentProcess(), &pmc, pmc.cb) do return -1
	return f64(pmc.PeakWorkingSetSize) / f64(1 << 20)
}

// Replicates bridge_build_checked's document loop, timed.
time_extract :: proc(st: ^sub.Source_Table, acls: []br.Bridge_Source) -> (n: int, dur: time.Duration) {
	t := time.now()
	for entry in acls {
		if entry.source_id == 0 || int(entry.source_id) >= len(st.current_by_src) do continue
		rid := st.current_by_src[entry.source_id]
		if rid == 0 || int(rid) >= len(st.revisions) do continue
		rev := st.revisions[rid]
		if !rev.is_current || rev.is_withdrawn do continue
		_ = string(st.blob_arena[rev.data_off:rev.data_off + u64(rev.byte_len)])
		n += 1
	}
	return n, time.since(t)
}

// Replicates the per-document cross-check: graph part masks and the verification comparison.
time_crosscheck :: proc(g: ^grp.Pharos_Graph, acls: []br.Bridge_Source, parts: []br.Source_Partition) -> (fails: int, dur: time.Duration) {
	t := time.now()
	masks: map[u32]br.Graph_Part_Mask
	br.graph_part_masks(g, &masks)
	part_of := make(map[sub.Source_Id]u32, len(parts))
	for p in parts do part_of[p.source_id] = p.part_id
	for entry in acls {
		gm, has := br.graph_mask_for_source(entry.source_id, part_of, masks)
		if has && entry.acl_mask != gm do fails += 1
	}
	delete(masks)
	delete(part_of)
	return fails, time.since(t)
}

// Full-cohort rebuild, scale arm.
run_scale :: proc(n: int) {
	vocab := make([]string, 2000)
	defer { for w in vocab do delete(w); delete(vocab) }
	for i in 0 ..< len(vocab) do vocab[i] = make_word(i)

	c := build_corpus(n, vocab, 0x5EED_0002)
	defer corpus_destroy(&c)

	coord := ing.ingest_init(.Pharos_Unicode_V3)
	defer ing.ingest_destroy(coord)
	t0 := time.now()
	_, ierr := ing.ingest_apply_mutations(coord, c.muts)
	perr := ing.publish_cohort_ebr(coord)
	fmt.printf("ingest n=%d apply+publish=%.1f ms err=%v pub=%v\n", n, ms(time.since(t0)), ierr, perr)

	view, vst := ing.acquire_reader_cohort(coord, .Latest_Coherent)
	if vst != .Ok || view == nil {
		fmt.printf("acquire failed: %v\n", vst)
		os.exit(1)
	}
	defer ing.release_reader_cohort(view)

	opts_checked := br.Bridge_Build_Options{graph = &view.graph, partitions = c.parts, verify = .Strict_Equal, ungraphed = .Deny_Fail_Closed}

	checked_ms  := make([dynamic]f64, 0, REPS)
	unchecked_ms := make([dynamic]f64, 0, REPS)
	extract_ms  := make([dynamic]f64, 0, REPS)
	cross_ms    := make([dynamic]f64, 0, REPS)
	weave_ms    := make([dynamic]f64, 0, REPS)
	verified, ungraphed, rejected: u32
	docs_indexed := 0

	for rep in 0 ..< REPS {
		// Rotate arm order each rep so neither arm always runs first.
		for k in 0 ..< 2 {
			checked_first := (k == 0) == (rep % 2 == 0)
			if checked_first {
				t := time.now()
				b, s, err := br.bridge_build_checked(&coord.sources, c.acls, view.meta.cohort_id, opts_checked)
				append(&checked_ms, ms(time.since(t)))
				verified, ungraphed, rejected = s.verified_graph_docs, s.ungraphed_docs, s.rejected_acl_mismatches
				docs_indexed = len(b.docs)
				if err != .None {
					fmt.printf("unexpected build error on clean corpus: %v\n", err)
					os.exit(1)
				}
				br.bridge_index_destroy(&b)
			} else {
				t := time.now()
				b, _, _ := br.bridge_build_checked(&coord.sources, c.acls, view.meta.cohort_id, br.Bridge_Build_Options{})
				append(&unchecked_ms, ms(time.since(t)))
				br.bridge_index_destroy(&b)
			}
		}

		// Phase split (replicated steps, same inputs as the bridge).
		_, de := time_extract(&coord.sources, c.acls)
		append(&extract_ms, ms(de))
		_, dc := time_crosscheck(&view.graph, c.acls, c.parts)
		append(&cross_ms, ms(dc))

		inputs := make([dynamic]sw.Weave_Doc_Input, 0, n)
		for entry in c.acls {
			rid := coord.sources.current_by_src[entry.source_id]
			rev := coord.sources.revisions[rid]
			body := string(coord.sources.blob_arena[rev.data_off:rev.data_off + u64(rev.byte_len)])
			var_fields: [sy.MAX_FIELDS]string
			var_fields[sy.MAX_FIELDS - 1] = body
			append(&inputs, sw.Weave_Doc_Input{ext_doc_id = u32(len(inputs)), acl_mask = entry.acl_mask, fields = var_fields})
		}
		t := time.now()
		weave := sw.weave_build_index(inputs[:], br.BRIDGE_WEIGHTS, br.BRIDGE_SCORER)
		append(&weave_ms, ms(time.since(t)))
		sw.weave_index_destroy(&weave)
		delete(inputs)
	}

	bytes_mib := f64(c.bytes) / f64(1 << 20)
	ck50 := pct(checked_ms[:], 0.5)
	fmt.printf("n=%d bytes=%d verified=%d ungraphed=%d rejected=%d docs_indexed=%d\n", n, c.bytes, verified, ungraphed, rejected, docs_indexed)
	fmt.printf("total_rebuild_checked  p50=%.2f p95=%.2f ms\n", ck50, pct(checked_ms[:], 0.95))
	fmt.printf("total_rebuild_unchecked p50=%.2f p95=%.2f ms\n", pct(unchecked_ms[:], 0.5), pct(unchecked_ms[:], 0.95))
	fmt.printf("source_extract_ms p50=%.2f p95=%.2f\n", pct(extract_ms[:], 0.5), pct(extract_ms[:], 0.95))
	fmt.printf("acl_crosscheck_ms p50=%.3f p95=%.3f\n", pct(cross_ms[:], 0.5), pct(cross_ms[:], 0.95))
	fmt.printf("weave_build_ms    p50=%.2f p95=%.2f\n", pct(weave_ms[:], 0.5), pct(weave_ms[:], 0.95))
	fmt.printf("docs/sec (checked p50)=%.0f  MiB/sec (checked p50)=%.2f  peak_ws_MiB=%.1f\n",
		f64(n) / (ck50 / 1000), bytes_mib / (ck50 / 1000), peak_working_set_mib())

	delete(checked_ms); delete(unchecked_ms); delete(extract_ms); delete(cross_ms); delete(weave_ms)
}

// Incremental round trip: ingest_apply + publish + bridge full rebuild, for 1-doc and 12-doc edits.
run_round_trip :: proc() {
	vocab := make([]string, 2000)
	defer { for w in vocab do delete(w); delete(vocab) }
	for i in 0 ..< len(vocab) do vocab[i] = make_word(i)

	N :: 1000
	c := build_corpus(N, vocab, 0x5EED_0003)
	defer corpus_destroy(&c)

	coord := ing.ingest_init(.Pharos_Unicode_V3)
	defer ing.ingest_destroy(coord)
	_, _ = ing.ingest_apply_mutations(coord, c.muts)
	_ = ing.publish_cohort_ebr(coord)
	view, _ := ing.acquire_reader_cohort(coord, .Latest_Coherent)
	if view == nil do os.exit(1)

	for edit_k in ([2]int{1, 12}) {
		apply_ms := make([dynamic]f64, 0, REPS)
		rebuild_ms := make([dynamic]f64, 0, REPS)
		rng := Lcg{s = u64(0xED17 + edit_k)}
		for _ in 0 ..< REPS {
			edits := make([]ing.Source_Mutation, edit_k)
			bodies := make([]string, edit_k)
			for j in 0 ..< edit_k {
				idx := 100 + j * 7
				bodies[j] = make_body(&rng, vocab, 2048)
				edits[j] = ing.Source_Mutation{part_id = u32(idx + 1), source_id = sub.Source_Id(idx + 1), raw_bytes = transmute([]u8)bodies[j], domain = .Narrative, acl_mask = c.acls[idx].acl_mask}
			}

			ing.release_reader_cohort(view)
			t0 := time.now()
			_, aerr := ing.ingest_apply_mutations(coord, edits)
			perr := ing.publish_cohort_ebr(coord)
			append(&apply_ms, ms(time.since(t0)))
			if aerr != .Ok || perr != .Ok {
				fmt.printf("edit failed: apply=%v publish=%v\n", aerr, perr)
				os.exit(1)
			}

			view, _ = ing.acquire_reader_cohort(coord, .Latest_Coherent)
			// The edit must be visible: each edited source's current revision holds the new body.
			for j in 0 ..< edit_k {
				sid := sub.Source_Id(100 + j * 7 + 1)
				rid := coord.sources.current_by_src[sid]
				rev := coord.sources.revisions[rid]
				got := string(coord.sources.blob_arena[rev.data_off:rev.data_off + u64(rev.byte_len)])
				if got != bodies[j] {
					fmt.printf("edit not visible for source %d\n", sid)
					os.exit(1)
				}
			}
			t1 := time.now()
			b, s, err := br.bridge_build_checked(&coord.sources, c.acls, view.meta.cohort_id, br.Bridge_Build_Options{graph = &view.graph, partitions = c.parts, verify = .Strict_Equal, ungraphed = .Deny_Fail_Closed})
			append(&rebuild_ms, ms(time.since(t1)))
			if err != .None || s.rejected_acl_mismatches != 0 {
				fmt.printf("rebuild after edit rejected: %v mismatches=%d\n", err, s.rejected_acl_mismatches)
				os.exit(1)
			}
			br.bridge_index_destroy(&b)
			for body in bodies do delete(body)
			delete(bodies)
			delete(edits)
		}
		fmt.printf("edit_docs=%d  ingest_apply_ms p50=%.2f p95=%.2f  bridge_rebuild_ms p50=%.2f p95=%.2f\n",
			edit_k, pct(apply_ms[:], 0.5), pct(apply_ms[:], 0.95), pct(rebuild_ms[:], 0.5), pct(rebuild_ms[:], 0.95))
		delete(apply_ms)
		delete(rebuild_ms)
	}
	ing.release_reader_cohort(view)
}

parse_n :: proc(s: string) -> int {
	n := 0
	for ch in s {
		if ch < '0' || ch > '9' {
			fmt.println("docs must be a decimal integer")
			os.exit(2)
		}
		n = n * 10 + int(ch - '0')
	}
	return n
}

PERSIST_DIR :: "C:/orraea-odin-target/syve-bridge-v03"

// v0.3 persistence arm: cold build+save vs warm open (SYVF01), with the warm-open phases timed separately.
run_persist :: proc(n: int) {
	vocab := make([]string, 2000)
	defer { for w in vocab do delete(w); delete(vocab) }
	for i in 0 ..< len(vocab) do vocab[i] = make_word(i)
	c := build_corpus(n, vocab, 0x5EED_0002)
	defer corpus_destroy(&c)
	coord := ing.ingest_init(.Pharos_Unicode_V3)
	defer ing.ingest_destroy(coord)
	_, _ = ing.ingest_apply_mutations(coord, c.muts)
	_ = ing.publish_cohort_ebr(coord)
	view, _ := ing.acquire_reader_cohort(coord, .Latest_Coherent)
	if view == nil do os.exit(1)
	defer ing.release_reader_cohort(view)
	opts := br.Bridge_Build_Options{graph = &view.graph, partitions = c.parts, verify = .Strict_Equal, ungraphed = .Deny_Fail_Closed}

	os.make_directory_all(PERSIST_DIR)
	path := fmt.aprintf("%s/bench-%d.syvf", PERSIST_DIR, n)
	defer delete(path)
	if os.exists(path) do os.remove(path)

	cold_ms := make([dynamic]f64, 0, REPS)
	warm_ms := make([dynamic]f64, 0, REPS)
	read_ms := make([dynamic]f64, 0, REPS)
	open_ms := make([dynamic]f64, 0, REPS)
	digest_ms := make([dynamic]f64, 0, REPS)
	masks_ms := make([dynamic]f64, 0, REPS)
	file_bytes: u64
	defer { delete(cold_ms); delete(warm_ms); delete(read_ms); delete(open_ms); delete(digest_ms); delete(masks_ms) }

	for rep in 0 ..< REPS {
		// Cold: no file -> build checked + serialize + atomic write.
		os.remove(path)
		t := time.now()
		b, r := br.bridge_open_or_rebuild(path, &coord.sources, c.acls, view, opts)
		append(&cold_ms, ms(time.since(t)))
		if r.admission != .Rebuilt_Missing || !r.saved {
			fmt.printf("cold arm unexpected admission %v saved=%v\n", r.admission, r.saved)
			os.exit(1)
		}
		file_bytes = r.file_bytes
		// Parity spot check on the first rep: warm-opened index must answer exactly like the built one.
		if rep == 0 {
			w, wr := br.bridge_open_or_rebuild(path, &coord.sources, c.acls, view, opts)
			if wr.admission != .Warm_Open { fmt.println("warm open failed:", wr.admission, wr.load_error); os.exit(1) }
			mismatches := persist_parity(&b, &w, &coord.sources, vocab)
			fmt.printf("parity_queries=60 mismatches=%d\n", mismatches)
			if mismatches != 0 do os.exit(1)
			br.bridge_index_destroy(&w)
		}
		br.bridge_index_destroy(&b)

		// Warm: same cohort, file present -> verified open.
		t = time.now()
		w, wr := br.bridge_open_or_rebuild(path, &coord.sources, c.acls, view, opts)
		append(&warm_ms, ms(time.since(t)))
		if wr.admission != .Warm_Open { fmt.println("warm arm admission:", wr.admission); os.exit(1) }
		br.bridge_index_destroy(&w)

		// Phase split of the warm path.
		t = time.now()
		buf, lerr := br.syvf_read_aligned(path)
		append(&read_ms, ms(time.since(t)))
		if lerr != .None do os.exit(1)
		t = time.now()
		o, _, _, oerr := br.bridge_from_syvf_checked(buf)
		append(&open_ms, ms(time.since(t)))
		if oerr != .None do os.exit(1)
		br.bridge_index_destroy(&o)
		t = time.now()
		_ = br.bridge_input_digest(&coord.sources, c.acls)
		append(&digest_ms, ms(time.since(t)))
		t = time.now()
		masks: map[u32]br.Graph_Part_Mask
		br.graph_part_masks(&view.graph, &masks)
		append(&masks_ms, ms(time.since(t)))
		delete(masks)
	}
	fmt.printf("n=%d syvf_bytes=%d\n", n, file_bytes)
	fmt.printf("cold_build_save_ms p50=%.2f p95=%.2f\n", pct(cold_ms[:], 0.5), pct(cold_ms[:], 0.95))
	fmt.printf("warm_open_ms      p50=%.2f p95=%.2f\n", pct(warm_ms[:], 0.5), pct(warm_ms[:], 0.95))
	fmt.printf("  read_ms         p50=%.2f p95=%.2f\n", pct(read_ms[:], 0.5), pct(read_ms[:], 0.95))
	fmt.printf("  verify_open_ms  p50=%.2f p95=%.2f (BLAKE3 all sections + structural checks + ns map rebuild)\n", pct(open_ms[:], 0.5), pct(open_ms[:], 0.95))
	fmt.printf("  input_digest_ms p50=%.2f p95=%.2f\n", pct(digest_ms[:], 0.5), pct(digest_ms[:], 0.95))
	fmt.printf("  graph_masks_ms  p50=%.2f p95=%.2f\n", pct(masks_ms[:], 0.5), pct(masks_ms[:], 0.95))
	fmt.printf("speedup_p50=%.1fx peak_ws_MiB=%.1f (file cache warm: opened right after writing)\n", pct(cold_ms[:], 0.5) / pct(warm_ms[:], 0.5), peak_working_set_mib())
	os.remove(path)
}

persist_parity :: proc(a, b: ^br.Bridge_Index, st: ^sub.Source_Table, vocab: []string) -> int {
	wa := br.bridge_workspace_init(len(a.docs), 10)
	defer br.bridge_workspace_destroy(&wa)
	wb := br.bridge_workspace_init(len(b.docs), 10)
	defer br.bridge_workspace_destroy(&wb)
	bad := 0
	for qi in 0 ..< 60 {
		q := strings.concatenate({vocab[(qi * 31) % len(vocab)], " ", vocab[(qi * 17 + 5) % len(vocab)]})
		defer delete(q)
		ha := br.bridge_query(a, &wa, st, nil, q, 0xFF, 10, .Require_Current)
		hb := br.bridge_query(b, &wb, st, nil, q, 0xFF, 10, .Require_Current)
		if len(ha) != len(hb) { bad += 1; continue }
		for i in 0 ..< len(ha) {
			if ha[i].rev_id != hb[i].rev_id || transmute(u32)ha[i].score != transmute(u32)hb[i].score { bad += 1; break }
		}
	}
	return bad
}

// Body with blank-line paragraph breaks (for the span arm).
make_body_paragraphs :: proc(rng: ^Lcg, vocab: []string, target: int) -> string {
	sb := strings.builder_make()
	words := 0
	for strings.builder_len(sb) < target {
		strings.write_string(&sb, vocab[lcg_next(rng) % u64(len(vocab))])
		words += 1
		if words % 60 == 0 {
			strings.write_string(&sb, ".\n\n")
		} else if words % 12 == 0 {
			strings.write_string(&sb, ". ")
		} else {
			strings.write_byte(&sb, ' ')
		}
	}
	return strings.to_string(sb)
}

// v0.3 span arm: bridge_query vs bridge_query_spans latency over the same queries.
run_spans :: proc(n: int) {
	vocab := make([]string, 2000)
	defer { for w in vocab do delete(w); delete(vocab) }
	for i in 0 ..< len(vocab) do vocab[i] = make_word(i)
	rng := Lcg{s = 0x5EED_0005}
	st := sub.source_table_init()
	defer sub.source_table_destroy(&st)
	acls := make([]br.Bridge_Source, n)
	defer delete(acls)
	total: u64
	for i in 0 ..< n {
		body := make_body_paragraphs(&rng, vocab, 1024 + int(lcg_next(&rng) % 3073))
		total += u64(len(body))
		sub.source_put_revision(&st, sub.Source_Id(i + 1), transmute([]u8)body)
		delete(body)
		acls[i] = br.Bridge_Source{source_id = sub.Source_Id(i + 1), acl_mask = 0xFF}
	}
	b := br.bridge_build(&st, acls, 1)
	defer br.bridge_index_destroy(&b)
	wd := br.bridge_workspace_init(len(b.docs), 10)
	defer br.bridge_workspace_destroy(&wd)
	wsp := br.bridge_workspace_init(len(b.docs), 10)
	defer br.bridge_workspace_destroy(&wsp)

	Q :: 200
	doc_ms := make([dynamic]f64, 0, Q)
	span_ms := make([dynamic]f64, 0, Q)
	defer { delete(doc_ms); delete(span_ms) }
	hits_total, refined := 0, 0
	span_bytes, doc_bytes: u64
	for qi in 0 ..< Q + 10 {
		q := strings.concatenate({vocab[(qi * 37) % len(vocab)], " ", vocab[(qi * 11 + 7) % len(vocab)]})
		defer delete(q)
		t := time.now()
		hd := br.bridge_query(&b, &wd, &st, nil, q, 0xFF, 10, .Require_Current)
		d1 := ms(time.since(t))
		nd := len(hd)
		t = time.now()
		hs := br.bridge_query_spans(&b, &wsp, &st, nil, q, 0xFF, 10, .Require_Current)
		d2 := ms(time.since(t))
		if len(hs) != nd { fmt.println("span arm changed result count"); os.exit(1) }
		if qi < 10 do continue // warm-up
		append(&doc_ms, d1)
		append(&span_ms, d2)
		for h in hs {
			hits_total += 1
			doc_bytes += u64(h.handle.end_byte - h.handle.start_byte)
			if h.span_kind == .Paragraph {
				refined += 1
				span_bytes += u64(h.span.end_byte - h.span.start_byte)
			}
		}
	}
	fmt.printf("n=%d bytes=%d queries=%d k=10 hits=%d refined_to_paragraph=%d\n", n, total, Q, hits_total, refined)
	fmt.printf("doc_query_ms  p50=%.3f p95=%.3f\n", pct(doc_ms[:], 0.5), pct(doc_ms[:], 0.95))
	fmt.printf("span_query_ms p50=%.3f p95=%.3f\n", pct(span_ms[:], 0.5), pct(span_ms[:], 0.95))
	if refined > 0 {
		fmt.printf("mean_doc_bytes=%.0f mean_span_bytes=%.0f (refined hits)\n", f64(doc_bytes) / f64(hits_total), f64(span_bytes) / f64(refined))
	}
}

// v0.3 EXPERIMENTAL delta tier arm: edit latency and ranking drift vs a full rebuild, cumulative edit batches.
run_delta :: proc(n: int) {
	vocab := make([]string, 2000)
	defer { for w in vocab do delete(w); delete(vocab) }
	for i in 0 ..< len(vocab) do vocab[i] = make_word(i)
	c := build_corpus(n, vocab, 0x5EED_0002)
	defer corpus_destroy(&c)
	coord := ing.ingest_init(.Pharos_Unicode_V3)
	defer ing.ingest_destroy(coord)
	_, _ = ing.ingest_apply_mutations(coord, c.muts)
	_ = ing.publish_cohort_ebr(coord)
	view, _ := ing.acquire_reader_cohort(coord, .Latest_Coherent)
	opts := br.Bridge_Build_Options{graph = &view.graph, partitions = c.parts, verify = .Strict_Equal, ungraphed = .Deny_Fail_Closed}
	base, _, _ := br.bridge_build_checked(&coord.sources, c.acls, view.meta.cohort_id, opts)
	ti := br.tiered_init(base, 10, 0.25, view.meta.permission_epoch)
	defer br.tiered_destroy(ti)

	rng := Lcg{s = 0xDE17A}
	edited := make([dynamic]sub.Source_Id)
	defer delete(edited)
	bodies := make([dynamic]string)
	defer { for b in bodies do delete(b); delete(bodies) }
	next_doc := 0
	for batch in ([3]int{1, 12, 100}) {
		edits := make([]ing.Source_Mutation, batch)
		defer delete(edits)
		changed := make([]sub.Source_Id, batch)
		defer delete(changed)
		for j in 0 ..< batch {
			idx := (next_doc * 37 + 11) % n
			next_doc += 1
			body := make_body(&rng, vocab, 2048)
			append(&bodies, body)
			edits[j] = ing.Source_Mutation{part_id = u32(idx + 1), source_id = sub.Source_Id(idx + 1), raw_bytes = transmute([]u8)body, domain = .Narrative, acl_mask = c.acls[idx].acl_mask}
			changed[j] = sub.Source_Id(idx + 1)
			append(&edited, sub.Source_Id(idx + 1))
		}
		ing.release_reader_cohort(view)
		_, _ = ing.ingest_apply_mutations(coord, edits)
		_ = ing.publish_cohort_ebr(coord)
		view, _ = ing.acquire_reader_cohort(coord, .Latest_Coherent)
		opts.graph = &view.graph

		t := time.now()
		res, _ := br.tiered_apply_edits(ti, &coord.sources, c.acls, changed, view, opts)
		delta_ms := ms(time.since(t))
		t = time.now()
		full, _, ferr := br.bridge_build_checked(&coord.sources, c.acls, view.meta.cohort_id, opts)
		full_ms := ms(time.since(t))
		if ferr != .None do os.exit(1)
		fws := br.bridge_workspace_init(len(full.docs), 10)

		// Ranking drift: random queries and queries targeted at edited bodies.
		exact, overlap_sum, queries := 0, 0.0, 0
		texact, toverlap_sum, tqueries := 0, 0.0, 0
		tier_q := make([dynamic]f64, 0, 300)
		full_q := make([dynamic]f64, 0, 300)
		for qi in 0 ..< 300 {
			q: string
			targeted := qi >= 200
			if targeted {
				words := strings.fields(bodies[len(bodies) - 1 - (qi % batch)])
				q = strings.concatenate({words[(qi * 3) % len(words)], " ", words[(qi * 5 + 1) % len(words)]})
				delete(words)
			} else {
				q = strings.concatenate({vocab[(qi * 41) % len(vocab)], " ", vocab[(qi * 13 + 9) % len(vocab)]})
			}
			defer delete(q)
			t = time.now()
			th := br.tiered_query(ti, &coord.sources, view, q, 0xFF, 10, .Require_Current)
			append(&tier_q, ms(time.since(t)))
			t = time.now()
			fh := br.bridge_query(&full, &fws, &coord.sources, view, q, 0xFF, 10, .Require_Current)
			append(&full_q, ms(time.since(t)))
			same := len(th) == len(fh)
			inter := 0
			for a, i in th {
				if i >= len(fh) || fh[i].source_id != a.source_id do same = false
				for b in fh do if b.source_id == a.source_id { inter += 1; break }
			}
			ov := f64(inter) / f64(max(1, max(len(th), len(fh))))
			if targeted {
				tqueries += 1; toverlap_sum += ov
				if same do texact += 1
			} else {
				queries += 1; overlap_sum += ov
				if same do exact += 1
			}
		}
		fmt.printf("n=%d batch=%d delta_sources=%d result=%v delta_apply_ms=%.2f full_rebuild_ms=%.2f\n", n, batch, len(edited), res, delta_ms, full_ms)
		fmt.printf("  random   queries=%d exact_top10=%d (%.1f%%) mean_overlap@10=%.3f\n", queries, exact, 100 * f64(exact) / f64(queries), overlap_sum / f64(queries))
		fmt.printf("  targeted queries=%d exact_top10=%d (%.1f%%) mean_overlap@10=%.3f\n", tqueries, texact, 100 * f64(texact) / f64(tqueries), toverlap_sum / f64(tqueries))
		fmt.printf("  query_ms tiered p50=%.3f p95=%.3f | full p50=%.3f p95=%.3f\n", pct(tier_q[:], 0.5), pct(tier_q[:], 0.95), pct(full_q[:], 0.5), pct(full_q[:], 0.95))
		delete(tier_q)
		delete(full_q)
		br.bridge_workspace_destroy(&fws)
		br.bridge_index_destroy(&full)
	}
	ing.release_reader_cohort(view)
}

main :: proc() {
	if len(os.args) > 2 && os.args[1] == "delta" {
		run_delta(parse_n(os.args[2]))
		return
	}
	if len(os.args) < 2 {
		fmt.println("usage: syve-bridge-bench <docs> | round-trip | persist <docs> | spans <docs>")
		os.exit(2)
	}
	if os.args[1] == "round-trip" {
		run_round_trip()
		return
	}
	if os.args[1] == "persist" && len(os.args) > 2 {
		run_persist(parse_n(os.args[2]))
		return
	}
	if os.args[1] == "spans" && len(os.args) > 2 {
		run_spans(parse_n(os.args[2]))
		return
	}
	n := 0
	for ch in os.args[1] {
		if ch < '0' || ch > '9' {
			fmt.println("docs must be a decimal integer")
			os.exit(2)
		}
		n = n * 10 + int(ch - '0')
	}
	run_scale(n)
}
