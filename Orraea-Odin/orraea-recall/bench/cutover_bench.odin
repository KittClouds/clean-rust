package orraea_recall_cutover_bench

// Phase 1 Cutover Benchmark (orraea-recall a002 vs a001):
//   - 50K SYVF02 verified open (5 reps)
//   - 1-doc delta sync latency (5 reps: syve-forge vs syve-weave fallback)
//   - 1,000 warm queries (5 rotated reps, verifying 0 warm allocations)

import "core:fmt"
import "core:math"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"

import rc "../src"
import om "../../orraea-memory/src"
import fg "../../syve-forge/src"
import sy "../../syve/src"
import sw "../../syve-weave/src"

REPS :: 5

pct :: proc(xs: []f64, p: f64) -> f64 {
	if len(xs) == 0 do return 0
	s := slice.clone(xs)
	defer delete(s)
	slice.sort(s)
	idx := int(math.ceil(p * f64(len(s)))) - 1
	return s[max(0, min(idx, len(s) - 1))]
}

main :: proc() {
	// 1. 50K SYVF02 verified open (5 reps)
	n50k := 50000
	w_inputs := make([]sw.Weave_Doc_Input, n50k)
	texts := make([]string, n50k)
	defer { for s in texts do delete(s); delete(texts); delete(w_inputs) }
	for i in 0 ..< n50k {
		texts[i] = fmt.aprintf("turbine rotor calibration epoch_%d boundary engine slab_%d shard_%d", i % 500, i % 97, i % 31)
		w_inputs[i] = sw.Weave_Doc_Input{
			ext_doc_id = u32(i + 1),
			acl_mask   = rc.ACL_BIT_SHARED if i % 4 != 0 else rc.ACL_BIT_SEALED,
			fields     = [sy.MAX_FIELDS]string{"doc", "", "recall", texts[i]},
		}
	}
	fi50, _ := fg.b4_build_index(w_inputs, [sy.MAX_FIELDS]f32{2.0, 1.5, 2.0, 1.0}, .ZF_BXQ_Plus, 8)
	p50k := "C:\\orraea-recall-target\\cutover_50k.syvf"
	defer os.remove(p50k)
	assert(fg.syvf02_save(&fi50, p50k, 8), "save 50K syvf02")
	fg.forge_index_destroy(&fi50)

	open50_ms := make([]f64, REPS); defer delete(open50_ms)
	for rep in 0 ..< REPS {
		t0 := time.now()
		fi_re, err := fg.syvf02_open(p50k, 8)
		assert(err == .None, "open 50K syvf02")
		open50_ms[rep] = time.duration_milliseconds(time.since(t0))
		fg.forge_index_destroy(&fi_re)
	}

	// 2. 1-doc delta sync + 1,000 warm queries on 1K-doc vault (a002 syve-forge vs a001 syve-weave)
	n1k := 1000
	docs := make([]rc.Lexical_Doc_Input, n1k)
	dtexts := make([]string, n1k)
	lids := make([]string, n1k)
	defer {
		for s in dtexts do delete(s)
		for l in lids do delete(l)
		delete(dtexts); delete(lids); delete(docs)
	}
	for i in 0 ..< n1k {
		lids[i] = fmt.aprintf("doc_%04d", i)
		dtexts[i] = fmt.aprintf("deterministic syve forge cache boundary shard_%d token_%d", i % 64, i % 17)
		docs[i] = rc.Lexical_Doc_Input{
			ext_doc_id = u32(i + 1),
			key        = om.Record_Key{domain_id = "d", local_id = lids[i]},
			revision_id = "r1",
			is_current = true,
			title      = "note",
			body_text  = dtexts[i],
			acl_u64    = rc.ACL_BIT_SHARED,
		}
	}

	ad_w := rc.syve_weave_adapter_create("bench-weave")
	defer rc.syve_weave_adapter_destroy(ad_w)
	ad_f := rc.syve_forge_adapter_create("bench-forge", 0)
	defer rc.syve_forge_adapter_destroy(ad_f)

	_ = rc.syve_adapter_apply_delta(ad_w, docs, nil)
	_ = rc.syve_forge_adapter_apply_delta(ad_f, docs, nil)

	delta_w_ms := make([]f64, REPS); defer delete(delta_w_ms)
	delta_f_ms := make([]f64, REPS); defer delete(delta_f_ms)
	for rep in 0 ..< REPS {
		up := rc.Lexical_Doc_Input{
			ext_doc_id  = 1,
			key         = om.Record_Key{domain_id = "d", local_id = lids[0]},
			revision_id = "r2",
			is_current  = true,
			title       = "note",
			body_text   = fmt.tprintf("titanium rotor delta update %d", rep),
			acl_u64     = rc.ACL_BIT_SHARED,
		}
		ups := [1]rc.Lexical_Doc_Input{up}
		dels := [1]u64{1}

		t0 := time.now()
		_ = rc.syve_adapter_apply_delta(ad_w, ups[:], dels[:])
		delta_w_ms[rep] = time.duration_milliseconds(time.since(t0))

		t1 := time.now()
		_ = rc.syve_forge_adapter_apply_delta(ad_f, ups[:], dels[:])
		delta_f_ms[rep] = time.duration_milliseconds(time.since(t1))
	}

	ws := rc.workspace_init(n1k)
	defer rc.workspace_destroy(&ws)
	out := make([dynamic]rc.Lexical_Hit, 0, 64); defer delete(out)
	qs := [10]string{"deterministic", "syve", "forge", "cache", "boundary", "shard_3", "token_5", "titanium rotor", "note", "cache boundary"}

	// Warmup + verify 0 warm allocs on 1000 queries
	for q in qs {
		_ = rc.syve_forge_adapter_query(ad_f, &ws, rc.Lexical_Query{query_text = q, acl_u64 = rc.ACL_BIT_SHARED, limit = 10}, nil, &out)
		_ = rc.syve_adapter_query(ad_w, &ws, rc.Lexical_Query{query_text = q, acl_u64 = rc.ACL_BIT_SHARED, limit = 10}, nil, &out)
	}

	orig := context.allocator
	trk: mem.Tracking_Allocator
	mem.tracking_allocator_init(&trk, orig)
	defer mem.tracking_allocator_destroy(&trk)
	context.allocator = mem.tracking_allocator(&trk)
	for _ in 0 ..< 100 {
		for q in qs do _ = rc.syve_forge_adapter_query(ad_f, &ws, rc.Lexical_Query{query_text = q, acl_u64 = rc.ACL_BIT_SHARED, limit = 10}, nil, &out)
	}
	context.allocator = orig
	warm_allocs := trk.total_allocation_count

	q1k_w_ms := make([]f64, REPS); defer delete(q1k_w_ms)
	q1k_f_ms := make([]f64, REPS); defer delete(q1k_f_ms)
	for rep in 0 ..< REPS {
		for k in 0 ..< 2 {
			w_first := (k == 0) == (rep % 2 == 0)
			if w_first {
				t0 := time.now()
				for _ in 0 ..< 100 do for q in qs do _ = rc.syve_adapter_query(ad_w, &ws, rc.Lexical_Query{query_text = q, acl_u64 = rc.ACL_BIT_SHARED, limit = 10}, nil, &out)
				q1k_w_ms[rep] = time.duration_milliseconds(time.since(t0))
			} else {
				t0 := time.now()
				for _ in 0 ..< 100 do for q in qs do _ = rc.syve_forge_adapter_query(ad_f, &ws, rc.Lexical_Query{query_text = q, acl_u64 = rc.ACL_BIT_SHARED, limit = 10}, nil, &out)
				q1k_f_ms[rep] = time.duration_milliseconds(time.since(t0))
			}
		}
	}

	fmt.printf("{{\"syvf02_50k_open_p50_ms\":%.3f,\"syvf02_50k_open_p95_ms\":%.3f,\"delta_1doc_weave_p50_ms\":%.3f,\"delta_1doc_forge_p50_ms\":%.3f,\"q1000_weave_p50_ms\":%.3f,\"q1000_forge_p50_ms\":%.3f,\"warm_allocs\":%d}}\n",
		pct(open50_ms, 0.50), pct(open50_ms, 0.95),
		pct(delta_w_ms, 0.50), pct(delta_f_ms, 0.50),
		pct(q1k_w_ms, 0.50), pct(q1k_f_ms, 0.50),
		warm_allocs)
}
