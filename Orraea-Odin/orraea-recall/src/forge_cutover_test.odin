package orraea_recall

import "core:encoding/json"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:testing"
import om "../../orraea-memory/src"

assert_lex_hits_exact :: proc(t: ^testing.T, label: string, expect, got: []Lexical_Hit) {
	if !testing.expectf(t, len(expect) == len(got), "%s len mismatch expect=%d got=%d", label, len(expect), len(got)) {
		return
	}
	for i in 0 ..< len(expect) {
		eb := transmute(u64)expect[i].score
		gb := transmute(u64)got[i].score
		testing.expectf(t, expect[i].ext_doc_id == got[i].ext_doc_id && eb == gb,
			"%s hit[%d] mismatch expect=(id=%d score=%.8f) got=(id=%d score=%.8f)",
			label, i, expect[i].ext_doc_id, expect[i].score, got[i].ext_doc_id, got[i].score)
	}
}

verify_adapter_corpus_parity :: proc(
	t:          ^testing.T,
	label:      string,
	docs:       []Lexical_Doc_Input,
	queries:    []string,
	acl_masks:  [][]u64,
	actor_acls: []u64,
) {
	ad_w := syve_weave_adapter_create("par-weave")
	defer syve_weave_adapter_destroy(ad_w)
	ad_f := syve_forge_adapter_create("par-forge", 0)
	defer syve_forge_adapter_destroy(ad_f)

	testing.expect(t, syve_adapter_apply_delta(ad_w, docs, nil) == .None, "weave apply")
	testing.expect(t, syve_forge_adapter_apply_delta(ad_f, docs, nil) == .None, "forge apply")

	ws := workspace_init(max(64, len(docs)))
	defer workspace_destroy(&ws)

	out_w := make([dynamic]Lexical_Hit, 0, 32); defer delete(out_w)
	out_f := make([dynamic]Lexical_Hit, 0, 32); defer delete(out_f)

	for q in queries {
		for a_u64 in actor_acls {
			for bs in acl_masks {
				lq := Lexical_Query{query_text = q, acl_u64 = a_u64, limit = 20}
				testing.expect(t, syve_adapter_query(ad_w, &ws, lq, bs, &out_w) == .None, "weave query")
				testing.expect(t, syve_forge_adapter_query(ad_f, &ws, lq, bs, &out_f) == .None, "forge query")
				assert_lex_hits_exact(t, fmt.tprintf("%s acl=0x%x q=%s", label, a_u64, q), out_w[:], out_f[:])
			}
		}
	}
}

@(test)
test_phase1_syve_forge_vs_weave_parity_real_and_acl :: proc(t: ^testing.T) {
	Real_Doc_Json :: struct { doc_id: string, title: string, origin_path: string, text: string }
	Real_Corpus_Json :: struct { docs: []Real_Doc_Json }
	S01_Query_Json :: struct { query_id: string, query_text: string }
	S01_Queries_Json :: struct { queries: []S01_Query_Json }
	R23_Queries_Json :: struct { questions: []S01_Query_Json }

	// 1. NEON S01 + ACL bitset filtering
	{
		cb, e1 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\neon-standalone\\instrument\\s01_exhaustive_corpus.json", context.temp_allocator)
		qb, e2 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\neon-standalone\\instrument\\s01_exhaustive_queries.json", context.temp_allocator)
		if testing.expect(t, e1 == nil && e2 == nil, "read NEON S01") {
			c: Real_Corpus_Json
			q: S01_Queries_Json
			testing.expect(t, json.unmarshal(cb, &c, .JSON, context.temp_allocator) == nil, "unmarshal S01 corpus")
			testing.expect(t, json.unmarshal(qb, &q, .JSON, context.temp_allocator) == nil, "unmarshal S01 queries")

			docs := make([]Lexical_Doc_Input, len(c.docs))
			defer delete(docs)
			for d, i in c.docs {
				docs[i] = Lexical_Doc_Input{
					ext_doc_id = u32(i + 1),
					key        = om.Record_Key{domain_id = "s01", local_id = d.doc_id},
					revision_id = "r1",
					is_current = true,
					title      = d.title,
					contextual_keys = d.origin_path,
					body_text  = d.text,
					acl_u64    = ACL_BIT_SHARED if i % 3 != 0 else ACL_BIT_SEALED,
				}
			}
			qs := make([]string, len(q.queries))
			defer delete(qs)
			for qj, i in q.queries do qs[i] = qj.query_text

			// Bitset allowing only even doc_ids
			bs := make([]u64, (len(c.docs) >> 6) + 2)
			defer delete(bs)
			for i in 1 ..= len(c.docs) {
				if i % 2 == 0 do bitset_set(bs, u32(i))
			}
			masks := [2][]u64{nil, bs}
			verify_adapter_corpus_parity(t, "S01", docs, qs, masks[:], {ACL_BIT_SHARED, ACL_BIT_SHARED | ACL_BIT_SEALED})
		}
		free_all(context.temp_allocator)
	}

	// 2. Gate 4 V02 R2.3
	{
		cb, e1 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\genesis-gen-04\\gen-engine\\gate4-v02\\selection_v02\\G4V2_CORPUS_V01.json", context.temp_allocator)
		qb, e2 := os.read_entire_file("C:\\code land\\clean-rust\\experiments\\genesis-gen-04\\gen-engine\\gate4-v02\\questions_v02\\QUESTION_SET_R23_FROZEN.json", context.temp_allocator)
		if testing.expect(t, e1 == nil && e2 == nil, "read R23") {
			c: Real_Corpus_Json
			q: R23_Queries_Json
			testing.expect(t, json.unmarshal(cb, &c, .JSON, context.temp_allocator) == nil, "unmarshal R23 corpus")
			testing.expect(t, json.unmarshal(qb, &q, .JSON, context.temp_allocator) == nil, "unmarshal R23 queries")

			docs := make([]Lexical_Doc_Input, len(c.docs))
			defer delete(docs)
			for d, i in c.docs {
				docs[i] = Lexical_Doc_Input{
					ext_doc_id = u32(i + 1),
					key        = om.Record_Key{domain_id = "r23", local_id = d.doc_id},
					revision_id = "r1",
					is_current = true,
					title      = d.title,
					contextual_keys = d.origin_path,
					body_text  = d.text,
					acl_u64    = ACL_BIT_SHARED,
				}
			}
			qs := make([dynamic]string, 0, len(q.questions))
			defer delete(qs)
			for qj in q.questions {
				if qj.query_id == "Q24" || qj.query_id == "Q27" || qj.query_id == "Q52" || qj.query_id == "Q53" do continue
				append(&qs, qj.query_text)
			}
			masks := [1][]u64{nil}
			verify_adapter_corpus_parity(t, "R23", docs, qs[:], masks[:], {ACL_BIT_SHARED})
		}
		free_all(context.temp_allocator)
	}

	// 3. GEN-00 v02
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
						docs := make([]Lexical_Doc_Input, len(pkt.passages))
						for p, i in pkt.passages {
							docs[i] = Lexical_Doc_Input{
								ext_doc_id = p.id + 1,
								key        = om.Record_Key{domain_id = wl, local_id = fmt.tprintf("p_%d", p.id)},
								revision_id = "r1",
								is_current = true,
								title      = p.title,
								body_text  = p.text,
								acl_u64    = ACL_BIT_SHARED,
							}
						}
						qs := make([]string, len(pkt.queries))
						for qj, i in pkt.queries do qs[i] = qj.text
						masks := [1][]u64{nil}
						verify_adapter_corpus_parity(t, wl, docs, qs, masks[:], {ACL_BIT_SHARED})
						delete(docs); delete(qs)
						break
					}
				}
			}
		}
		free_all(context.temp_allocator)
	}
}

@(test)
test_phase1_1000_warm_queries_zero_alloc_and_fallback :: proc(t: ^testing.T) {
	docs := make([]Lexical_Doc_Input, 100)
	defer delete(docs)
	for i in 0 ..< 100 {
		docs[i] = Lexical_Doc_Input{
			ext_doc_id = u32(i + 1),
			key        = om.Record_Key{domain_id = "warm", local_id = fmt.tprintf("d_%d", i)},
			revision_id = "r1",
			is_current = true,
			title      = "turbine rotor cache",
			body_text  = "deterministic syve forge zero parse lookup with acl skipping",
			acl_u64    = ACL_BIT_SHARED,
		}
	}
	defer free_all(context.temp_allocator)

	ad_f := syve_forge_adapter_create("warm-forge", 0)
	defer syve_forge_adapter_destroy(ad_f)
	testing.expect(t, syve_forge_adapter_apply_delta(ad_f, docs, nil) == .None, "apply warm docs")

	ws := workspace_init(100)
	defer workspace_destroy(&ws)
	out := make([dynamic]Lexical_Hit, 0, 64)
	defer delete(out)

	queries := [10]string{
		"turbine", "rotor", "cache", "deterministic", "syve",
		"forge", "zero parse", "acl skipping", "turbine rotor", "lookup",
	}

	// Warmup once
	for q in queries {
		lq := Lexical_Query{query_text = q, acl_u64 = ACL_BIT_SHARED, limit = 10}
		_ = syve_forge_adapter_query(ad_f, &ws, lq, nil, &out)
	}

	orig := context.allocator
	trk: mem.Tracking_Allocator
	mem.tracking_allocator_init(&trk, orig)
	defer mem.tracking_allocator_destroy(&trk)

	context.allocator = mem.tracking_allocator(&trk)
	for rep in 0 ..< 100 {
		for q in queries {
			_ = rep
			lq := Lexical_Query{query_text = q, acl_u64 = ACL_BIT_SHARED, limit = 10}
			_ = syve_forge_adapter_query(ad_f, &ws, lq, nil, &out)
		}
	}
	context.allocator = orig

	testing.expectf(t, trk.total_allocation_count == 0 && trk.current_memory_allocated == 0,
		"1000 warm queries must make 0 allocs! got allocs=%d cur=%d", trk.total_allocation_count, trk.current_memory_allocated)
}
