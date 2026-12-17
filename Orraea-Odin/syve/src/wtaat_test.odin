package syve

import "core:fmt"
import "core:testing"

// Windowed TAAT must (a) skip windows whose bound is strictly < theta, and (b) stay bit-identical to Exhaustive_TAAT.
@(test)
test_windowed_taat_skips_and_parity :: proc(t: ^testing.T) {
	N :: 6000
	docs := make([]Raw_Doc, N, context.temp_allocator)
	p0 := make([]Raw_Posting, N, context.temp_allocator)
	p1 := make([dynamic]Raw_Posting, 0, N, context.temp_allocator)
	for i in 0 ..< N {
		docs[i] = Raw_Doc{ext_doc_id = u32(i), acl_mask = 0x1, field_len = {2, 8, 4, 200}}
		// First 128 docs carry a very strong match; everything after is a weak single-tf match.
		tf := u16(40) if i < 128 else u16(1)
		p0[i] = Raw_Posting{u32(i), {0, 0, 0, tf}}
		if i % 3 == 0 do append(&p1, Raw_Posting{u32(i), {0, 0, 0, 1}})
	}
	terms := []Raw_Term_Input{{0x11, p0}, {0x12, p1[:]}}
	weights := [MAX_FIELDS]f32{4.0, 2.0, 1.5, 1.0}
	out_t := make([dynamic]Scored_Hit, 0, 64)
	out_w := make([dynamic]Scored_Hit, 0, 64)
	defer { delete(out_t); delete(out_w) }

	for sc in ([]Scorer_Kind{.SLGD_F_Plus, .BSPL_F_Plus, .LXQ_Plus, .BXQ_Plus, .MLM_QLD_Bits}) {
		idx := syve_build_index(docs, terms, weights, sc)
		defer syve_index_destroy(&idx)
		idx.adaptive_cfg.wtaat_window = 256
		ws := workspace_init(idx.num_docs, 64)
		defer workspace_destroy(&ws)

		q := [2]Query_Term{{0, 1.0, 0}, {1, 1.0, 0}}
		_ = syve_search(&idx, &ws, q[:], max(u64), 10, sc, .Exhaustive_TAAT, &out_t)
		st := syve_search(&idx, &ws, q[:], max(u64), 10, sc, .Windowed_TAAT, &out_w)

		testing.expect(t, st.blocks_bound_skipped > 0, fmt.tprintf("window skip expected on %v, got %d", sc, st.blocks_bound_skipped))
		testing.expect_value(t, len(out_w), len(out_t))
		for i in 0 ..< min(len(out_w), len(out_t)) {
			testing.expect_value(t, out_w[i].doc_id, out_t[i].doc_id)
			testing.expect_value(t, out_w[i].order_key, out_t[i].order_key)
		}
		// Windowed path must decode strictly fewer blocks than it would without skipping.
		testing.expect(t, st.blocks_decoded < st.blocks_total, fmt.tprintf("windowed decoded %d of %d blocks on %v", st.blocks_decoded, st.blocks_total, sc))
	}
}

// ACL skip accounting is per posting block, not per window: each 128-doc block spans two 64-doc windows here.
@(test)
test_windowed_acl_skips_count_each_block_once :: proc(t: ^testing.T) {
	N :: BLOCK_SIZE * 4
	docs := make([]Raw_Doc, N, context.temp_allocator)
	posts := make([]Raw_Posting, N, context.temp_allocator)
	for i in 0 ..< N {
		docs[i] = Raw_Doc{ext_doc_id = u32(i), acl_mask = 0x01, field_len = {1, 1, 1, 32}}
		posts[i] = Raw_Posting{u32(i), {0, 0, 0, 1}}
	}
	terms := [1]Raw_Term_Input{{0xAC2, posts}}
	idx := syve_build_index(docs, terms[:], [MAX_FIELDS]f32{1, 1, 1, 1}, .BXQ_Plus)
	defer syve_index_destroy(&idx)
	idx.adaptive_cfg.wtaat_window = 64
	ws := workspace_init(idx.num_docs, 16)
	defer workspace_destroy(&ws)
	q := [1]Query_Term{{0, 1.0, 0}}
	out := make([dynamic]Scored_Hit, 0, 16)
	defer delete(out)

	st := syve_search(&idx, &ws, q[:], 0x02, 10, .BXQ_Plus, .Windowed_TAAT, &out)
	testing.expect_value(t, st.blocks_total, u64(4))
	testing.expect_value(t, st.blocks_acl_skipped, st.blocks_total)
	testing.expect_value(t, len(out), 0)
}

// Automatic routing stays on the measured winner until windowed routing has a stable query-class win.
@(test)
test_adaptive_uses_dense_simd_taat_after_crossover :: proc(t: ^testing.T) {
	N :: 512
	docs := make([]Raw_Doc, N, context.temp_allocator)
	posts := make([]Raw_Posting, N, context.temp_allocator)
	for i in 0 ..< N {
		docs[i] = Raw_Doc{ext_doc_id = u32(i), acl_mask = 0x01, field_len = {1, 1, 1, 32}}
		posts[i] = Raw_Posting{u32(i), {0, 0, 0, 1}}
	}
	terms := [1]Raw_Term_Input{{0xAC3, posts}}
	idx := syve_build_index(docs, terms[:], [MAX_FIELDS]f32{1, 1, 1, 1}, .BXQ_Plus)
	defer syve_index_destroy(&idx)
	ws := workspace_init(idx.num_docs, 16)
	defer workspace_destroy(&ws)
	q := [1]Query_Term{{0, 1.0, 0}}
	out_adaptive := make([dynamic]Scored_Hit, 0, 16)
	out_exact := make([dynamic]Scored_Hit, 0, 16)
	defer delete(out_adaptive)
	defer delete(out_exact)

	st := syve_search(&idx, &ws, q[:], 0x01, 10, .BXQ_Plus, .Adaptive, &out_adaptive)
	testing.expect_value(t, st.mode_used, Traversal_Mode.Exhaustive_TAAT)
	_ = syve_search(&idx, &ws, q[:], 0x01, 10, .BXQ_Plus, .Exhaustive_TAAT, &out_exact)
	testing.expect_value(t, len(out_adaptive), len(out_exact))
	for i in 0 ..< min(len(out_adaptive), len(out_exact)) {
		testing.expect_value(t, out_adaptive[i].doc_id, out_exact[i].doc_id)
		testing.expect_value(t, out_adaptive[i].order_key, out_exact[i].order_key)
		testing.expect_value(t, transmute(u32)out_adaptive[i].score, transmute(u32)out_exact[i].score)
	}
}
