package looking_glass_db

import "core:mem"
import bj "../../bionic-jina/src"

// Streaming Bionic-Jina embedder. Rows are fed one text at a time and batched
// with exactly the A006 greedy rule (at most 24 sequences, at most 2048 budget
// tokens, at least one sequence per batch), so the batch shapes - and hence
// the GPU outputs - match the A006/A007 whole-corpus path for the same texts.

A008_EMBED_MAX_SEQS :: 24
A008_EMBED_MAX_TOKENS :: 2048

A008_Prefix_Mode :: enum u8 { None, Jina_V5 }
A008_Device_Mode :: enum u8 { Cuda_Then_Cpu, Cpu_Only }

// Jina v5 retrieval prompts as used by the pinned frozen Jina H0 vectors
// (program-infrastructure kammi-embed Family::JinaV5 prefixes()).
a008_query_prefix :: proc(mode: A008_Prefix_Mode) -> string { return "Query: " if mode == .Jina_V5 else "" }
a008_doc_prefix :: proc(mode: A008_Prefix_Mode) -> string { return "Document: " if mode == .Jina_V5 else "" }

A008_Embedder :: struct {
	allocator: mem.Allocator,
	crystal: bj.Crystal,
	tokenizer: bj.Bpe_Tokenizer,
	scratch: bj.Bpe_Scratch,
	gpu: bj.Gpu_Engine,
	cpu: bj.Cpu_Engine,
	crystal_ready, tokenizer_ready, scratch_ready, gpu_ready, cpu_ready: bool,
	device: string,
	text_buf: [dynamic]u8,
	pending_tokens: [dynamic]i32,
	pending_ranges: [A008_EMBED_MAX_SEQS]A006_Token_Range,
	pending_count, pending_budget, pending_first_row: int,
	next_row: int,
	vectors: [dynamic]f32,
	truncated, batches: u32,
	tokens: u64,
	failed: bool,
}

// e must be heap-allocated by the caller (it embeds several KiB of engine state).
a008_embedder_init :: proc(e: ^A008_Embedder, crystal_path: string, device: A008_Device_Mode, row_hint: int, allocator: mem.Allocator) -> bool {
	if e == nil do return false
	e.allocator = allocator
	e.device = "unavailable"
	e.text_buf = make([dynamic]u8, 0, 4096, allocator)
	e.pending_tokens = make([dynamic]i32, 0, A008_EMBED_MAX_TOKENS+bj.MAX_SEQ_LEN, allocator)
	e.vectors = make([dynamic]f32, 0, max(row_hint, 1)*SEMANTIC_DIM, allocator)
	crystal, crystal_ok := bj.crystal_open(crystal_path, true, true, allocator)
	if !crystal_ok do return false
	e.crystal, e.crystal_ready = crystal, true
	if !bj.bpe_tokenizer_init(&e.tokenizer, e.crystal.bpe_raw, allocator) do return false
	e.tokenizer_ready = true
	bj.bpe_scratch_init(&e.scratch, allocator)
	e.scratch_ready = true
	if device == .Cuda_Then_Cpu {
		e.gpu_ready = bj.gpu_engine_init(&e.gpu, &e.crystal, A008_EMBED_MAX_SEQS, A008_EMBED_MAX_TOKENS, true, allocator)
		if e.gpu_ready { e.device = "cuda_sm86"; return true }
	}
	e.cpu_ready = bj.cpu_engine_init(&e.cpu, &e.crystal, .P3_Packed_Cpu, bj.CPU_DEFAULT_THREADS, A008_EMBED_MAX_TOKENS, allocator)
	if !e.cpu_ready do return false
	e.device = "cpu_avx2"
	return true
}

a008_embedder_destroy :: proc(e: ^A008_Embedder) {
	if e == nil do return
	if e.gpu_ready do bj.gpu_engine_destroy(&e.gpu)
	if e.cpu_ready do bj.cpu_engine_destroy(&e.cpu)
	if e.scratch_ready do bj.bpe_scratch_destroy(&e.scratch)
	if e.tokenizer_ready do bj.bpe_tokenizer_destroy(&e.tokenizer)
	if e.crystal_ready do bj.crystal_destroy(&e.crystal, e.allocator)
	delete(e.text_buf); delete(e.pending_tokens); delete(e.vectors)
	e.gpu_ready, e.cpu_ready, e.scratch_ready, e.tokenizer_ready, e.crystal_ready = false, false, false, false, false
}

a008_embedder_flush :: proc(e: ^A008_Embedder) -> bool {
	if e.failed do return false
	if e.pending_count == 0 do return true
	count := e.pending_count
	need := (e.pending_first_row+count)*SEMANTIC_DIM
	if len(e.vectors) < need {
		if resize(&e.vectors, need) != nil { e.failed = true; return false }
	}
	seqs := make([][]i32, count, context.temp_allocator)
	for j in 0..<count {
		r := e.pending_ranges[j]
		seqs[j] = e.pending_tokens[int(r.start):int(r.start+r.count)]
	}
	sub := e.vectors[e.pending_first_row*SEMANTIC_DIM:(e.pending_first_row+count)*SEMANTIC_DIM]
	ok := bj.gpu_embed_tokens(&e.gpu, &e.crystal, seqs, SEMANTIC_DIM, sub) if e.gpu_ready else bj.cpu_embed_tokens(&e.cpu, &e.crystal, seqs, SEMANTIC_DIM, sub)
	delete(seqs, context.temp_allocator)
	if !ok { e.failed = true; return false }
	e.batches += 1
	e.pending_first_row += count
	e.pending_count, e.pending_budget = 0, 0
	clear(&e.pending_tokens)
	return true
}

a008_embedder_add :: proc(e: ^A008_Embedder, prefix: string, text: []u8) -> bool {
	if e.failed || (!e.gpu_ready && !e.cpu_ready) do return false
	clear(&e.text_buf)
	append(&e.text_buf, ..transmute([]u8)prefix)
	append(&e.text_buf, ..text)
	encoded := bj.bpe_encode(&e.tokenizer, string(e.text_buf[:]), &e.scratch, bj.MAX_SEQ_LEN, true)
	if len(encoded) == bj.MAX_SEQ_LEN do e.truncated += 1
	candidate := max(1, len(encoded))
	if e.pending_count > 0 && (e.pending_count == A008_EMBED_MAX_SEQS || e.pending_budget+candidate > A008_EMBED_MAX_TOKENS) {
		if !a008_embedder_flush(e) do return false
	}
	if e.pending_count == 0 do e.pending_first_row = e.next_row
	e.pending_ranges[e.pending_count] = A006_Token_Range{start = u32(len(e.pending_tokens)), count = u32(len(encoded))}
	append(&e.pending_tokens, ..encoded)
	e.pending_count += 1
	e.pending_budget += candidate
	e.next_row += 1
	e.tokens += u64(len(encoded))
	return true
}

// Feeds every span (re-read from the verified cold store, in row order), then
// every query, then the row-0 duplicate probe, matching the A006 row layout:
// [spans | queries | duplicate of span 0].
a008_embed_import :: proc(e: ^A008_Embedder, imp: ^A008_Import, prefix: A008_Prefix_Mode, cold_lru_bytes: u64 = 1024*1024) -> (cold_disk_bytes: u64, cold_digest_checks: u64, ok: bool) {
	if e == nil || imp == nil || len(imp.content_ids) == 0 do return 0, 0, false
	cold, cs := cold_span_store_open(imp.cold_final_path, cold_lru_bytes, imp.allocator)
	if cs != .Ok do return 0, 0, false
	defer cold_span_store_close(&cold)
	max_len: u64
	for c in imp.content_store.contents do max_len = max(max_len, c.raw_byte_len)
	buf := make([]u8, int(max_len), imp.allocator)
	if buf == nil && max_len > 0 do return 0, 0, false
	defer delete(buf, imp.allocator)
	doc_prefix := a008_doc_prefix(prefix)
	for content_id in imp.content_ids {
		n, read_ok := a008_read_content(&cold, &imp.content_store.contents[int(content_id)], buf)
		if !read_ok || !a008_embedder_add(e, doc_prefix, buf[:n]) do return cold.disk_bytes_read, cold.digest_checks, false
	}
	query_prefix := a008_query_prefix(prefix)
	for q in imp.queries {
		if !a008_embedder_add(e, query_prefix, transmute([]u8)q.text) do return cold.disk_bytes_read, cold.digest_checks, false
	}
	n0, read0 := a008_read_content(&cold, &imp.content_store.contents[int(imp.content_ids[0])], buf)
	if !read0 || !a008_embedder_add(e, doc_prefix, buf[:n0]) do return cold.disk_bytes_read, cold.digest_checks, false
	if !a008_embedder_flush(e) do return cold.disk_bytes_read, cold.digest_checks, false
	return cold.disk_bytes_read, cold.digest_checks, len(e.vectors) == e.next_row*SEMANTIC_DIM
}

a008_read_content :: proc(cold: ^Cold_Span_Store, entry: ^Content_Entry, buf: []u8) -> (int, bool) {
	if entry.raw_byte_len > u64(len(buf)) do return 0, false
	coord := Cold_Span_Coord{start_chunk = entry.cold_start_chunk, chunk_offset = entry.cold_chunk_offset, byte_len = entry.raw_byte_len}
	n, status := cold_span_read_verified(cold, coord, 0, entry.raw_byte_len, buf)
	return n, status == .Ok && u64(n) == entry.raw_byte_len
}
