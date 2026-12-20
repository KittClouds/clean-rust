package main

import "core:fmt"
import "core:os"
import bq "../src"
import kit "../../kitsune-vault/src"

Live_Check_State :: struct {
	live_gen_by_sym: map[u64]u64,
}

check_symbol_live :: proc(
	vpath: string,
	sym_id: u64,
	generation: u64,
	text_blake3: [32]u8,
	user_data: rawptr,
) -> bool {
	_ = vpath
	_ = text_blake3
	st := (^Live_Check_State)(user_data)
	live_gen, ok := st.live_gen_by_sym[sym_id]
	return ok && live_gen == generation
}

mock_embed_batch :: proc(
	items: []bq.Pending_Item,
	out_vectors: []f32,
	user_data: rawptr,
) -> (embedded_count: int, ok: bool) {
	_ = user_data
	for item, idx in items {
		base := idx * bq.DIMENSION
		axis := int(item.sym_id % 16)
		out_vectors[base+axis] = 1
	}
	return len(items), true
}

main :: proc() {
	root := "C:/bionic-quant-target/bionic-quant-vault-smoke"
	_ = os.remove_all(root)
	defer _ = os.remove_all(root)
	vault, open_err := kit.vault_open(kit.DEFAULT_VAULT_CONFIG(root))
	if open_err != .None {
		fmt.eprintf("vault_open failed: %v\n", open_err)
		os.exit(1)
	}
	defer kit.vault_close(vault)

	row_count := 3
	space_id: bq.Space_ID
	for i in 0..<len(space_id) { space_id[i] = u8(i*7 + 1) }
	vectors := make([]f32, row_count*bq.DIMENSION)
	defer delete(vectors)
	vectors[0] = 1
	vectors[bq.DIMENSION+0] = 0.8
	vectors[bq.DIMENSION+1] = 0.6
	vectors[2*bq.DIMENSION+1] = 1

	keys := make([][32]u8, row_count)
	defer delete(keys)
	for row in 0..<row_count {
		input_text := fmt.aprintf("bionic-quant-vault-smoke-%d", row)
		defer delete(input_text)
		keys[row] = bq.vector_cache_key(input_text,
			"smoke-config", "smoke-space", u32(bq.DIMENSION), "E0_raw_source", "document")
	}
	receipt, commit_err := bq.vault_commit_exact_batch(vault, keys, vectors, "bq-smoke-a001")
	if commit_err != .None || len(receipt.revision_ids) != row_count {
		fmt.eprintf("exact batch commit failed: %v\n", commit_err)
		os.exit(1)
	}
	defer bq.exact_commit_receipt_destroy(&receipt)

	locators := make([]bq.Exact_Locator, row_count)
	defer delete(locators)
	written, locator_status := bq.vault_build_exact_locator_table(vault, receipt.revision_ids, locators)
	if locator_status != .Ok || written != row_count {
		fmt.eprintf("locator resolve failed: %v rows=%d\n", locator_status, written)
		os.exit(1)
	}

	slabs := make([]bq.Slab_32, 1)
	defer delete(slabs)
	plan := bq.hadamard_plan_init(space_id)
	for row in 0..<row_count {
		quantized: bq.Quantized_Vector
		work: [bq.DIMENSION]f32
		vector := vectors[row*bq.DIMENSION:(row+1)*bq.DIMENSION]
		if !bq.quantize_vector_with_plan(vector, plan, &quantized, work[:]) {
			fmt.eprintf("quantization failed on row %d\n", row)
			os.exit(1)
		}
		slabs[0].header.file_id = 1
		slabs[0].header.generation = 1
		metadata := bq.Row_Metadata{
			symbol_id = u64(700+row), row_id = u32(row), acl_mask = 1, norm = quantized.norm,
		}
		if !bq.slab_append(&slabs[0], quantized, metadata) {
			fmt.eprintf("slab append failed on row %d\n", row)
			os.exit(1)
		}
	}

	index := bq.Index_View{
		slabs = slabs,
		exact_locators = locators,
		row_count = u32(row_count),
		space_id = space_id,
	}
	query := vectors[:bq.DIMENSION]
	scratch: bq.Search_Scratch
	stats, search_err := bq.search_top64_vault_exact10(
		index, query, bq.Search_Options{query_acl = 1, result_k = 10}, vault, nil, &scratch,
	)
	if search_err != .None || scratch.result_len == 0 || scratch.results[0].row_id != 0 ||
		scratch.results[0].symbol_id != 700 || stats.candidates_kept != u32(row_count) {
		fmt.eprintf("Vault exact rerank failed: %v candidates=%d results=%d\n", search_err, stats.candidates_kept, scratch.result_len)
		os.exit(1)
	}

	// Exercise BC1 SQLite pending_queue enqueue, reconcile, and batched flush -> CoW directory.
	if q_err := bq.pending_queue_init(vault); q_err != .None {
		fmt.eprintf("pending_queue_init failed: %v\n", q_err)
		os.exit(1)
	}
	pending_inputs := []bq.Pending_Item_Input{
		{vpath = "src/a.rs", sym_id = 900, e1_text = "fn live_alpha()", file_id = 10, acl_mask = 1, generation = 2},
		{vpath = "src/a.rs", sym_id = 901, e1_text = "fn deleted_beta()", file_id = 10, acl_mask = 1, generation = 1},
		{vpath = "src/b.rs", sym_id = 902, e1_text = "fn superseded_gamma()", file_id = 11, acl_mask = 1, generation = 1},
		{vpath = "src/b.rs", sym_id = 903, e1_text = "fn live_delta()", file_id = 11, acl_mask = 1, generation = 3},
	}
	if enq_err := bq.pending_queue_enqueue(vault, pending_inputs); enq_err != .None {
		fmt.eprintf("pending_queue_enqueue failed: %v\n", enq_err)
		os.exit(1)
	}

	live_state := Live_Check_State{live_gen_by_sym = make(map[u64]u64)}
	defer delete(live_state.live_gen_by_sym)
	live_state.live_gen_by_sym[900] = 2
	live_state.live_gen_by_sym[902] = 2 // generation mismatch -> superseded
	live_state.live_gen_by_sym[903] = 3 // 901 missing -> deleted

	pruned, rec_err := bq.reconcile_pending_against_live(vault, check_symbol_live, &live_state)
	if rec_err != .None || pruned != 2 {
		fmt.eprintf("reconcile_pending_against_live failed: pruned=%d err=%v\n", pruned, rec_err)
		os.exit(1)
	}

	dir := bq.cow_directory_init(space_id, true, 20)
	defer { _ = bq.cow_directory_destroy(&dir) }

	drained, flush_err := bq.flush_pending_to_vault_and_directory(
		vault, &dir, "smoke-config", "smoke-space", "E1_sig_and_doc", "document",
		"bq-flush", 2, mock_embed_batch, nil,
	)
	if flush_err != .None || drained != 2 {
		fmt.eprintf("flush_pending_to_vault_and_directory failed: drained=%d err=%v\n", drained, flush_err)
		os.exit(1)
	}

	rem_count, cnt_err := bq.pending_queue_count(vault)
	if cnt_err != .None || rem_count != 0 {
		fmt.eprintf("pending_queue_count expected 0 got %d err=%v\n", rem_count, cnt_err)
		os.exit(1)
	}

	snap, snap_ok := bq.cow_acquire(&dir, 0)
	if !snap_ok || snap.root.view.row_count != 2 {
		fmt.eprintf("cow_acquire failed or unexpected row_count=%d\n", snap.root.view.row_count)
		os.exit(1)
	}
	defer bq.cow_release(&dir, snap)

	q_pending: [bq.DIMENSION]f32
	q_pending[900 % 16] = 1
	p_stats, p_err := bq.search_top64_vault_exact10(
		snap.root.view, q_pending[:], bq.Search_Options{query_acl = 1, result_k = 5}, vault, nil, &scratch,
	)
	if p_err != .None || scratch.result_len == 0 || scratch.results[0].symbol_id != 900 || p_stats.candidates_kept != 2 {
		fmt.eprintf("pending drain vault search failed: %v sym=%d\n", p_err, scratch.results[0].symbol_id)
		os.exit(1)
	}

	fmt.printf("BionicQuant BC0+BC1 smoke passed: committed=%d direct_locators=%d candidates=%d winner=%d score=%.6f pending_pruned=%d pending_drained=%d\n",
		row_count, written, stats.candidates_kept, scratch.results[0].row_id, scratch.results[0].score, pruned, drained)
}
