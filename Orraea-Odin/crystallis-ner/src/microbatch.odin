package crystallis_ner

MAX_MICROBATCH_SIZE :: 8

Microbatch_Workspace :: struct {
	order:         []int,
	seq_lengths:   []int,
	word_counts:   []int,
	word_buckets:  []int,
	input_ids:     []i32,
	attn_mask:     []i32,
	word_idx:      []i32,
	word_mask:     []i32,
	query_idx:     []i32,
	query_mask:    []i32,
	num_words:     []i32,
	max_batch:     int,
	max_q:         int,
}

microbatch_workspace_init :: proc(w: ^Microbatch_Workspace, window_count, max_batch, max_q: int, allocator := context.allocator) -> bool {
	if w == nil || window_count <= 0 || max_batch <= 0 || max_batch > MAX_MICROBATCH_SIZE || max_q <= 0 do return false
	w^ = {}
	w.max_batch = max_batch
	w.max_q = max_q
	w.order = make([]int, window_count, allocator)
	w.seq_lengths = make([]int, window_count, allocator)
	w.word_counts = make([]int, window_count, allocator)
	w.word_buckets = make([]int, window_count, allocator)
	w.input_ids = make([]i32, max_batch*MAX_SEQ_LEN, allocator)
	w.attn_mask = make([]i32, max_batch*MAX_SEQ_LEN, allocator)
	w.word_idx = make([]i32, max_batch*MAX_SEQ_LEN, allocator)
	w.word_mask = make([]i32, max_batch*MAX_SEQ_LEN, allocator)
	w.query_idx = make([]i32, max_batch*max_q, allocator)
	w.query_mask = make([]i32, max_batch*max_q, allocator)
	w.num_words = make([]i32, max_batch, allocator)
	return true
}

microbatch_workspace_destroy :: proc(w: ^Microbatch_Workspace) {
	if w == nil do return
	if len(w.order) > 0 do delete(w.order)
	if len(w.seq_lengths) > 0 do delete(w.seq_lengths)
	if len(w.word_counts) > 0 do delete(w.word_counts)
	if len(w.word_buckets) > 0 do delete(w.word_buckets)
	if len(w.input_ids) > 0 do delete(w.input_ids)
	if len(w.attn_mask) > 0 do delete(w.attn_mask)
	if len(w.word_idx) > 0 do delete(w.word_idx)
	if len(w.word_mask) > 0 do delete(w.word_mask)
	if len(w.query_idx) > 0 do delete(w.query_idx)
	if len(w.query_mask) > 0 do delete(w.query_mask)
	if len(w.num_words) > 0 do delete(w.num_words)
	w^ = {}
}

@(private)
microbatch_sort_order :: proc(w: ^Microbatch_Workspace, count: int) {
	for i in 1..<count {
		key := w.order[i]
		key_len := w.seq_lengths[key]
		j := i
		for j > 0 {
			prev := w.order[j-1]
			prev_len := w.seq_lengths[prev]
			if prev_len < key_len || (prev_len == key_len && prev < key) do break
			w.order[j] = prev
			j -= 1
		}
		w.order[j] = key
	}
}

@(private)
microbatch_zero_i32 :: proc(values: []i32) {
	for i in 0..<len(values) { values[i] = 0 }
}

// Sort by encoded length, pad each group to one shared sequence/word bucket,
// execute one CUDA forward per microbatch, then scatter decoded outputs back to input order.
gpu_extract_windows_batched :: proc(
	e: ^Gpu_Engine,
	texts: []string,
	labels: []string,
	scratches: []Ner_Scratch,
	w: ^Microbatch_Workspace,
	threshold: f32 = 0.5,
	use_abstention := true,
) -> bool {
	if e == nil || w == nil || len(texts) == 0 || len(texts) > len(w.order) || len(texts) > len(scratches) ||
	   len(labels) == 0 || len(labels) > w.max_q || e.max_batch != w.max_batch {
		return false
	}
	N := len(texts)
	Q := len(labels)

	for i := 0; i < N; i += 1 {
		w.order[i] = i
		_, _, nw, word_bucket := pack_window(&e.crystal.tok, texts[i], labels, &scratches[i])
		if len(scratches[i].input_ids) <= 0 || len(scratches[i].input_ids) > MAX_SEQ_LEN do return false
		w.seq_lengths[i] = len(scratches[i].input_ids)
		w.word_counts[i] = nw
		w.word_buckets[i] = word_bucket
		free_all(context.temp_allocator)
	}
	microbatch_sort_order(w, N)

	for base := 0; base < N; base += w.max_batch {
		real_count := min(w.max_batch, N-base)
		max_tokens := 0
		W := 1
		for slot := 0; slot < real_count; slot += 1 {
			idx := w.order[base+slot]
			max_tokens = max(max_tokens, w.seq_lengths[idx])
			W = max(W, w.word_buckets[idx])
		}
		S := pick_length_bucket(max_tokens)
		if max_tokens > S || S > MAX_SEQ_LEN || W > MAX_SEQ_LEN do return false
		BS := w.max_batch * S
		BW := w.max_batch * W
		BQ := w.max_batch * Q
		microbatch_zero_i32(w.input_ids[:BS])
		microbatch_zero_i32(w.attn_mask[:BS])
		microbatch_zero_i32(w.word_idx[:BW])
		microbatch_zero_i32(w.word_mask[:BW])
		microbatch_zero_i32(w.query_idx[:BQ])
		microbatch_zero_i32(w.query_mask[:BQ])
		microbatch_zero_i32(w.num_words[:w.max_batch])

		for slot := 0; slot < real_count; slot += 1 {
			idx := w.order[base+slot]
			s := &scratches[idx]
			seq_start := slot*S
			n_tok := len(s.input_ids)
			copy(w.input_ids[seq_start:seq_start+n_tok], s.input_ids[:])
			copy(w.attn_mask[seq_start:seq_start+n_tok], s.attn_mask[:])
			word_start := slot*W
			copy(w.word_idx[word_start:word_start+len(s.word_idx)], s.word_idx[:])
			copy(w.word_mask[word_start:word_start+len(s.word_mask)], s.word_mask[:])
			query_start := slot*Q
			copy(w.query_idx[query_start:query_start+Q], s.query_idx[:Q])
			copy(w.query_mask[query_start:query_start+Q], s.query_mask[:Q])
			w.num_words[slot] = i32(w.word_counts[idx])
		}

		pair_logits, null_logits, cand_s, cand_e, cand_v, ok := gpu_engine_forward_batch(
			e, w.max_batch, S, W, Q,
			w.input_ids[:BS], w.attn_mask[:BS], w.word_idx[:BW], w.word_mask[:BW],
			w.query_idx[:BQ], w.query_mask[:BQ], w.num_words[:w.max_batch],
		)
		if !ok do return false

		for slot := 0; slot < real_count; slot += 1 {
			idx := w.order[base+slot]
			logit_start := slot*Q*POOL_SIZE
			logit_end := logit_start + Q*POOL_SIZE
			null_start := slot*Q
			cand_start := slot*POOL_SIZE
			cand_end := cand_start + POOL_SIZE
			decode_flat_mentions(
				texts[idx], labels, scratches[idx].words[:],
				pair_logits[logit_start:logit_end], null_logits[null_start:null_start+Q],
				cand_s[cand_start:cand_end], cand_e[cand_start:cand_end], cand_v[cand_start:cand_end],
				threshold, use_abstention, &scratches[idx],
			)
		}
	}
	return true
}
