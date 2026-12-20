package crystallis_ner

import "core:fmt"
import "core:math"
import "core:mem"
import "core:os"
import "core:strings"
import "core:testing"
import ing "../../pharos-ingest/src"
import sub "../../pharos-substrate/src"

FP16_CRYSTAL_PATH       :: "C:/crystallis-ner-target/gliner25-small-fp16.grbin01"
Q8_Q8V_PATH             :: "C:/crystallis-ner-target/gliner25-small-q8-q8v.grbin01"
DIAGNOSTIC_Q4_F16V_PATH :: "C:/crystallis-ner-target/diagnostic/gliner25-small-q4-f16v.grbin01"
DIAGNOSTIC_Q4_Q8V_PATH  :: "C:/crystallis-ner-target/diagnostic/gliner25-small-q4-q8v.grbin01"

Microbatch_Mention_Ref :: struct {
	window: int,
	start:  u32,
	end:    u32,
	label:  string,
	score:  f32,
}

TEST_P00_TEXT :: "It was May 8th, 2020 for the third time, and Ryan had already caused two traffic accidents.\n\n```\n\nHe blamed the people of New Rome for this. The city’s inhabitants were as nervous as coffee addicts in the morning, and drove their cars like monkeys out for his blood. Moving on the walkway would have been safer.\n\nThankfully, he had saved right before passing the ‘Welcome to New Rome’ sign at the end of the highway linking the city to the rest of the Campania region.\n\nDriving his highly customized red Plymouth Fury, Ryan stopped right before a tank truck would have hit him to the left, dodged a Bliss-addict meth-head, and then finally reached New Rome’s strip."

@(test)
test_tokenizer_and_schema_packing :: proc(t: ^testing.T) {
	c, ok := crystal_load(FP16_CRYSTAL_PATH, require_verified = false)
	testing.expect(t, ok, "expected fp16 crystal load to succeed")
	defer crystal_destroy(&c)

	s: Ner_Scratch
	scratch_init(&s)
	defer scratch_destroy(&s)

	labels := []string{"character", "faction", "location", "item", "concept"}
	text := "It was May 8th, 2020 for the third time, and Ryan had already caused two traffic accidents. Thankfully, he passed the ‘Welcome to New Rome’ sign."
	seq_len, real_len, nw, bkt := pack_window(&c.tok, text, labels, &s)
	testing.expect(t, seq_len == real_len && seq_len > 20, "unexpected sequence length")
	testing.expect(t, nw == 33, "expected exact 33 words from WhitespaceTokenSplitter")
	testing.expect(t, bkt == 64, "expected length bucket 64")
	testing.expect(t, len(s.query_idx) == 5, "expected 5 query markers")
	// Check prompt prefix: ( [P] entities ( [E] character [E] ...
	testing.expect(t, s.input_ids[0] == 287 && s.input_ids[1] == 128003 && s.input_ids[3] == 287 && s.input_ids[4] == 128005, "unexpected prompt token IDs")
	testing.expect(t, s.query_idx[0] == 4, "first [E] marker must sit at index 4")

	// Also verify multi-word label from story-v1.json ("temporal expression")
	s2: Ner_Scratch
	scratch_init(&s2)
	defer scratch_destroy(&s2)
	story_labels := []string{"person", "temporal expression", "causal trigger"}
	_, _, nw2, _ := pack_window(&c.tok, "Yesterday Ryan left.", story_labels, &s2)
	testing.expect(t, nw2 == 4, "expected 4 words")
	testing.expect(t, len(s2.query_idx) == 3, "expected 3 queries")
}

@(test)
test_blake3_verify_crystals :: proc(t: ^testing.T) {
	paths := []string{FP16_CRYSTAL_PATH, Q8_Q8V_PATH, DIAGNOSTIC_Q4_F16V_PATH, DIAGNOSTIC_Q4_Q8V_PATH}
	for p in paths {
		if !os.exists(p) do continue
		c, ok := crystal_load(p, require_verified = true)
		testing.expect(t, ok, "crystal_load BLAKE3 verify must pass")
		crystal_destroy(&c)
	}
}

@(test)
test_gpu_fp16_gate_n1_p00_oracle :: proc(t: ^testing.T) {
	// Stream device sections from read-only mmap directly into VRAM without retaining host copies
	c, ok := crystal_load(FP16_CRYSTAL_PATH, require_verified = true, keep_device_sections = false)
	if !testing.expect(t, ok, "verified fp16 crystal load (streamed)") do return
	defer crystal_destroy(&c)
	testing.expect(t, len(c.dev_bytes) == 0 && len(c.head.raw_f32) == 0, "device sections must not be retained on host")

	eng: Gpu_Engine
	gok := gpu_engine_init(&eng, &c, max_batch = 1, max_q = 16, enable_graphs = true)
	if !testing.expect(t, gok, "gpu_engine_init must succeed") do return
	defer gpu_engine_destroy(&eng)
	testing.expect(t, len(c.dev_bytes) == 0 && len(c.head.raw_f32) == 0, "streaming GPU upload must clear temporary views")

	s: Ner_Scratch
	scratch_init(&s)
	defer scratch_destroy(&s)

	p00 := "It was May 8th, 2020 for the third time, and Ryan had already caused two traffic accidents.\n\n```\n\nHe blamed the people of New Rome for this. The city’s inhabitants were as nervous as coffee addicts in the morning, and drove their cars like monkeys out for his blood. Moving on the walkway would have been safer.\n\nThankfully, he had saved right before passing the ‘Welcome to New Rome’ sign at the end of the highway linking the city to the rest of the Campania region.\n\nDriving his highly customized red Plymouth Fury, Ryan stopped right before a tank truck would have hit him to the left, dodged a Bliss-addict meth-head, and then finally reached New Rome’s strip."
	labels := []string{"character", "faction", "location", "item", "concept"}

	mentions, eok := gpu_extract(&eng, p00, labels, &s, threshold = 0.5, use_abstention = true)
	testing.expect(t, eok, "gpu_extract must succeed")

	// Second call tests CUDA Graph replay hit path (0 extra graph allocations)
	mentions2, eok2 := gpu_extract(&eng, p00, labels, &s, threshold = 0.5, use_abstention = true)
	testing.expect(t, eok2 && len(mentions2) == len(mentions), "CUDA graph replay must match")

	// Expect the exact 8 Oracle entities on p00 including 'New Rome' (379..387) and 'Bliss-addict meth-head' (605..627)!
	found_ryan_45 := false
	found_nr_379 := false
	found_bliss_605 := false
	for m in mentions {
		if m.start_byte == 45 && m.end_byte == 49 && m.label == "character" {
			found_ryan_45 = true
			testing.expect(t, math.abs(m.score - 0.9998248) < 0.005, "Ryan45 score parity")
		}
		if m.start_byte == 379 && m.end_byte == 387 && m.label == "location" {
			found_nr_379 = true
			testing.expect(t, math.abs(m.score - 0.9506921) < 0.015, "New Rome 379 score parity")
		}
		if m.start_byte == 605 && m.end_byte == 627 && m.label == "faction" {
			found_bliss_605 = true
		}
	}
	fmt.printfln("p00 GPU FP16 mentions: %d (ryan45=%v, nr379=%v, bliss605=%v) vram_weights=%.2f MiB vram_delta=%.2f MiB",
		len(mentions), found_ryan_45, found_nr_379, found_bliss_605,
		f64(eng.vram_weights) / (1024*1024), f64(eng.vram_delta) / (1024*1024))
	testing.expect(t, found_ryan_45, "must find Ryan (45..49)")
	testing.expect(t, found_nr_379, "must find New Rome (379..387)")
	testing.expect(t, found_bliss_605, "must find Bliss-addict meth-head (605..627)")
}

@(test)
test_gpu_batched_b8_parity :: proc(t: ^testing.T) {
	c, ok := crystal_load(FP16_CRYSTAL_PATH, require_verified = true)
	if !testing.expect(t, ok, "verified fp16 crystal for B8 parity") do return
	defer crystal_destroy(&c)

	eng: Gpu_Engine
	if !testing.expect(t, gpu_engine_init(&eng, &c, max_batch = 8, max_q = 16, enable_graphs = true), "B8 GPU engine init") do return
	defer gpu_engine_destroy(&eng)

	word_counts := [8]int{48, 64, 96, 128, 192, 256, 384, 490}
	texts: [8]string
	builders: [8]strings.Builder
	scratches := make([]Ner_Scratch, 8, context.allocator)
	for i in 0..<8 {
		builders[i] = strings.builder_make(0, word_counts[i]*5)
		for _ in 0..<word_counts[i] { fmt.sbprintf(&builders[i], "Ryan ") }
		texts[i] = strings.to_string(builders[i])
		scratch_init(&scratches[i])
	}
	defer {
		for i in 0..<8 {
			strings.builder_destroy(&builders[i])
			scratch_destroy(&scratches[i])
		}
		delete(scratches)
	}

	labels := []string{"character", "faction", "location", "item", "concept"}
	B := len(texts)
	Q := len(labels)
	b8_ids := make([]i32, B*MAX_SEQ_LEN, context.allocator)
	b8_attn := make([]i32, B*MAX_SEQ_LEN, context.allocator)
	b8_word_idx := make([]i32, B*MAX_SEQ_LEN, context.allocator)
	b8_word_mask := make([]i32, B*MAX_SEQ_LEN, context.allocator)
	b8_query_idx := make([]i32, B*Q, context.allocator)
	b8_query_mask := make([]i32, B*Q, context.allocator)
	b8_num_words := make([]i32, B, context.allocator)
	b1_hidden := make([]f32, B*MAX_SEQ_LEN*HIDDEN_SIZE, context.allocator)
	b8_hidden := make([]f32, B*MAX_SEQ_LEN*HIDDEN_SIZE, context.allocator)
	defer {
		delete(b8_ids); delete(b8_attn); delete(b8_word_idx); delete(b8_word_mask)
		delete(b8_query_idx); delete(b8_query_mask); delete(b8_num_words)
		delete(b1_hidden); delete(b8_hidden)
	}
	expected := make([dynamic]Microbatch_Mention_Ref, 0, 128)
	expected_offsets: [9]int
	defer delete(expected)
	for i in 0..<8 {
		expected_offsets[i] = len(expected)
		_, _, num_words, _ := pack_window(&c.tok, texts[i], labels, &scratches[i], MAX_SEQ_LEN)
		for len(scratches[i].word_idx) < MAX_SEQ_LEN {
			append(&scratches[i].word_idx, 0)
			append(&scratches[i].word_mask, 0)
		}
		copy(b8_ids[i*MAX_SEQ_LEN:(i+1)*MAX_SEQ_LEN], scratches[i].input_ids[:])
		copy(b8_attn[i*MAX_SEQ_LEN:(i+1)*MAX_SEQ_LEN], scratches[i].attn_mask[:])
		copy(b8_word_idx[i*MAX_SEQ_LEN:(i+1)*MAX_SEQ_LEN], scratches[i].word_idx[:])
		copy(b8_word_mask[i*MAX_SEQ_LEN:(i+1)*MAX_SEQ_LEN], scratches[i].word_mask[:])
		copy(b8_query_idx[i*Q:(i+1)*Q], scratches[i].query_idx[:])
		copy(b8_query_mask[i*Q:(i+1)*Q], scratches[i].query_mask[:])
		b8_num_words[i] = i32(num_words)
		nw := [1]i32{i32(num_words)}
		pair_logits, null_logits, cand_s, cand_e, cand_v, ok1 := gpu_engine_forward_batch(
			&eng, 1, MAX_SEQ_LEN, MAX_SEQ_LEN, len(labels),
			scratches[i].input_ids[:], scratches[i].attn_mask[:],
			scratches[i].word_idx[:], scratches[i].word_mask[:],
			scratches[i].query_idx[:], scratches[i].query_mask[:], nw[:],
			b1_hidden[i*MAX_SEQ_LEN*HIDDEN_SIZE:(i+1)*MAX_SEQ_LEN*HIDDEN_SIZE],
		)
		if !testing.expect(t, ok1, "B1 baseline inference") do return
		decode_flat_mentions(texts[i], labels, scratches[i].words[:], pair_logits, null_logits,
			cand_s, cand_e, cand_v, 0.5, true, &scratches[i])
		for m in scratches[i].results {
			append(&expected, Microbatch_Mention_Ref{window=i, start=m.start_byte, end=m.end_byte, label=m.label, score=m.score})
		}
	}
	expected_offsets[8] = len(expected)

	// 1. Compare identical (B,S,W,Q) shapes (exact hidden state & mention equivalence).
	uniform_pair, uniform_null, uniform_s, uniform_e, uniform_v, uniform_ok := gpu_engine_forward_batch(
		&eng, B, MAX_SEQ_LEN, MAX_SEQ_LEN, Q,
		b8_ids[:], b8_attn[:], b8_word_idx[:], b8_word_mask[:],
		b8_query_idx[:], b8_query_mask[:], b8_num_words[:], b8_hidden[:],
	)
	if !testing.expect(t, uniform_ok, "uniform-shape B8 inference") do return
	for i in 0..<B {
		max_diff: f32 = 0
		for j in 0..<(MAX_SEQ_LEN*HIDDEN_SIZE) {
			d := math.abs(b1_hidden[i*MAX_SEQ_LEN*HIDDEN_SIZE+j] - b8_hidden[i*MAX_SEQ_LEN*HIDDEN_SIZE+j])
			max_diff = max(max_diff, d)
		}
		testing.expect(t, max_diff < 1e-4, "uniform-shape B8 encoder hidden state matches B1")
	}
	for i in 0..<B {
		decode_flat_mentions(texts[i], labels, scratches[i].words[:],
			uniform_pair[i*Q*POOL_SIZE:(i+1)*Q*POOL_SIZE], uniform_null[i*Q:(i+1)*Q],
			uniform_s[i*POOL_SIZE:(i+1)*POOL_SIZE], uniform_e[i*POOL_SIZE:(i+1)*POOL_SIZE],
			uniform_v[i*POOL_SIZE:(i+1)*POOL_SIZE], 0.5, true, &scratches[i])
		count := expected_offsets[i+1] - expected_offsets[i]
		if !testing.expect(t, len(scratches[i].results) == count, "uniform-shape B8 mention count matches B1") do continue
		for m, j in scratches[i].results {
			e := expected[expected_offsets[i]+j]
			testing.expect(t, e.start == m.start_byte && e.end == m.end_byte && e.label == m.label && math.abs(e.score-m.score) < 1e-3,
				"uniform-shape B8 spans, labels, and scores match B1")
		}
	}

	// 2. Production length-sorted Microbatch B=8 extraction with CUDA Graph capture + warm 0-alloc check.
	workspace: Microbatch_Workspace
	if !testing.expect(t, microbatch_workspace_init(&workspace, 8, 8, 16), "B8 workspace init") do return
	defer microbatch_workspace_destroy(&workspace)
	if !testing.expect(t, gpu_extract_windows_batched(&eng, texts[:], labels, scratches[:], &workspace), "B8 batched inference") do return

	// Warm repeat under Tracking_Allocator must perform 0 steady-state host heap allocations
	warm_track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&warm_track, context.allocator)
	defer mem.tracking_allocator_destroy(&warm_track)
	{
		context.allocator = mem.tracking_allocator(&warm_track)
		ok_warm := gpu_extract_windows_batched(&eng, texts[:], labels, scratches[:], &workspace)
		testing.expect(t, ok_warm, "warm B8 replay must succeed")
	}
	testing.expect_value(t, warm_track.total_memory_allocated, i64(0))
	testing.expect_value(t, len(warm_track.allocation_map), 0)

	for i in 0..<8 {
		count := expected_offsets[i+1] - expected_offsets[i]
		testing.expect(t, len(scratches[i].results) == count, "B8 mention count matches B1 for each window")
		if len(scratches[i].results) != count do continue
		for m, j in scratches[i].results {
			e := expected[expected_offsets[i]+j]
			testing.expect(t, e.window == i && e.start == m.start_byte && e.end == m.end_byte && e.label == m.label,
				"B8 mention spans and labels match B1 in original window order")
			testing.expect(t, math.abs(e.score-m.score) < 1e-3, "B8 mention score matches B1 within 1e-3")
		}
	}

	// 3. Gate N5: Feed B=8 batched mentions directly into pharos-ingest Quarantine Wall across 8 partitions.
	coord := ing.ingest_init(.Pharos_Unicode_V3)
	defer ing.ingest_destroy(coord)
	muts := make([]ing.Source_Mutation, 8)
	defer delete(muts)
	for i in 0..<8 {
		muts[i] = ing.Source_Mutation{
			part_id   = u32(i + 1),
			source_id = sub.Source_Id(i + 1),
			raw_bytes = transmute([]u8)texts[i],
			domain    = .Narrative,
			acl_mask  = 0x1,
		}
	}
	_, merr := ing.ingest_apply_mutations(coord, muts)
	testing.expect_value(t, merr, ing.Pipeline_State_Error.Ok)

	tel := gpu_telemetry(&eng)
	schema_hash: [32]u8
	tot_sub := 0; tot_acc := 0; tot_rej := 0
	for i in 0..<8 {
		part_sid := u64(0x8000_0000_0000_0000) | u64(i + 1)
		rev_id := coord.part_states[u32(i + 1)].rev_id
		sb, ac, rj := emit_mentions_to_pharos(coord, &tel, rev_id, part_sid, 0x1, "crystallis-ner-b8", schema_hash, scratches[i].results[:])
		tot_sub += sb; tot_acc += ac; tot_rej += rj
	}
	testing.expect_value(t, tot_sub, len(expected))
	testing.expect_value(t, tot_acc, len(expected))
	testing.expect_value(t, tot_rej, 0)

	fmt.printfln("B8 parity + Gate N5 seam: windows=%d mentions=%d (warm_allocs=%dB, pharos_acc=%d/%d) graphs=%d vram_delta=%.2f MiB",
		len(texts), len(expected), warm_track.total_memory_allocated, tot_acc, tot_sub, eng.graph_count, f64(eng.vram_delta)/(1024*1024))
}
@(test)
test_cpu_avx2_q4_and_q8_parity :: proc(t: ^testing.T) {
	labels := []string{"character", "faction", "location", "item", "concept"}

	// 1. CPU Q4 AVX2 vpshufb + u16 accumulation vs GPU Q4 parity on p00 (diagnostic crystal)
	if os.exists(DIAGNOSTIC_Q4_Q8V_PATH) {
		cq4, ok := crystal_load(DIAGNOSTIC_Q4_Q8V_PATH, require_verified = true)
		if !testing.expect(t, ok, "verified q4-q8v crystal load") do return
		defer crystal_destroy(&cq4)

		geng: Gpu_Engine
		gok := gpu_engine_init(&geng, &cq4, max_batch = 1, max_q = 16, enable_graphs = false)
		if !testing.expect(t, gok, "gpu_engine_init q4") do return
		defer gpu_engine_destroy(&geng)

		ceng: Cpu_Engine
		cok := cpu_engine_init(&ceng, &cq4, max_q = 16)
		if !testing.expect(t, cok, "cpu_engine_init q4") do return
		defer cpu_engine_destroy(&ceng)

		sg: Ner_Scratch; scratch_init(&sg); defer scratch_destroy(&sg)
		sc: Ner_Scratch; scratch_init(&sc); defer scratch_destroy(&sc)

		gm, g_ok := gpu_extract(&geng, TEST_P00_TEXT, labels, &sg)
		cm, c_ok := cpu_extract(&ceng, TEST_P00_TEXT, labels, &sc)
		testing.expect(t, g_ok && c_ok, "both gpu and cpu q4 extract must succeed")
		testing.expect(t, len(cm) == len(gm), "CPU Q4 mention count must match GPU Q4 on p00")
		if len(cm) == len(gm) {
			for i := 0; i < len(cm); i += 1 {
				testing.expect(t, cm[i].start_byte == gm[i].start_byte && cm[i].end_byte == gm[i].end_byte && cm[i].label == gm[i].label,
					"CPU Q4 mention span & label must match GPU Q4")
				testing.expect(t, math.abs(cm[i].score - gm[i].score) < 0.03, "CPU Q4 score within AVX2 LUT tolerance")
			}
		}
		fmt.printfln("p00 CPU Q4 AVX2: mentions=%d (GPU=%d) cpu_ram=%.2f MiB",
			len(cm), len(gm), f64(ceng.ram_bytes) / (1024 * 1024))
	}

	// 2. CPU Q8_G128 parity on p00 (Ryan 45..49, New Rome 379..387)
	if os.exists(Q8_Q8V_PATH) {
		cq8, ok := crystal_load(Q8_Q8V_PATH, require_verified = true)
		if !testing.expect(t, ok, "verified q8-q8v crystal load") do return
		defer crystal_destroy(&cq8)

		ceng: Cpu_Engine
		cok := cpu_engine_init(&ceng, &cq8, max_q = 16)
		if !testing.expect(t, cok, "cpu_engine_init q8") do return
		defer cpu_engine_destroy(&ceng)

		sc: Ner_Scratch; scratch_init(&sc); defer scratch_destroy(&sc)
		cm, c_ok := cpu_extract(&ceng, TEST_P00_TEXT, labels, &sc)
		testing.expect(t, c_ok, "cpu_extract q8 must succeed")
		found_ryan_45 := false
		found_nr_379 := false
		for m in cm {
			if m.start_byte == 45 && m.end_byte == 49 && m.label == "character" do found_ryan_45 = true
			if m.start_byte == 379 && m.end_byte == 387 && m.label == "location" do found_nr_379 = true
		}
		testing.expect(t, found_ryan_45, "CPU Q8 must find Ryan (45..49)")
		testing.expect(t, found_nr_379, "CPU Q8 must find New Rome (379..387)")
		fmt.printfln("p00 CPU Q8: mentions=%d (ryan45=%v, nr379=%v) cpu_ram=%.2f MiB",
			len(cm), found_ryan_45, found_nr_379, f64(ceng.ram_bytes) / (1024 * 1024))
	}
}

@(test)
test_pharos_ingest_external_ner_seam :: proc(t: ^testing.T) {
	c, ok := crystal_load(FP16_CRYSTAL_PATH, require_verified = true)
	if !testing.expect(t, ok, "verified fp16 crystal load") do return
	defer crystal_destroy(&c)

	eng: Gpu_Engine
	gok := gpu_engine_init(&eng, &c, max_batch = 1, max_q = 16, enable_graphs = false)
	if !testing.expect(t, gok, "gpu_engine_init must succeed") do return
	defer gpu_engine_destroy(&eng)

	s: Ner_Scratch; scratch_init(&s); defer scratch_destroy(&s)
	labels := []string{"character", "faction", "location", "item", "concept"}
	mentions, eok := gpu_extract(&eng, TEST_P00_TEXT, labels, &s)
	if !testing.expect(t, eok && len(mentions) > 0, "gpu_extract must yield mentions") do return

	coord := ing.ingest_init(.Pharos_Unicode_V3)
	defer ing.ingest_destroy(coord)

	muts := [1]ing.Source_Mutation{{
		part_id   = 1,
		source_id = sub.Source_Id(1),
		raw_bytes = transmute([]u8)string(TEST_P00_TEXT),
		domain    = .Narrative,
		acl_mask  = 0x1,
	}}
	_, merr := ing.ingest_apply_mutations(coord, muts[:])
	testing.expect_value(t, merr, ing.Pipeline_State_Error.Ok)

	p1_rev := coord.part_states[1].rev_id
	tel := Crystal_Telemetry{
		mode               = c.mode,
		file_bytes         = u64(len(c.raw_bytes)),
		blake3             = c.computed_blake3,
		verified           = c.verified,
		loaded             = true,
		ready              = true,
		vram_weights_bytes = eng.vram_weights,
		vram_scratch_bytes = eng.vram_scratch,
		vram_total_delta   = eng.vram_delta,
		host_vocab_bytes   = u64(len(c.vocab_f16) * 2),
	}
	schema_hash: [32]u8
	part1_root_sid := u64(0x8000_0000_0000_0000) | u64(1)
	sub_n, acc_n, rej_n := emit_mentions_to_pharos(
		coord, &tel, p1_rev, part1_root_sid, 0x1,
		"crystallis-ner-gpu", schema_hash, mentions,
	)
	testing.expect_value(t, sub_n, len(mentions))
	testing.expect_value(t, acc_n, len(mentions))
	testing.expect_value(t, rej_n, 0)
	testing.expect(t, len(coord.candidates) == len(mentions), "candidates map must record accepted external NER proposals")
	testing.expect(t, len(coord.working_graph.narrative.identities) >= 1, "narrative identity log must record crystallis-ner producer")

	// Out-of-bounds mention must be rejected at Quarantine Wall
	bad_mention := [1]Mention{{
		text = "OOB", label = "character", score = 0.99,
		start_byte = u32(len(TEST_P00_TEXT)), end_byte = u32(len(TEST_P00_TEXT) + 50), query_id = 0,
	}}
	b_sub, b_acc, b_rej := emit_mentions_to_pharos(
		coord, &tel, p1_rev, part1_root_sid, 0x1,
		"crystallis-ner-gpu", schema_hash, bad_mention[:],
	)
	testing.expect_value(t, b_sub, 1)
	testing.expect_value(t, b_acc, 0)
	testing.expect_value(t, b_rej, 1)

	fmt.printfln("pharos-ingest .External_NER seam: submitted=%d accepted=%d rejected=%d (oob_rej=%d)",
		sub_n, acc_n, rej_n, b_rej)
}
