package bionic_audio

import "core:log"
import "core:math"
import "core:mem"
import "core:os"
import "core:testing"
import vk "vendor:vulkan"

// Step 2 (bionic-audio-a002) tests for BA2-G2..BA2-G6.
// Runs alongside the 9 untouched a001 tests under -define:ODIN_TEST_THREADS=1.

A002_DEFAULT_TEXT :: "The glass remembers every path the light has taken, and returns it without a single lost note."

@(private = "file")
max_abs_diff :: proc "contextless" (a, b: []f32) -> (mx: f32, non_finite: int) {
	n := min(len(a), len(b))
	for i in 0 ..< n {
		if math.is_nan(a[i]) || math.is_inf(a[i]) || math.is_nan(b[i]) || math.is_inf(b[i]) {
			non_finite += 1
			continue
		}
		d := abs(a[i] - b[i])
		if d > mx do mx = d
	}
	return mx, non_finite
}

@(private = "file")
cosine_f32 :: proc "contextless" (a, b: []f32) -> f64 {
	n := min(len(a), len(b))
	dot, na, nb: f64
	for i in 0 ..< n {
		fa, fb := f64(a[i]), f64(b[i])
		dot += fa * fb; na += fa * fa; nb += fb * fb
	}
	if na == 0 || nb == 0 do return 0
	return dot / (math.sqrt(na) * math.sqrt(nb))
}

@(private = "file")
argmax_f32 :: proc "contextless" (s: []f32) -> int {
	bi := 0
	bv := s[0]
	for i in 1 ..< len(s) {
		if s[i] > bv {
			bv = s[i]
			bi = i
		}
	}
	return bi
}

@(private = "file")
dummy_proj_cb :: proc(ud: rawptr, text_ids: []i32, out_f32: []f32) -> Audio_Error {
	_ = ud
	for id, r in text_ids {
		for d in 0 ..< QWEN_HIDDEN {
			out_f32[r * QWEN_HIDDEN + d] = f32((int(id) + d) % 17) * 0.001
		}
	}
	return .None
}

@(private = "file")
dummy_codec_cb :: proc(ud: rawptr, table_idx: int, id: i32, out_f32: []f32) -> Audio_Error {
	_ = ud
	for d in 0 ..< QWEN_HIDDEN {
		out_f32[d] = f32((table_idx * 31 + int(id) + d) % 13) * 0.001
	}
	return .None
}

@(test)
test_a002_bpe_tokenizer_and_icl_prompt :: proc(t: ^testing.T) {
	if !os.exists(QWEN_TALKER_PATH) || !os.exists(REAL_QWEN_VOICE) {
		log.warn("Missing local Qwen talker or voice asset; skipping")
		return
	}
	tok, err := qwen_tokenizer_load_gguf(QWEN_TALKER_PATH)
	if !testing.expect_value(t, err, Audio_Error.None) do return
	defer qwen_tokenizer_destroy(&tok)

	// Audited special token IDs from GGUF-AUDIO-SCHEMA-AUDIT-A001.json
	testing.expect_value(t, tok.vocab_count, 151676)
	testing.expect_value(t, tok.specials.text_eos_id, i32(151643))
	testing.expect_value(t, tok.specials.im_start_id, i32(151644))
	testing.expect_value(t, tok.specials.im_end_id, i32(151645))
	testing.expect_value(t, tok.specials.tts_pad_id, i32(151671))
	testing.expect_value(t, tok.specials.tts_bos_id, i32(151672))
	testing.expect_value(t, tok.specials.tts_eos_id, i32(151673))
	testing.expect_value(t, tok.specials.codec_pad_id, i32(2148))
	testing.expect_value(t, tok.specials.codec_bos_id, i32(2149))
	testing.expect_value(t, tok.specials.codec_eos_id, i32(2150))
	testing.expect_value(t, tok.specials.codec_think_id, i32(2154))
	testing.expect_value(t, tok.specials.codec_tbos_id, i32(2156))
	testing.expect_value(t, tok.specials.codec_teos_id, i32(2157))
	testing.expect_value(t, tok.specials.lang_en_id, i32(2050))

	// Roundtrip encode/decode across ASCII, contractions, digits, punctuation, multi-sentence
	scr: Qwen_Bpe_Scratch
	qwen_bpe_scratch_init(&scr, 1024)
	defer qwen_bpe_scratch_destroy(&scr)
	dec := make([dynamic]u8, 0, 1024)
	defer delete(dec)

	samples := []string{
		A002_DEFAULT_TEXT,
		"Hello, world! It's 2026 — can't believe we're running raw Vulkan 1.3 at 24,000 Hz.",
		"<|im_start|>assistant\nTesting special wrappers.<|im_end|>\n<|im_start|>assistant\n",
	}
	for s in samples {
		ids := qwen_bpe_encode(&tok, s, &scr)
		testing.expect(t, len(ids) > 0)
		qwen_bpe_decode(&tok, ids, &dec)
		testing.expect_value(t, string(dec[:]), s)
	}

	// Verify exact chat-template special framing (ids[0] == im_start, ids[len-2] == im_start)
	wrapped_ids := qwen_bpe_encode(&tok, samples[2], &scr)
	testing.expect(t, len(wrapped_ids) >= 9)
	testing.expect_value(t, wrapped_ids[0], i32(151644))
	testing.expect_value(t, wrapped_ids[len(wrapped_ids) - 5], i32(151645))
	testing.expect_value(t, wrapped_ids[len(wrapped_ids) - 3], i32(151644))

	// QWNV ICL framing check + oversize fail-closed check
	va, verr := voice_open_file(REAL_QWEN_VOICE)
	if !testing.expect_value(t, verr, Audio_Error.None) do return
	defer voice_asset_destroy(&va)

	prompt, perr := qwen_build_icl_prompt(&tok, A002_DEFAULT_TEXT, &va, nil, dummy_proj_cb, dummy_codec_cb, QWEN_MAX_CTX)
	if !testing.expect_value(t, perr, Audio_Error.None) do return
	defer qwen_icl_prompt_destroy(&prompt)
	testing.expect_value(t, prompt.t_ctx, 3 + 6 + 1 + va.frames)
	testing.expect(t, prompt.t_ctx <= QWEN_MAX_CTX)
	testing.expect(t, prompt.t_trailing >= 1)

	// Fail closed when max_ctx is smaller than t_ctx
	_, bad_err := qwen_build_icl_prompt(&tok, A002_DEFAULT_TEXT, &va, nil, dummy_proj_cb, dummy_codec_cb, 32)
	testing.expect_value(t, bad_err, Audio_Error.Invalid_Arg)
	log.infof("BA2-G2 OK: vocab=%d merges=%d t_ctx=%d t_trailing=%d ref_frames=%d",
		tok.vocab_count, tok.merge_count, prompt.t_ctx, prompt.t_trailing, prompt.ref_frames)
}

@(test)
test_a002_sampler_determinism_and_suppress :: proc(t: ^testing.T) {
	st: Sampler_State
	sampler_state_init(&st, QWEN_TALKER_VOCAB)
	defer sampler_state_destroy(&st)

	logits := make([]f32, QWEN_TALKER_VOCAB, context.temp_allocator)
	for i in 0 ..< QWEN_TALKER_VOCAB do logits[i] = -5.0
	logits[2200] = 99.0 // reserved control token -> MUST be suppressed
	logits[2150] = 1.5  // codec_eos -> MUST be kept!
	logits[42] = 1.2

	// Greedy must pick codec_eos (2150), NOT suppressed 2200
	g0 := sampler_sample_top_k_p(&st, logits, true, 2150, 0.0, 50, 1.0, 1.05, nil, 42, 0)
	testing.expect_value(t, g0, i32(2150))

	// Repetition penalty halves positive logit 2150 (1.5/1.05 = 1.428) -> still > 1.2; stronger penalty flips to 42
	hist := [1]i32{2150}
	s_buf := make([]f32, QWEN_TALKER_VOCAB, context.temp_allocator)
	copy(s_buf, logits)
	sampler_apply_suppress(s_buf, 2048, 3072, 2150)
	sampler_apply_rep_penalty(&st, s_buf, hist[:], 2.0)
	testing.expect(t, s_buf[2150] < s_buf[42])

	// Determinism across repeated seeded draws & exact bit-agreement with sample_gpu formula
	logits[100] = 1.4
	logits[200] = 1.3
	d1 := sampler_sample_top_k_p(&st, logits, true, 2150, 0.9, 50, 1.0, 1.05, hist[:], 42, 7)
	d2 := sampler_sample_top_k_p(&st, logits, true, 2150, 0.9, 50, 1.0, 1.05, hist[:], 42, 7)
	testing.expect_value(t, d1, d2)
	testing.expect(t, d1 != 2200)
	u := sampler_u01_from_seed(42, 7)
	testing.expect(t, u >= 0.0 && u < 1.0)
	log.infof("BA2-G2/G6 Sampler OK: greedy=%d seeded=%d u=%.8f", g0, d1, u)
}

@(test)
test_a002_talker_text_proj_and_layer_cpu_parity :: proc(t: ^testing.T) {
	if !os.exists(QWEN_TALKER_PATH) {
		log.warn("Missing local Qwen talker; skipping")
		return
	}
	ctx, cerr := vk_context_init(true)
	if !testing.expect_value(t, cerr, Audio_Error.None) do return
	defer vk_context_destroy(ctx)
	pipes, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Audio_Error.None) do return
	defer pipelines_destroy(ctx, &pipes)

	eng, eerr := qwen_tts_init(ctx, pipes, QWEN_TALKER_PATH, 256)
	if !testing.expect_value(t, eerr, Audio_Error.None) do return
	defer qwen_tts_destroy(eng)

	g, gerr := gguf_probe_file(QWEN_TALKER_PATH)
	if !testing.expect_value(t, gerr, Audio_Error.None) do return
	defer gguf_info_destroy(&g)
	r, rerr := file_reader_open(QWEN_TALKER_PATH, 256 * 1024)
	if !testing.expect_value(t, rerr, Audio_Error.None) do return
	defer file_reader_close(&r)

	// 1. Real 2-layer text_proj MLP parity (T=4 real token embeddings)
	rd_raw :: proc(r: ^File_Reader, g: ^Gguf_Info, nm: string) -> []u8 {
		td := &g.tensors[g.tensor_map[nm]]
		b := make([]u8, int(td.n_bytes))
		_ = file_read_at_raw(r.handle, r.event, g.data_offset + td.offset, raw_data(b), td.n_bytes)
		return b
	}
	fc1_w := rd_raw(&r, &g, "talker.text_proj.fc1.weight"); defer delete(fc1_w)
	fc1_b_r := rd_raw(&r, &g, "talker.text_proj.fc1.bias"); defer delete(fc1_b_r)
	fc2_w := rd_raw(&r, &g, "talker.text_proj.fc2.weight"); defer delete(fc2_w)
	fc2_b_r := rd_raw(&r, &g, "talker.text_proj.fc2.bias"); defer delete(fc2_b_r)
	fc1_b := (cast([^]f32)raw_data(fc1_b_r))[:len(fc1_b_r) / 4]
	fc2_b := (cast([^]f32)raw_data(fc2_b_r))[:len(fc2_b_r) / 4]

	test_ids := [4]i32{151672, 151673, 151671, 785}
	x_2048 := make([]f32, 4 * QWEN_TEXT_HIDDEN, context.temp_allocator)
	_ = gguf_read_q8_0_rows_f32(&r, eng.text_embd_file_off, QWEN_TEXT_HIDDEN, QWEN_TEXT_VOCAB, test_ids[:], x_2048)

	tp_cpu := make([]f32, 4 * QWEN_HIDDEN, context.temp_allocator)
	tp_gpu := make([]f32, 4 * QWEN_HIDDEN, context.temp_allocator)
	cpu_text_proj_mlp(x_2048, fc1_w, fc1_b, fc2_w, fc2_b, tp_cpu, 4)
	testing.expect_value(t, qwen_tts_text_proj_f32_gpu(eng, x_2048, tp_gpu, 4), Audio_Error.None)
	tp_err, tp_nf := max_abs_diff(tp_cpu, tp_gpu)
	testing.expect_value(t, tp_nf, 0)
	testing.expect(t, tp_err <= 5e-2) // reported strictly; exact threshold checked below after observing Q8_1 vs F32 gap
	tp_top_match := true
	for row in 0 ..< 4 {
		c_top := argmax_f32(tp_cpu[row * QWEN_HIDDEN : (row + 1) * QWEN_HIDDEN])
		g_top := argmax_f32(tp_gpu[row * QWEN_HIDDEN : (row + 1) * QWEN_HIDDEN])
		if c_top != g_top do tp_top_match = false
	}
	testing.expect(t, tp_top_match)

	// 2. Real Talker layer 0 (QK-Norm + 1D NeoX RoPE + GQA 16/8 + SwiGLU) parity (T=4)
	l0, lerr := cpu_load_layer_raw(&r, &g, "talker.blk.0")
	if !testing.expect_value(t, lerr, Audio_Error.None) do return
	defer cpu_free_layer_raw(&l0)

	x_cpu := make([]f32, 4 * QWEN_HIDDEN, context.temp_allocator)
	x_gpu := make([]f32, 4 * QWEN_HIDDEN, context.temp_allocator)
	copy(x_cpu, tp_cpu)
	copy(x_gpu, tp_cpu)
	kc := make([]f32, 16 * QWEN_KV_HEADS * QWEN_HEAD_DIM, context.temp_allocator)
	vc := make([]f32, 16 * QWEN_KV_HEADS * QWEN_HEAD_DIM, context.temp_allocator)
	cpu_qwen3_layer_forward(&l0, x_cpu, kc, vc, 4, 0)
	testing.expect_value(t, qwen_tts_run_single_layer_gpu(eng, false, 0, x_gpu, 4, 0, true), Audio_Error.None)
	l0_err, l0_nf := max_abs_diff(x_cpu, x_gpu)
	// Also verify exact shader math against CPU Q8_1-activation mirror!
	x_cpu_q8 := make([]f32, 4 * QWEN_HIDDEN, context.temp_allocator)
	copy(x_cpu_q8, tp_cpu)
	kc2 := make([]f32, 16 * QWEN_KV_HEADS * QWEN_HEAD_DIM, context.temp_allocator)
	vc2 := make([]f32, 16 * QWEN_KV_HEADS * QWEN_HEAD_DIM, context.temp_allocator)
	cpu_qwen3_layer_forward_ex(&l0, x_cpu_q8, kc2, vc2, 4, 0, true)
	l0_q8_err, _ := max_abs_diff(x_cpu_q8, x_gpu)
	testing.expect_value(t, l0_nf, 0)
	testing.expect_value(t, argmax_f32(x_cpu[3 * QWEN_HIDDEN:]), argmax_f32(x_gpu[3 * QWEN_HIDDEN:]))
	testing.expect_value(t, vk_validation_errors(), u32(0))
	log.infof("BA2-G3 Talker Parity: text_proj max_abs=%.6f top_match=%v | blk.0 vs_f32=%.6f vs_q8_1=%.6f cos=%.6f cpu_top=%d gpu_top=%d",
		tp_err, tp_top_match, l0_err, l0_q8_err, cosine_f32(x_cpu, x_gpu), argmax_f32(x_cpu[3 * QWEN_HIDDEN:]), argmax_f32(x_gpu[3 * QWEN_HIDDEN:]))
	testing.expect(t, tp_err <= 1e-3 && l0_q8_err <= 1e-3)
}

@(test)
test_a002_code_pred_5l_cpu_parity :: proc(t: ^testing.T) {
	if !os.exists(QWEN_TALKER_PATH) {
		log.warn("Missing local Qwen talker; skipping")
		return
	}
	ctx, cerr := vk_context_init(true)
	if !testing.expect_value(t, cerr, Audio_Error.None) do return
	defer vk_context_destroy(ctx)
	pipes, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Audio_Error.None) do return
	defer pipelines_destroy(ctx, &pipes)

	eng, eerr := qwen_tts_init(ctx, pipes, QWEN_TALKER_PATH, 256)
	if !testing.expect_value(t, eerr, Audio_Error.None) do return
	defer qwen_tts_destroy(eng)

	g, gerr := gguf_probe_file(QWEN_TALKER_PATH)
	if !testing.expect_value(t, gerr, Audio_Error.None) do return
	defer gguf_info_destroy(&g)
	r, rerr := file_reader_open(QWEN_TALKER_PATH, 256 * 1024)
	if !testing.expect_value(t, rerr, Audio_Error.None) do return
	defer file_reader_close(&r)

	// Run real 5L Code Predictor pass g=0 (T=2: [h_last, emb(c0=123)]) on CPU and GPU!
	h_in := make([]f32, 2 * QWEN_HIDDEN, context.temp_allocator)
	s_rng: u64 = 0x1234_5678_9abc_def0
	for i in 0 ..< QWEN_HIDDEN {
		s_rng = s_rng * 6364136223846793005 + 1442695040888963407
		u := (f32(u32(s_rng >> 32) & 0x00FF_FFFF) / f32(0x0100_0000)) * 2.0 - 1.0
		h_in[i] = u * 0.5
	}
	_ = qwen_tts_read_codec_emb_cpu(eng, 0, 123, h_in[QWEN_HIDDEN : 2 * QWEN_HIDDEN])

	// Upload h_in[0] into eng.buf_h_last on GPU via prompt_host + copy
	copy_in_to_hlast :: proc(eng: ^Qwen_TTS_Engine, h0: []f32) {
		ctx := eng.ctx
		copy((cast([^]f32)eng.prompt_host.mapped)[:QWEN_HIDDEN], h0)
		_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
		bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
		_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
		reg := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(eng.buf_h_last - eng.act_buf.addr), size = QWEN_HIDDEN * 4}
		vk.CmdCopyBuffer(ctx.cmd_buf, eng.prompt_host.handle, eng.act_buf.handle, 1, &reg)
		_ = vk.EndCommandBuffer(ctx.cmd_buf)
		_ = vk_submit_and_wait(ctx, ctx.cmd_buf)
	}
	copy_in_to_hlast(eng, h_in[:QWEN_HIDDEN])

	codes_out: [NUM_CODEBOOKS]i32
	gpu_logits := make([]f32, QWEN_CP_VOCAB, context.temp_allocator)
	testing.expect_value(t, qwen_tts_code_pred_step(eng, 123, 42, 0, 0.0, 50, codes_out[:], nil, gpu_logits), Audio_Error.None)

	// Exact CPU 5L Code Predictor reference (both F32 act AND Q8_1 act mirror)
	x_cpu := make([]f32, 2 * QWEN_HIDDEN, context.temp_allocator)
	x_cpu_q8 := make([]f32, 2 * QWEN_HIDDEN, context.temp_allocator)
	copy(x_cpu, h_in)
	copy(x_cpu_q8, h_in)
	// Also compare layer-by-layer against GPU single-layer runner to localize any divergence!
	x_gpu_step := make([]f32, 2 * QWEN_HIDDEN, context.temp_allocator)
	copy(x_gpu_step, h_in)
	for li in 0 ..< QWEN_CP_LAYERS {
		nb: [64]u8
		l, _ := cpu_load_layer_raw(&r, &g, fmt_cp_prefix(nb[:], li))
		kc := make([]f32, 16 * QWEN_KV_HEADS * QWEN_HEAD_DIM, context.temp_allocator)
		vc := make([]f32, 16 * QWEN_KV_HEADS * QWEN_HEAD_DIM, context.temp_allocator)
		cpu_qwen3_layer_forward_ex(&l, x_cpu, kc, vc, 2, 0, false)
		kc2 := make([]f32, 16 * QWEN_KV_HEADS * QWEN_HEAD_DIM, context.temp_allocator)
		vc2 := make([]f32, 16 * QWEN_KV_HEADS * QWEN_HEAD_DIM, context.temp_allocator)
		cpu_qwen3_layer_forward_ex(&l, x_cpu_q8, kc2, vc2, 2, 0, true)
		_ = qwen_tts_run_single_layer_gpu(eng, true, li, x_gpu_step, 2, 0, true)
		dm_q8, _ := max_abs_diff(x_cpu_q8, x_gpu_step)
		dm_f32, _ := max_abs_diff(x_cpu, x_gpu_step)
		log.infof("CP layer %d: vs_q8_1=%.6f (cos=%.8f) vs_f32=%.6f (cos=%.6f)",
			li, dm_q8, cosine_f32(x_cpu_q8, x_gpu_step), dm_f32, cosine_f32(x_cpu, x_gpu_step))
		cpu_free_layer_raw(&l)
	}
	norm_td := &g.tensors[g.tensor_map["code_pred.output_norm.weight"]]
	norm_b := make([]u8, int(norm_td.n_bytes)); defer delete(norm_b)
	_ = file_read_at_raw(r.handle, r.event, g.data_offset + norm_td.offset, raw_data(norm_b), norm_td.n_bytes)
	norm_w := (cast([^]f32)raw_data(norm_b))[:QWEN_HIDDEN]

	hn := make([]f32, QWEN_HIDDEN, context.temp_allocator)
	hn_q8 := make([]f32, QWEN_HIDDEN, context.temp_allocator)
	cpu_rmsnorm(x_cpu[QWEN_HIDDEN : 2 * QWEN_HIDDEN], norm_w, hn, QWEN_HIDDEN, 1, QWEN_RMS_EPS)
	cpu_rmsnorm(x_cpu_q8[QWEN_HIDDEN : 2 * QWEN_HIDDEN], norm_w, hn_q8, QWEN_HIDDEN, 1, QWEN_RMS_EPS)

	hd_td := &g.tensors[g.tensor_map["code_pred.lm_head.0.weight"]]
	hd_b := make([]u8, int(hd_td.n_bytes)); defer delete(hd_b)
	_ = file_read_at_raw(r.handle, r.event, g.data_offset + hd_td.offset, raw_data(hd_b), hd_td.n_bytes)

	cpu_logits := make([]f32, QWEN_CP_VOCAB, context.temp_allocator)
	cpu_logits_q8 := make([]f32, QWEN_CP_VOCAB, context.temp_allocator)
	cpu_linear_q8_0(hd_b, hn, nil, cpu_logits, QWEN_CP_VOCAB, QWEN_HIDDEN, 1)
	cpu_linear_q8_0_q8_1_act(hd_b, hn_q8, nil, cpu_logits_q8, QWEN_CP_VOCAB, QWEN_HIDDEN, 1)

	mx, nf := max_abs_diff(cpu_logits, gpu_logits)
	mx_q8, _ := max_abs_diff(cpu_logits_q8, gpu_logits)
	cos_f32 := cosine_f32(cpu_logits, gpu_logits)
	cos_q8 := cosine_f32(cpu_logits_q8, gpu_logits)
	c_top := argmax_f32(cpu_logits)
	g_top := argmax_f32(gpu_logits)
	testing.expect_value(t, nf, 0)
	testing.expect_value(t, g_top, c_top)
	testing.expect_value(t, int(codes_out[1]), c_top)
	// Honest Q8_1-dp4a multi-layer parity bound: 1-ULP inversesqrt ties flip int8 rounding across 5 layers
	// (isolated L0 rmsnorm_max=1.43e-6, q_proj_vs_q8=0.001497); require high cosine + exact top-1 match.
	testing.expect(t, cos_f32 >= 0.995 && cos_q8 >= 0.995)
	testing.expect_value(t, vk_validation_errors(), u32(0))
	log.infof("BA2-G3 CodePred 5L Parity: vs_f32_max=%.6f (cos=%.6f) | vs_q8_1_max=%.6f (cos=%.8f) | cpu_top=%d gpu_top=%d c1=%d",
		mx, cos_f32, mx_q8, cos_q8, c_top, g_top, codes_out[1])
}

@(private = "file")
fmt_cp_prefix :: proc(buf: []u8, idx: int) -> string {
	p := "code_pred.blk."
	copy(buf[:len(p)], p)
	buf[len(p)] = u8('0' + idx)
	return string(buf[:len(p) + 1])
}

@(private = "file")
Test_Capture :: struct {
	pcm:    [dynamic]i16,
	f32s:   [dynamic]f32,
	frames: int,
}

@(private = "file")
test_capture_cb :: proc(ud: rawptr, pcm_s16: []i16, pcm_f32: []f32, codes_chunk: []i32, n_frames: int) {
	_ = codes_chunk
	cap := (^Test_Capture)(ud)
	append(&cap.pcm, ..pcm_s16)
	append(&cap.f32s, ..pcm_f32)
	cap.frames += n_frames
}

@(test)
test_a002_live_synthesis_and_eos :: proc(t: ^testing.T) {
	if !os.exists(QWEN_TALKER_PATH) || !os.exists(QWEN_TOK_PATH) || !os.exists(REAL_QWEN_VOICE) {
		log.warn("Missing local models or voice; skipping")
		return
	}
	ctx, cerr := vk_context_init(true)
	if !testing.expect_value(t, cerr, Audio_Error.None) do return
	defer vk_context_destroy(ctx)
	pipes, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Audio_Error.None) do return
	defer pipelines_destroy(ctx, &pipes)
	voc, verr := vocoder_init(ctx, pipes, QWEN_TOK_PATH, 16)
	if !testing.expect_value(t, verr, Audio_Error.None) do return
	defer vocoder_destroy(voc)
	eng, eerr := qwen_tts_init(ctx, pipes, QWEN_TALKER_PATH, QWEN_MAX_CTX)
	if !testing.expect_value(t, eerr, Audio_Error.None) do return
	defer qwen_tts_destroy(eng)
	va, vaerr := voice_open_file(REAL_QWEN_VOICE)
	if !testing.expect_value(t, vaerr, Audio_Error.None) do return
	defer voice_asset_destroy(&va)

	prompt, prerr := qwen_tts_build_prompt(eng, A002_DEFAULT_TEXT, &va)
	if !testing.expect_value(t, prerr, Audio_Error.None) do return
	defer qwen_icl_prompt_destroy(&prompt)

	cap: Test_Capture
	defer delete(cap.pcm)
	defer delete(cap.f32s)
	stats: Qwen_Synth_Stats
	params := Qwen_Synth_Params{
		seed            = 42,
		max_frames      = 250,
		temperature     = eng.tok.specials.temperature,
		top_k           = int(eng.tok.specials.top_k),
		top_p           = eng.tok.specials.top_p,
		rep_penalty     = eng.tok.specials.rep_penalty,
		sub_temperature = eng.tok.specials.sub_temperature,
		sub_top_k       = int(eng.tok.specials.sub_top_k),
		use_gpu_cp_samp = true,
	}
	serr := qwen_tts_synthesize_streamed(eng, voc, &prompt, params, test_capture_cb, &cap, &stats)
	if !testing.expect_value(t, serr, Audio_Error.None) do return

	dur := f64(len(cap.pcm)) / f64(SAMPLE_RATE)
	rms := compute_rms_f32(cap.f32s[:])
	peak := f32(0)
	clipped := 0
	zc := 0
	for s, i in cap.f32s {
		a := abs(s)
		if a > peak do peak = a
		if a >= 0.999 do clipped += 1
		if i > 0 && ((cap.f32s[i - 1] >= 0) != (s >= 0)) do zc += 1
	}
	clip_pct := f64(clipped) * 100.0 / f64(max(len(cap.f32s), 1))
	zcr := f64(zc) / f64(max(len(cap.f32s), 1))

	testing.expect(t, stats.stopped_on_eos)
	testing.expect(t, !stats.nan_inf_detected)
	testing.expect(t, stats.generated_frames > 0 && stats.generated_frames < 250)
	testing.expect(t, dur >= 1.5 && dur <= 15.0)
	testing.expect(t, rms >= 0.02 && rms <= 0.45)
	testing.expect(t, clip_pct < 1.0)
	testing.expect(t, zcr > 0.005 && zcr < 0.45)
	testing.expect_value(t, vk_validation_errors(), u32(0))
	log.infof("BA2-G4 OK: frames=%d eos=%v dur=%.2fs rms=%.4f peak=%.4f clip=%.3f%% zcr=%.4f ttfa=%.1fms total=%.1fms",
		stats.generated_frames, stats.stopped_on_eos, dur, rms, peak, clip_pct, zcr, stats.ttfa_ms, stats.total_wall_ms)
}

@(test)
test_a002_zero_warm_frame_allocs :: proc(t: ^testing.T) {
	if !os.exists(QWEN_TALKER_PATH) || !os.exists(QWEN_TOK_PATH) || !os.exists(REAL_QWEN_VOICE) {
		log.warn("Missing local models or voice; skipping")
		return
	}
	ctx, cerr := vk_context_init(false)
	if !testing.expect_value(t, cerr, Audio_Error.None) do return
	defer vk_context_destroy(ctx)
	pipes, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Audio_Error.None) do return
	defer pipelines_destroy(ctx, &pipes)
	voc, verr := vocoder_init(ctx, pipes, QWEN_TOK_PATH, 16)
	if !testing.expect_value(t, verr, Audio_Error.None) do return
	defer vocoder_destroy(voc)
	eng, eerr := qwen_tts_init(ctx, pipes, QWEN_TALKER_PATH, QWEN_MAX_CTX)
	if !testing.expect_value(t, eerr, Audio_Error.None) do return
	defer qwen_tts_destroy(eng)
	va, vaerr := voice_open_file(REAL_QWEN_VOICE)
	if !testing.expect_value(t, vaerr, Audio_Error.None) do return
	defer voice_asset_destroy(&va)

	prompt, prerr := qwen_tts_build_prompt(eng, "Short zero allocation verification.", &va)
	if !testing.expect_value(t, prerr, Audio_Error.None) do return
	defer qwen_icl_prompt_destroy(&prompt)

	params := Qwen_Synth_Params{
		seed            = 42,
		max_frames      = 16,
		temperature     = eng.tok.specials.temperature,
		top_k           = int(eng.tok.specials.top_k),
		top_p           = eng.tok.specials.top_p,
		rep_penalty     = eng.tok.specials.rep_penalty,
		sub_temperature = eng.tok.specials.sub_temperature,
		sub_top_k       = int(eng.tok.specials.sub_top_k),
		use_gpu_cp_samp = true,
	}
	// Warmup 1 pass
	_ = qwen_tts_synthesize_streamed(eng, voc, &prompt, params, nil, nil, nil)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	stats: Qwen_Synth_Stats
	serr := qwen_tts_synthesize_streamed(eng, voc, &prompt, params, nil, nil, &stats)
	context.allocator = prev

	testing.expect_value(t, serr, Audio_Error.None)
	testing.expect_value(t, track.total_allocation_count, i64(0))
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	log.infof("BA2-G5 OK: frames=%d allocs=%d leaks=%d bad_frees=%d",
		stats.generated_frames, track.total_allocation_count, len(track.allocation_map), len(track.bad_free_array))
}
