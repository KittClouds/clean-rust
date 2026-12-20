package syve_forge_bench

// Gate F2 & F3 Benchmark Runner for Orraea-Odin/syve-forge.
// Modes:
//   syve-forge-bench.exe f2_one <corpus:bridge|mixed> <arm:B0|B1|B2|B3_P1|B3_P2|B3_P4|B3_P8|B4_P8> <n>
//   syve-forge-bench.exe f2_sweep <corpus:bridge|mixed> <n>
//   syve-forge-bench.exe f3 <n>

import "core:fmt"
import "core:math"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:sys/windows"
import "core:time"

import fg "../src"
import sy "../../syve/src"
import sw "../../syve-weave/src"
import br "../../syve-bridge/src"
import sub "../../pharos-substrate/src"

WEIGHTS :: [sy.MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}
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

build_bridge_corpus :: proc(n: int) -> (docs: []sw.Weave_Doc_Input, owned: [dynamic]string, total_bytes: u64) {
	vocab := make([]string, 2000)
	defer { for w in vocab do delete(w); delete(vocab) }
	for i in 0 ..< len(vocab) do vocab[i] = make_word(i)

	docs = make([]sw.Weave_Doc_Input, n)
	owned = make([dynamic]string, 0, n)
	rng := Lcg{s = 0x5EED_0002}
	for i in 0 ..< n {
		size := 1024 + int(lcg_next(&rng) % 3073)
		txt := make_body(&rng, vocab, size)
		append(&owned, txt)
		total_bytes += u64(len(txt))
		acl: u64 = 0x01 if lcg_next(&rng) % 4 == 0 else 0xFF
		var_fields: [sy.MAX_FIELDS]string
		var_fields[sy.MAX_FIELDS - 1] = txt
		docs[i] = sw.Weave_Doc_Input{
			ext_doc_id = u32(i),
			acl_mask   = acl,
			fields     = var_fields,
		}
	}
	return
}

// Realistic high-vocab mixed prose/code/compound corpus (~50K+ unique literals + compounds + stems at scale).
build_mixed_highvocab_corpus :: proc(n: int) -> (docs: []sw.Weave_Doc_Input, owned: [dynamic]string, total_bytes: u64) {
	base_words := [?]string{
		"cache", "caches", "cached", "caching", "verify", "verifies", "verified", "verifying",
		"parse", "parses", "parsed", "parsing", "index", "indexes", "indexed", "indexing",
		"graph", "node", "nodes", "edge", "edges", "route", "routing", "routed",
		"slab", "posting", "block", "shard", "merge", "stream", "epoch", "atomic",
	}
	docs = make([]sw.Weave_Doc_Input, n)
	owned = make([dynamic]string, 0, n * 4)
	rng := Lcg{s = 0xCAFE_5001}
	for i in 0 ..< n {
		uid_a := i % 15000
		uid_b := (i * 7 + 31) % 20000
		s0 := fmt.aprintf("FastBoundaryEngine_%d CacheLayer_%d", uid_a, i % 4000)
		s1 := fmt.aprintf("fn handle_shard_%d mesh_relay_%d", uid_b, uid_a)
		s2 := fmt.aprintf("crates/mod_%d/src/sub_%d.rs", i % 500, uid_a % 100)
		sb := strings.builder_make(512)
		for _ in 0 ..< 95 {
			r := lcg_next(&rng)
			if r % 6 == 0 {
				fmt.sbprintf(&sb, "FastBoundaryEngine_%d ", int(r % 18000))
			} else if r % 11 == 0 {
				fmt.sbprintf(&sb, "vcs-%02d-node-%d ", int(r % 50), int(r % 12000))
			} else {
				strings.write_string(&sb, base_words[int(r) % len(base_words)])
				strings.write_byte(&sb, ' ')
			}
		}
		s3 := strings.to_string(sb)
		append(&owned, s0); append(&owned, s1); append(&owned, s2); append(&owned, s3)
		total_bytes += u64(len(s0) + len(s1) + len(s2) + len(s3))
		acls := [4]u64{0x01, 0x02, 0x04, 0xFF}
		docs[i] = sw.Weave_Doc_Input{
			ext_doc_id = u32(i),
			acl_mask   = acls[int(lcg_next(&rng)) % 4],
			fields     = [sy.MAX_FIELDS]string{s0, s1, s2, s3},
		}
	}
	return
}

pct :: proc(xs: []f64, p: f64) -> f64 {
	if len(xs) == 0 do return 0
	s := slice.clone(xs)
	defer delete(s)
	slice.sort(s)
	idx := int(math.ceil(p * f64(len(s)))) - 1
	return s[max(0, min(idx, len(s) - 1))]
}

peak_ws_bytes :: proc() -> u64 {
	pmc: windows.PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(windows.PROCESS_MEMORY_COUNTERS)
	if !windows.GetProcessMemoryInfo(windows.GetCurrentProcess(), &pmc, pmc.cb) do return 0
	return u64(pmc.PeakWorkingSetSize)
}

run_arm_once :: proc(arm: string, docs: []sw.Weave_Doc_Input) -> (ms_dur: f64, n_terms: u32, n_blocks: u32, arena_bytes: u64, stats: fg.Forge_Stats) {
	t0 := time.now()
	switch arm {
	case "B0":
		wi := sw.weave_build_index(docs, WEIGHTS, .ZF_BXQ_Plus)
		ms_dur = time.duration_milliseconds(time.since(t0))
		n_terms = u32(len(wi.core.terms))
		n_blocks = u32(len(wi.core.blocks))
		arena_bytes = u64(len(wi.core.arena))
		sw.weave_index_destroy(&wi)
	case "B1":
		fi, st := fg.b1_build_index(docs, WEIGHTS, .ZF_BXQ_Plus)
		ms_dur = time.duration_milliseconds(time.since(t0))
		stats = st
		n_terms = u32(len(fi.wi.core.terms))
		n_blocks = u32(len(fi.wi.core.blocks))
		arena_bytes = u64(len(fi.wi.core.arena))
		fg.forge_index_destroy(&fi)
	case "B2":
		fi, st := fg.b2_build_index(docs, WEIGHTS, .ZF_BXQ_Plus)
		ms_dur = time.duration_milliseconds(time.since(t0))
		stats = st
		n_terms = u32(len(fi.wi.core.terms))
		n_blocks = u32(len(fi.wi.core.blocks))
		arena_bytes = u64(len(fi.wi.core.arena))
		fg.forge_index_destroy(&fi)
	case "B3_P1", "B3_P2", "B3_P4", "B3_P8":
		p := 1
		if arm == "B3_P2" do p = 2
		else if arm == "B3_P4" do p = 4
		else if arm == "B3_P8" do p = 8
		fi, st := fg.b3_build_index(docs, WEIGHTS, .ZF_BXQ_Plus, p)
		ms_dur = time.duration_milliseconds(time.since(t0))
		stats = st
		n_terms = u32(len(fi.wi.core.terms))
		n_blocks = u32(len(fi.wi.core.blocks))
		arena_bytes = u64(len(fi.wi.core.arena))
		fg.forge_index_destroy(&fi)
	case "B4_P8":
		fi, st := fg.b4_build_index(docs, WEIGHTS, .ZF_BXQ_Plus, 8)
		ms_dur = time.duration_milliseconds(time.since(t0))
		stats = st
		n_terms = u32(len(fi.wi.core.terms))
		n_blocks = u32(len(fi.wi.core.blocks))
		arena_bytes = u64(len(fi.wi.core.arena))
		fg.forge_index_destroy(&fi)
	}
	return
}

run_f2_one :: proc(corpus_kind, arm: string, n: int) {
	docs: []sw.Weave_Doc_Input
	owned: [dynamic]string
	raw_bytes: u64
	if corpus_kind == "mixed" {
		docs, owned, raw_bytes = build_mixed_highvocab_corpus(n)
	} else {
		docs, owned, raw_bytes = build_bridge_corpus(n)
	}
	defer { for s in owned do delete(s); delete(owned); delete(docs) }

	// Measure peak live bytes via Tracking_Allocator in this isolated process
	orig := context.allocator
	trk: mem.Tracking_Allocator
	mem.tracking_allocator_init(&trk, orig)
	defer mem.tracking_allocator_destroy(&trk)

	context.allocator = mem.tracking_allocator(&trk)
	ms_dur, n_terms, n_blocks, arena_b, st := run_arm_once(arm, docs)
	context.allocator = orig

	ws_b := peak_ws_bytes()
	fmt.printf("{{\"corpus\":\"%s\",\"arm\":\"%s\",\"n\":%d,\"raw_bytes\":%d,\"ms\":%.3f,\"peak_live_bytes\":%d,\"peak_ws_bytes\":%d,\"alloc_count\":%d,\"leaks\":%d,\"terms\":%d,\"blocks\":%d,\"arena_bytes\":%d,\"t_presort_ms\":%.3f,\"t_shard_lex_ms\":%.3f,\"t_vocab_merge_ms\":%.3f,\"t_stem_merge_ms\":%.3f,\"t_slab_pack_ms\":%.3f,\"t_finalize_ms\":%.3f}}\n",
		corpus_kind, arm, n, raw_bytes, ms_dur,
		trk.peak_memory_allocated, ws_b, trk.total_allocation_count, trk.current_memory_allocated,
		n_terms, n_blocks, arena_b,
		st.t_presort_ms, st.t_shard_lex_ms, st.t_vocab_merge_ms, st.t_stem_merge_ms, st.t_slab_pack_ms, st.t_finalize_ms)
}

run_f2_sweep :: proc(corpus_kind: string, n: int) {
	docs: []sw.Weave_Doc_Input
	owned: [dynamic]string
	raw_bytes: u64
	if corpus_kind == "mixed" {
		docs, owned, raw_bytes = build_mixed_highvocab_corpus(n)
	} else {
		docs, owned, raw_bytes = build_bridge_corpus(n)
	}
	defer { for s in owned do delete(s); delete(owned); delete(docs) }

	arms_full := [7]string{"B0", "B1", "B2", "B3_P1", "B3_P4", "B3_P8", "B4_P8"}
	arms_100k := [5]string{"B2", "B3_P1", "B3_P4", "B3_P8", "B4_P8"}
	arms := arms_100k[:] if n >= 100000 else arms_full[:]
	na := len(arms)

	samples := make([][]f64, na)
	defer { for s in samples do delete(s); delete(samples) }
	for ai in 0 ..< na do samples[ai] = make([]f64, REPS)

	// Warmup first fast arm once to warm allocator pages
	_, _, _, _, _ = run_arm_once(arms[na - 1], docs)

	for rep in 0 ..< REPS {
		for step in 0 ..< na {
			ai := (step + rep) % na
			dur, _, _, _, _ := run_arm_once(arms[ai], docs)
			samples[ai][rep] = dur
		}
	}

	b0_p50 := pct(samples[0], 0.50) if arms[0] == "B0" else 0.0
	fmt.printf("{{\"corpus\":\"%s\",\"n\":%d,\"raw_bytes\":%d,\"reps\":%d,\"results\":[", corpus_kind, n, raw_bytes, REPS)
	for ai in 0 ..< na {
		p50 := pct(samples[ai], 0.50)
		p95 := pct(samples[ai], 0.95)
		spd := b0_p50 / p50 if (b0_p50 > 0 && p50 > 0) else 0.0
		comma := "," if ai < na - 1 else ""
		fmt.printf("{{\"arm\":\"%s\",\"p50_ms\":%.3f,\"p95_ms\":%.3f,\"speedup_vs_b0\":%.2f}}%s", arms[ai], p50, p95, spd, comma)
	}
	fmt.print("]}\n")
}

run_f3 :: proc(n: int) {
	docs, owned, raw_bytes := build_bridge_corpus(n)
	defer { for s in owned do delete(s); delete(owned); delete(docs) }

	b0_weave := sw.weave_build_index(docs, WEIGHTS, .ZF_BXQ_Plus)
	// Build minimal valid Bridge_Index wrapper for SYVF01 comparison
	bdocs := make([]br.Bridge_Doc, n)
	defer delete(bdocs)
	for d, i in docs do bdocs[i] = br.Bridge_Doc{source_id = sub.Source_Id(i + 1), rev_id = sub.Rev_Id(i + 1), acl_mask = d.acl_mask, byte_len = u32(len(d.fields[3]))}
	b0_bridge := br.Bridge_Index{weave = b0_weave, docs = bdocs, built = true}
	defer sw.weave_index_destroy(&b0_bridge.weave)

	stamp := br.SYVF_Stamp{vault_epoch = 1, generation_id = 1}
	bopts := br.Bridge_Build_Options{}
	bstats := br.Bridge_Build_Stats{}

	b4_fi, _ := fg.b4_build_index(docs, WEIGHTS, .ZF_BXQ_Plus, 8)
	defer fg.forge_index_destroy(&b4_fi)

	p1 := fmt.tprintf("C:\\syve-forge-target\\bench_f3_v1_%d.syvf", n)
	p2 := fmt.tprintf("C:\\syve-forge-target\\bench_f3_v2_%d.syvf", n)
	defer { os.remove(p1); os.remove(p2); free_all(context.temp_allocator) }

	s1_ms := make([]f64, REPS); defer delete(s1_ms)
	s2_ms := make([]f64, REPS); defer delete(s2_ms)
	o1_ms := make([]f64, REPS); defer delete(o1_ms)
	o2_ms := make([]f64, REPS); defer delete(o2_ms)
	v1_bytes, v2_bytes: u64

	for rep in 0 ..< REPS {
		for k in 0 ..< 2 {
			v1_first := (k == 0) == (rep % 2 == 0)
			if v1_first {
				t0 := time.now()
				bytes := br.bridge_to_syvf_bytes(&b0_bridge, stamp, bopts, bstats)
				v1_bytes = u64(len(bytes))
				_ = br.syvf_write_atomic(p1, bytes)
				delete(bytes)
				s1_ms[rep] = time.duration_milliseconds(time.since(t0))
			} else {
				t0 := time.now()
				bytes := fg.syvf02_encode(&b4_fi, 8)
				v2_bytes = u64(len(bytes))
				_ = fg.syvf02_write_atomic(p2, bytes)
				delete(bytes)
				s2_ms[rep] = time.duration_milliseconds(time.since(t0))
			}
		}
	}

	for rep in 0 ..< REPS {
		for k in 0 ..< 2 {
			v1_first := (k == 0) == (rep % 2 == 0)
			if v1_first {
				t0 := time.now()
				buf, rerr := br.syvf_read_aligned(p1)
				if rerr != .None { fmt.eprintf("syvf01 read err=%v\n", rerr); os.exit(1) }
				bi_re, _, _, cerr := br.bridge_from_syvf_checked(buf)
				if cerr != .None { mem.free_bytes(buf); fmt.eprintf("syvf01 check err=%v\n", cerr); os.exit(1) }
				o1_ms[rep] = time.duration_milliseconds(time.since(t0))
				br.bridge_index_destroy(&bi_re)
			} else {
				t0 := time.now()
				fi_re, cerr := fg.syvf02_open(p2, 8)
				if cerr != .None { fmt.eprintf("syvf02 open err=%v\n", cerr); os.exit(1) }
				o2_ms[rep] = time.duration_milliseconds(time.since(t0))
				fg.forge_index_destroy(&fi_re)
			}
		}
	}

	// Open both for warm query non-regression test across 200 mixed queries (5 rotated reps)
	b_buf, _ := br.syvf_read_aligned(p1)
	b_re, _, _, _ := br.bridge_from_syvf_checked(b_buf)
	defer br.bridge_index_destroy(&b_re)

	f_re, _ := fg.syvf02_open(p2, 8)
	defer fg.forge_index_destroy(&f_re)

	queries := make([dynamic]string, 0, 200)
	defer { for q in queries do delete(q); delete(queries) }
	rng := Lcg{s = 0x9999_1111}
	for qi in 0 ..< 200 {
		w1 := make_word(int(lcg_next(&rng) % 676))
		w2 := make_word(int(lcg_next(&rng) % 676))
		w3 := make_word(int(lcg_next(&rng) % 676))
		append(&queries, fmt.aprintf("%s %s %s", w1, w2, w3))
		delete(w1); delete(w2); delete(w3)
		_ = qi
	}

	ws := sw.weave_workspace_init(u32(n))
	defer sw.weave_workspace_destroy(&ws)
	out1 := make([dynamic]sy.Scored_Hit, 0, 20); defer delete(out1)
	out2 := make([dynamic]sy.Scored_Hit, 0, 20); defer delete(out2)

	// Verify 100% bit-exact parity once + warmup
	for q in queries {
		sw.weave_search_text(&b_re.weave, &ws, q, 0xFF, 10, .ZF_BXQ_Plus, sw.COV_RIDF_LIN, .Group_Adaptive, &out1)
		fg.forge_search_text(&f_re, &ws, q, 0xFF, 10, .ZF_BXQ_Plus, sw.COV_RIDF_LIN, .Group_Adaptive, &out2)
		if len(out1) != len(out2) { fmt.eprintf("F3 parity len mismatch\n"); os.exit(1) }
		for i in 0 ..< len(out1) {
			if out1[i].doc_id != out2[i].doc_id || transmute(u32)out1[i].score != transmute(u32)out2[i].score {
				fmt.eprintf("F3 parity bit mismatch q=%s\n", q); os.exit(1)
			}
		}
	}

	QREPS :: 9
	q1_ms := make([]f64, QREPS); defer delete(q1_ms)
	q2_ms := make([]f64, QREPS); defer delete(q2_ms)
	for rep in 0 ..< QREPS {
		for k in 0 ..< 2 {
			v1_first := (k == 0) == (rep % 2 == 0)
			if v1_first {
				t0 := time.now()
				for q in queries do sw.weave_search_text(&b_re.weave, &ws, q, 0xFF, 10, .ZF_BXQ_Plus, sw.COV_RIDF_LIN, .Group_Adaptive, &out1)
				q1_ms[rep] = time.duration_milliseconds(time.since(t0))
			} else {
				t0 := time.now()
				for q in queries do fg.forge_search_text(&f_re, &ws, q, 0xFF, 10, .ZF_BXQ_Plus, sw.COV_RIDF_LIN, .Group_Adaptive, &out2)
				q2_ms[rep] = time.duration_milliseconds(time.since(t0))
			}
		}
	}

	fmt.printf("{{\"n\":%d,\"raw_bytes\":%d,\"syvf01_bytes\":%d,\"syvf02_bytes\":%d,\"syvf01_save_p50_ms\":%.3f,\"syvf02_save_p50_ms\":%.3f,\"syvf01_open_p50_ms\":%.3f,\"syvf01_open_p95_ms\":%.3f,\"syvf02_open_p50_ms\":%.3f,\"syvf02_open_p95_ms\":%.3f,\"open_speedup\":%.2f,\"q200_syvf01_p50_ms\":%.3f,\"q200_syvf02_p50_ms\":%.3f,\"query_ratio\":%.3f}}\n",
		n, raw_bytes, v1_bytes, v2_bytes,
		pct(s1_ms, 0.50), pct(s2_ms, 0.50),
		pct(o1_ms, 0.50), pct(o1_ms, 0.95),
		pct(o2_ms, 0.50), pct(o2_ms, 0.95),
		pct(o1_ms, 0.50) / max(0.001, pct(o2_ms, 0.50)),
		pct(q1_ms, 0.50), pct(q2_ms, 0.50),
		pct(q2_ms, 0.50) / max(0.001, pct(q1_ms, 0.50)))
}

main :: proc() {
	if len(os.args) < 2 {
		fmt.eprint("usage: f2_one <corpus> <arm> <n> | f2_sweep <corpus> <n> | f3 <n>\n")
		os.exit(1)
	}
	mode := os.args[1]
	switch mode {
	case "f2_one":
		c := os.args[2]
		arm := os.args[3]
		n, _ := strconv.parse_int(os.args[4])
		run_f2_one(c, arm, n)
	case "f2_sweep":
		c := os.args[2]
		n, _ := strconv.parse_int(os.args[3])
		run_f2_sweep(c, n)
	case "f3":
		n, _ := strconv.parse_int(os.args[2])
		run_f3(n)
	case:
		fmt.eprintf("unknown mode: %s\n", mode)
		os.exit(1)
	}
}
