package bionic_jina

import "core:fmt"
import "core:math"
import "core:mem"
import "core:os"
import "core:testing"
import win "core:sys/windows"
import bq "../../bionic-quant/src"

F16V_CRYSTAL_PATH :: "C:/bionic-jina-target/jina-v5-c6b-f16v.bjin01"
Q8V_CRYSTAL_PATH  :: "C:/bionic-jina-target/jina-v5-c6b-q8v.bjin01"

@(private)
cosine_f32 :: proc(a, b: []f32) -> f64 {
	dot, na, nb := f64(0), f64(0), f64(0)
	for i in 0..<len(a) {
		af := f64(a[i])
		bf := f64(b[i])
		dot += af * bf
		na += af * af
		nb += bf * bf
	}
	return dot / max(math.sqrt(na) * math.sqrt(nb), 1e-12)
}

@(test)
test_gate_j1_custody_and_fail_closed :: proc(t: ^testing.T) {
	if !os.exists(Q8V_CRYSTAL_PATH) do return

	c, ok := crystal_open(Q8V_CRYSTAL_PATH, require_verified = true, keep_device_sections = false)
	testing.expect(t, ok, "verified Q8V crystal_open must succeed")
	testing.expect(t, c.verified, "crystal must be BLAKE3 verified")
	testing.expect(t, len(c.dev_bytes) == 0, "keep_device_sections=false must not retain C6B weights on host")
	crystal_destroy(&c)

	// 1-byte tamper in payload must fail closed
	tamper_path := "C:/bionic-jina-target/_tmp_tamper_test.bjin01"
	raw, rerr := os.read_entire_file(Q8V_CRYSTAL_PATH, context.allocator)
	if !testing.expect(t, rerr == nil && len(raw) > BJIN_HEADER_SIZE + 1024, "read Q8V for tamper test") do return
	defer {
		delete(raw)
		_ = os.remove(tamper_path)
	}
	raw[BJIN_HEADER_SIZE + 512] ~= 0x01
	_ = os.write_entire_file(tamper_path, raw)
	_, bad_ok := crystal_open(tamper_path, require_verified = true, keep_device_sections = false)
	testing.expect(t, !bad_ok, "1-byte payload tamper must fail closed")

	// Tampering c6b_blake3 must fail closed even before payload check
	raw[BJIN_HEADER_SIZE + 512] ~= 0x01
	raw[64] ~= 0x01
	_ = os.write_entire_file(tamper_path, raw)
	_, bad_c6b := crystal_open(tamper_path, require_verified = false, keep_device_sections = false)
	testing.expect(t, !bad_c6b, "FROZEN_C6B_BLAKE3 tamper must fail closed")
}

@(test)
test_gate_j1_bpe_tokenizer_edge_cases_and_zero_alloc :: proc(t: ^testing.T) {
	if !os.exists(Q8V_CRYSTAL_PATH) do return
	c, ok := crystal_open(Q8V_CRYSTAL_PATH, require_verified = true, keep_device_sections = false)
	if !testing.expect(t, ok, "open Q8V for tokenizer") do return
	defer crystal_destroy(&c)

	tok: Bpe_Tokenizer
	if !testing.expect(t, bpe_tokenizer_init(&tok, c.bpe_raw), "bpe_tokenizer_init") do return
	defer bpe_tokenizer_destroy(&tok)

	sc: Bpe_Scratch
	bpe_scratch_init(&sc)
	defer bpe_scratch_destroy(&sc)

	// 1. Exact HF edge-case vector checks captured from Python tokenizers 0.23.2
	q0 := bpe_encode(&tok, "Query: how does the refuge tear open and threaten the characters?", &sc)
	exp_q0 := []i32{2929, 25, 1268, 1587, 279, 14850, 18036, 1825, 323, 40250, 279, 5885, 30, 128001}
	testing.expect(t, len(q0) == len(exp_q0), "q0 token count")
	for i in 0..<min(len(q0), len(exp_q0)) {
		testing.expect_value(t, q0[i], exp_q0[i])
	}

	ws := bpe_encode(&tok, "   hello  world\n\n  foo", &sc)
	exp_ws := []i32{256, 24748, 220, 1917, 271, 220, 15586, 128001}
	testing.expect(t, len(ws) == len(exp_ws), "ws token count")
	for i in 0..<min(len(ws), len(exp_ws)) {
		testing.expect_value(t, ws[i], exp_ws[i])
	}

	con := bpe_encode(&tok, "It's DON'T we're I've I'LL", &sc)
	exp_con := []i32{2181, 596, 45373, 17773, 584, 2351, 358, 3077, 358, 6, 4178, 128001}
	testing.expect(t, len(con) == len(exp_con), "contraction token count")
	for i in 0..<min(len(con), len(exp_con)) {
		testing.expect_value(t, con[i], exp_con[i])
	}

	mk := bpe_encode(&tok, "<|mask|> hello <|end_of_text|>", &sc)
	exp_mk := []i32{128002, 24748, 220, 128001, 128001}
	testing.expect(t, len(mk) == len(exp_mk), "added token count")
	for i in 0..<min(len(mk), len(exp_mk)) {
		testing.expect_value(t, mk[i], exp_mk[i])
	}

	em := bpe_encode(&tok, "", &sc)
	testing.expect(t, len(em) == 1 && em[0] == 128001, "empty input -> [EOS]")

	// 2. Zero warm steady-state heap allocations under Tracking_Allocator
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	{
		context.allocator = mem.tracking_allocator(&track)
		for _ in 0..<100 {
			_ = bpe_encode(&tok, "Document: Verification protocols require exact UTF-8 byte intervals and SHA-256 digests across 1024 tokens.", &sc)
		}
	}
	testing.expect_value(t, len(track.allocation_map), 0)
}

@(test)
test_gate_j1_j4_gpu_determinism_zero_alloc_and_evict_lifecycle :: proc(t: ^testing.T) {
	if !os.exists(Q8V_CRYSTAL_PATH) do return
	c, ok := crystal_open(Q8V_CRYSTAL_PATH, require_verified = true, keep_device_sections = false)
	if !testing.expect(t, ok, "open Q8V streamed") do return
	defer crystal_destroy(&c)

	tok: Bpe_Tokenizer
	if !testing.expect(t, bpe_tokenizer_init(&tok, c.bpe_raw), "init tok") do return
	defer bpe_tokenizer_destroy(&tok)
	sc: Bpe_Scratch
	bpe_scratch_init(&sc)
	defer bpe_scratch_destroy(&sc)

	ge: Gpu_Engine
	if !testing.expect(t, gpu_engine_init(&ge, &c), "gpu_engine_init") do return
	defer gpu_engine_destroy(&ge)
	testing.expect_value(t, ge.telemetry.lifecycle, Engine_Lifecycle.Warm)

	// Confirm only nvcuda.dll is loaded (zero cudart64 / cublas64 / onnxruntime)
	w_ort := win.utf8_to_wstring("onnxruntime.dll", context.temp_allocator)
	w_cublas := win.utf8_to_wstring("cublas64_12.dll", context.temp_allocator)
	w_cudart := win.utf8_to_wstring("cudart64_12.dll", context.temp_allocator)
	testing.expect(t, win.GetModuleHandleW(w_ort) == nil, "onnxruntime.dll must not be loaded")
	testing.expect(t, win.GetModuleHandleW(w_cublas) == nil, "cublas64_12.dll must not be loaded")
	testing.expect(t, win.GetModuleHandleW(w_cudart) == nil, "cudart64_12.dll must not be loaded")

	texts := [8]string{
		"Query: how does the refuge tear open and threaten the characters?",
		"Document: The refuge tore open while the room lost its certainty.",
		"Document: Kai and Aella braced as the hidden structure began to fail.",
		"Query: which retention window governs lot intake after supersession?",
		"Document: A recipe note describes lemon bread, citrus zest, butter, and flour.",
		"Document: Verification protocols preserve exact UTF-8 byte intervals and hashes.",
		"Query: how are Matryoshka representations truncated cleanly?",
		"Document: Short text.",
	}
	seqs: [8][]i32
	bufs: [8][64]i32
	for i in 0..<8 {
		enc := bpe_encode(&tok, texts[i], &sc, MAX_SEQ_LEN, true)
		copy(bufs[i][:], enc)
		seqs[i] = bufs[i][:len(enc)]
	}

	out1 := make([]f32, 8 * HIDDEN_SIZE)
	out2 := make([]f32, 8 * HIDDEN_SIZE)
	out_b1 := make([]f32, HIDDEN_SIZE)
	defer { delete(out1); delete(out2); delete(out_b1) }

	// Warm graph capture for B=1 and B=8
	testing.expect(t, gpu_embed_tokens(&ge, &c, seqs[:1], HIDDEN_SIZE, out_b1), "B=1 graph warmup")
	testing.expect(t, gpu_embed_tokens(&ge, &c, seqs[:], HIDDEN_SIZE, out1), "B=8 graph warmup")

	// Zero steady-state warm host allocs + bitwise determinism
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	{
		context.allocator = mem.tracking_allocator(&track)
		for _ in 0..<10 {
			testing.expect(t, gpu_embed_tokens(&ge, &c, seqs[:], HIDDEN_SIZE, out2), "warm B=8 replay")
		}
	}
	testing.expect_value(t, len(track.allocation_map), 0)

	max_det := f32(0)
	for i in 0..<len(out1) {
		d := abs(out1[i] - out2[i])
		if d > max_det do max_det = d
	}
	testing.expect_value(t, max_det, f32(0))

	// Varlen B=8 vs B=1 parity check on seq 0
	cos_b1_b8 := cosine_f32(out_b1, out1[:HIDDEN_SIZE])
	testing.expect(t, cos_b1_b8 > 0.99999, "B=1 vs B=8 varlen FA2 isolation")

	// Cold -> Warm -> Evict -> Warm lifecycle stress (50 batches across evict/reload cycles)
	gpu_evict(&ge)
	testing.expect_value(t, ge.telemetry.lifecycle, Engine_Lifecycle.Evicted)
	testing.expect_value(t, ge.telemetry.evict_count, u64(1))
	testing.expect(t, gpu_ensure_warm(&ge, &c), "gpu_ensure_warm reload")
	testing.expect_value(t, ge.telemetry.lifecycle, Engine_Lifecycle.Warm)
	testing.expect_value(t, ge.telemetry.load_count, u64(2))

	for _ in 0..<50 {
		testing.expect(t, gpu_embed_tokens(&ge, &c, seqs[:], HIDDEN_SIZE, out2), "50-batch post-reload")
	}
	max_post := f32(0)
	for i in 0..<len(out1) {
		d := abs(out1[i] - out2[i])
		if d > max_post do max_post = d
	}
	testing.expect_value(t, max_post, f32(0))
	fmt.printfln("Gate J1/J4 GPU Q8V: det=%.8f B1vsB8_cos=%.7f vram_weights=%.2fMiB vram_delta=%.2fMiB graphs=%d",
		max_det, cos_b1_b8, f64(ge.telemetry.vram_weights_bytes)/1048576.0,
		f64(ge.telemetry.vram_delta_bytes)/1048576.0, ge.telemetry.captured_graphs)
}

@(test)
test_gate_j2_j3_vocab_mrl_cpu_and_bionic_quant_seam :: proc(t: ^testing.T) {
	if !os.exists(F16V_CRYSTAL_PATH) || !os.exists(Q8V_CRYSTAL_PATH) do return

	cf, okf := crystal_open(F16V_CRYSTAL_PATH, require_verified = true, keep_device_sections = false)
	cq, okq := crystal_open(Q8V_CRYSTAL_PATH, require_verified = true, keep_device_sections = true)
	if !testing.expect(t, okf && okq, "open F16V & Q8V crystals") do return
	defer crystal_destroy(&cf)
	defer crystal_destroy(&cq)

	tok: Bpe_Tokenizer
	if !testing.expect(t, bpe_tokenizer_init(&tok, cq.bpe_raw), "init tok") do return
	defer bpe_tokenizer_destroy(&tok)
	sc: Bpe_Scratch
	bpe_scratch_init(&sc)
	defer bpe_scratch_destroy(&sc)

	texts := [4]string{
		"Query: how does the refuge tear open and threaten the characters?",
		"Document: The refuge tore open while the room lost its certainty.",
		"Document: Kai and Aella braced as the hidden structure began to fail.",
		"Document: A recipe note describes lemon bread, citrus zest, butter, and flour.",
	}
	seqs: [4][]i32
	bufs: [4][64]i32
	for i in 0..<4 {
		enc := bpe_encode(&tok, texts[i], &sc, MAX_SEQ_LEN, true)
		copy(bufs[i][:], enc)
		seqs[i] = bufs[i][:len(enc)]
	}

	gf, gq: Gpu_Engine
	if !testing.expect(t, gpu_engine_init(&gf, &cf) && gpu_engine_init(&gq, &cq), "gpu inits") do return
	defer gpu_engine_destroy(&gf)
	defer gpu_engine_destroy(&gq)

	ce: Cpu_Engine
	if !testing.expect(t, cpu_engine_init(&ce, &cq, .P3_Packed_Cpu, 4, 256), "cpu init") do return
	defer cpu_engine_destroy(&ce)

	out_f := make([]f32, 4 * HIDDEN_SIZE)
	out_q := make([]f32, 4 * HIDDEN_SIZE)
	out_c := make([]f32, 4 * HIDDEN_SIZE)
	defer { delete(out_f); delete(out_q); delete(out_c) }

	testing.expect(t, gpu_embed_tokens(&gf, &cf, seqs[:], HIDDEN_SIZE, out_f), "gpu f16v")
	testing.expect(t, gpu_embed_tokens(&gq, &cq, seqs[:], HIDDEN_SIZE, out_q), "gpu q8v")
	testing.expect(t, cpu_embed_tokens(&ce, &cq, seqs[:], HIDDEN_SIZE, out_c), "cpu p3")

	min_q8_cos, min_cpu_cos := f64(1.0), f64(1.0)
	for i in 0..<4 {
		cf_i := out_f[i*HIDDEN_SIZE : (i+1)*HIDDEN_SIZE]
		cq_i := out_q[i*HIDDEN_SIZE : (i+1)*HIDDEN_SIZE]
		cc_i := out_c[i*HIDDEN_SIZE : (i+1)*HIDDEN_SIZE]
		min_q8_cos = min(min_q8_cos, cosine_f32(cf_i, cq_i))
		min_cpu_cos = min(min_cpu_cos, cosine_f32(cq_i, cc_i))
	}
	testing.expect(t, min_q8_cos > 0.9998, "Q8V vs F16V cosine must exceed 0.9998")
	testing.expect(t, min_cpu_cos > 0.990, "CPU P3 vs GPU Q8V cosine must exceed 0.990")

	// Direct bionic-quant fused TQ4 epilogue + Cow_Directory seam parity
	space := bq.Space_ID{0 = 0xA1, 1 = 0xB2, 2 = 0xC3}
	dir := bq.cow_directory_init(space, true)
	defer bq.cow_directory_destroy(&dir)
	sids := [4]u64{101, 102, 103, 104}
	acls := [4]u64{1, 1, 1, 1}
	n_comm, comm_ok := jina_embed_into_bionic_quant(&gq, &cq, &tok, &sc, &dir, 7, sids[:], acls[:], texts[:])
	testing.expect(t, comm_ok && n_comm == 4, "jina_embed_into_bionic_quant must commit 4 rows")

	// Compare GPU-produced slab codes against CPU bq.quantize_vector_with_plan
	snap, snap_ok := bq.cow_acquire(&dir, 0)
	if !testing.expect(t, snap_ok, "cow_acquire") do return
	defer bq.cow_release(&dir, snap)

	exact_nibs := 0
	tot_nibs := 4 * bq.DIMENSION
	plan := bq.hadamard_plan_init(space)
	work: [bq.DIMENSION]f32
	qv: bq.Quantized_Vector
	for lane in 0..<4 {
		_ = bq.quantize_vector_with_plan(out_q[lane*bq.DIMENSION:(lane+1)*bq.DIMENSION], plan, &qv, work[:])
		for pair in 0..<bq.PACKED_BYTES {
			gpu_b := snap.root.view.slabs[0].codes[pair * bq.SLAB_ROWS + lane]
			cpu_b := qv.codes[pair]
			if (gpu_b & 0x0F) == (cpu_b & 0x0F) do exact_nibs += 1
			if (gpu_b >> 4) == (cpu_b >> 4) do exact_nibs += 1
		}
	}
	nibble_pct := f64(exact_nibs) * 100.0 / f64(tot_nibs)
	testing.expect(t, nibble_pct >= 99.9, "GPU fused TQ4 epilogue must match CPU >= 99.9%")

	// Search committed Cow_Directory via BQ1 + TQ4 + exact rerank -> top-1 must hit symbol_id 101!
	search_sc: bq.Search_Scratch
	_, search_ok := bq.search_bq1_funnel_top64_exact10(snap.root.view, out_q[:bq.DIMENSION], bq.Search_Options{query_acl = 1, result_k = 4, bq1_shortlist = 4}, &search_sc)
	testing.expect(t, search_ok && search_sc.result_len > 0 && search_sc.results[0].symbol_id == 101, "Cow_Directory search top-1 must retrieve symbol 101")

	fmt.printfln("Gate J2/J3: Q8V_min_cos=%.6f CPU_P3_min_cos=%.6f fused_TQ4_match=%.2f%% top1_sym=%d",
		min_q8_cos, min_cpu_cos, nibble_pct, search_sc.results[0].symbol_id)
}
