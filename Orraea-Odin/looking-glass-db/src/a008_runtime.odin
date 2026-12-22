package looking_glass_db

import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:mem"
import "core:os"
import "core:slice"
import "core:sys/windows"
import "core:time"
import ph "../../pharos-substrate/src"

A008_TARGET_DIR :: "G:/looking-glass-db-a008-target"

A008_Process_Memory :: struct {
	peak_working_set_bytes: u64,
	peak_pagefile_bytes: u64,
	working_set_bytes: u64,
}

a008_process_memory :: proc() -> A008_Process_Memory {
	pmc: windows.PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(pmc)
	out: A008_Process_Memory
	if windows.GetProcessMemoryInfo(windows.GetCurrentProcess(), &pmc, size_of(pmc)) {
		out.peak_working_set_bytes = u64(pmc.PeakWorkingSetSize)
		out.peak_pagefile_bytes = u64(pmc.PeakPagefileUsage)
		out.working_set_bytes = u64(pmc.WorkingSetSize)
	}
	return out
}

a008_import_options_h0 :: proc(output_dir: string) -> A008_Import_Options {
	return A008_Import_Options{jina_meta_path = A006_H0_META_JINA, gemma_meta_path = A006_H0_META_GEMMA, output_dir = output_dir,
		expected_spans = A006_H0_SPANS, expected_queries = A006_H0_QUERIES, cold_format = LGCS_FORMAT_V2_PACKED, cold_chunk_bytes = 16*1024}
}

// ---------------------------------------------------------------------------
// Full A008 H0 pipeline: streaming import -> cold-store-fed embedding -> CoW
// bridge -> A005 queries -> LGDB01/LGWL01 publication.

A008_Union_Stats :: struct {
	queries: u32,
	union_total: u32,
	from_semantic, from_path, from_support, from_opposition: u32,
	capped_queries: u32,
	max_union: u32,
}

A008_Run_Result :: struct {
	status: bool,
	failure_stage: u32,
	import_status: A008_Import_Status,
	prefix: A008_Prefix_Mode,
	device: string,
	import_stats: A008_Import_Stats,
	graph_nodes, graph_entity_nodes, graph_edges, span_edges, parent_links, sequential_links, cross_chapter_links, crosswalk_entries: u32,
	embedded_rows, token_truncated_rows, embed_batches: u32,
	embed_tokens: u64,
	embed_cold_disk_bytes, embed_cold_digest_checks: u64,
	duplicate_embedding_bitwise_identical: bool,
	duplicate_embedding_max_abs_delta: f32,
	a005_queries_ok: u32,
	unions: A008_Union_Stats,
	scored: bool,
	judged_total, semantic_hits_at10, rdr_hits_at10, gold_in_union: u32,
	store: A007_H0_Store_Result,
	seconds_import, seconds_embed, seconds_bridge, seconds_queries, seconds_persist, seconds_total: f64,
	memory: A008_Process_Memory,
}

A008_Run_Options :: struct {
	output_dir: string,
	prefix: A008_Prefix_Mode,
	device: A008_Device_Mode,
	score: bool,
	persist: bool,
}

@(private="file")
a008_union_add :: proc(ids: ^[RDR_MAX_CANDIDATES]u64, count: ^int, id: u64) -> bool {
	for i in 0..<count^ { if ids[i] == id do return false }
	if count^ >= RDR_MAX_CANDIDATES do return false
	ids[count^] = id
	count^ += 1
	return true
}

@(private="file")
a008_secs :: proc(t: time.Tick) -> f64 { return time.duration_seconds(time.tick_since(t)) }

// out must be caller-owned (heap or static); nothing large is returned by value.
a008_run_h0 :: proc(opts: A008_Run_Options, out: ^A008_Run_Result, allocator := context.allocator) {
	out^ = {}
	out.prefix = opts.prefix
	total_tick := time.tick_now()
	tick := time.tick_now()
	imp := new(A008_Import, allocator)
	if imp == nil { out.failure_stage = 1; return }
	defer { a008_import_destroy(imp); free(imp, allocator) }
	if !a008_import_stream(imp, a008_import_options_h0(opts.output_dir), allocator) { out.import_status = imp.status; out.failure_stage = 2; return }
	out.import_stats = imp.stats
	vector_files := [4]string{A006_H0_VECTORS_GEMMA, A006_H0_QUERIES_GEMMA, A006_H0_VECTORS_JINA, A006_H0_QUERIES_JINA}
	vector_sizes := [4]u64{A006_H0_SPANS*SEMANTIC_DIM*4, A006_H0_QUERIES*SEMANTIC_DIM*4, A006_H0_SPANS*SEMANTIC_DIM*4, A006_H0_QUERIES*SEMANTIC_DIM*4}
	for path, i in vector_files {
		size, ok := a008_file_size(path)
		if !ok || size != vector_sizes[i] { out.failure_stage = 3; return }
	}
	if imp.stats.judged_queries != A006_H0_JUDGED_QUERIES || imp.stats.abstention_probes != A006_H0_ABSTENTION_PROBES { out.failure_stage = 4; return }
	index := &imp.index
	out.graph_nodes, out.graph_entity_nodes, out.graph_edges = u32(len(index.nodes)), index.entity_nodes, u32(len(index.edges))
	out.span_edges, out.parent_links, out.sequential_links, out.cross_chapter_links = index.span_edge_count, index.parent_links, index.sequential_links, index.cross_chapter_links
	out.crosswalk_entries = u32(len(imp.crosswalk))
	out.seconds_import = a008_secs(tick)

	tick = time.tick_now()
	embedder := new(A008_Embedder, allocator)
	if embedder == nil { out.failure_stage = 5; return }
	defer { a008_embedder_destroy(embedder); free(embedder, allocator) }
	if !a008_embedder_init(embedder, A006_BIONIC_CRYSTAL, opts.device, A006_H0_SPANS+A006_H0_QUERIES+1, allocator) { out.failure_stage = 6; return }
	out.device = embedder.device
	disk, digests, embed_ok := a008_embed_import(embedder, imp, opts.prefix)
	out.embed_cold_disk_bytes, out.embed_cold_digest_checks = disk, digests
	if !embed_ok { out.failure_stage = 7; return }
	embedded := embedder.vectors[:]
	rows := embedder.next_row
	out.embedded_rows, out.token_truncated_rows, out.embed_batches, out.embed_tokens = u32(rows), embedder.truncated, embedder.batches, embedder.tokens
	if rows != A006_H0_SPANS+A006_H0_QUERIES+1 { out.failure_stage = 8; return }
	out.duplicate_embedding_bitwise_identical = true
	for d in 0..<SEMANTIC_DIM {
		a, b := embedded[d], embedded[(rows-1)*SEMANTIC_DIM+d]
		if a != b do out.duplicate_embedding_bitwise_identical = false
		out.duplicate_embedding_max_abs_delta = max(out.duplicate_embedding_max_abs_delta, abs(a-b))
	}
	out.seconds_embed = a008_secs(tick)

	tick = time.tick_now()
	ids := make([]u64, A006_H0_SPANS, allocator)
	groups := make([]u32, A006_H0_SPANS, allocator)
	defer delete(ids, allocator); defer delete(groups, allocator)
	for span, row in imp.spans_light {
		ids[row] = u64(index.nodes[row].id)
		groups[row] = u32(graptor_fnv1a64(span.doc_id) % 32)
	}
	bridge := new(Semantic_Cow_Bridge, allocator)
	if bridge == nil { out.failure_stage = 9; return }
	if semantic_cow_bridge_build(bridge, embedded[:A006_H0_SPANS*SEMANTIC_DIM], ids, groups, 32, allocator) != .Ok { free(bridge, allocator); out.failure_stage = 9; return }
	defer { semantic_cow_bridge_destroy(bridge); free(bridge, allocator) }
	support := make([]Symbolic_Input_Edge, int(index.span_edge_count), allocator)
	lawvere_edges := make([]Lawvere_Edge, int(index.span_edge_count), allocator)
	defer delete(support, allocator); defer delete(lawvere_edges, allocator)
	for edge, i in index.edges[:int(index.span_edge_count)] {
		support[i] = Symbolic_Input_Edge{src = edge.src, dst = edge.dst, relation_kind = u16(edge.kind),
			born_clock = 1, valid_from_tick = 0, next_change_tick = max(u64), weight = edge.weight}
		lawvere_edges[i] = Lawvere_Edge{from = edge.src, to = edge.dst, forward_cost = 1, undo_cost = 1,
			valid_from_tick = 0, next_change_tick = max(u64), transition_class = u32(edge.kind), active = true}
	}
	symbolic, symbolic_status := symbolic_csr_build(u32(A006_H0_SPANS), support, nil, allocator)
	if symbolic_status != .Ok { out.failure_stage = 10; return }
	defer symbolic_csr_destroy(&symbolic)
	lawvere := lawvere_graph_init(u32(A006_H0_SPANS), lawvere_edges, allocator)
	defer lawvere_graph_destroy(&lawvere)
	workspace := new(A005_Workspace, allocator)
	if workspace == nil { out.failure_stage = 11; return }
	if a005_workspace_init(workspace, u32(A006_H0_SPANS), 1, allocator) != .Ok { free(workspace, allocator); out.failure_stage = 11; return }
	defer { a005_workspace_destroy(workspace); free(workspace, allocator) }
	out.seconds_bridge = a008_secs(tick)

	tick = time.tick_now()
	gate := Conformal_Gate{lambda_positive = 0, lambda_negative = 1, bypass_threshold = math.inf_f64(1), alpha = 0.10, status = true}
	wells := [1]u32{0}
	well_rates := [1]f64{0.5}
	order := make([]int, RDR_MAX_CANDIDATES, allocator)
	defer delete(order, allocator)
	for query, qi in imp.queries {
		query_vector := embedded[(A006_H0_SPANS+qi)*SEMANTIC_DIM:(A006_H0_SPANS+qi+1)*SEMANTIC_DIM]
		query_node := u32(graptor_fnv1a64(query.id) % u64(A006_H0_SPANS))
		qresult := a005_query(&symbolic, gate, bridge, &lawvere, query_node, query_node, u16(Graptor_Edge_Kind.Contains), 1, u64(qi+1),
			query_vector, wells[:], well_rates[:], workspace)
		if qresult.status != .Ok { out.failure_stage = 12; return }
		out.a005_queries_ok += 1
		// Label-free union composition, recomputed with the A005 union order.
		union_ids: [RDR_MAX_CANDIDATES]u64
		union_count := 0
		for i in 0..<qresult.semantic_result.count do if a008_union_add(&union_ids, &union_count, qresult.semantic_result.ids[i]) do out.unions.from_semantic += 1
		for i in 0..<qresult.path_result.count do if a008_union_add(&union_ids, &union_count, qresult.path_result.ids[i]) do out.unions.from_path += 1
		for i in 0..<int(qresult.gear1.support_count) do if a008_union_add(&union_ids, &union_count, u64(workspace.gear1.support_hits[i].entity_id)) do out.unions.from_support += 1
		for i in 0..<int(qresult.gear1.opposition_count) do if a008_union_add(&union_ids, &union_count, u64(workspace.gear1.opposition_hits[i].entity_id)) do out.unions.from_opposition += 1
		out.unions.queries += 1
		out.unions.union_total += u32(union_count)
		out.unions.max_union = max(out.unions.max_union, u32(union_count))
		if union_count >= RDR_MAX_CANDIDATES do out.unions.capped_queries += 1
		if !opts.score || query.is_abstention_probe do continue
		// RDR readout top-10: union candidates by support score, ties by id.
		n := int(qresult.candidate_count)
		for i in 0..<n do order[i] = i
		scores := qresult.support_scores
		cand := qresult.candidate_ids
		for i in 1..<n {
			j := i
			for j > 0 {
				a, b := order[j-1], order[j]
				if scores[a] > scores[b] || (scores[a] == scores[b] && cand[a] <= cand[b]) do break
				order[j-1], order[j] = b, a
				j -= 1
			}
		}
		for gold in query.relevant_span_ids {
			out.judged_total += 1
			gold_row, found := imp.builder.span_lookup[gold]
			if !found do continue
			gold_id := u64(index.nodes[gold_row].id)
			for rank in 0..<min(ATLAS_TOP_K, qresult.semantic_result.count) {
				if qresult.semantic_result.ids[rank] == gold_id { out.semantic_hits_at10 += 1; break }
			}
			for rank in 0..<min(10, n) {
				if cand[order[rank]] == gold_id { out.rdr_hits_at10 += 1; break }
			}
			for i in 0..<union_count {
				if union_ids[i] == gold_id { out.gold_in_union += 1; break }
			}
		}
	}
	out.scored = opts.score
	out.seconds_queries = a008_secs(tick)

	if opts.persist {
		tick = time.tick_now()
		unique_vector_rows := make([]u32, A006_H0_SPANS, allocator)
		unique_vectors := make([]f32, A006_H0_SPANS*SEMANTIC_DIM, allocator)
		defer delete(unique_vector_rows, allocator); defer delete(unique_vectors, allocator)
		if unique_vector_rows == nil || unique_vectors == nil { out.failure_stage = 13; return }
		store := &out.store
		for row in 0..<A006_H0_SPANS {
			content_id := imp.content_ids[row]
			entry := &imp.content_store.contents[int(content_id)]
			if imp.content_is_first[row] {
				entry.vector_row_start, entry.vector_row_count = store.vector_rows, 1
				copy(unique_vectors[int(store.vector_rows)*SEMANTIC_DIM:(int(store.vector_rows)+1)*SEMANTIC_DIM], embedded[row*SEMANTIC_DIM:(row+1)*SEMANTIC_DIM])
				unique_vector_rows[row] = store.vector_rows
				store.vector_rows += 1
			} else {
				vector_row := entry.vector_row_start
				unique_vector_rows[row] = vector_row
				prior := unique_vectors[int(vector_row)*SEMANTIC_DIM:(int(vector_row)+1)*SEMANTIC_DIM]
				for d in 0..<SEMANTIC_DIM { if prior[d] != embedded[row*SEMANTIC_DIM+d] { store.status = .Vector_Dedup_Mismatch; out.failure_stage = 14; return } }
			}
		}
		store.cold_bytes, store.cold_chunks = imp.stats.cold_bytes, imp.stats.cold_chunks
		if !a007_publish_store(&imp.content_store, imp.content_edges[:], index, imp.crosswalk, imp.content_ids[:], unique_vector_rows, unique_vectors, opts.output_dir, store, allocator) {
			out.failure_stage = 15; return
		}
		store.no_hot_text_after_return = true
		store.status = .Ok
		out.seconds_persist = a008_secs(tick)
	}
	out.seconds_total = a008_secs(total_tick)
	out.memory = a008_process_memory()
	out.status = out.a005_queries_ok == A006_H0_QUERIES
}

// ---------------------------------------------------------------------------
// Import-only memory measurement (no embedding): streaming vs. A006 batch path.

A008_Import_Measure :: struct {
	status: bool,
	mode: string,
	spans: u32,
	span_limit: u32,
	cold_format: u32,
	cold_bytes: u64,
	cold_chunks: u32,
	cold_file_bytes: u64,
	graph_nodes, graph_edges, cross_chapter_links: u32,
	content_edges: u32,
	unique_contents: u32,
	heap_peak_bytes: u64,
	heap_live_after_bytes: u64,
	heap_alloc_count: u64,
	raw_input_resident_peak_bytes: u64,   // bytes of input text/JSON held resident at once (upper bound)
	stats: A008_Import_Stats,
	seconds: f64,
	memory: A008_Process_Memory,
}

a008_measure_stream_import :: proc(output_dir: string, span_limit: int, cold_format: u32, out: ^A008_Import_Measure) {
	out^ = {}
	out.mode, out.span_limit, out.cold_format = "stream", u32(span_limit), cold_format
	budget: Budgeted_Tracking_Allocator
	budgeted_tracking_allocator_init(&budget, 1 << 34)
	tracked := budgeted_tracking_allocator(&budget)
	tick := time.tick_now()
	{
		context.allocator = tracked
		imp := new(A008_Import, tracked)
		opts := a008_import_options_h0(output_dir)
		opts.span_limit, opts.cold_format = span_limit, cold_format
		if span_limit > 0 do opts.expected_spans = 0
		ok := a008_import_stream(imp, opts, tracked)
		if ok {
			out.stats = imp.stats
			out.spans, out.cold_bytes, out.cold_chunks, out.cold_file_bytes = imp.stats.spans, imp.stats.cold_bytes, imp.stats.cold_chunks, imp.stats.cold_file_bytes
			out.graph_nodes, out.graph_edges, out.cross_chapter_links = u32(len(imp.index.nodes)), u32(len(imp.index.edges)), imp.index.cross_chapter_links
			out.content_edges, out.unique_contents = u32(len(imp.content_edges)), u32(len(imp.content_store.contents))
			out.raw_input_resident_peak_bytes = imp.stats.window_bytes+imp.stats.field_buffer_capacity_bytes
		}
		a008_import_destroy(imp)
		free(imp, tracked)
		free_all(context.temp_allocator)
		out.status = ok
	}
	out.seconds = a008_secs(tick)
	out.heap_peak_bytes, out.heap_live_after_bytes, out.heap_alloc_count = budget.peak_live_bytes, budget.live_bytes, budget.alloc_count
	out.memory = a008_process_memory()
}

// The A006 batch import shape: both metadata files read whole, parsed into JSON
// trees, span text kept as slices of those trees through graph build, crosswalk
// and the cold-store write. Mirrors a006_run_h0_dev stages 1-16 plus the A007
// cold-store loop; the embedding and query stages are excluded on both sides.
a008_measure_legacy_import :: proc(output_dir: string, cold_format: u32, out: ^A008_Import_Measure) {
	out^ = {}
	out.mode, out.cold_format = "legacy-batch", cold_format
	budget: Budgeted_Tracking_Allocator
	budgeted_tracking_allocator_init(&budget, 1 << 34)
	tracked := budgeted_tracking_allocator(&budget)
	tick := time.tick_now()
	{
		context.allocator = tracked
		out.status = a008_legacy_import_body(output_dir, cold_format, out, tracked)
		free_all(context.temp_allocator)
	}
	out.seconds = a008_secs(tick)
	out.heap_peak_bytes, out.heap_live_after_bytes, out.heap_alloc_count = budget.peak_live_bytes, budget.live_bytes, budget.alloc_count
	out.memory = a008_process_memory()
}

@(private="file")
a008_legacy_import_body :: proc(output_dir: string, cold_format: u32, out: ^A008_Import_Measure, allocator: mem.Allocator) -> bool {
	gemma_raw, gemma_err := os.read_entire_file(A006_H0_META_GEMMA, allocator)
	if gemma_err != nil do return false
	defer delete(gemma_raw, allocator)
	jina_raw, jina_err := os.read_entire_file(A006_H0_META_JINA, allocator)
	if jina_err != nil do return false
	defer delete(jina_raw, allocator)
	gemma_json, gp := json.parse(gemma_raw, parse_integers = true, allocator = allocator)
	if gp != .None do return false
	defer json.destroy_value(gemma_json, allocator)
	jina_json, jp := json.parse(jina_raw, parse_integers = true, allocator = allocator)
	if jp != .None do return false
	defer json.destroy_value(jina_json, allocator)
	gemma_root, g_ok := gemma_json.(json.Object)
	jina_root, j_ok := jina_json.(json.Object)
	if !g_ok || !j_ok || !a006_meta_header_valid(gemma_root) || !a006_meta_header_valid(jina_root) do return false
	gs, gs_ok := gemma_root["spans"].(json.Array)
	js, js_ok := jina_root["spans"].(json.Array)
	if !gs_ok || !js_ok || len(gs) != A006_H0_SPANS || len(js) != A006_H0_SPANS do return false
	spans := make([]Graptor_H0_Span, A006_H0_SPANS, allocator)
	defer delete(spans, allocator)
	for row in 0..<A006_H0_SPANS {
		g, gok := gs[row].(json.Object)
		j, jok := js[row].(json.Object)
		if !gok || !jok do return false
		g_id, a1 := a006_json_string(g, "span_id"); j_id, b1 := a006_json_string(j, "span_id")
		g_doc, a2 := a006_json_string(g, "doc_id"); j_doc, b2 := a006_json_string(j, "doc_id")
		g_text, a3 := a006_json_string(g, "text"); j_text, b3 := a006_json_string(j, "text")
		g_head, a4 := a006_json_string(g, "heading_path"); j_head, b4 := a006_json_string(j, "heading_path")
		g_nid, a5 := a006_json_u64(g, "numeric_id"); j_nid, b5 := a006_json_u64(j, "numeric_id")
		g_par, a6 := a006_json_nullable_u64(g, "parent_numeric_id"); j_par, b6 := a006_json_nullable_u64(j, "parent_numeric_id")
		g_start, a7 := a006_json_u64(g, "start_byte"); j_start, b7 := a006_json_u64(j, "start_byte")
		fields_ok := a1&&b1&&a2&&b2&&a3&&b3&&a4&&b4&&a5&&b5&&a6&&b6&&a7&&b7
		twins_equal := g_id == j_id && g_doc == j_doc && g_text == j_text && g_head == j_head && g_nid == j_nid && g_par == j_par && g_start == j_start
		if !fields_ok || !twins_equal do return false
		spans[row] = Graptor_H0_Span{span_id = j_id, doc_id = j_doc, text = j_text, start_byte = u32(j_start),
			numeric_id = j_nid, parent_numeric_id = j_par, heading_path = j_head}
	}
	index, index_status := graptor_build_index(spans, allocator)
	if index_status != .Ok do return false
	defer graptor_index_destroy(&index)
	crosswalk, cw := a006_crosswalk_build(spans, &index, allocator)
	if cw != .Ok do return false
	defer delete(crosswalk, allocator)
	content_store := content_dedup_store_init(allocator)
	defer content_dedup_store_destroy(&content_store)
	content_edges := make([dynamic]A007_Content_Edge, 0, 512, allocator)
	defer delete(content_edges)
	cold_building := fmt.tprintf("%s/spans.lgcs01.building", output_dir)
	cold_final := fmt.tprintf("%s/spans.lgcs01", output_dir)
	cold, cs := cold_span_store_create(cold_building, 16*1024, LGCS_DEFAULT_LRU_BYTES, allocator, cold_format)
	if cs != .Ok do return false
	for span in spans {
		raw := transmute([]u8)span.text
		_, content_id, is_new, bs := content_dedup_bind(&content_store, fmt.tprintf("%s/%s", span.doc_id, span.span_id), 0, max(u64), 1, 0, max(u64), raw, 0, 0)
		if bs != .Ok { cold_span_store_close(&cold); return false }
		if is_new {
			coord, as := cold_span_store_append(&cold, raw)
			if as != .Ok { cold_span_store_close(&cold); return false }
			entry := &content_store.contents[int(content_id)]
			entry.cold_start_chunk, entry.cold_chunk_offset = coord.start_chunk, coord.chunk_offset
			a007_content_local_edges(content_id, span.text, &content_edges)
		}
	}
	if cold_span_store_finalize(&cold) != .Ok { cold_span_store_close(&cold); return false }
	out.cold_bytes, out.cold_chunks = cold.total_bytes, cold.chunk_count
	cold_span_store_close(&cold)
	if !a007_move_replace(cold_building, cold_final) do return false
	size, _ := a008_file_size(cold_final)
	out.cold_file_bytes = size
	out.spans = A006_H0_SPANS
	out.graph_nodes, out.graph_edges, out.cross_chapter_links = u32(len(index.nodes)), u32(len(index.edges)), index.cross_chapter_links
	out.content_edges, out.unique_contents = u32(len(content_edges)), u32(len(content_store.contents))
	// Both raw files plus every decoded JSON string stay resident here.
	out.raw_input_resident_peak_bytes = u64(len(gemma_raw)+len(jina_raw))
	return true
}

// ---------------------------------------------------------------------------
// Store verification: every content row in LGDB01 section 2 is read back from
// LGCS01 through the verified reader and its BLAKE3 must equal the stored
// content digest. Works for format 1 (A007) and format 2 (A008) cold stores.

A008_Store_Verify :: struct {
	status: bool,
	detail: string,
	cold_format: u32,
	contents: u32,
	verified_contents: u32,
	verified_bytes: u64,
	cold_chunks: u32,
	cold_file_bytes: u64,
	disk_bytes_read: u64,
	digest_checks: u64,
}

a008_verify_store :: proc(dir: string, out: ^A008_Store_Verify, allocator := context.allocator) {
	out^ = {}
	index_path := fmt.tprintf("%s/index.lgdb01", dir)
	cold_path := fmt.tprintf("%s/spans.lgcs01", dir)
	size, size_ok := a008_file_size(index_path)
	if !size_ok { out.detail = "index missing"; return }
	contents := make([]u8, int(size), allocator)
	defer delete(contents, allocator)
	n, status := lgdb01_read_verified(index_path, 2, contents)
	if status != .Ok || n%80 != 0 { out.detail = "contents section"; return }
	cold, cs := cold_span_store_open(cold_path, 1024*1024, allocator)
	if cs != .Ok { out.detail = "cold store refused"; return }
	defer cold_span_store_close(&cold)
	out.cold_format, out.cold_chunks = cold.format_version, cold.chunk_count
	out.cold_file_bytes, _ = a008_file_size(cold_path)
	buf := make([]u8, 1 << 20, allocator)
	defer delete(buf, allocator)
	rows := n/80
	out.contents = u32(rows)
	for i in 0..<rows {
		at := i*80
		entry: Content_Entry
		entry.cold_start_chunk = cold_get_u32(contents, at+8)
		entry.cold_chunk_offset = cold_get_u32(contents, at+12)
		entry.raw_byte_len = cold_get_u64(contents, at+16)
		read_n, ok := a008_read_content(&cold, &entry, buf)
		if !ok { out.detail = "cold read"; return }
		digest := ph.blake3_hash(buf[:read_n])
		for k in 0..<32 do if digest[k] != contents[at+48+k] { out.detail = "content digest mismatch"; return }
		out.verified_contents += 1
		out.verified_bytes += u64(read_n)
	}
	out.disk_bytes_read, out.digest_checks = cold.disk_bytes_read, cold.digest_checks
	out.status = out.verified_contents == out.contents && out.contents > 0
}

// ---------------------------------------------------------------------------
// LGDB01 section comparison between two published stores (e.g. A007 r04 vs.
// A008). Section 2 rows are additionally compared with the cold-coordinate
// fields (bytes 8..15 of each 80-byte row) masked out.

A008_Section_Compare :: struct {
	section_id: u32,
	bytes_a, bytes_b: u64,
	identical: bool,
	identical_masked: bool,
	rows_coord_changed: u32,
}

A008_Snapshot_Compare :: struct {
	status: bool,
	sections: [8]A008_Section_Compare,
}

a008_compare_snapshots :: proc(dir_a, dir_b: string, out: ^A008_Snapshot_Compare, allocator := context.allocator) {
	out^ = {}
	path_a := fmt.tprintf("%s/index.lgdb01", dir_a)
	path_b := fmt.tprintf("%s/index.lgdb01", dir_b)
	size_a, ok_a := a008_file_size(path_a)
	size_b, ok_b := a008_file_size(path_b)
	if !ok_a || !ok_b do return
	a := make([]u8, int(size_a), allocator)
	b := make([]u8, int(size_b), allocator)
	defer delete(a, allocator); defer delete(b, allocator)
	for id in 0..<u32(8) {
		na, sa := lgdb01_read_verified(path_a, id, a)
		nb, sb := lgdb01_read_verified(path_b, id, b)
		if sa != .Ok || sb != .Ok do return
		c := &out.sections[id]
		c.section_id, c.bytes_a, c.bytes_b = id, u64(na), u64(nb)
		c.identical = na == nb && slice.equal(a[:na], b[:nb])
		c.identical_masked = c.identical
		if id == 2 && na == nb && na%80 == 0 {
			c.identical_masked = true
			for row in 0..<na/80 {
				at := row*80
				for k in 0..<80 {
					if k >= 8 && k < 16 do continue
					if a[at+k] != b[at+k] { c.identical_masked = false; break }
				}
				if !slice.equal(a[at+8:at+16], b[at+8:at+16]) do c.rows_coord_changed += 1
			}
		}
	}
	out.status = true
}

// ---------------------------------------------------------------------------
// Vector comparisons used by the label-free diagnosis and the CPU/CUDA check.

A008_Vector_Compare :: struct {
	rows: u32,
	max_abs_delta: f64,
	min_cosine, mean_cosine: f64,
	bitwise_identical_rows: u32,
	topk_queries: u32,
	topk_overlap_total: u32,     // sum over queries of |top10(a) n top10(b)|
	topk_identical_sets: u32,
	topk_identical_order: u32,
	topk_min_overlap: u32,
}

a008_normalize_row :: proc(v: []f32, out: []f64) {
	norm := 0.0
	for x in v do norm += f64(x)*f64(x)
	inv := 1.0/math.sqrt(max(norm, 1.0e-30))
	for x, i in v do out[i] = f64(x)*inv
}

// Rows [0,row_count) of a and b are compared elementwise (cosine, max |delta|).
a008_compare_rows :: proc(a, b: []f32, row_count: int, out: ^A008_Vector_Compare) {
	na := make([]f64, SEMANTIC_DIM, context.temp_allocator)
	nb := make([]f64, SEMANTIC_DIM, context.temp_allocator)
	defer delete(na, context.temp_allocator); defer delete(nb, context.temp_allocator)
	out.min_cosine = 2
	sum := 0.0
	for r in 0..<row_count {
		ra, rb := a[r*SEMANTIC_DIM:(r+1)*SEMANTIC_DIM], b[r*SEMANTIC_DIM:(r+1)*SEMANTIC_DIM]
		same := true
		for d in 0..<SEMANTIC_DIM {
			if ra[d] != rb[d] do same = false
			out.max_abs_delta = max(out.max_abs_delta, abs(f64(ra[d])-f64(rb[d])))
		}
		if same do out.bitwise_identical_rows += 1
		a008_normalize_row(ra, na)
		a008_normalize_row(rb, nb)
		cos := 0.0
		for d in 0..<SEMANTIC_DIM do cos += na[d]*nb[d]
		out.min_cosine = min(out.min_cosine, cos)
		sum += cos
	}
	out.rows += u32(row_count)
	if row_count > 0 do out.mean_cosine = sum/f64(row_count)
}

// Exact flat cosine top-10 over span rows, ties by lower row.
a008_flat_top10 :: proc(spans: []f64, span_count: int, query: []f64, top: ^[10]int) {
	best: [10]f64
	for i in 0..<10 { best[i] = -math.inf_f64(1); top[i] = -1 }
	for r in 0..<span_count {
		s := 0.0
		row := spans[r*SEMANTIC_DIM:(r+1)*SEMANTIC_DIM]
		for d in 0..<SEMANTIC_DIM do s += row[d]*query[d]
		if s <= best[9] do continue
		k := 9
		for k > 0 && s > best[k-1] { best[k], top[k] = best[k-1], top[k-1]; k -= 1 }
		best[k], top[k] = s, r
	}
}

a008_normalized_matrix :: proc(v: []f32, rows: int, allocator: mem.Allocator) -> []f64 {
	out := make([]f64, rows*SEMANTIC_DIM, allocator)
	if out == nil do return nil
	for r in 0..<rows do a008_normalize_row(v[r*SEMANTIC_DIM:(r+1)*SEMANTIC_DIM], out[r*SEMANTIC_DIM:(r+1)*SEMANTIC_DIM])
	return out
}

// Compares per-query flat top-10 span sets of two embeddings of the same rows.
// span_a/span_b: span rows; query_a/query_b: query rows (query_count each).
a008_compare_topk :: proc(span_a, span_b: []f32, span_count: int, query_a, query_b: []f32, query_count: int, out: ^A008_Vector_Compare, allocator: mem.Allocator) -> bool {
	sa := a008_normalized_matrix(span_a, span_count, allocator)
	sb := a008_normalized_matrix(span_b, span_count, allocator)
	defer delete(sa, allocator); defer delete(sb, allocator)
	if sa == nil || sb == nil do return false
	qa := make([]f64, SEMANTIC_DIM, allocator)
	qb := make([]f64, SEMANTIC_DIM, allocator)
	defer delete(qa, allocator); defer delete(qb, allocator)
	out.topk_min_overlap = 10
	for q in 0..<query_count {
		a008_normalize_row(query_a[q*SEMANTIC_DIM:(q+1)*SEMANTIC_DIM], qa)
		a008_normalize_row(query_b[q*SEMANTIC_DIM:(q+1)*SEMANTIC_DIM], qb)
		ta, tb: [10]int
		a008_flat_top10(sa, span_count, qa, &ta)
		a008_flat_top10(sb, span_count, qb, &tb)
		overlap: u32
		for x in ta { for y in tb { if x == y { overlap += 1; break } } }
		same_order := true
		for i in 0..<10 do if ta[i] != tb[i] do same_order = false
		out.topk_queries += 1
		out.topk_overlap_total += overlap
		out.topk_min_overlap = min(out.topk_min_overlap, overlap)
		if overlap == 10 do out.topk_identical_sets += 1
		if same_order do out.topk_identical_order += 1
	}
	return true
}

a008_read_f32_file :: proc(path: string, expected_values: int, allocator: mem.Allocator) -> []f32 {
	bytes, err := os.read_entire_file(path, allocator)
	if err != nil do return nil
	if len(bytes) != expected_values*4 { delete(bytes, allocator); return nil }
	return slice.reinterpret([]f32, bytes)
}

// ---------------------------------------------------------------------------
// Label-free diagnosis of the a006 top-10 anomaly. Reads no relevance labels.

A008_Hub_Stats :: struct {
	entity_nodes: u32,
	mention_edges: u32,
	max_entity_degree: u32,
	entities_degree_ge_100: u32,
	entities_degree_ge_1000: u32,
	top_entity_degrees: [10]u32,
	span_edges_in_symbolic_projection: u32,
	entity_edges_in_symbolic_projection: u32,
}

A008_Diagnosis :: struct {
	status: bool,
	failure_stage: u32,
	device: string,
	hubs: A008_Hub_Stats,
	// live Bionic-Jina vs. frozen Jina-v5-nano Q4F16 H0 vectors (same model family)
	live_none_vs_frozen_spans: A008_Vector_Compare,
	live_none_vs_frozen_queries: A008_Vector_Compare,
	live_none_vs_frozen_topk: A008_Vector_Compare,
	live_prefix_vs_frozen_spans: A008_Vector_Compare,
	live_prefix_vs_frozen_queries: A008_Vector_Compare,
	live_prefix_vs_frozen_topk: A008_Vector_Compare,
	live_none_vs_live_prefix_topk: A008_Vector_Compare,
	seconds: f64,
}

a008_hub_stats :: proc(index: ^Graptor_Index, out: ^A008_Hub_Stats, allocator: mem.Allocator) {
	out.entity_nodes = index.entity_nodes
	degree := make([]u32, int(index.entity_nodes), allocator)
	defer delete(degree, allocator)
	for edge, i in index.edges {
		if edge.kind != .Entity_Mention do continue
		out.mention_edges += 1
		degree[int(edge.src-index.span_nodes)] += 1
		if u32(i) < index.span_edge_count do out.entity_edges_in_symbolic_projection += 1
	}
	out.span_edges_in_symbolic_projection = index.span_edge_count
	for d in degree {
		out.max_entity_degree = max(out.max_entity_degree, d)
		if d >= 100 do out.entities_degree_ge_100 += 1
		if d >= 1000 do out.entities_degree_ge_1000 += 1
		k := 9
		if d <= out.top_entity_degrees[9] do continue
		for k > 0 && d > out.top_entity_degrees[k-1] { out.top_entity_degrees[k] = out.top_entity_degrees[k-1]; k -= 1 }
		out.top_entity_degrees[k] = d
	}
}

a008_diagnose_labelfree :: proc(output_dir: string, out: ^A008_Diagnosis, allocator := context.allocator) {
	out^ = {}
	tick := time.tick_now()
	imp := new(A008_Import, allocator)
	defer { a008_import_destroy(imp); free(imp, allocator) }
	if !a008_import_stream(imp, a008_import_options_h0(output_dir), allocator) { out.failure_stage = 1; return }
	a008_hub_stats(&imp.index, &out.hubs, allocator)
	frozen_spans := a008_read_f32_file(A006_H0_VECTORS_JINA, A006_H0_SPANS*SEMANTIC_DIM, allocator)
	frozen_queries := a008_read_f32_file(A006_H0_QUERIES_JINA, A006_H0_QUERIES*SEMANTIC_DIM, allocator)
	defer delete(frozen_spans, allocator); defer delete(frozen_queries, allocator)
	if frozen_spans == nil || frozen_queries == nil { out.failure_stage = 2; return }
	arms := [2]A008_Prefix_Mode{.None, .Jina_V5}
	live: [2][]f32
	defer { for v in live do delete(v, allocator) }
	for arm, i in arms {
		e := new(A008_Embedder, allocator)
		if !a008_embedder_init(e, A006_BIONIC_CRYSTAL, .Cuda_Then_Cpu, A006_H0_SPANS+A006_H0_QUERIES+1, allocator) { a008_embedder_destroy(e); free(e, allocator); out.failure_stage = 3; return }
		out.device = e.device
		_, _, ok := a008_embed_import(e, imp, arm)
		if ok {
			live[i] = make([]f32, len(e.vectors), allocator)
			copy(live[i], e.vectors[:])
		}
		a008_embedder_destroy(e)
		free(e, allocator)
		if !ok { out.failure_stage = 4; return }
	}
	S, Q := A006_H0_SPANS, A006_H0_QUERIES
	pairs := [2]^A008_Vector_Compare{&out.live_none_vs_frozen_spans, &out.live_prefix_vs_frozen_spans}
	qpairs := [2]^A008_Vector_Compare{&out.live_none_vs_frozen_queries, &out.live_prefix_vs_frozen_queries}
	kpairs := [2]^A008_Vector_Compare{&out.live_none_vs_frozen_topk, &out.live_prefix_vs_frozen_topk}
	for i in 0..<2 {
		a008_compare_rows(live[i][:S*SEMANTIC_DIM], frozen_spans, S, pairs[i])
		a008_compare_rows(live[i][S*SEMANTIC_DIM:(S+Q)*SEMANTIC_DIM], frozen_queries, Q, qpairs[i])
		if !a008_compare_topk(live[i][:S*SEMANTIC_DIM], frozen_spans, S, live[i][S*SEMANTIC_DIM:(S+Q)*SEMANTIC_DIM], frozen_queries, Q, kpairs[i], allocator) { out.failure_stage = 5; return }
	}
	if !a008_compare_topk(live[0][:S*SEMANTIC_DIM], live[1][:S*SEMANTIC_DIM], S, live[0][S*SEMANTIC_DIM:(S+Q)*SEMANTIC_DIM], live[1][S*SEMANTIC_DIM:(S+Q)*SEMANTIC_DIM], Q, &out.live_none_vs_live_prefix_topk, allocator) { out.failure_stage = 6; return }
	out.seconds = a008_secs(tick)
	out.status = true
}

// ---------------------------------------------------------------------------
// CPU fallback (cpu_embed_tokens) vs. CUDA on the identical H0 rows.

A008_Device_Compare :: struct {
	status: bool,
	failure_stage: u32,
	prefix: A008_Prefix_Mode,
	cuda_device, cpu_device: string,
	rows: u32,
	cuda_seconds, cpu_seconds: f64,
	cuda_rows_per_second, cpu_rows_per_second: f64,
	all_rows: A008_Vector_Compare,
	topk: A008_Vector_Compare,
	cpu_duplicate_bitwise_identical: bool,
}

a008_compare_devices :: proc(output_dir: string, prefix: A008_Prefix_Mode, out: ^A008_Device_Compare, allocator := context.allocator) {
	out^ = {}
	out.prefix = prefix
	imp := new(A008_Import, allocator)
	defer { a008_import_destroy(imp); free(imp, allocator) }
	if !a008_import_stream(imp, a008_import_options_h0(output_dir), allocator) { out.failure_stage = 1; return }
	devices := [2]A008_Device_Mode{.Cuda_Then_Cpu, .Cpu_Only}
	vec: [2][]f32
	defer { for v in vec do delete(v, allocator) }
	for dev, i in devices {
		e := new(A008_Embedder, allocator)
		if !a008_embedder_init(e, A006_BIONIC_CRYSTAL, dev, A006_H0_SPANS+A006_H0_QUERIES+1, allocator) { a008_embedder_destroy(e); free(e, allocator); out.failure_stage = 2; return }
		if i == 0 { out.cuda_device = e.device } else { out.cpu_device = e.device }
		tick := time.tick_now()
		_, _, ok := a008_embed_import(e, imp, prefix)
		secs := a008_secs(tick)
		if ok {
			vec[i] = make([]f32, len(e.vectors), allocator)
			copy(vec[i], e.vectors[:])
		}
		rows := e.next_row
		a008_embedder_destroy(e)
		free(e, allocator)
		if !ok { out.failure_stage = 3; return }
		out.rows = u32(rows)
		if i == 0 { out.cuda_seconds = secs; out.cuda_rows_per_second = f64(rows)/max(secs, 1e-9) } else { out.cpu_seconds = secs; out.cpu_rows_per_second = f64(rows)/max(secs, 1e-9) }
	}
	if out.cuda_device != "cuda_sm86" { out.failure_stage = 4; return }
	S, Q := A006_H0_SPANS, A006_H0_QUERIES
	a008_compare_rows(vec[0], vec[1], int(out.rows), &out.all_rows)
	if !a008_compare_topk(vec[0][:S*SEMANTIC_DIM], vec[1][:S*SEMANTIC_DIM], S, vec[0][S*SEMANTIC_DIM:(S+Q)*SEMANTIC_DIM], vec[1][S*SEMANTIC_DIM:(S+Q)*SEMANTIC_DIM], Q, &out.topk, allocator) { out.failure_stage = 5; return }
	out.cpu_duplicate_bitwise_identical = slice.equal(vec[1][:SEMANTIC_DIM], vec[1][(int(out.rows)-1)*SEMANTIC_DIM:int(out.rows)*SEMANTIC_DIM])
	out.status = true
}
