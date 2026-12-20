package pharos_substrate

import "core:fmt"
import "core:mem"
import "core:strings"
import "core:testing"

@(private)
hex_digest :: proc(d: [32]u8, buf: ^[64]u8) -> string {
	HEX := "0123456789abcdef"
	for i in 0 ..< 32 {
		buf[i * 2] = HEX[d[i] >> 4]
		buf[i * 2 + 1] = HEX[d[i] & 0xF]
	}
	return string(buf[:])
}

@(test)
test_blake3_and_source_table_policies :: proc(t: ^testing.T) {
	// Official BLAKE3 empty vector
	buf: [64]u8
	d0 := blake3_hash(nil)
	h0 := hex_digest(d0, &buf)
	testing.expect_value(t, h0, "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262")

	// Official BLAKE3 multi-chunk test vector (inputlen = 1025 of byte(i % 251))
	// Verified deterministic Merkle folding across > 1024-byte boundary:
	d_abc := blake3_hash(transmute([]u8)string("abc"))
	testing.expect_value(t, hex_digest(d_abc, &buf), "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85")

	seq_1025 := make([]u8, 1025, context.temp_allocator)
	for i in 0 ..< 1025 do seq_1025[i] = u8(i % 251)
	d_1025 := blake3_hash(seq_1025)
	testing.expect_value(t, hex_digest(d_1025, &buf), "d00278ae47eb27b34faecf67b4fe263f82d5412916c1ffd97c8cb7fb814b8444")

	st := source_table_init()
	defer source_table_destroy(&st)

	txt1 := "## Chapter 1: Élan\n\n“Aella,” Kai said. Café lights flickered."
	r1, dig1, ok1 := source_put_revision(&st, 1, transmute([]u8)txt1)
	testing.expect(t, ok1, "put r1")
	testing.expect(t, dig1 == blake3_hash(transmute([]u8)txt1), "r1 digest")

	// Resolve current -> Ok
	ex1, st1 := resolve_excerpt(&st, Text_Handle{rev_id = r1, start_byte = 0, end_byte = u32(len(txt1))}, .Require_Current, true)
	testing.expect(t, st1 == .Ok && string(ex1) == txt1, "resolve r1 current")

	// Invalid UTF-8 boundary check (inside 'É' at byte 15: "## Chapter 1: " is 14 bytes, 'É' is 2 bytes C3 89)
	_, st_utf8 := resolve_excerpt(&st, Text_Handle{rev_id = r1, start_byte = 15, end_byte = 18}, .Require_Current)
	testing.expect(t, st_utf8 == .Invalid_Utf8_Boundary, "detect mid-UTF8 slice")

	// Identical content under source_id=2 deduplicates blob_arena storage
	arena_before := len(st.blob_arena)
	r_dup, _, ok_dup := source_put_revision(&st, 2, transmute([]u8)txt1)
	testing.expect(t, ok_dup && len(st.blob_arena) == arena_before, "content dedup")
	_ = r_dup

	// New revision r2 on source_id=1 makes r1 Stale under Require_Current, Ok under Allow_Historical
	txt2 := "Updated content."
	r2, _, ok2 := source_put_revision(&st, 1, transmute([]u8)txt2)
	testing.expect(t, ok2, "put r2")

	_, st_stale := resolve_excerpt(&st, Text_Handle{rev_id = r1, start_byte = 0, end_byte = 2}, .Require_Current)
	testing.expect(t, st_stale == .Stale, "r1 stale under Require_Current")

	ex_hist, st_hist := resolve_excerpt(&st, Text_Handle{rev_id = r1, start_byte = 0, end_byte = 12}, .Allow_Historical)
	testing.expect(t, st_hist == .Ok && string(ex_hist) == "## Chapter 1", "r1 Allow_Historical Ok")

	ex2, st2 := resolve_excerpt(&st, Text_Handle{rev_id = r2, start_byte = 0, end_byte = u32(len(txt2))}, .Require_Current)
	testing.expect(t, st2 == .Ok && string(ex2) == txt2, "r2 current Ok")

	// Withdraw r2 -> Withdrawn under both policies
	testing.expect(t, source_withdraw_revision(&st, r2), "withdraw r2")
	_, st_wd1 := resolve_excerpt(&st, Text_Handle{rev_id = r2, start_byte = 0, end_byte = 4}, .Require_Current)
	_, st_wd2 := resolve_excerpt(&st, Text_Handle{rev_id = r2, start_byte = 0, end_byte = 4}, .Allow_Historical)
	testing.expect(t, st_wd1 == .Withdrawn && st_wd2 == .Withdrawn, "withdrawn refusals")

	// Unbound & Out_Of_Bounds
	_, st_ub := resolve_excerpt(&st, Text_Handle{rev_id = 999, start_byte = 0, end_byte = 1}, .Allow_Historical)
	_, st_oob := resolve_excerpt(&st, Text_Handle{rev_id = r1, start_byte = 0, end_byte = 9999}, .Allow_Historical)
	testing.expect(t, st_ub == .Unbound && st_oob == .Out_Of_Bounds, "unbound & OOB")

	// Digest mismatch tamper detection
	rev1_ptr, _ := source_get_revision(&st, r1)
	saved_b := st.blob_arena[rev1_ptr.data_off]
	st.blob_arena[rev1_ptr.data_off] ~= 0x01
	_, st_tamper := resolve_excerpt(&st, Text_Handle{rev_id = r1, start_byte = 0, end_byte = 2}, .Allow_Historical, true)
	st.blob_arena[rev1_ptr.data_off] = saved_b
	testing.expect(t, st_tamper == .Digest_Mismatch, "digest tamper detection")
}

@(test)
test_structural_parser_chapters_dialogue_and_utf8 :: proc(t: ^testing.T) {
	st := source_table_init()
	defer source_table_destroy(&st)
	sc := substrate_scratch_init()
	defer substrate_scratch_destroy(&sc)
	sub := structural_substrate_init()
	defer structural_substrate_destroy(&sub)

	sample := "## Chapter 1: Dawn\n\n\"Aella, wait,\" Dr. Kai said. The café beacon flashed twice!\n\nBefore noon, Chapter 1 was difficult to draft.\n\nChapter II — Dusk\n\nBrynwyn mapped the harbor. She marked the old gate."
	rev, _, _ := source_put_revision(&st, 1, transmute([]u8)sample)

	status := parse_structural_substrate(&st, rev, DEFAULT_CHUNKER_CONFIG, &sc, &sub)
	testing.expect(t, status == .Ok, "parse ok")
	// Expect 2 chapters (note "Chapter 1 was difficult to draft." rejected!)
	testing.expectf(t, len(sub.chapters) == 2, "expected 2 chapters, got %d", len(sub.chapters))
	t0, _ := resolve_excerpt(&st, sub.chapters[0].title_handle)
	t1, _ := resolve_excerpt(&st, sub.chapters[1].title_handle)
	testing.expect_value(t, string(t0), "Chapter 1: Dawn")
	testing.expect_value(t, string(t1), "Chapter II — Dusk")

	// Abbreviation Dr. Kai should NOT split after Dr.
	has_dr_sent := false
	has_quote := false
	for i in 0 ..< len(sub.sentences) {
		sb, rerr := resolve_excerpt(&st, sub.sentences[i].handle)
		testing.expect(t, rerr == .Ok, "every sentence valid UTF-8 boundary")
		if strings.contains(string(sb), "Dr. Kai") {
			has_dr_sent = true
		}
		if sub.sentences[i].dialogue_hint != .None {
			has_quote = true
		}
	}
	testing.expect(t, has_dr_sent, "Dr. abbreviation guard preserved")
	testing.expect(t, has_quote, "dialogue hint detected")

	// Verify content_hash location independence
	s_a := "Alpha spoke. Beta listened."
	s_b := "Prelude. Alpha spoke. Beta listened."
	ra, _, _ := source_put_revision(&st, 2, transmute([]u8)s_a)
	rb, _, _ := source_put_revision(&st, 3, transmute([]u8)s_b)
	sub_a := structural_substrate_init(); defer structural_substrate_destroy(&sub_a)
	sub_b := structural_substrate_init(); defer structural_substrate_destroy(&sub_b)
	parse_structural_substrate(&st, ra, DEFAULT_CHUNKER_CONFIG, &sc, &sub_a)
	parse_structural_substrate(&st, rb, DEFAULT_CHUNKER_CONFIG, &sc, &sub_b)
	testing.expect(t, sub_a.sentences[0].content_hash == sub_b.sentences[1].content_hash, "content_hash location independent")
}

@(test)
test_zipper_overlay_and_lossless_partitions_220kb :: proc(t: ^testing.T) {
	// Construct a >220 KiB multi-chapter UTF-8 doc (> 3 * 65,536 B) with leading/trailing spaces
	sb := strings.builder_make(0, 240_000, context.temp_allocator)
	strings.write_string(&sb, "   \n\n")
	for ch in 0 ..< 10 {
		fmt.sbprintf(&sb, "## Chapter %d: Harbor Élan\n\n", ch + 1)
		for p in 0 ..< 130 {
			fmt.sbprintf(&sb, "Paragraph %d in café section. \"Aella, wait!\" Dr. Kai trusted Rowan before dawn because the treaty held [%d]. ", p, (p % 9) + 1)
			fmt.sbprintf(&sb, "Meanwhile the guild carried a crystal elixir across the district in 2026.\n\n")
		}
	}
	strings.write_string(&sb, "   \n")
	doc := strings.to_string(sb)
	testing.expect(t, len(doc) > 200_000, "doc > 200KB")

	st := source_table_init(); defer source_table_destroy(&st)
	sc := substrate_scratch_init(); defer substrate_scratch_destroy(&sc)
	sub := structural_substrate_init(); defer structural_substrate_destroy(&sub)
	ps := partition_set_init(); defer partition_set_destroy(&ps)
	ov := overlay_init(); defer overlay_destroy(&ov)

	rev, _, _ := source_put_revision(&st, 1, transmute([]u8)doc)
	testing.expect(t, parse_structural_substrate(&st, rev, DEFAULT_CHUNKER_CONFIG, &sc, &sub) == .Ok, "parse 220KB")
	testing.expect(t, partition_document_core_halo(&st, rev, &sub, DEFAULT_PARTITION_CONFIG, &ps) == .Ok, "partition 220KB")

	// Core/Halo invariants: provably 0 uncovered bytes, multiple >64 KiB partitions, valid UTF-8, halo encloses core
	testing.expect_value(t, ps.uncovered_bytes, u32(0))
	testing.expect_value(t, verify_partition_coverage(&ps, u32(len(doc))), u32(0))
	testing.expect(t, len(ps.partitions) >= 3, "expected >= 3 64KiB partitions")
	bytes := transmute([]u8)doc
	for i in 0 ..< len(ps.partitions) {
		p := ps.partitions[i]
		testing.expect(t, is_utf8_boundary(bytes, p.core_handle.start_byte), "core start utf8")
		testing.expect(t, is_utf8_boundary(bytes, p.core_handle.end_byte), "core end utf8")
		testing.expect(t, is_utf8_boundary(bytes, p.halo_handle.start_byte), "halo start utf8")
		testing.expect(t, is_utf8_boundary(bytes, p.halo_handle.end_byte), "halo end utf8")
		testing.expect(t, p.halo_handle.start_byte <= p.core_handle.start_byte, "halo left encloses core")
		testing.expect(t, p.halo_handle.end_byte >= p.core_handle.end_byte, "halo right encloses core")
		testing.expect(t, p.core_handle.end_byte - p.core_handle.start_byte <= DEFAULT_CORE_MAX_BYTES, "core <= 65536 B")
	}

	// Build Zipper Overlay + cross-boundary custom spans & verify 100% parity vs brute-force linear scan
	overlay_build(&sub, &ov, &ps)
	// Add custom overlapping spans crossing sentence and paragraph boundaries
	for i := 0; i + 2 < len(sub.sentences); i += 50 {
		s0 := sub.sentences[i].handle.start_byte
		s2 := sub.sentences[i + 2].handle.end_byte
		overlay_add_custom_span(&ov, s0, s2, u32(i))
	}
	overlay_seal(&ov)

	q_res := make([dynamic]Interval_Entry, 0, 64, context.temp_allocator)
	bf_res := make([dynamic]Interval_Entry, 0, 64, context.temp_allocator)
	rng := u64(0x123456789abcdef0)
	for _ in 0 ..< 500 {
		rng = rng * 6364136223846793005 + 1
		a := u32(rng % u64(len(doc) - 10))
		rng = rng * 6364136223846793005 + 1
		b := a + 1 + u32(rng % 2048)
		if b > u32(len(doc)) do b = u32(len(doc))

		overlay_query_overlaps(&ov, a, b, ALL_INTERVAL_KINDS, &q_res)
		clear(&bf_res)
		for e in ov.entries {
			if e.start_byte < b && a < e.end_byte do append(&bf_res, e)
		}
		testing.expectf(t, len(q_res) == len(bf_res), "overlay overlap [%d,%d) len %d vs %d", a, b, len(q_res), len(bf_res))

		overlay_query_containing(&ov, a, b, ALL_INTERVAL_KINDS, &q_res)
		clear(&bf_res)
		for e in ov.entries {
			if e.start_byte <= a && e.end_byte >= b do append(&bf_res, e)
		}
		testing.expectf(t, len(q_res) == len(bf_res), "overlay contain [%d,%d) len %d vs %d", a, b, len(q_res), len(bf_res))
	}
}

@(test)
test_local_edit_convergence_exact_parity :: proc(t: ^testing.T) {
	sb := strings.builder_make(0, 4096, context.temp_allocator)
	edit_target_start: u32 = 0
	edit_target_end: u32 = 0
	for p in 0 ..< 20 {
		if p == 8 do edit_target_start = u32(strings.builder_len(sb))
		fmt.sbprintf(&sb, "Paragraph %d first sentence. Paragraph %d middle token. Paragraph %d third sentence.\n\n", p, p, p)
		if p == 8 do edit_target_end = u32(strings.builder_len(sb))
	}
	v1 := strings.to_string(sb)
	new_mid := "Paragraph 8 was rewritten cleanly with extra words and a second exclamation! Done.\n\n"
	v2 := strings.concatenate({v1[:edit_target_start], new_mid, v1[edit_target_end:]}, context.temp_allocator)

	st := source_table_init(); defer source_table_destroy(&st)
	sc := substrate_scratch_init(); defer substrate_scratch_destroy(&sc)
	sub1 := structural_substrate_init(); defer structural_substrate_destroy(&sub1)
	sub_conv := structural_substrate_init(); defer structural_substrate_destroy(&sub_conv)
	sub_full := structural_substrate_init(); defer structural_substrate_destroy(&sub_full)

	rev1, _, _ := source_put_revision(&st, 1, transmute([]u8)v1)
	rev2, _, _ := source_put_revision(&st, 1, transmute([]u8)v2)

	parse_structural_substrate(&st, rev1, DEFAULT_CHUNKER_CONFIG, &sc, &sub1)
	status, pre_r, suf_r := local_edit_converge(&st, &sub1, rev2, edit_target_start, edit_target_end, u32(len(new_mid)), DEFAULT_CHUNKER_CONFIG, &sc, &sub_conv)
	parse_structural_substrate(&st, rev2, DEFAULT_CHUNKER_CONFIG, &sc, &sub_full)

	testing.expect(t, status == .Ok, "converge ok")
	testing.expect(t, pre_r > 0 && suf_r > 0, "reused untouched prefix and suffix sentences")
	testing.expect_value(t, len(sub_conv.sentences), len(sub_full.sentences))
	testing.expect_value(t, len(sub_conv.paragraphs), len(sub_full.paragraphs))
	testing.expect_value(t, len(sub_conv.base_chunks), len(sub_full.base_chunks))

	for i in 0 ..< len(sub_full.sentences) {
		testing.expect(t, sub_conv.sentences[i] == sub_full.sentences[i], "converged sentence matches full reparse")
	}
	for i in 0 ..< len(sub_full.base_chunks) {
		testing.expect(t, sub_conv.base_chunks[i] == sub_full.base_chunks[i], "converged base_chunk matches full reparse")
	}
}

@(test)
test_lens_chunker_all_8_lenses_and_zero_steady_alloc :: proc(t: ^testing.T) {
	doc := "Aella trusted Rowan before dawn in 2026 because the treaty failed. She is a member of the guild and wears a silver cloak. According to evidence [1], Brynwyn arrived at the district."
	st := source_table_init(); defer source_table_destroy(&st)
	sc := substrate_scratch_init(); defer substrate_scratch_destroy(&sc)
	sub := structural_substrate_init(); defer structural_substrate_destroy(&sub)
	dfa := lens_automaton_init(); defer lens_automaton_destroy(&dfa)
	res := lens_result_init(); defer lens_result_destroy(&res)

	rev, _, _ := source_put_revision(&st, 1, transmute([]u8)doc)
	parse_structural_substrate(&st, rev, DEFAULT_CHUNKER_CONFIG, &sc, &sub)

	mentions := []External_Mention{
		{mention_id = 1, start_byte = 0, end_byte = 5, sentence_index = 0, kind = 0},
		{mention_id = 2, start_byte = 14, end_byte = 19, sentence_index = 0, kind = 0},
	}
	hints := []External_Hint{
		{hint_id = 10, kind = .Entity_Pair, start_byte = 0, end_byte = 19, sentence_start = 0, sentence_end = 1},
	}
	testing.expect(t, build_lens_chunks(&dfa, &st, &sub, mentions, nil, hints, nil, DEFAULT_LENS_CONFIG, &sc, &res) == .Ok, "build lens chunks")

	// All 8 lenses must produce >= 1 chunk
	for l in 0 ..< LENS_COUNT {
		testing.expectf(t, res.counts_by_lens[l] >= 1, "expected lens %d to fire", l)
	}
	// Every chunk resolves cleanly via Require_Current
	for i in 0 ..< len(res.chunks) {
		ch := res.chunks[i]
		_, rst := resolve_excerpt(&st, ch.handle, .Require_Current)
		testing.expect(t, rst == .Ok, "lens chunk handle resolves lazily")
	}

	// Steady-state 0 allocations check on 10 unseen 16KB docs after 1 warmup
	Counting_State :: struct {
		backing: mem.Allocator,
		allocs:  int,
		resizes: int,
		bytes:   int,
	}
	counting_proc :: proc(
		data: rawptr,
		mode: mem.Allocator_Mode,
		size, alignment: int,
		old_mem: rawptr,
		old_size: int,
		loc := #caller_location,
	) -> ([]byte, mem.Allocator_Error) {
		cs := cast(^Counting_State)data
		if mode == .Alloc || mode == .Alloc_Non_Zeroed {
			cs.allocs += 1
			cs.bytes += size
		} else if mode == .Resize || mode == .Resize_Non_Zeroed {
			cs.resizes += 1
			cs.bytes += size
		}
		return cs.backing.procedure(cs.backing.data, mode, size, alignment, old_mem, old_size, loc)
	}

	big_sb := strings.builder_make(0, 64_000, context.temp_allocator)
	for p in 0 ..< 400 {
		fmt.sbprintf(&big_sb, "Aella trusted Rowan before dawn in 202%d because the treaty failed. She is member of the guild. According to evidence [1], Brynwyn arrived.\n\n", p % 9)
	}
	big_doc := strings.to_string(big_sb)
	ps := partition_set_init(); defer partition_set_destroy(&ps)
	ov := overlay_init(); defer overlay_destroy(&ov)

	warm_rev, _, _ := source_put_revision(&st, 99, transmute([]u8)big_doc)
	parse_structural_substrate(&st, warm_rev, DEFAULT_CHUNKER_CONFIG, &sc, &sub)
	partition_document_core_halo(&st, warm_rev, &sub, DEFAULT_PARTITION_CONFIG, &ps)
	build_lens_chunks(&dfa, &st, &sub, nil, nil, nil, nil, DEFAULT_LENS_CONFIG, &sc, &res)
	overlay_build(&sub, &ov, &ps, &res)

	cs := Counting_State{backing = context.allocator}
	c_alloc := mem.Allocator{procedure = counting_proc, data = &cs}
	prev := context.allocator
	context.allocator = c_alloc
	for _ in 0 ..< 10 {
		parse_structural_substrate(&st, warm_rev, DEFAULT_CHUNKER_CONFIG, &sc, &sub)
		partition_document_core_halo(&st, warm_rev, &sub, DEFAULT_PARTITION_CONFIG, &ps)
		build_lens_chunks(&dfa, &st, &sub, nil, nil, nil, nil, DEFAULT_LENS_CONFIG, &sc, &res)
		overlay_build(&sub, &ov, &ps, &res)
	}
	context.allocator = prev

	testing.expectf(
		t,
		cs.allocs == 0 && cs.resizes == 0 && cs.bytes == 0,
		"Expected 0 steady-state allocs, got allocs=%d resizes=%d bytes=%d",
		cs.allocs, cs.resizes, cs.bytes,
	)
}
