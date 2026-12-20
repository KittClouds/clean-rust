package looking_glass_db

import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:os"
import "core:testing"
import bj "../../bionic-jina/src"

A006_H0_META_GEMMA :: "C:/code land/clean-rust/experiments/orbital-greenfield-01/data/h0_scale_gemma300_q4.meta.json"
A006_H0_VECTORS_GEMMA :: "C:/code land/clean-rust/experiments/orbital-greenfield-01/data/h0_scale_gemma300_q4.spans.f32.bin"
A006_H0_QUERIES_GEMMA :: "C:/code land/clean-rust/experiments/orbital-greenfield-01/data/h0_scale_gemma300_q4.queries.f32.bin"
A006_H0_META_JINA :: "C:/code land/clean-rust/experiments/orbital-greenfield-01/data/h0_scale_jina_v5_nano_q4f16.meta.json"
A006_H0_VECTORS_JINA :: "C:/code land/clean-rust/experiments/orbital-greenfield-01/data/h0_scale_jina_v5_nano_q4f16.spans.f32.bin"
A006_H0_QUERIES_JINA :: "C:/code land/clean-rust/experiments/orbital-greenfield-01/data/h0_scale_jina_v5_nano_q4f16.queries.f32.bin"
A006_BIONIC_CRYSTAL :: "C:/bionic-jina-target/jina-v5-c6b-q8v.bjin01"
A006_H0_SPANS :: 5040
A006_H0_QUERIES :: 28
A006_H0_JUDGED_QUERIES :: 24
A006_H0_ABSTENTION_PROBES :: 4

A006_H0_Query_View :: struct {
	id: string,
	text: string,
	is_abstention_probe: bool,
	relevant_span_ids: json.Value,
}

A006_H0_Result :: struct {
	status: bool,
	device: string,
	spans: u32,
	queries: u32,
	judged_queries: u32,
	abstention_probes: u32,
	graph_nodes: u32,
	graph_entity_nodes: u32,
	graph_edges: u32,
	parent_links: u32,
	cross_chapter_links: u32,
	crosswalk_entries: u32,
	embedded_rows: u32,
	token_truncated_rows: u32,
	duplicate_embedding_bitwise_identical: bool,
	duplicate_embedding_max_abs_delta: f32,
	a005_queries_ok: u32,
	judged_relevant_at10: u32,
	judged_relevant_total: u32,
	a007_store: A007_H0_Store_Result,
	failure_stage: u32,
}

A006_Token_Range :: struct { start: u32, count: u32 }

a006_run_h0_dev :: proc(allocator := context.allocator, diagnostic := false, persist_a007 := false, a007_output_dir: string = A007_H0_OUTPUT_DIR) -> A006_H0_Result {
	result: A006_H0_Result
	a006_mark(diagnostic, "run:start")
	gemma_raw, gemma_err := os.read_entire_file(A006_H0_META_GEMMA, allocator)
	if gemma_err != nil { result.failure_stage = 1; return result }
	defer delete(gemma_raw, allocator)
	jina_raw, jina_err := os.read_entire_file(A006_H0_META_JINA, allocator)
	if jina_err != nil { result.failure_stage = 2; return result }
	defer delete(jina_raw, allocator)
	gemma_json, gemma_parse_err := json.parse(gemma_raw, parse_integers = true)
	if gemma_parse_err != .None { result.failure_stage = 3; return result }
	defer json.destroy_value(gemma_json)
	jina_json, jina_parse_err := json.parse(jina_raw, parse_integers = true)
	if jina_parse_err != .None { result.failure_stage = 4; return result }
	defer json.destroy_value(jina_json)
	a006_mark(diagnostic, "metadata:parsed")
	gemma_root, gemma_root_ok := gemma_json.(json.Object)
	jina_root, jina_root_ok := jina_json.(json.Object)
	if !gemma_root_ok || !jina_root_ok || !a006_meta_header_valid(gemma_root) || !a006_meta_header_valid(jina_root) {
		result.failure_stage = 5; return result
	}
	gemma_spans_v, has_gs := gemma_root["spans"]
	jina_spans_v, has_js := jina_root["spans"]
	gemma_spans_a, gs_ok := gemma_spans_v.(json.Array)
	jina_spans_a, js_ok := jina_spans_v.(json.Array)
	if !has_gs || !has_js || !gs_ok || !js_ok || len(gemma_spans_a) != A006_H0_SPANS || len(jina_spans_a) != A006_H0_SPANS {
		result.failure_stage = 6; return result
	}
	gemma_span_objects := make([]json.Object, A006_H0_SPANS, allocator)
	jina_span_objects := make([]json.Object, A006_H0_SPANS, allocator)
	defer delete(gemma_span_objects, allocator); defer delete(jina_span_objects, allocator)
	for span_value, row in gemma_spans_a { object, ok := span_value.(json.Object); if !ok { result.failure_stage = 7; return result }; gemma_span_objects[row] = object }
	for span_value, row in jina_spans_a { object, ok := span_value.(json.Object); if !ok { result.failure_stage = 7; return result }; jina_span_objects[row] = object }
	spans := make([]Graptor_H0_Span, A006_H0_SPANS, allocator)
	defer delete(spans, allocator)
	for row in 0..<A006_H0_SPANS {
		g_obj := gemma_span_objects[row]
		j_obj := jina_span_objects[row]
		g_id, id_g_ok := a006_json_string(g_obj, "span_id")
		j_id, id_j_ok := a006_json_string(j_obj, "span_id")
		g_doc, doc_g_ok := a006_json_string(g_obj, "doc_id")
		j_doc, doc_j_ok := a006_json_string(j_obj, "doc_id")
		g_text, text_g_ok := a006_json_string(g_obj, "text")
		j_text, text_j_ok := a006_json_string(j_obj, "text")
		g_heading, heading_g_ok := a006_json_string(g_obj, "heading_path")
		j_heading, heading_j_ok := a006_json_string(j_obj, "heading_path")
		g_nid, nid_g_ok := a006_json_u64(g_obj, "numeric_id")
		j_nid, nid_j_ok := a006_json_u64(j_obj, "numeric_id")
		g_parent, parent_g_ok := a006_json_nullable_u64(g_obj, "parent_numeric_id")
		j_parent, parent_j_ok := a006_json_nullable_u64(j_obj, "parent_numeric_id")
		g_start, start_g_ok := a006_json_u64(g_obj, "start_byte")
		j_start, start_j_ok := a006_json_u64(j_obj, "start_byte")
		if !id_g_ok || !id_j_ok || !doc_g_ok || !doc_j_ok || !text_g_ok || !text_j_ok || !heading_g_ok || !heading_j_ok ||
			!nid_g_ok || !nid_j_ok || !parent_g_ok || !parent_j_ok || !start_g_ok || !start_j_ok ||
			g_id != j_id || g_doc != j_doc || g_text != j_text || g_heading != j_heading || g_nid != j_nid || g_parent != j_parent || g_start != j_start {
			result.failure_stage = 8; return result
		}
		spans[row] = Graptor_H0_Span{
			span_id = j_id, doc_id = j_doc, text = j_text, start_byte = u32(j_start),
			numeric_id = j_nid, parent_numeric_id = j_parent, category = "", heading_path = j_heading,
		}
	}
	queries_v, has_q := jina_root["queries"]
	queries_a, q_ok := queries_v.(json.Array)
	if !has_q || !q_ok || len(queries_a) != A006_H0_QUERIES { result.failure_stage = 9; return result }
	queries := make([]A006_H0_Query_View, A006_H0_QUERIES, allocator)
	defer delete(queries, allocator)
	for query_value, qi in queries_a {
		q_obj, ok_obj := query_value.(json.Object)
		if !ok_obj { result.failure_stage = 10; return result }
		id, ok_id := a006_json_string(q_obj, "id")
		text, ok_text := a006_json_string(q_obj, "text")
		probe, ok_probe := a006_json_bool(q_obj, "is_abstention_probe")
		relevant, has_relevant := q_obj["relevant_span_ids"]
		if !ok_id || !ok_text || !ok_probe || !has_relevant { result.failure_stage = 11; return result }
		queries[qi] = A006_H0_Query_View{id = id, text = text, is_abstention_probe = probe, relevant_span_ids = relevant}
		if probe { result.abstention_probes += 1 } else { result.judged_queries += 1 }
	}
	a006_mark(diagnostic, "metadata:views-built")
	if result.judged_queries != A006_H0_JUDGED_QUERIES || result.abstention_probes != A006_H0_ABSTENTION_PROBES {
		result.failure_stage = 12; return result
	}
	if !a006_file_length(A006_H0_VECTORS_GEMMA, A006_H0_SPANS*SEMANTIC_DIM*4, allocator) ||
		!a006_file_length(A006_H0_QUERIES_GEMMA, A006_H0_QUERIES*SEMANTIC_DIM*4, allocator) ||
		!a006_file_length(A006_H0_VECTORS_JINA, A006_H0_SPANS*SEMANTIC_DIM*4, allocator) ||
		!a006_file_length(A006_H0_QUERIES_JINA, A006_H0_QUERIES*SEMANTIC_DIM*4, allocator) {
		result.failure_stage = 13; return result
	}
	index, index_status := graptor_build_index(spans, allocator)
	if index_status != .Ok { result.failure_stage = 14; return result }
	a006_mark(diagnostic, "graph:built")
	defer graptor_index_destroy(&index)
	crosswalk, crosswalk_status := a006_crosswalk_build(spans, &index, allocator)
	if crosswalk_status != .Ok { result.failure_stage = 15; return result }
	a006_mark(diagnostic, "crosswalk:built")
	defer delete(crosswalk, allocator)
	if len(crosswalk) != A006_H0_SPANS*3 { result.failure_stage = 16; return result }

	all_texts := make([]string, A006_H0_SPANS+A006_H0_QUERIES+1, allocator)
	defer delete(all_texts, allocator)
	for span, i in spans do all_texts[i] = span.text
	for query, i in queries do all_texts[A006_H0_SPANS+i] = query.text
	// The final duplicate crosses a batch boundary, making batch-shape sensitivity
	// observable without mixing the three frozen vector spaces.
	all_texts[len(all_texts)-1] = spans[0].text
	a006_mark(diagnostic, "embedding:begin")
	embedded, device, truncated, embedded_ok := a006_embed_in_process(all_texts, A006_BIONIC_CRYSTAL, allocator, diagnostic)
	if !embedded_ok { result.failure_stage = 17; return result }
	a006_mark(diagnostic, "embedding:complete")
	defer delete(embedded, allocator)
	if len(embedded) != len(all_texts)*SEMANTIC_DIM { result.failure_stage = 18; return result }
	result.duplicate_embedding_bitwise_identical = true
	for d in 0..<SEMANTIC_DIM {
		a, b := embedded[d], embedded[(len(all_texts)-1)*SEMANTIC_DIM+d]
		if a != b do result.duplicate_embedding_bitwise_identical = false
		result.duplicate_embedding_max_abs_delta = max(result.duplicate_embedding_max_abs_delta, abs(a-b))
	}
	ids := make([]u64, A006_H0_SPANS, allocator)
	groups := make([]u32, A006_H0_SPANS, allocator)
	defer delete(ids, allocator); defer delete(groups, allocator)
	for span, row in spans {
		ids[row] = u64(index.nodes[row].id)
		groups[row] = u32(graptor_fnv1a64(span.doc_id) % 32)
	}
	bridge := new(Semantic_Cow_Bridge, allocator)
	if bridge == nil { result.failure_stage = 19; return result }
	bridge_status := semantic_cow_bridge_build(bridge, embedded[:A006_H0_SPANS*SEMANTIC_DIM], ids, groups, 32, allocator)
	if bridge_status != .Ok { free(bridge, allocator); result.failure_stage = 19; return result }
	a006_mark(diagnostic, "bridge:built")
	defer { semantic_cow_bridge_destroy(bridge); free(bridge, allocator) }
	support := make([]Symbolic_Input_Edge, int(index.span_edge_count), allocator)
	lawvere_edges := make([]Lawvere_Edge, int(index.span_edge_count), allocator)
	defer delete(support, allocator); defer delete(lawvere_edges, allocator)
	for edge, i in index.edges[:int(index.span_edge_count)] {
		rel_kind := u16(edge.kind)
		support[i] = Symbolic_Input_Edge{src = edge.src, dst = edge.dst, relation_kind = rel_kind,
			born_clock = 1, valid_from_tick = 0, next_change_tick = max(u64), weight = edge.weight}
		lawvere_edges[i] = Lawvere_Edge{from = edge.src, to = edge.dst, forward_cost = 1, undo_cost = 1,
			valid_from_tick = 0, next_change_tick = max(u64), transition_class = u32(edge.kind), active = true}
	}
	symbolic, symbolic_status := symbolic_csr_build(u32(A006_H0_SPANS), support, nil, allocator)
	if symbolic_status != .Ok { result.failure_stage = 20; return result }
	a006_mark(diagnostic, "symbolic:built")
	defer symbolic_csr_destroy(&symbolic)
	lawvere := lawvere_graph_init(u32(A006_H0_SPANS), lawvere_edges, allocator)
	defer lawvere_graph_destroy(&lawvere)
	workspace := new(A005_Workspace, allocator)
	if workspace == nil { result.failure_stage = 21; return result }
	workspace_status := a005_workspace_init(workspace, u32(A006_H0_SPANS), 1, allocator)
	if workspace_status != .Ok { free(workspace, allocator); result.failure_stage = 21; return result }
	a006_mark(diagnostic, "a005:workspace-ready")
	defer { a005_workspace_destroy(workspace); free(workspace, allocator) }
	gate := Conformal_Gate{lambda_positive = 0, lambda_negative = 1, bypass_threshold = math.inf_f64(1), alpha = 0.10, status = true}
	wells := [1]u32{0}
	well_rates := [1]f64{0.5}
	span_ids := make(map[string]u32, A006_H0_SPANS, allocator)
	defer delete(span_ids)
	for span, i in spans do span_ids[span.span_id] = u32(i)
	for query, qi in queries {
		if diagnostic { fmt.eprintln("a005:query ", qi) }
		query_vector := embedded[(A006_H0_SPANS+qi)*SEMANTIC_DIM : (A006_H0_SPANS+qi+1)*SEMANTIC_DIM]
		query_node := u32(graptor_fnv1a64(query.id) % u64(A006_H0_SPANS))
		qresult := a005_query(&symbolic, gate, bridge, &lawvere, query_node, query_node, u16(Graptor_Edge_Kind.Contains), 1, u64(qi+1),
			query_vector, wells[:], well_rates[:], workspace)
		if qresult.status != .Ok { result.failure_stage = 22; return result }
		result.a005_queries_ok += 1
		if !query.is_abstention_probe {
			relevant, ok_arr := query.relevant_span_ids.(json.Array)
			if !ok_arr { result.failure_stage = 23; return result }
			for gold_v in relevant {
				gold, ok_gold := gold_v.(json.String)
				if !ok_gold { result.failure_stage = 24; return result }
				result.judged_relevant_total += 1
				if gold_row, found := span_ids[string(gold)]; found {
					for rank in 0..<min(ATLAS_TOP_K, qresult.semantic_result.count) {
						if qresult.semantic_result.ids[rank] == u64(index.nodes[gold_row].id) { result.judged_relevant_at10 += 1; break }
					}
				}
			}
		}
	}
	result.status = result.a005_queries_ok == A006_H0_QUERIES && result.judged_relevant_total > 0
	result.device = device
	result.spans = u32(len(spans))
	result.queries = u32(len(queries))
	result.graph_nodes = u32(len(index.nodes))
	result.graph_entity_nodes = index.entity_nodes
	result.graph_edges = u32(len(index.edges))
	result.parent_links = index.parent_links
	result.cross_chapter_links = index.cross_chapter_links
	result.crosswalk_entries = u32(len(crosswalk))
	result.embedded_rows = u32(len(all_texts))
	result.token_truncated_rows = u32(truncated)
	if persist_a007 {
		result.a007_store = a007_persist_h0(spans,&index,crosswalk,embedded[:A006_H0_SPANS*SEMANTIC_DIM],output_dir=a007_output_dir,allocator=allocator)
		if result.a007_store.status != .Ok { result.status=false;result.failure_stage = 25; return result }
	}
	return result
}

@(private)
a006_meta_header_valid :: proc(root: json.Object) -> bool {
	dim, dim_ok := a006_json_u64(root, "dim")
	model, model_ok := a006_json_string(root, "model_id")
	return dim_ok && model_ok && dim == SEMANTIC_DIM && len(model) > 0
}

@(private)
a006_json_string :: proc(object: json.Object, key: string) -> (string, bool) {
	value, exists := object[key]
	if !exists do return "", false
	text, ok := value.(json.String)
	if !ok do return "", false
	return string(text), true
}

@(private)
a006_json_u64 :: proc(object: json.Object, key: string) -> (u64, bool) {
	value, exists := object[key]
	if !exists do return 0, false
	integer, ok := value.(json.Integer)
	if !ok || integer < 0 do return 0, false
	return u64(integer), true
}

@(private)
a006_json_nullable_u64 :: proc(object: json.Object, key: string) -> (u64, bool) {
	value, exists := object[key]
	if !exists do return 0, false
	if _, is_null := value.(json.Null); is_null do return 0, true
	integer, ok := value.(json.Integer)
	if !ok || integer < 0 do return 0, false
	return u64(integer), true
}

@(private)
a006_json_bool :: proc(object: json.Object, key: string) -> (bool, bool) {
	value, exists := object[key]
	if !exists do return false, false
	boolean, ok := value.(json.Boolean)
	if !ok do return false, false
	return bool(boolean), true
}

@(private)
a006_file_length :: proc(path: string, expected: int, allocator: mem.Allocator) -> bool {
	bytes, err := os.read_entire_file(path, allocator)
	if err != nil do return false
	defer delete(bytes, allocator)
	return len(bytes) == expected
}

@(private)
a006_embed_in_process :: proc(texts: []string, crystal_path: string, allocator: mem.Allocator, diagnostic := false) -> (vectors: []f32, device: string, truncated: int, ok: bool) {
	if len(texts) == 0 do return nil, "unavailable", 0, false
	a006_mark(diagnostic, "embedding:crystal-open")
	crystal, crystal_ok := bj.crystal_open(crystal_path, true, true, allocator)
	if !crystal_ok do return nil, "unavailable", 0, false
	a006_mark(diagnostic, "embedding:crystal-ready")
	defer bj.crystal_destroy(&crystal, allocator)
	tokenizer: bj.Bpe_Tokenizer
	if !bj.bpe_tokenizer_init(&tokenizer, crystal.bpe_raw, allocator) do return nil, "unavailable", 0, false
	defer bj.bpe_tokenizer_destroy(&tokenizer)
	scratch: bj.Bpe_Scratch
	bj.bpe_scratch_init(&scratch, allocator)
	defer bj.bpe_scratch_destroy(&scratch)
	all_ids := make([dynamic]i32, 0, len(texts)*64, allocator)
	defer delete(all_ids)
	ranges := make([]A006_Token_Range, len(texts), allocator)
	defer delete(ranges, allocator)
	for text, i in texts {
		encoded := bj.bpe_encode(&tokenizer, text, &scratch, bj.MAX_SEQ_LEN, true)
		if len(encoded) == bj.MAX_SEQ_LEN do truncated += 1
		ranges[i] = A006_Token_Range{start = u32(len(all_ids)), count = u32(len(encoded))}
		append(&all_ids, ..encoded)
	}
	a006_mark(diagnostic, "embedding:tokenized")
	vectors = make([]f32, len(texts)*SEMANTIC_DIM, allocator)
	if len(vectors) != len(texts)*SEMANTIC_DIM { delete(vectors, allocator); return nil, "unavailable", truncated, false }
	gpu: bj.Gpu_Engine
	a006_mark(diagnostic, "embedding:gpu-init")
	gpu_ready := bj.gpu_engine_init(&gpu, &crystal, 24, 2048, true, allocator)
	if gpu_ready { a006_mark(diagnostic, "embedding:cuda-ready") }
	cpu: bj.Cpu_Engine
	cpu_ready := false
	device = "cuda_sm86"
	if !gpu_ready {
		a006_mark(diagnostic, "embedding:cpu-fallback-init")
		cpu_ready = bj.cpu_engine_init(&cpu, &crystal, .P3_Packed_Cpu, bj.CPU_DEFAULT_THREADS, 2048, allocator)
		if !cpu_ready { delete(vectors, allocator); return nil, "unavailable", truncated, false }
		device = "cpu_avx2"
		a006_mark(diagnostic, "embedding:cpu-ready")
	}
	defer {
		if gpu_ready do bj.gpu_engine_destroy(&gpu)
		if cpu_ready do bj.cpu_engine_destroy(&cpu)
	}
	base := 0
	for base < len(texts) {
		count, token_count := 0, 0
		for base+count < len(texts) && count < 24 {
			candidate := max(1, int(ranges[base+count].count))
			if count > 0 && token_count+candidate > 2048 do break
			token_count += candidate
			count += 1
		}
		if count == 0 { delete(vectors, allocator); return nil, device, truncated, false }
		seqs := make([][]i32, count, context.temp_allocator)
		for j in 0..<count {
			range := ranges[base+j]
			seqs[j] = all_ids[int(range.start):int(range.start+range.count)]
		}
		sub := vectors[base*SEMANTIC_DIM:(base+count)*SEMANTIC_DIM]
		batch_ok := bj.gpu_embed_tokens(&gpu, &crystal, seqs, SEMANTIC_DIM, sub) if gpu_ready else bj.cpu_embed_tokens(&cpu, &crystal, seqs, SEMANTIC_DIM, sub)
		delete(seqs, context.temp_allocator)
		if !batch_ok {
			delete(vectors, allocator)
			return nil, device, truncated, false
		}
		if diagnostic && base%120 == 0 { fmt.eprintln("embedding:rows ", base+count) }
		base += count
	}
	return vectors, device, truncated, true
}

@(private)
a006_mark :: proc(diagnostic: bool, message: string) {
	if diagnostic do fmt.eprintln("A006 ", message)
}

a006_smoke :: proc() -> bool {
	spans := [2]Graptor_H0_Span{
		{span_id = "smoke-0", doc_id = "smoke-doc", text = "Root API", numeric_id = 1},
		{span_id = "smoke-1", doc_id = "smoke-doc", text = "Child API", numeric_id = 2, parent_numeric_id = 1},
	}
	index, index_status := graptor_build_index(spans[:])
	defer graptor_index_destroy(&index)
	if index_status != .Ok || index.parent_links != 1 do return false
	entries, crosswalk_status := a006_crosswalk_build(spans[:], &index)
	defer delete(entries)
	if crosswalk_status != .Ok || len(entries) != 6 do return false
	chunks, chunk_ok := graptor_chunk_text("Root API. Child API.", 12, 2)
	defer delete(chunks)
	return chunk_ok && len(chunks) >= 2
}

@(test)
a006_chunk_offsets_are_exact_utf8_byte_ranges :: proc(t: ^testing.T) {
	text := "Alpha café section. Beta delta gamma."
	chunks, ok := graptor_chunk_text(text, 18, 3)
	defer delete(chunks)
	testing.expect(t, ok && len(chunks) >= 2, "byte-bounded chunker emits multiple chunks")
	for chunk in chunks {
		testing.expect(t, chunk.start_byte < chunk.end_byte && int(chunk.end_byte) <= len(text), "chunk range is valid and half-open")
	}
	testing.expect(t, text[int(chunks[0].start_byte):int(chunks[0].end_byte)] == "Alpha café ", "UTF-8 text remains intact at a chunk boundary")
}

@(test)
a006_chunker_rejects_invalid_bounds_and_accepts_empty :: proc(t: ^testing.T) {
	bad, bad_ok := graptor_chunk_text("abc", 10, 10)
	defer delete(bad)
	empty, empty_ok := graptor_chunk_text("", 32, 4)
	defer delete(empty)
	testing.expect(t, !bad_ok && bad == nil, "overlap equal to width is rejected")
	testing.expect(t, empty_ok && len(empty) == 0, "empty input yields a valid empty chunk list")
}

@(test)
a006_graph_preserves_document_local_parent_edges :: proc(t: ^testing.T) {
	spans := [3]Graptor_H0_Span{
		{span_id = "s1", doc_id = "d1", text = "API root", numeric_id = 1, parent_numeric_id = 0, heading_path = "Root"},
		{span_id = "s2", doc_id = "d1", text = "API child", numeric_id = 2, parent_numeric_id = 1, heading_path = "Root > Child"},
		{span_id = "s3", doc_id = "d2", text = "API other", numeric_id = 1, parent_numeric_id = 0, heading_path = "Other"},
	}
	index, status := graptor_build_index(spans[:])
	defer graptor_index_destroy(&index)
	testing.expect(t, status == .Ok && index.parent_links == 1, "parent resolution stays within document identity")
	testing.expect(t, index.span_nodes == 3 && index.entity_nodes == 1 && len(index.nodes) == 4, "exact surface candidates have explicit graph identity nodes")
	testing.expect(t, index.cross_chapter_links == 2, "repeated capitalized terms produce candidate cross-chapter links")
	mention_edges := 0
	for edge in index.edges { if edge.kind == .Entity_Mention do mention_edges += 1 }
	testing.expect(t, mention_edges == 3 && index.span_edge_count < u32(len(index.edges)), "mention edges remain separate from span-only downstream projection")
}

@(test)
a006_graph_rejects_duplicate_span_identity :: proc(t: ^testing.T) {
	spans := [2]Graptor_H0_Span{
		{span_id = "same", doc_id = "d", text = "One", numeric_id = 1},
		{span_id = "same", doc_id = "d", text = "Two", numeric_id = 2},
	}
	index, status := graptor_build_index(spans[:])
	defer graptor_index_destroy(&index)
	testing.expect(t, status == .Duplicate_Span, "duplicate source span identifiers fail closed")
}

@(test)
a006_thread_ingest_keeps_order_and_thread_identity :: proc(t: ^testing.T) {
	messages := [2]Graptor_Message{
		{message_id = "m1", thread_id = "t1", speaker = "user", text = "first", ordinal = 1},
		{message_id = "m2", thread_id = "t1", speaker = "assistant", text = "reply", ordinal = 2, reply_to_message_id = "m1"},
	}
	result, ok := graptor_thread_chunks(messages[:])
	defer graptor_thread_result_destroy(&result)
	testing.expect(t, ok && result.message_count == 2 && len(result.chunks) == 2, "message thread becomes two ordered chunks")
	testing.expect(t, result.text == "user: first\nassistant: reply\n" && len(result.edges) == 1 && result.edges[0].kind == .Reply_To,
		"thread view owns exact rendered text and explicit reply ancestry")
	bad_messages := messages
	bad_messages[1].thread_id = "t2"
	bad_result, bad_ok := graptor_thread_chunks(bad_messages[:])
	defer graptor_thread_result_destroy(&bad_result)
	testing.expect(t, !bad_ok, "mixed thread IDs are rejected")
}
