package bionic_jina

import bq "../../bionic-quant/src"

// Direct zero-copy Odin seam: tokenizes texts with Bpe_Tokenizer, runs GPU G5 + fused
// k_final_pool_mrl_and_tq4 (768-D L2 + H*D + TQ4 codes + BQ1 sign planes), and
// commits finished rows straight into bionic_quant.Cow_Directory with zero named pipes.
jina_embed_into_bionic_quant :: proc(
	eng: ^Gpu_Engine,
	c: ^Crystal,
	bpe: ^Bpe_Tokenizer,
	tok_scratch: ^Bpe_Scratch,
	dir: ^bq.Cow_Directory,
	file_id: u32,
	symbol_ids: []u64,
	acl_masks: []u64,
	texts: []string,
	locators: []bq.Exact_Locator = nil,
	publish := true,
) -> (committed: int, ok: bool) {
	n := len(texts)
	if n == 0 do return 0, true
	if len(symbol_ids) != n || len(acl_masks) != n do return 0, false
	if len(locators) > 0 && len(locators) != n do return 0, false

	// Align GPU BQ signs to dir.space_id once if caller swapped directories
	if !gpu_engine_set_bq_space(eng, dir.space_id) do return 0, false

	max_b := min(eng.max_seqs, DEFAULT_GPU_MICROBATCH_SEQS)
	max_t := min(eng.max_tokens, DEFAULT_GPU_MICROBATCH_TOKENS)

	rows_buf := make([]bq.Directory_Prequantized_Row, n, context.temp_allocator)
	vecs_f32 := make([]f32, n * bq.DIMENSION, context.temp_allocator)
	tq4_buf  := make([]u8, max_b * bq.PACKED_BYTES, context.temp_allocator)
	bq1_buf  := make([]u8, max_b * bq.SIGN_PLANE_BYTES, context.temp_allocator)

	// Tokenize each text once (reusable arena allocation in temp_allocator)
	all_toks := make([][]i32, n, context.temp_allocator)
	for i in 0..<n {
		encoded := bpe_encode(bpe, texts[i], tok_scratch, MAX_SEQ_LEN, true)
		cp := make([]i32, len(encoded), context.temp_allocator)
		copy(cp, encoded)
		all_toks[i] = cp
	}

	idx := 0
	for idx < n {
		b_count := 0
		t_sum := 0
		for idx + b_count < n && b_count < max_b {
			sl := max(1, len(all_toks[idx + b_count]))
			if b_count > 0 && t_sum + sl > max_t do break
			t_sum += sl
			b_count += 1
		}
		if b_count == 0 do return 0, false

		sub_f32 := vecs_f32[idx * bq.DIMENSION : (idx + b_count) * bq.DIMENSION]
		if !gpu_embed_tokens_and_tq4(eng, c, all_toks[idx : idx + b_count], sub_f32, tq4_buf, bq1_buf) {
			return 0, false
		}

		for j in 0..<b_count {
			gi := idx + j
			row := bq.Directory_Prequantized_Row{
				symbol_id = symbol_ids[gi],
				acl_mask  = acl_masks[gi],
				vector    = vecs_f32[gi * bq.DIMENSION : (gi + 1) * bq.DIMENSION],
				norm      = 1.0, // GPU output is already unit-L2 normalized
			}
			copy(row.codes[:], tq4_buf[j * bq.PACKED_BYTES : (j + 1) * bq.PACKED_BYTES])
			copy(row.bq1_bits[:], bq1_buf[j * bq.SIGN_PLANE_BYTES : (j + 1) * bq.SIGN_PLANE_BYTES])
			if len(locators) > 0 {
				row.locator = locators[gi]
				row.has_locator = true
			}
			rows_buf[gi] = row
		}
		idx += b_count
	}

	_, up_ok := bq.cow_upsert_prequantized_file(dir, file_id, rows_buf, publish)
	if !up_ok do return 0, false
	return n, true
}
