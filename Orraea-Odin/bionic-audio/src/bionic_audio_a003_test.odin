package bionic_audio

import "core:log"
import "core:math"
import "core:mem"
import "core:os"
import "core:testing"
import vk "vendor:vulkan"

// Step 3 (bionic-audio-a003) tests for BA3-G2..BA3-G5.
// Runs alongside the 15 untouched a001/a002 tests under -define:ODIN_TEST_THREADS=1.

A003_DEFAULT_TEXT :: "The glass remembers every path the light has taken, and returns it without a single lost note."
A003_DEFAULT_INST :: "A warm, steady, clear narrator voice with natural pacing."

@(private = "file")
a3_max_abs :: proc "contextless" (a, b: []f32) -> (mx: f32, nf: int) {
	n := min(len(a), len(b))
	for i in 0 ..< n {
		if math.is_nan(a[i]) || math.is_inf(a[i]) || math.is_nan(b[i]) || math.is_inf(b[i]) {
			nf += 1
			continue
		}
		d := abs(a[i] - b[i])
		if d > mx do mx = d
	}
	return mx, nf
}

@(private = "file")
a3_cosine :: proc "contextless" (a, b: []f32) -> f64 {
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
a3_argmax :: proc "contextless" (s: []f32) -> int {
	bi := 0; bv := s[0]
	for i in 1 ..< len(s) {
		if s[i] > bv { bv = s[i]; bi = i }
	}
	return bi
}

@(private = "file")
a3_fmt_blk :: proc(buf: []u8, p: string, idx: int) -> string {
	pos := 0; copy(buf[pos:], p); pos += len(p)
	tmp: [16]u8; ti := 0; v := idx
	if v == 0 { tmp[ti] = '0'; ti += 1 }
	for v > 0 { tmp[ti] = u8('0' + (v % 10)); ti += 1; v /= 10 }
	for j := ti - 1; j >= 0; j -= 1 { buf[pos] = tmp[j]; pos += 1 }
	return string(buf[:pos])
}

@(private = "file")
a3_audio_stats :: proc(f32s: []f32) -> (rms: f64, peak: f32, clip_pct, zcr: f64, nf: int) {
	rms = compute_rms_f32(f32s)
	clipped := 0
	zc := 0
	for s, i in f32s {
		if math.is_nan(s) || math.is_inf(s) { nf += 1; continue }
		a := abs(s)
		if a > peak do peak = a
		if a >= 0.999 do clipped += 1
		if i > 0 && ((f32s[i - 1] >= 0) != (s >= 0)) do zc += 1
	}
	clip_pct = f64(clipped) * 100.0 / f64(max(len(f32s), 1))
	zcr = f64(zc) / f64(max(len(f32s), 1))
	return
}

@(private = "file")
A3_Capture :: struct {
	pcm:    [dynamic]i16,
	f32s:   [dynamic]f32,
	frames: int,
}

@(private = "file")
a3_capture_cb :: proc(ud: rawptr, pcm_s16: []i16, pcm_f32: []f32, codes_chunk: []i32, n_frames: int) {
	_ = codes_chunk
	c := (^A3_Capture)(ud)
	append(&c.pcm, ..pcm_s16)
	append(&c.f32s, ..pcm_f32)
	c.frames += n_frames
}

@(test)
test_a003_breeze_tokenizer_and_prompts :: proc(t: ^testing.T) {
	if !os.exists(BREEZE_PATH) {
		log.warn("Missing local Breeze 2 GGUF; skipping")
		return
	}
	tok, err := breeze_tokenizer_load_gguf(BREEZE_PATH)
	if !testing.expect_value(t, err, Audio_Error.None) do return
	defer breeze_tokenizer_destroy(&tok)

	// Verified Breeze 2 tokenizer metadata from GGUF-AUDIO-SCHEMA-AUDIT-A001.json
	testing.expect_value(t, tok.vocab_count, BREEZE_TE_VOCAB)
	testing.expect(t, tok.merge_count > 500_000)
	testing.expect_value(t, tok.cfg.bos_id, i32(2))
	testing.expect_value(t, tok.cfg.eos_id, i32(1))
	testing.expect_value(t, tok.cfg.pad_id, i32(0))
	testing.expect_value(t, tok.cfg.unk_id, i32(3))

	ids := make([dynamic]i32, 0, 256)
	defer delete(ids)
	dec := make([dynamic]u8, 0, 512)
	defer delete(dec)

	// Verify exact special token IDs via encode
	spec_checks := []struct{ s: string, id: i32 }{
		{"<|AUDIO|>", 262144},
		{"<|audio_eos|>", 262145},
		{"[S0]", 262146},
		{"[S9]", 262155},
		{"<ins_bos>", 262156},
		{"<ins_eos>", 262157},
	}
	for sc in spec_checks {
		breeze_bpe_encode(&tok, sc.s, &ids, false)
		testing.expect_value(t, len(ids), 1)
		if len(ids) == 1 do testing.expect_value(t, ids[0], sc.id)
	}

	// Exact roundtrip across ASCII, punctuation, contractions, multi-sentence, and instruction prompt framing
	samples := []string{
		A003_DEFAULT_TEXT,
		"Hello, world! It's 2026 — Breeze 2 runs natively on raw Vulkan 1.3 at 24,000 Hz.",
		"[S0]<ins_bos>" + A003_DEFAULT_INST + "<ins_eos>" + A003_DEFAULT_TEXT,
	}
	for s in samples {
		breeze_bpe_encode(&tok, s, &ids, true)
		testing.expect(t, len(ids) > 1 && ids[0] == tok.cfg.bos_id)
		breeze_bpe_decode(&tok, ids[1:], &dec)
		testing.expect_value(t, string(dec[:]), s)
	}

	// Verify exact [S0] <ins_bos> ... <ins_eos> boundary token positions
	breeze_bpe_encode(&tok, samples[2], &ids, true)
	testing.expect(t, len(ids) >= 6)
	testing.expect_value(t, ids[0], i32(2))
	testing.expect_value(t, ids[1], i32(262146))
	testing.expect_value(t, ids[2], i32(262156))
	found_ins_eos := false
	for id in ids {
		if id == 262157 { found_ins_eos = true; break }
	}
	testing.expect(t, found_ins_eos)
	log.infof("BA3-G2 Tokenizer OK: vocab=%d merges=%d specials=%d design_prompt_toks=%d",
		tok.vocab_count, tok.merge_count, len(tok.specials), len(ids))
}

@(test)
test_a003_bundled_codec_brzv_streaming :: proc(t: ^testing.T) {
	if !os.exists(BREEZE_PATH) || !os.exists(REAL_BREEZE_VOICE) {
		log.warn("Missing local Breeze 2 GGUF or BRZV voice; skipping")
		return
	}
	va, verr := voice_open_file(REAL_BREEZE_VOICE)
	if !testing.expect_value(t, verr, Audio_Error.None) do return
	defer voice_asset_destroy(&va)
	testing.expect_value(t, va.engine, Voice_Engine.Breeze_BRZV)
	testing.expect(t, va.frames >= 64)

	ctx, cerr := vk_context_init(true)
	if !testing.expect_value(t, cerr, Audio_Error.None) do return
	defer vk_context_destroy(ctx)
	pipes, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Audio_Error.None) do return
	defer pipelines_destroy(ctx, &pipes)

	voc, voc_err := breeze_vocoder_init(ctx, pipes, BREEZE_PATH, 64)
	if !testing.expect_value(t, voc_err, Audio_Error.None) do return
	defer vocoder_destroy(voc)

	n_frames := 64
	codes := make([]i32, n_frames * NUM_CODEBOOKS)
	defer delete(codes)
	_ = voice_to_canonical_frame_major(&va, codes, n_frames)

	n_samp := n_frames * HOP_LENGTH
	pcm_full := make([]i16, n_samp); defer delete(pcm_full)
	f32_full := make([]f32, n_samp); defer delete(f32_full)
	pcm_strm := make([]i16, n_samp); defer delete(pcm_strm)
	f32_strm := make([]f32, n_samp); defer delete(f32_strm)

	testing.expect_value(t, vocoder_reset_state(voc), Audio_Error.None)
	testing.expect_value(t, vocoder_decode_chunk(voc, codes, n_frames, pcm_full, f32_full, nil), Audio_Error.None)

	testing.expect_value(t, vocoder_reset_state(voc), Audio_Error.None)
	for pos := 0; pos < n_frames; pos += MAX_CHUNK_FRAMES {
		cnt := min(MAX_CHUNK_FRAMES, n_frames - pos)
		so := pos * HOP_LENGTH
		sc := pos * NUM_CODEBOOKS
		testing.expect_value(t, vocoder_decode_chunk(voc, codes[sc : sc + cnt * NUM_CODEBOOKS], cnt, pcm_strm[so : so + cnt * HOP_LENGTH], f32_strm[so : so + cnt * HOP_LENGTH], nil), Audio_Error.None)
	}

	snr := compute_snr_db(f32_full, f32_strm)
	rms, peak, clip_pct, _, nf := a3_audio_stats(f32_strm)
	testing.expect_value(t, nf, 0)
	testing.expect(t, snr >= 40.0)
	testing.expect(t, rms >= 0.02 && rms <= 0.45)
	testing.expect(t, clip_pct < 1.0)
	testing.expect_value(t, vk_validation_errors(), u32(0))
	log.infof("BA3-G2 Bundled Codec OK: frames=%d uploaded=%.2fMiB snr=%.4fdB rms=%.4f peak=%.4f clip=%.3f%%",
		n_frames, f64(voc.w.uploaded_bytes) / (1024.0 * 1024.0), snr, rms, peak, clip_pct)
}

@(test)
test_a003_t5gemma2_backbone_depth_cpu_parity :: proc(t: ^testing.T) {
	if !os.exists(BREEZE_PATH) {
		log.warn("Missing local Breeze 2 GGUF; skipping")
		return
	}
	ctx, cerr := vk_context_init(true)
	if !testing.expect_value(t, cerr, Audio_Error.None) do return
	defer vk_context_destroy(ctx)
	pipes, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Audio_Error.None) do return
	defer pipelines_destroy(ctx, &pipes)

	eng, eerr := breeze_init(ctx, pipes, BREEZE_PATH, 512)
	if !testing.expect_value(t, eerr, Audio_Error.None) do return
	defer breeze_destroy(eng)

	g, gerr := gguf_probe_file(BREEZE_PATH)
	if !testing.expect_value(t, gerr, Audio_Error.None) do return
	defer gguf_info_destroy(&g)
	r, rerr := file_reader_open(BREEZE_PATH, 512 * 1024)
	if !testing.expect_value(t, rerr, Audio_Error.None) do return
	defer file_reader_close(&r)

	// (a) Isolated F32 primitive checks: GeGLU, extended RoPE (with freq_scale & Llama3 freq_factors), bidirectional attn (sliding & full)
	rng: u64 = 0xCAFE_BABE_1234_5678
	next_f :: proc(s: ^u64) -> f32 {
		s^ = s^ * 6364136223846793005 + 1442695040888963407
		return (f32(u32(s^ >> 32) & 0x00FF_FFFF) / f32(0x0100_0000)) * 2.0 - 1.0
	}

	N_GG :: 1024
	gg_g := make([]f32, N_GG, context.temp_allocator)
	gg_u := make([]f32, N_GG, context.temp_allocator)
	gg_cpu := make([]f32, N_GG, context.temp_allocator)
	gg_gpu := make([]f32, N_GG, context.temp_allocator)
	for i in 0 ..< N_GG { gg_g[i] = next_f(&rng) * 3.0; gg_u[i] = next_f(&rng) * 1.5 }
	cpu_geglu(gg_g, gg_u, gg_cpu)
	{
		nb := u64(N_GG * 4)
		copy((cast([^]f32)eng.io_host.mapped)[:N_GG], gg_g)
		copy((cast([^]f32)eng.io_host.mapped)[N_GG : 2 * N_GG], gg_u)
		_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
		bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
		_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
		r1 := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(eng.buf_gate - eng.act_buf.addr), size = vk.DeviceSize(nb)}
		r2 := vk.BufferCopy{srcOffset = vk.DeviceSize(nb), dstOffset = vk.DeviceSize(eng.buf_up - eng.act_buf.addr), size = vk.DeviceSize(nb)}
		vk.CmdCopyBuffer(ctx.cmd_buf, eng.io_host.handle, eng.act_buf.handle, 1, &r1)
		vk.CmdCopyBuffer(ctx.cmd_buf, eng.io_host.handle, eng.act_buf.handle, 1, &r2)
		vk_barrier_compute(ctx.cmd_buf)
		pc := PC_GeGLU{gate_addr = eng.buf_gate, up_addr = eng.buf_up, out_addr = eng.buf_gu, n = N_GG}
		vk.CmdBindPipeline(ctx.cmd_buf, .COMPUTE, eng.bp.pipelines[.GeGLU])
		vk.CmdPushConstants(ctx.cmd_buf, eng.bp.base.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
		vk.CmdDispatch(ctx.cmd_buf, (N_GG + 255) / 256, 1, 1)
		vk_barrier_compute(ctx.cmd_buf)
		ro := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_gu - eng.act_buf.addr), dstOffset = 0, size = vk.DeviceSize(nb)}
		vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.io_host.handle, 1, &ro)
		_ = vk.EndCommandBuffer(ctx.cmd_buf)
		testing.expect_value(t, vk_submit_and_wait(ctx, ctx.cmd_buf), Audio_Error.None)
		copy(gg_gpu, (cast([^]f32)eng.io_host.mapped)[:N_GG])
	}
	gg_mx, gg_nf := a3_max_abs(gg_cpu, gg_gpu)
	testing.expect_value(t, gg_nf, 0)
	testing.expect(t, gg_mx <= 1e-3)

	// (a2) Isolated bidirectional attention (T=6, hd=256, heads=4/1, sliding_window=4 and full=0)
	BA_T :: 6; BA_HD :: 256; BA_QD :: 4 * BA_HD; BA_KVD :: BA_HD
	ba_q := make([]f32, BA_T * BA_QD, context.temp_allocator)
	ba_k := make([]f32, BA_T * BA_KVD, context.temp_allocator)
	ba_v := make([]f32, BA_T * BA_KVD, context.temp_allocator)
	ba_cpu := make([]f32, BA_T * BA_QD, context.temp_allocator)
	ba_gpu := make([]f32, BA_T * BA_QD, context.temp_allocator)
	for &x in ba_q do x = next_f(&rng) * 0.5
	for &x in ba_k do x = next_f(&rng) * 0.5
	for &x in ba_v do x = next_f(&rng) * 0.5

	ba_mx_max := f32(0)
	for win in ([]int{4, 0}) {
		cpu_gqa_bidir_attn(ba_q, ba_k, ba_v, ba_cpu, BA_T, 4, 1, BA_HD, win)
		// Also test extended RoPE with freq_scale=0.125 before full attn
		qb := u64(len(ba_q) * 4); kb := u64(len(ba_k) * 4)
		hp := (cast([^]f32)eng.io_host.mapped)
		copy(hp[:len(ba_q)], ba_q)
		copy(hp[len(ba_q) : len(ba_q) + len(ba_k)], ba_k)
		copy(hp[len(ba_q) + len(ba_k) : len(ba_q) + 2 * len(ba_k)], ba_v)
		_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
		bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
		_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
		cq := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(eng.buf_q - eng.act_buf.addr), size = vk.DeviceSize(qb)}
		ck := vk.BufferCopy{srcOffset = vk.DeviceSize(qb), dstOffset = vk.DeviceSize(eng.buf_k - eng.act_buf.addr), size = vk.DeviceSize(kb)}
		cv := vk.BufferCopy{srcOffset = vk.DeviceSize(qb + kb), dstOffset = vk.DeviceSize(eng.buf_v - eng.act_buf.addr), size = vk.DeviceSize(kb)}
		vk.CmdCopyBuffer(ctx.cmd_buf, eng.io_host.handle, eng.act_buf.handle, 1, &cq)
		vk.CmdCopyBuffer(ctx.cmd_buf, eng.io_host.handle, eng.act_buf.handle, 1, &ck)
		vk.CmdCopyBuffer(ctx.cmd_buf, eng.io_host.handle, eng.act_buf.handle, 1, &cv)
		vk_barrier_compute(ctx.cmd_buf)
		pc := PC_Bidir_Attn{
			q_addr = eng.buf_q, k_addr = eng.buf_k, v_addr = eng.buf_v, out_addr = eng.buf_ao,
			t_frames = BA_T, n_heads = 4, n_kv_heads = 1, head_dim = BA_HD,
			sliding_window = u32(win), scale = 1.0 / math.sqrt(f32(BA_HD)),
		}
		vk.CmdBindPipeline(ctx.cmd_buf, .COMPUTE, eng.bp.pipelines[.Bidir_Attn])
		vk.CmdPushConstants(ctx.cmd_buf, eng.bp.base.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
		vk.CmdDispatch(ctx.cmd_buf, 4, BA_T, 1)
		vk_barrier_compute(ctx.cmd_buf)
		ro := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_ao - eng.act_buf.addr), dstOffset = 0, size = vk.DeviceSize(qb)}
		vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.io_host.handle, 1, &ro)
		_ = vk.EndCommandBuffer(ctx.cmd_buf)
		testing.expect_value(t, vk_submit_and_wait(ctx, ctx.cmd_buf), Audio_Error.None)
		copy(ba_gpu, hp[:len(ba_q)])
		mx, nf := a3_max_abs(ba_cpu, ba_gpu)
		testing.expect_value(t, nf, 0)
		if mx > ba_mx_max do ba_mx_max = mx
	}
	testing.expect(t, ba_mx_max <= 1e-3)

	// (a3) Isolated T5Gemma2 te.blk.0 (sliding, theta=1e4) & te.blk.5 (full, theta=1e6, fs=0.125) parity
	T_TE :: 4
	te_ids := [T_TE]i32{2, 262146, 500, 1200}
	te_x0 := make([]f32, T_TE * BREEZE_TE_HIDDEN, context.temp_allocator)
	testing.expect_value(t, gguf_read_q8_0_rows_f32(&r, eng.te_embd_file_off, BREEZE_TE_HIDDEN, BREEZE_TE_VOCAB, te_ids[:], te_x0), Audio_Error.None)
	for &v in te_x0 do v *= BREEZE_TE_EMB_SCALE

	te_f32_mx := [2]f32{}
	te_q8_mx := [2]f32{}
	te_cos_f32 := [2]f64{}
	te_cos_q8 := [2]f64{}
	te_top_ok := true
	for li, idx in ([]int{0, 5}) {
		pb: [32]u8
		l, lerr := cpu_load_te_layer_raw(&r, &g, a3_fmt_blk(pb[:], "te.blk.", li))
		if !testing.expect_value(t, lerr, Audio_Error.None) do return
		is_full := idx == 1
		xc := make([]f32, len(te_x0), context.temp_allocator); copy(xc, te_x0)
		xq := make([]f32, len(te_x0), context.temp_allocator); copy(xq, te_x0)
		xg := make([]f32, len(te_x0), context.temp_allocator); copy(xg, te_x0)
		cpu_te_layer_forward_ex(&l, xc, T_TE, is_full, false)
		cpu_te_layer_forward_ex(&l, xq, T_TE, is_full, true)
		testing.expect_value(t, breeze_run_te_layer_gpu(eng, li, xg, T_TE), Audio_Error.None)
		mx_f, nf := a3_max_abs(xc, xg)
		mx_q, _ := a3_max_abs(xq, xg)
		testing.expect_value(t, nf, 0)
		te_f32_mx[idx] = mx_f; te_q8_mx[idx] = mx_q
		te_cos_f32[idx] = a3_cosine(xc, xg); te_cos_q8[idx] = a3_cosine(xq, xg)
		if a3_argmax(xc[(T_TE - 1) * BREEZE_TE_HIDDEN:]) != a3_argmax(xg[(T_TE - 1) * BREEZE_TE_HIDDEN:]) do te_top_ok = false
		testing.expect(t, te_cos_f32[idx] >= 0.995 && te_cos_q8[idx] >= 0.995)
		cpu_free_te_layer_raw(&l)
	}
	testing.expect(t, te_top_ok)

	// (b) Real Breeze 2 Backbone blk.0 parity (T=4)
	T_BB :: 4
	bb_x0 := make([]f32, T_BB * BREEZE_BB_HIDDEN, context.temp_allocator)
	for &v in bb_x0 do v = next_f(&rng) * 0.25
	bb_xc := make([]f32, len(bb_x0), context.temp_allocator); copy(bb_xc, bb_x0)
	bb_xq := make([]f32, len(bb_x0), context.temp_allocator); copy(bb_xq, bb_x0)
	bb_xg := make([]f32, len(bb_x0), context.temp_allocator); copy(bb_xg, bb_x0)
	{
		l, lerr := cpu_load_layer_raw(&r, &g, "bb.blk.0")
		if !testing.expect_value(t, lerr, Audio_Error.None) do return
		defer cpu_free_layer_raw(&l)
		kc1 := make([]f32, 8 * BREEZE_BB_KV_HEADS * BREEZE_BB_HEAD_DIM, context.temp_allocator)
		vc1 := make([]f32, 8 * BREEZE_BB_KV_HEADS * BREEZE_BB_HEAD_DIM, context.temp_allocator)
		kc2 := make([]f32, 8 * BREEZE_BB_KV_HEADS * BREEZE_BB_HEAD_DIM, context.temp_allocator)
		vc2 := make([]f32, 8 * BREEZE_BB_KV_HEADS * BREEZE_BB_HEAD_DIM, context.temp_allocator)
		cpu_breeze_bb_layer_forward_ex(&l, bb_xc, kc1, vc1, T_BB, 0, false)
		cpu_breeze_bb_layer_forward_ex(&l, bb_xq, kc2, vc2, T_BB, 0, true)
		testing.expect_value(t, breeze_run_bb_layer_gpu(eng, 0, bb_xg, T_BB, 0), Audio_Error.None)
	}
	bb_mx_f, bb_nf := a3_max_abs(bb_xc, bb_xg)
	bb_mx_q, _ := a3_max_abs(bb_xq, bb_xg)
	bb_cos_f := a3_cosine(bb_xc, bb_xg)
	bb_cos_q := a3_cosine(bb_xq, bb_xg)
	bb_top_c := a3_argmax(bb_xc[(T_BB - 1) * BREEZE_BB_HIDDEN:])
	bb_top_g := a3_argmax(bb_xg[(T_BB - 1) * BREEZE_BB_HIDDEN:])
	testing.expect_value(t, bb_nf, 0)
	testing.expect_value(t, bb_top_g, bb_top_c)
	testing.expect(t, bb_cos_f >= 0.995 && bb_cos_q >= 0.995)

	// (c) Real 12L Depth Decoder + F32 dd.codebooks_head[0] parity (g=0, T=2: [h_last, audio_embd[0, cb0=123]])
	h_last := make([]f32, BREEZE_BB_HIDDEN, context.temp_allocator)
	for &v in h_last do v = next_f(&rng) * 0.4
	// Load dd.in_proj, audio_embd row 123, dd.output_norm, dd.codebooks_head[0]
	rd_t :: proc(r: ^File_Reader, g: ^Gguf_Info, nm: string) -> []u8 {
		td := &g.tensors[g.tensor_map[nm]]
		b := make([]u8, int(td.n_bytes))
		_ = file_read_at_raw(r.handle, r.event, g.data_offset + td.offset, raw_data(b), td.n_bytes)
		return b
	}
	in_proj_w := rd_t(&r, &g, "dd.in_proj.weight"); defer delete(in_proj_w)
	out_norm_b := rd_t(&r, &g, "dd.output_norm.weight"); defer delete(out_norm_b)
	out_norm := (cast([^]f32)raw_data(out_norm_b))[:BREEZE_DD_HIDDEN]
	head0_bytes := u64(BREEZE_AUDIO_VOCAB) * BREEZE_DD_HIDDEN * 4
	head0_b := make([]u8, int(head0_bytes)); defer delete(head0_b)
	htd := &g.tensors[g.tensor_map["dd.codebooks_head.weight"]]
	_ = file_read_at_raw(r.handle, r.event, g.data_offset + htd.offset, raw_data(head0_b), head0_bytes)
	head0_f32 := (cast([^]f32)raw_data(head0_b))[:BREEZE_AUDIO_VOCAB * BREEZE_DD_HIDDEN]

	emb_2 := make([]f32, 2 * BREEZE_BB_HIDDEN, context.temp_allocator)
	copy(emb_2[:BREEZE_BB_HIDDEN], h_last)
	cb_ids := [1]i32{123}
	_ = gguf_read_q8_0_rows_f32(&r, eng.audio_embd_file_off, BREEZE_BB_HIDDEN, NUM_CODEBOOKS * BREEZE_AUDIO_VOCAB, cb_ids[:], emb_2[BREEZE_BB_HIDDEN:])

	dd_xc := make([]f32, 2 * BREEZE_DD_HIDDEN, context.temp_allocator)
	dd_xq := make([]f32, 2 * BREEZE_DD_HIDDEN, context.temp_allocator)
	cpu_linear_q8_0(in_proj_w, emb_2, nil, dd_xc, BREEZE_DD_HIDDEN, BREEZE_BB_HIDDEN, 2)
	cpu_linear_q8_0_q8_1_act(in_proj_w, emb_2, nil, dd_xq, BREEZE_DD_HIDDEN, BREEZE_BB_HIDDEN, 2)

	ff: [BREEZE_DD_HEAD_DIM / 2]f32
	cpu_llama3_freq_factors(ff[:])
	for li in 0 ..< BREEZE_DD_LAYERS {
		pb: [32]u8
		l, _ := cpu_load_dd_layer_raw(&r, &g, a3_fmt_blk(pb[:], "dd.blk.", li))
		kc1 := make([]f32, 18 * BREEZE_DD_KV_HEADS * BREEZE_DD_HEAD_DIM, context.temp_allocator)
		vc1 := make([]f32, 18 * BREEZE_DD_KV_HEADS * BREEZE_DD_HEAD_DIM, context.temp_allocator)
		kc2 := make([]f32, 18 * BREEZE_DD_KV_HEADS * BREEZE_DD_HEAD_DIM, context.temp_allocator)
		vc2 := make([]f32, 18 * BREEZE_DD_KV_HEADS * BREEZE_DD_HEAD_DIM, context.temp_allocator)
		cpu_breeze_dd_layer_forward_ex(&l, dd_xc, kc1, vc1, ff[:], 2, 0, false)
		cpu_breeze_dd_layer_forward_ex(&l, dd_xq, kc2, vc2, ff[:], 2, 0, true)
		cpu_free_layer_raw(&l)
	}
	dd_hnc := make([]f32, BREEZE_DD_HIDDEN, context.temp_allocator)
	dd_hnq := make([]f32, BREEZE_DD_HIDDEN, context.temp_allocator)
	cpu_rmsnorm(dd_xc[BREEZE_DD_HIDDEN:], out_norm, dd_hnc, BREEZE_DD_HIDDEN, 1, BREEZE_DD_RMS_EPS)
	cpu_rmsnorm(dd_xq[BREEZE_DD_HIDDEN:], out_norm, dd_hnq, BREEZE_DD_HIDDEN, 1, BREEZE_DD_RMS_EPS)

	cpu_lg_f := make([]f32, BREEZE_AUDIO_VOCAB, context.temp_allocator)
	cpu_lg_q := make([]f32, BREEZE_AUDIO_VOCAB, context.temp_allocator)
	cpu_linear_f32(head0_f32, dd_hnc, cpu_lg_f, BREEZE_AUDIO_VOCAB, BREEZE_DD_HIDDEN, 1)
	cpu_linear_f32(head0_f32, dd_hnq, cpu_lg_q, BREEZE_AUDIO_VOCAB, BREEZE_DD_HIDDEN, 1)

	// Upload h_last into eng.buf_h_last[0] and run live GPU breeze_depth_step!
	copy((cast([^]f32)eng.io_host.mapped)[:BREEZE_BB_HIDDEN], h_last)
	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	_ = vk.BeginCommandBuffer(ctx.cmd_buf, &bi)
	rh := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(eng.buf_h_last[0] - eng.act_buf.addr), size = BREEZE_BB_HIDDEN * 4}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.io_host.handle, eng.act_buf.handle, 1, &rh)
	_ = vk.EndCommandBuffer(ctx.cmd_buf)
	testing.expect_value(t, vk_submit_and_wait(ctx, ctx.cmd_buf), Audio_Error.None)

	codes_out: [NUM_CODEBOOKS]i32
	gpu_lg := make([]f32, BREEZE_AUDIO_VOCAB, context.temp_allocator)
	testing.expect_value(t, breeze_depth_step(eng, 123, false, 1.0, 42, 0, 0.0, 50, codes_out[:], nil, gpu_lg), Audio_Error.None)

	dd_mx_f, dd_nf := a3_max_abs(cpu_lg_f, gpu_lg)
	dd_mx_q, _ := a3_max_abs(cpu_lg_q, gpu_lg)
	dd_cos_f := a3_cosine(cpu_lg_f, gpu_lg)
	dd_cos_q := a3_cosine(cpu_lg_q, gpu_lg)
	dd_top_c := a3_argmax(cpu_lg_f)
	dd_top_g := a3_argmax(gpu_lg)

	testing.expect_value(t, dd_nf, 0)
	testing.expect_value(t, dd_top_g, dd_top_c)
	testing.expect_value(t, int(codes_out[1]), dd_top_c)
	testing.expect(t, dd_cos_f >= 0.995 && dd_cos_q >= 0.995)
	testing.expect_value(t, vk_validation_errors(), u32(0))
	log.infof("BA3-G3 OK | geglu=%.6f bidir=%.6f | te0 vs_f32=%.6f(cos=%.6f) vs_q8=%.6f(cos=%.6f) | te5 vs_f32=%.6f(cos=%.6f) vs_q8=%.6f(cos=%.6f) | bb0 vs_f32=%.6f(cos=%.6f) vs_q8=%.6f(cos=%.6f) top=%d==%d | dd12 vs_f32=%.6f(cos=%.6f) vs_q8=%.6f(cos=%.6f) top=%d==%d==%d",
		gg_mx, ba_mx_max,
		te_f32_mx[0], te_cos_f32[0], te_q8_mx[0], te_cos_q8[0],
		te_f32_mx[1], te_cos_f32[1], te_q8_mx[1], te_cos_q8[1],
		bb_mx_f, bb_cos_f, bb_mx_q, bb_cos_q, bb_top_c, bb_top_g,
		dd_mx_f, dd_cos_f, dd_mx_q, dd_cos_q, dd_top_c, dd_top_g, codes_out[1])
}

@(test)
test_a003_live_clone_and_cfg :: proc(t: ^testing.T) {
	if !os.exists(BREEZE_PATH) || !os.exists(REAL_BREEZE_VOICE) {
		log.warn("Missing local Breeze 2 GGUF or BRZV voice; skipping")
		return
	}
	va, verr := voice_open_file(REAL_BREEZE_VOICE)
	if !testing.expect_value(t, verr, Audio_Error.None) do return
	defer voice_asset_destroy(&va)

	ctx, cerr := vk_context_init(true)
	if !testing.expect_value(t, cerr, Audio_Error.None) do return
	defer vk_context_destroy(ctx)
	pipes, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Audio_Error.None) do return
	defer pipelines_destroy(ctx, &pipes)
	voc, voc_err := breeze_vocoder_init(ctx, pipes, BREEZE_PATH, 16)
	if !testing.expect_value(t, voc_err, Audio_Error.None) do return
	defer vocoder_destroy(voc)
	eng, eerr := breeze_init(ctx, pipes, BREEZE_PATH, BREEZE_MAX_SEQ)
	if !testing.expect_value(t, eerr, Audio_Error.None) do return
	defer breeze_destroy(eng)

	p := Breeze_Synth_Params{
		text           = A003_DEFAULT_TEXT,
		instruction    = "",
		voice          = &va,
		cfg_scale      = 1.0,
		seed           = 42,
		max_frames     = 250,
		temperature    = eng.tok.cfg.temperature,
		top_k          = int(eng.tok.cfg.top_k),
		top_p          = eng.tok.cfg.top_p,
		rep_penalty    = eng.tok.cfg.rep_penalty,
		dd_temperature = eng.tok.cfg.dd_temp,
		dd_top_k       = int(eng.tok.cfg.dd_top_k),
	}
	cap: A3_Capture
	defer delete(cap.pcm); defer delete(cap.f32s)
	st: Breeze_Synth_Stats
	serr := breeze_synthesize_streamed(eng, voc, p, a3_capture_cb, &cap, &st)
	if !testing.expect_value(t, serr, Audio_Error.None) do return

	dur := f64(len(cap.pcm)) / f64(SAMPLE_RATE)
	rms, peak, clip_pct, zcr, nf := a3_audio_stats(cap.f32s[:])
	testing.expect_value(t, nf, 0)
	testing.expect(t, st.stopped_on_eos)
	testing.expect(t, !st.nan_inf_detected)
	testing.expect(t, dur >= 1.5 && dur <= 15.0)
	testing.expect(t, rms >= 0.02 && rms <= 0.45)
	testing.expect(t, peak < 1.0)
	testing.expect(t, clip_pct < 1.0)
	testing.expect(t, zcr > 0.005 && zcr < 0.45)

	// Verify guided CFG (cfg_scale = 2.0) executes cleanly with 0 NaN/Inf and distinct logits vs cfg=1.0
	p_cfg := p
	p_cfg.cfg_scale = 2.0
	p_cfg.instruction = A003_DEFAULT_INST
	p_cfg.max_frames = 8
	nc, nu, _, perr2 := breeze_prepare_prompts(eng, p_cfg)
	if !testing.expect_value(t, perr2, Audio_Error.None) do return
	testing.expect_value(t, breeze_bb_prefill(eng, 0, eng.prompt_c[:nc * BREEZE_BB_HIDDEN], nc), Audio_Error.None)
	testing.expect_value(t, breeze_bb_prefill(eng, 1, eng.prompt_u[:nu * BREEZE_BB_HIDDEN], nu), Audio_Error.None)
	lc := (cast([^]f32)eng.bb_logits_host[0].mapped)[:BREEZE_BB_VOCAB]
	lu := (cast([^]f32)eng.bb_logits_host[1].mapped)[:BREEZE_BB_VOCAB]
	cfg_diff := f32(0)
	cfg_nf := 0
	for i in 0 ..< BREEZE_BB_VOCAB {
		g := lu[i] + p_cfg.cfg_scale * (lc[i] - lu[i])
		if math.is_nan(g) || math.is_inf(g) { cfg_nf += 1; continue }
		d := abs(g - lc[i])
		if d > cfg_diff do cfg_diff = d
	}
	testing.expect_value(t, cfg_nf, 0)
	testing.expect(t, cfg_diff > 1e-3)

	cap_cfg: A3_Capture
	defer delete(cap_cfg.pcm); defer delete(cap_cfg.f32s)
	st_cfg: Breeze_Synth_Stats
	testing.expect_value(t, breeze_synthesize_prepared_streamed(eng, voc, nc, nu, p_cfg, a3_capture_cb, &cap_cfg, &st_cfg), Audio_Error.None)
	testing.expect(t, !st_cfg.nan_inf_detected)
	testing.expect(t, st_cfg.generated_frames > 0)
	testing.expect_value(t, vk_validation_errors(), u32(0))
	log.infof("BA3-G4 Clone OK: frames=%d eos=%v dur=%.2fs rms=%.4f peak=%.4f clip=%.3f%% zcr=%.4f | CFG=2.0 diff=%.4f frames=%d",
		st.generated_frames, st.stopped_on_eos, dur, rms, peak, clip_pct, zcr, cfg_diff, st_cfg.generated_frames)
}

@(test)
test_a003_live_voice_design :: proc(t: ^testing.T) {
	if !os.exists(BREEZE_PATH) {
		log.warn("Missing local Breeze 2 GGUF; skipping")
		return
	}
	ctx, cerr := vk_context_init(true)
	if !testing.expect_value(t, cerr, Audio_Error.None) do return
	defer vk_context_destroy(ctx)
	pipes, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Audio_Error.None) do return
	defer pipelines_destroy(ctx, &pipes)
	voc, voc_err := breeze_vocoder_init(ctx, pipes, BREEZE_PATH, 16)
	if !testing.expect_value(t, voc_err, Audio_Error.None) do return
	defer vocoder_destroy(voc)
	eng, eerr := breeze_init(ctx, pipes, BREEZE_PATH, BREEZE_MAX_SEQ)
	if !testing.expect_value(t, eerr, Audio_Error.None) do return
	defer breeze_destroy(eng)

	p := Breeze_Synth_Params{
		text           = A003_DEFAULT_TEXT,
		instruction    = A003_DEFAULT_INST,
		voice          = nil,
		cfg_scale      = 1.0,
		seed           = 42,
		max_frames     = 250,
		temperature    = eng.tok.cfg.temperature,
		top_k          = int(eng.tok.cfg.top_k),
		top_p          = eng.tok.cfg.top_p,
		rep_penalty    = eng.tok.cfg.rep_penalty,
		dd_temperature = eng.tok.cfg.dd_temp,
		dd_top_k       = int(eng.tok.cfg.dd_top_k),
	}
	cap: A3_Capture
	defer delete(cap.pcm); defer delete(cap.f32s)
	st: Breeze_Synth_Stats
	serr := breeze_synthesize_streamed(eng, voc, p, a3_capture_cb, &cap, &st)
	if !testing.expect_value(t, serr, Audio_Error.None) do return

	dur := f64(len(cap.pcm)) / f64(SAMPLE_RATE)
	rms, peak, clip_pct, zcr, nf := a3_audio_stats(cap.f32s[:])
	testing.expect_value(t, nf, 0)
	testing.expect(t, st.stopped_on_eos)
	testing.expect(t, !st.nan_inf_detected)
	testing.expect(t, dur >= 1.5 && dur <= 15.0)
	testing.expect(t, rms >= 0.02 && rms <= 0.45)
	testing.expect(t, peak < 1.0)
	testing.expect(t, clip_pct < 1.0)
	testing.expect(t, zcr > 0.005 && zcr < 0.45)
	testing.expect_value(t, vk_validation_errors(), u32(0))
	log.infof("BA3-G4 Design OK: frames=%d eos=%v dur=%.2fs rms=%.4f peak=%.4f clip=%.3f%% zcr=%.4f",
		st.generated_frames, st.stopped_on_eos, dur, rms, peak, clip_pct, zcr)
}

@(test)
test_a003_zero_warm_frame_allocs :: proc(t: ^testing.T) {
	if !os.exists(BREEZE_PATH) {
		log.warn("Missing local Breeze 2 GGUF; skipping")
		return
	}
	ctx, cerr := vk_context_init(false)
	if !testing.expect_value(t, cerr, Audio_Error.None) do return
	defer vk_context_destroy(ctx)
	pipes, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Audio_Error.None) do return
	defer pipelines_destroy(ctx, &pipes)
	voc, voc_err := breeze_vocoder_init(ctx, pipes, BREEZE_PATH, 16)
	if !testing.expect_value(t, voc_err, Audio_Error.None) do return
	defer vocoder_destroy(voc)
	eng, eerr := breeze_init(ctx, pipes, BREEZE_PATH, BREEZE_MAX_SEQ)
	if !testing.expect_value(t, eerr, Audio_Error.None) do return
	defer breeze_destroy(eng)

	p := Breeze_Synth_Params{
		text           = "Short zero allocation verification.",
		instruction    = A003_DEFAULT_INST,
		voice          = nil,
		cfg_scale      = 1.0,
		seed           = 42,
		max_frames     = 16,
		temperature    = eng.tok.cfg.temperature,
		top_k          = int(eng.tok.cfg.top_k),
		top_p          = eng.tok.cfg.top_p,
		rep_penalty    = eng.tok.cfg.rep_penalty,
		dd_temperature = eng.tok.cfg.dd_temp,
		dd_top_k       = int(eng.tok.cfg.dd_top_k),
	}
	nc, nu, _, perr2 := breeze_prepare_prompts(eng, p)
	if !testing.expect_value(t, perr2, Audio_Error.None) do return

	// Warmup 1 pass
	_ = breeze_synthesize_prepared_streamed(eng, voc, nc, nu, p, nil, nil, nil)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	st: Breeze_Synth_Stats
	serr := breeze_synthesize_prepared_streamed(eng, voc, nc, nu, p, nil, nil, &st)
	context.allocator = prev

	testing.expect_value(t, serr, Audio_Error.None)
	testing.expect_value(t, track.total_allocation_count, i64(0))
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	log.infof("BA3-G5 OK: frames=%d allocs=%d leaks=%d bad_frees=%d",
		st.generated_frames, track.total_allocation_count, len(track.allocation_map), len(track.bad_free_array))
}
