package bionic_audio

import "core:log"
import "core:math"
import "core:mem"
import "core:os"
import "core:testing"
import vk "vendor:vulkan"

QWEN_TOK_PATH    :: "C:\\phoenix-tts\\qwen3-tts-0.6b\\qwen-tokenizer-12hz-Q8_0.gguf"
QWEN_TALKER_PATH :: "C:\\phoenix-tts\\qwen3-tts-0.6b\\qwen-talker-0.6b-base-Q8_0.gguf"
BREEZE_PATH      :: "C:\\phoenix-tts\\breeze-native-20260906\\breeze-tts-2-q8_0.gguf"
REAL_BREEZE_VOICE :: "C:\\phoenix-tts\\reader-storage\\voices\\29650c9fb37cad39debf7519b3b577c0e01157beb20c4f1822c54847940ecd8b.breeze"
REAL_QWEN_VOICE   :: "C:\\phoenix-tts\\reader-storage\\voices\\ed74203dd3be06aad3ca1ea731e89d57e7fa7b0b24e94e35fa7ec5903a31e653.qwen"

@(private = "file")
Rng :: struct { s: u64 }
@(private = "file")
rng_u32 :: proc(r: ^Rng) -> u32 {
	r.s = r.s * 6364136223846793005 + 1442695040888963407
	return u32(r.s >> 32)
}
@(private = "file")
rng_f32 :: proc(r: ^Rng) -> f32 {
	return (f32(rng_u32(r) & 0x00FF_FFFF) / f32(0x0100_0000)) * 2.0 - 1.0
}

@(private = "file")
run_cb :: proc(ctx: ^Vk_Context, fn: proc(cmd: vk.CommandBuffer, ud: rawptr), ud: rawptr) -> Audio_Error {
	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(ctx.cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
	fn(ctx.cmd_buf, ud)
	if vk.EndCommandBuffer(ctx.cmd_buf) != .SUCCESS do return .Vulkan_Submit
	return vk_submit_and_wait(ctx, ctx.cmd_buf)
}

@(private = "file")
make_brzv :: proc(frames: int, text: string) -> []u8 {
	total := 24 + len(text) + frames * 16 * 4
	b := make([]u8, total, context.temp_allocator)
	copy(b[0:4], "BRZV")
	store_u32_le(b, 4, 1)
	store_u32_le(b, 8, SAMPLE_RATE)
	store_u32_le(b, 12, NUM_CODEBOOKS)
	store_u32_le(b, 16, u32(frames))
	store_u32_le(b, 20, u32(len(text)))
	copy(b[24:24 + len(text)], text)
	off := 24 + len(text)
	for f in 0 ..< frames {
		for k in 0 ..< 16 {
			store_u32_le(b, off + (f * 16 + k) * 4, u32((f * 37 + k * 13) % 2048))
		}
	}
	return b
}

@(private = "file")
make_qwnv :: proc(frames: int, spk_dim: int, text: string) -> []u8 {
	total := 28 + len(text) + spk_dim * 4 + frames * 16 * 4
	b := make([]u8, total, context.temp_allocator)
	copy(b[0:4], "QWNV")
	store_u32_le(b, 4, 1)
	store_u32_le(b, 8, SAMPLE_RATE)
	store_u32_le(b, 12, NUM_CODEBOOKS)
	store_u32_le(b, 16, u32(frames))
	store_u32_le(b, 20, u32(len(text)))
	store_u32_le(b, 24, u32(spk_dim))
	copy(b[28:28 + len(text)], text)
	s_off := 28 + len(text)
	for i in 0 ..< spk_dim {
		fv := f32(i % 17) * 0.01 - 0.08
		store_u32_le(b, s_off + i * 4, transmute(u32)fv)
	}
	c_off := s_off + spk_dim * 4
	for k in 0 ..< 16 {
		for f in 0 ..< frames {
			store_u32_le(b, c_off + (k * frames + f) * 4, u32((f * 37 + k * 13) % 2048))
		}
	}
	return b
}

@(test)
test_vulkan_context_and_no_coopmat2 :: proc(t: ^testing.T) {
	ctx, err := vk_context_init(true)
	if !testing.expect_value(t, err, Audio_Error.None) do return
	defer vk_context_destroy(ctx)
	testing.expect(t, ctx.caps.bda)
	testing.expect(t, ctx.caps.float16)
	testing.expect(t, ctx.caps.int8)
	testing.expect(t, ctx.caps.dp4a)
	testing.expect(t, !ctx.caps.coop_matrix2_enabled)
	pipes, perr := pipelines_init(ctx)
	testing.expect_value(t, perr, Audio_Error.None)
	defer pipelines_destroy(ctx, &pipes)
	testing.expect_value(t, vk_validation_errors(), u32(0))
	log.infof("GPU: %s | sg=%d [%d..%d] | ts=%.2f ns | coopmat=%v | coop_matrix2=%v | pipes=%d",
		vk_caps_device_name(&ctx.caps), ctx.caps.subgroup_size,
		ctx.caps.min_subgroup_size, ctx.caps.max_subgroup_size,
		ctx.caps.timestamp_period_ns, ctx.caps.coop_matrix,
		ctx.caps.coop_matrix2_enabled, int(Shader_Kind.Count))
}

@(test)
test_blake3_known_vectors :: proc(t: ^testing.T) {
	h_buf: [64]u8
	// Official BLAKE3-256 test vectors
	d0 := blake3_sum_256(nil)
	testing.expect_value(t, blake3_to_hex(d0, &h_buf), "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262")
	abc := transmute([]u8)string("abc")
	d1 := blake3_sum_256(abc)
	testing.expect_value(t, blake3_to_hex(d1, &h_buf), "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85")
	// Multi-chunk boundary sensitivity (1024 vs 1025 bytes)
	seq := make([]u8, 1025, context.temp_allocator)
	for i in 0 ..< 1025 do seq[i] = u8(i % 251)
	testing.expect(t, blake3_sum_256(seq[:1024]) != blake3_sum_256(seq))
	// Multi-chunk exact match against content-addressed enrolled voice filenames (9 and 17 chunks)
	if os.exists(REAL_BREEZE_VOICE) {
		b_bytes, b_err := os.read_entire_file_from_path(REAL_BREEZE_VOICE, context.temp_allocator)
		testing.expect(t, b_err == nil)
		testing.expect_value(t, blake3_to_hex(blake3_sum_256(b_bytes), &h_buf), "29650c9fb37cad39debf7519b3b577c0e01157beb20c4f1822c54847940ecd8b")
	}
	if os.exists(REAL_QWEN_VOICE) {
		q_bytes, q_err := os.read_entire_file_from_path(REAL_QWEN_VOICE, context.temp_allocator)
		testing.expect(t, q_err == nil)
		testing.expect_value(t, blake3_to_hex(blake3_sum_256(q_bytes), &h_buf), "ed74203dd3be06aad3ca1ea731e89d57e7fa7b0b24e94e35fa7ec5903a31e653")
	}
}

@(test)
test_brzv_and_qwnv_roundtrip_and_rejections :: proc(t: ^testing.T) {
	// BRZV roundtrip + canonical order
	br := make_brzv(3, "Hello!")
	ba, berr := voice_parse_bytes(br)
	if !testing.expect_value(t, berr, Audio_Error.None) do return
	defer voice_asset_destroy(&ba)
	testing.expect_value(t, ba.engine, Voice_Engine.Breeze_BRZV)
	testing.expect_value(t, voice_transcript(&ba), "Hello!")
	b_codes := make([]i32, 3 * 16, context.temp_allocator)
	testing.expect_value(t, voice_to_canonical_frame_major(&ba, b_codes), 3)
	for f in 0 ..< 3 {
		for k in 0 ..< 16 {
			testing.expect_value(t, b_codes[f * 16 + k], i32((f * 37 + k * 13) % 2048))
		}
	}

	// BRZV negatives: every truncation, trailing byte, code == 2048, bad UTF-8, NUL, empty, wrong hash
	for n in 0 ..< len(br) {
		_, e := voice_parse_bytes(br[:n])
		testing.expect(t, e == .Bad_Voice)
	}
	br_extra := make([]u8, len(br) + 1, context.temp_allocator)
	copy(br_extra, br)
	_, e_ex := voice_parse_bytes(br_extra)
	testing.expect_value(t, e_ex, Audio_Error.Bad_Voice)

	br_bad_code := make([]u8, len(br), context.temp_allocator)
	copy(br_bad_code, br)
	store_u32_le(br_bad_code, 24 + 6, 2048)
	_, e_bc := voice_parse_bytes(br_bad_code)
	testing.expect_value(t, e_bc, Audio_Error.Bad_Voice)

	br_bad_utf8 := make([]u8, len(br), context.temp_allocator)
	copy(br_bad_utf8, br)
	br_bad_utf8[24] = 0xFF
	_, e_bu := voice_parse_bytes(br_bad_utf8)
	testing.expect_value(t, e_bu, Audio_Error.Bad_Voice)

	br_nul := make([]u8, len(br), context.temp_allocator)
	copy(br_nul, br)
	br_nul[25] = 0
	_, e_bn := voice_parse_bytes(br_nul)
	testing.expect_value(t, e_bn, Audio_Error.Bad_Voice)

	br_ws := make_brzv(1, "   ")
	_, e_ws := voice_parse_bytes(br_ws)
	testing.expect_value(t, e_ws, Audio_Error.Bad_Voice)

	wrong_h := ba.hash
	wrong_h[0] ~= 1
	_, e_wh := voice_parse_bytes(br, wrong_h, true)
	testing.expect_value(t, e_wh, Audio_Error.Voice_Hash_Mismatch)

	// QWNV roundtrip + transposition [book][frame] -> [frame][book]
	qw := make_qwnv(3, 8, "Qwen!")
	qa, qerr := voice_parse_bytes(qw)
	if !testing.expect_value(t, qerr, Audio_Error.None) do return
	defer voice_asset_destroy(&qa)
	testing.expect_value(t, qa.engine, Voice_Engine.Qwen_QWNV)
	testing.expect_value(t, qa.speaker_dim, 8)
	q_codes := make([]i32, 3 * 16, context.temp_allocator)
	testing.expect_value(t, voice_to_canonical_frame_major(&qa, q_codes), 3)
	for f in 0 ..< 3 {
		for k in 0 ..< 16 {
			testing.expect_value(t, q_codes[f * 16 + k], i32((f * 37 + k * 13) % 2048))
		}
	}

	// QWNV negatives: truncation, trailing byte, NaN speaker, Inf speaker, code == 2048
	for n in 0 ..< len(qw) {
		_, e := voice_parse_bytes(qw[:n])
		testing.expect(t, e == .Bad_Voice)
	}
	qw_nan := make([]u8, len(qw), context.temp_allocator)
	copy(qw_nan, qw)
	store_u32_le(qw_nan, 28 + 5, transmute(u32)math.nan_f32())
	_, e_nan := voice_parse_bytes(qw_nan)
	testing.expect_value(t, e_nan, Audio_Error.Bad_Voice)

	qw_inf := make([]u8, len(qw), context.temp_allocator)
	copy(qw_inf, qw)
	store_u32_le(qw_inf, 28 + 5, transmute(u32)math.inf_f32(1))
	_, e_inf := voice_parse_bytes(qw_inf)
	testing.expect_value(t, e_inf, Audio_Error.Bad_Voice)

	qw_bc := make([]u8, len(qw), context.temp_allocator)
	copy(qw_bc, qw)
	store_u32_le(qw_bc, 28 + 5 + 8 * 4, 2048)
	_, e_qbc := voice_parse_bytes(qw_bc)
	testing.expect_value(t, e_qbc, Audio_Error.Bad_Voice)
}

@(test)
test_real_local_voices_brzv_and_qwnv :: proc(t: ^testing.T) {
	if !os.exists(REAL_BREEZE_VOICE) || !os.exists(REAL_QWEN_VOICE) {
		log.warn("local voices missing; skipping")
		return
	}
	bv, berr := voice_open_file(REAL_BREEZE_VOICE)
	if !testing.expect_value(t, berr, Audio_Error.None) do return
	defer voice_asset_destroy(&bv)
	testing.expect_value(t, bv.engine, Voice_Engine.Breeze_BRZV)
	testing.expect(t, bv.frames >= 1 && bv.frames <= MAX_VOICE_FRAMES)

	qv, qerr := voice_open_file(REAL_QWEN_VOICE)
	if !testing.expect_value(t, qerr, Audio_Error.None) do return
	defer voice_asset_destroy(&qv)
	testing.expect_value(t, qv.engine, Voice_Engine.Qwen_QWNV)
	testing.expect_value(t, qv.speaker_dim, 1024)
	testing.expect(t, qv.frames >= 1 && qv.frames <= MAX_VOICE_FRAMES)

	h1, h2: [64]u8
	log.infof("BRZV real: frames=%d text=%d B hash=%s", bv.frames, bv.transcript_end - bv.transcript_off, blake3_to_hex(bv.hash, &h1))
	log.infof("QWNV real: frames=%d spk=%d text=%d B hash=%s", qv.frames, qv.speaker_dim, qv.transcript_end - qv.transcript_off, blake3_to_hex(qv.hash, &h2))
}

@(test)
test_gguf_audio_schema_audit :: proc(t: ^testing.T) {
	if !os.exists(QWEN_TOK_PATH) || !os.exists(QWEN_TALKER_PATH) || !os.exists(BREEZE_PATH) {
		log.warn("local audio GGUFs missing; skipping")
		return
	}
	out_path := "G:\\bionic-audio-a001-target\\GGUF-AUDIO-SCHEMA-AUDIT-TEST.json"
	testing.expect_value(t, audit_local_audio_ggufs(QWEN_TOK_PATH, QWEN_TALKER_PATH, BREEZE_PATH, out_path), Audio_Error.None)
	defer os.remove(out_path)
	data, ok := os.read_entire_file_from_path(out_path, context.temp_allocator)
	testing.expect(t, ok == nil && len(data) > 1000)
}

@(test)
test_audio_shaders_rvq_snake_pcm_ln_gelu_parity :: proc(t: ^testing.T) {
	ctx, err := vk_context_init(true)
	if !testing.expect_value(t, err, Audio_Error.None) do return
	defer vk_context_destroy(ctx)
	pipes, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Audio_Error.None) do return
	defer pipelines_destroy(ctx, &pipes)
	rng := Rng{0xBA10_0001}

	// 1. RVQ sum embed (T=4, dim=256, 1 sem + 15 aco, 64-entry tables)
	T :: 4
	DIM :: 256
	ENTRIES :: 64
	tables := make([][]f32, 16, context.temp_allocator)
	tbl_bufs: [16]Vk_Buffer
	tbl_addrs: [16]u64
	for k in 0 ..< 16 {
		tables[k] = make([]f32, ENTRIES * DIM, context.temp_allocator)
		for &v in tables[k] do v = rng_f32(&rng) * 0.2
		tbl_bufs[k], _ = vk_buffer_create(ctx, u64(len(tables[k])) * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
		_ = vk_copy_to_device(ctx, tbl_bufs[k].handle, 0, mem.slice_to_bytes(tables[k]))
		tbl_addrs[k] = tbl_bufs[k].addr
	}
	defer for k in 0 ..< 16 do vk_buffer_destroy(ctx, &tbl_bufs[k])
	ptrs_buf, _ := vk_buffer_create(ctx, 16 * 8, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	defer vk_buffer_destroy(ctx, &ptrs_buf)
	_ = vk_copy_to_device(ctx, ptrs_buf.handle, 0, mem.slice_to_bytes(tbl_addrs[:]))

	codes := make([]i32, T * 16, context.temp_allocator)
	for &c in codes do c = i32(rng_u32(&rng) % ENTRIES)
	cb_buf, _ := vk_buffer_create(ctx, u64(len(codes)) * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	sem_buf, _ := vk_buffer_create(ctx, T * DIM * 4, {.STORAGE_BUFFER, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	aco_buf, _ := vk_buffer_create(ctx, T * DIM * 4, {.STORAGE_BUFFER, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	defer { vk_buffer_destroy(ctx, &cb_buf); vk_buffer_destroy(ctx, &sem_buf); vk_buffer_destroy(ctx, &aco_buf) }
	_ = vk_copy_to_device(ctx, cb_buf.handle, 0, mem.slice_to_bytes(codes))

	Rvq_Job :: struct { p: vk.Pipeline, l: vk.PipelineLayout, ca, ta, sa, aa: u64 }
	rj := Rvq_Job{pipes.pipelines[.RVQ_Sum], pipes.layout, cb_buf.addr, ptrs_buf.addr, sem_buf.addr, aco_buf.addr}
	testing.expect_value(t, run_cb(ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
		j := (^Rvq_Job)(ud)
		pc := PC_RVQ_Sum{codes_addr = j.ca, tables_addr = j.ta, sem_out_addr = j.sa, aco_out_addr = j.aa, t_frames = T, dim = DIM, n_sem = 1, n_aco = 15}
		vk.CmdBindPipeline(cmd, .COMPUTE, j.p)
		vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
		vk.CmdDispatch(cmd, (DIM + 127) / 128, T, 1)
	}, &rj), Audio_Error.None)

	sem_got := make([]f32, T * DIM, context.temp_allocator)
	aco_got := make([]f32, T * DIM, context.temp_allocator)
	sem_ref := make([]f32, T * DIM, context.temp_allocator)
	aco_ref := make([]f32, T * DIM, context.temp_allocator)
	_ = vk_copy_from_device(ctx, sem_buf.handle, 0, mem.slice_to_bytes(sem_got))
	_ = vk_copy_from_device(ctx, aco_buf.handle, 0, mem.slice_to_bytes(aco_got))
	rvq_sum_embed_cpu_ref(codes, tables, T, DIM, 1, 15, sem_ref, aco_ref)
	max_rvq: f32 = 0
	for i in 0 ..< T * DIM {
		max_rvq = max(max_rvq, abs(sem_got[i] - sem_ref[i]))
		max_rvq = max(max_rvq, abs(aco_got[i] - aco_ref[i]))
	}
	log.infof("rvq_sum_embed max_err=%.6f", max_rvq)
	testing.expectf(t, max_rvq <= 1e-5, "rvq err %g", max_rvq)

	// 2. SnakeBeta + PCM16 clamp + LayerNorm + GELU
	C :: 96
	N :: T * C
	x := make([]f32, N, context.temp_allocator)
	al := make([]f32, C, context.temp_allocator)
	be := make([]f32, C, context.temp_allocator)
	ea := make([]f32, C, context.temp_allocator)
	eb := make([]f32, C, context.temp_allocator)
	lnw := make([]f32, C, context.temp_allocator)
	lnb := make([]f32, C, context.temp_allocator)
	for &v in x do v = rng_f32(&rng) * 1.8
	for i in 0 ..< C {
		al[i] = rng_f32(&rng) * 1.2
		be[i] = rng_f32(&rng) * 1.2
		ea[i] = math.exp(al[i])
		eb[i] = 1.0 / (math.exp(be[i]) + 1e-9)
		lnw[i] = 0.5 + rng_f32(&rng)
		lnb[i] = rng_f32(&rng) * 0.2
	}
	bx, _ := vk_buffer_create(ctx, N * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	ba, _ := vk_buffer_create(ctx, C * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bb, _ := vk_buffer_create(ctx, C * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bw, _ := vk_buffer_create(ctx, C * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	b_bias, _ := vk_buffer_create(ctx, C * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bo, _ := vk_buffer_create(ctx, N * 4, {.STORAGE_BUFFER, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	bp, _ := vk_buffer_create(ctx, N * 2, {.STORAGE_BUFFER, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	defer {
		vk_buffer_destroy(ctx, &bx); vk_buffer_destroy(ctx, &ba); vk_buffer_destroy(ctx, &bb)
		vk_buffer_destroy(ctx, &bw); vk_buffer_destroy(ctx, &b_bias); vk_buffer_destroy(ctx, &bo); vk_buffer_destroy(ctx, &bp)
	}
	_ = vk_copy_to_device(ctx, bx.handle, 0, mem.slice_to_bytes(x))
	_ = vk_copy_to_device(ctx, ba.handle, 0, mem.slice_to_bytes(ea))
	_ = vk_copy_to_device(ctx, bb.handle, 0, mem.slice_to_bytes(eb))
	_ = vk_copy_to_device(ctx, bw.handle, 0, mem.slice_to_bytes(lnw))
	_ = vk_copy_to_device(ctx, b_bias.handle, 0, mem.slice_to_bytes(lnb))

	Sn_Job :: struct { p: vk.Pipeline, l: vk.PipelineLayout, xa, aa, iba, oa, pa: u64 }
	sj := Sn_Job{pipes.pipelines[.Snake_PCM], pipes.layout, bx.addr, ba.addr, bb.addr, bo.addr, bp.addr}
	_ = run_cb(ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
		j := (^Sn_Job)(ud)
		pc := PC_Snake_PCM{x_addr = j.xa, a_addr = j.aa, inv_b_addr = j.iba, out_addr = j.oa, n_elems = N, channels = C, mode = 0}
		vk.CmdBindPipeline(cmd, .COMPUTE, j.p)
		vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
		vk.CmdDispatch(cmd, (N + 255) / 256, 1, 1)
	}, &sj)
	sn_got := make([]f32, N, context.temp_allocator)
	sn_ref := make([]f32, N, context.temp_allocator)
	_ = vk_copy_from_device(ctx, bo.handle, 0, mem.slice_to_bytes(sn_got))
	snake_beta_cpu_ref(x, al, be, sn_ref, T, C)
	max_sn: f32 = 0
	for i in 0 ..< N do max_sn = max(max_sn, abs(sn_got[i] - sn_ref[i]))
	log.infof("snake_beta max_err=%.6f", max_sn)
	testing.expectf(t, max_sn <= 1e-4, "snake err %g", max_sn)

	// PCM16 clamp
	_ = run_cb(ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
		j := (^Sn_Job)(ud)
		pc := PC_Snake_PCM{x_addr = j.xa, out_addr = j.oa, pcm_addr = j.pa, n_elems = N, mode = 1}
		vk.CmdBindPipeline(cmd, .COMPUTE, j.p)
		vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
		vk.CmdDispatch(cmd, ((N + 1) / 2 + 255) / 256, 1, 1)
	}, &sj)
	pcm_got := make([]i16, N, context.temp_allocator)
	pcm_ref := make([]i16, N, context.temp_allocator)
	_ = vk_copy_from_device(ctx, bp.handle, 0, mem.slice_to_bytes(pcm_got))
	pcm16_clamp_cpu_ref(x, nil, pcm_ref)
	max_pcm := 0
	for i in 0 ..< N do max_pcm = max(max_pcm, abs(int(pcm_got[i]) - int(pcm_ref[i])))
	log.infof("pcm16_clamp max_lsb_err=%d", max_pcm)
	testing.expect(t, max_pcm <= 1)

	// LayerNorm
	Ln_Job :: struct { p: vk.Pipeline, l: vk.PipelineLayout, xa, wa, ba, oa: u64 }
	lj := Ln_Job{pipes.pipelines[.LayerNorm], pipes.layout, bx.addr, bw.addr, b_bias.addr, bo.addr}
	_ = run_cb(ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
		j := (^Ln_Job)(ud)
		pc := PC_LayerNorm{x_addr = j.xa, w_addr = j.wa, b_addr = j.ba, out_addr = j.oa, n = C, num_vecs = T, eps = 1e-6}
		vk.CmdBindPipeline(cmd, .COMPUTE, j.p)
		vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
		vk.CmdDispatch(cmd, T, 1, 1)
	}, &lj)
	ln_got := make([]f32, N, context.temp_allocator)
	ln_ref := make([]f32, N, context.temp_allocator)
	_ = vk_copy_from_device(ctx, bo.handle, 0, mem.slice_to_bytes(ln_got))
	layernorm_cpu_ref(x, lnw, lnb, ln_ref, C, T, 1e-6)
	max_ln: f32 = 0
	for i in 0 ..< N do max_ln = max(max_ln, abs(ln_got[i] - ln_ref[i]))
	log.infof("layernorm max_err=%.6f", max_ln)
	testing.expectf(t, max_ln <= 1e-4, "layernorm err %g", max_ln)

	// GELU
	Gl_Job :: struct { p: vk.Pipeline, l: vk.PipelineLayout, xa, oa: u64 }
	gj := Gl_Job{pipes.pipelines[.Gelu], pipes.layout, bx.addr, bo.addr}
	_ = run_cb(ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
		j := (^Gl_Job)(ud)
		pc := PC_Gelu{x_addr = j.xa, out_addr = j.oa, n = N}
		vk.CmdBindPipeline(cmd, .COMPUTE, j.p)
		vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
		vk.CmdDispatch(cmd, (N + 255) / 256, 1, 1)
	}, &gj)
	gl_got := make([]f32, N, context.temp_allocator)
	gl_ref := make([]f32, N, context.temp_allocator)
	_ = vk_copy_from_device(ctx, bo.handle, 0, mem.slice_to_bytes(gl_got))
	gelu_cpu_ref(x, gl_ref)
	max_gl: f32 = 0
	for i in 0 ..< N do max_gl = max(max_gl, abs(gl_got[i] - gl_ref[i]))
	log.infof("gelu max_err=%.6f", max_gl)
	testing.expectf(t, max_gl <= 1e-4, "gelu err %g", max_gl)

	// 3. RoPE + Sliding-window attention (seq=80 > window=72, ring=80)
	NH :: 4; NKV :: 2; HD :: 64; TS :: 80; WIN :: 72; RING :: 80
	QD :: NH * HD; KVD :: NKV * HD
	q_in := make([]f32, TS * QD, context.temp_allocator)
	k_in := make([]f32, TS * KVD, context.temp_allocator)
	v_in := make([]f32, TS * KVD, context.temp_allocator)
	for &v in q_in do v = rng_f32(&rng)
	for &v in k_in do v = rng_f32(&rng)
	for &v in v_in do v = rng_f32(&rng)

	bq, _ := vk_buffer_create(ctx, u64(len(q_in)) * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bk, _ := vk_buffer_create(ctx, u64(len(k_in)) * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bv, _ := vk_buffer_create(ctx, u64(len(v_in)) * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bkr, _ := vk_buffer_create(ctx, RING * KVD * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bvr, _ := vk_buffer_create(ctx, RING * KVD * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bao, _ := vk_buffer_create(ctx, u64(len(q_in)) * 4, {.STORAGE_BUFFER, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	defer {
		vk_buffer_destroy(ctx, &bq); vk_buffer_destroy(ctx, &bk); vk_buffer_destroy(ctx, &bv)
		vk_buffer_destroy(ctx, &bkr); vk_buffer_destroy(ctx, &bvr); vk_buffer_destroy(ctx, &bao)
	}
	_ = vk_copy_to_device(ctx, bq.handle, 0, mem.slice_to_bytes(q_in))
	_ = vk_copy_to_device(ctx, bk.handle, 0, mem.slice_to_bytes(k_in))
	_ = vk_copy_to_device(ctx, bv.handle, 0, mem.slice_to_bytes(v_in))

	At_Job :: struct { pr, pa: vk.Pipeline, l: vk.PipelineLayout, qa, ka, va, kra, vra, oa: u64 }
	aj := At_Job{pipes.pipelines[.RoPE_Ring], pipes.pipelines[.Sliding_Attn], pipes.layout, bq.addr, bk.addr, bv.addr, bkr.addr, bvr.addr, bao.addr}
	testing.expect_value(t, run_cb(ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
		j := (^At_Job)(ud)
		pcr := PC_RoPE_Ring{q_addr = j.qa, k_addr = j.ka, v_addr = j.va, k_ring_addr = j.kra, v_ring_addr = j.vra, t_frames = TS, n_heads = NH, n_kv_heads = NKV, head_dim = HD, pos0 = 0, ring = RING, freq_base = 10000.0}
		vk.CmdBindPipeline(cmd, .COMPUTE, j.pr)
		vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pcr)), &pcr)
		vk.CmdDispatch(cmd, NH + NKV, TS, 1)
		vk_barrier_compute(cmd)
		pca := PC_Sliding_Attn{q_addr = j.qa, k_ring_addr = j.kra, v_ring_addr = j.vra, out_addr = j.oa, t_frames = TS, n_heads = NH, n_kv_heads = NKV, head_dim = HD, pos0 = 0, window = WIN, ring = RING, scale = 1.0 / math.sqrt(f32(HD))}
		vk.CmdBindPipeline(cmd, .COMPUTE, j.pa)
		vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pca)), &pca)
		vk.CmdDispatch(cmd, NH, TS, 1)
	}, &aj), Audio_Error.None)

	q_ref := make([]f32, TS * QD, context.temp_allocator); copy(q_ref, q_in)
	kr_ref := make([]f32, RING * KVD, context.temp_allocator)
	vr_ref := make([]f32, RING * KVD, context.temp_allocator)
	att_ref := make([]f32, TS * QD, context.temp_allocator)
	att_got := make([]f32, TS * QD, context.temp_allocator)
	rope_kv_ring_cpu_ref(q_ref, k_in, v_in, kr_ref, vr_ref, TS, NH, NKV, HD, 0, RING, 10000.0)
	sliding_attn_cpu_ref(q_ref, kr_ref, vr_ref, att_ref, TS, NH, NKV, HD, 0, WIN, RING, 1.0 / math.sqrt(f32(HD)))
	_ = vk_copy_from_device(ctx, bao.handle, 0, mem.slice_to_bytes(att_got))
	max_att: f32 = 0
	for i in 0 ..< TS * QD do max_att = max(max_att, abs(att_got[i] - att_ref[i]))
	log.infof("rope+sliding_attn (seq=80, win=72) max_err=%.6f", max_att)
	testing.expectf(t, max_att <= 1e-4, "sliding attn err %g", max_att)

	// 4. Q8_0 linear with bias + LayerScale
	COLS :: 128; ROWS :: 64
	xf := make([]f32, T * COLS, context.temp_allocator)
	for &v in xf do v = rng_f32(&rng)
	xq := make([]u8, T * (COLS / 32) * 36, context.temp_allocator)
	quantize_q8_1_cpu_ref(xf, xq)
	wraw := make([]u8, ROWS * (COLS / 32) * 34, context.temp_allocator)
	for b in 0 ..< len(wraw) / 34 {
		store_u16_le(wraw, b * 34, f32_to_f16(0.02 + abs(rng_f32(&rng)) * 0.04))
		for j in 0 ..< 32 do wraw[b * 34 + 2 + j] = u8(i8(i32(rng_u32(&rng) % 255) - 127))
	}
	bias := make([]f32, ROWS, context.temp_allocator)
	sc := make([]f32, ROWS, context.temp_allocator)
	for r in 0 ..< ROWS { bias[r] = rng_f32(&rng) * 0.2; sc[r] = 0.01 + abs(rng_f32(&rng)) }
	lref := make([]f32, T * ROWS, context.temp_allocator)
	linear_q8_0_cpu_ref(wraw, xq, bias, sc, lref, COLS, ROWS, T)

	bwq, _ := vk_buffer_create(ctx, u64(len(wraw)), {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bxf, _ := vk_buffer_create(ctx, u64(len(xf)) * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bxq, _ := vk_buffer_create(ctx, u64(len(xq)), {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	bbi, _ := vk_buffer_create(ctx, ROWS * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bsc, _ := vk_buffer_create(ctx, ROWS * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	blo, _ := vk_buffer_create(ctx, T * ROWS * 4, {.STORAGE_BUFFER, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	defer {
		vk_buffer_destroy(ctx, &bwq); vk_buffer_destroy(ctx, &bxf); vk_buffer_destroy(ctx, &bxq)
		vk_buffer_destroy(ctx, &bbi); vk_buffer_destroy(ctx, &bsc); vk_buffer_destroy(ctx, &blo)
	}
	_ = vk_copy_to_device(ctx, bwq.handle, 0, wraw)
	_ = vk_copy_to_device(ctx, bxf.handle, 0, mem.slice_to_bytes(xf))
	_ = vk_copy_to_device(ctx, bbi.handle, 0, mem.slice_to_bytes(bias))
	_ = vk_copy_to_device(ctx, bsc.handle, 0, mem.slice_to_bytes(sc))
	Lin_Job :: struct { pq, pl: vk.Pipeline, l: vk.PipelineLayout, xfa, xqa, wa, bia, sca, oa: u64, sg: u32 }
	lij := Lin_Job{pipes.pipelines[.Quant_Q8_1], pipes.pipelines[.Linear_Q8_0], pipes.layout, bxf.addr, bxq.addr, bwq.addr, bbi.addr, bsc.addr, blo.addr, ctx.caps.subgroup_size}
	_ = run_cb(ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
		j := (^Lin_Job)(ud)
		pcq := PC_Quant_Q8_1{x_addr = j.xfa, out_addr = j.xqa, n = T * COLS}
		vk.CmdBindPipeline(cmd, .COMPUTE, j.pq)
		vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pcq)), &pcq)
		vk.CmdDispatch(cmd, ((T * COLS) / 32 + 3) / 4, 1, 1)
		vk_barrier_compute(cmd)
		pcl := PC_Linear{w_addr = j.wa, x_addr = j.xqa, bias_addr = j.bia, scale_addr = j.sca, out_addr = j.oa, cols = COLS, rows = ROWS, t_frames = T}
		vk.CmdBindPipeline(cmd, .COMPUTE, j.pl)
		vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pcl)), &pcl)
		rpw := max(u32(128) / max(j.sg, 1), 1)
		vk.CmdDispatch(cmd, T, (ROWS + rpw - 1) / rpw, 1)
	}, &lij)
	lgot := make([]f32, T * ROWS, context.temp_allocator)
	_ = vk_copy_from_device(ctx, blo.handle, 0, mem.slice_to_bytes(lgot))
	max_lin: f32 = 0
	for i in 0 ..< T * ROWS do max_lin = max(max_lin, abs(lgot[i] - lref[i]))
	log.infof("linear_q8_0 (+bias+scale) max_err=%.6f", max_lin)
	testing.expectf(t, max_lin <= 1e-3, "linear q8_0 err %g", max_lin)
	testing.expect_value(t, vk_validation_errors(), u32(0))
}

@(test)
test_causal_conv1d_and_convt1d_streaming_parity :: proc(t: ^testing.T) {
	ctx, err := vk_context_init(true)
	if !testing.expect_value(t, err, Audio_Error.None) do return
	defer vk_context_destroy(ctx)
	pipes, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Audio_Error.None) do return
	defer pipelines_destroy(ctx, &pipes)
	rng := Rng{0xC091_D002}

	// 1. Dense dilated causal Conv1d (T=12 vs 3x4 chunks, k=7, d=3 -> left_ctx=18 > chunk=4!)
	T_FULL :: 12; CHUNK :: 4; IC :: 32; OC :: 48; K :: 7; DIL :: 3; L :: (K - 1) * DIL
	x := make([]f32, T_FULL * IC, context.temp_allocator)
	w := make([]f32, OC * K * IC, context.temp_allocator)
	b := make([]f32, OC, context.temp_allocator)
	for &v in x do v = rng_f32(&rng) * 0.5
	for &v in w do v = rng_f32(&rng) * 0.1
	for &v in b do v = rng_f32(&rng) * 0.1

	ring_cpu := make([]f32, L * IC, context.temp_allocator)
	out_full_ref := make([]f32, T_FULL * OC, context.temp_allocator)
	causal_conv1d_cpu_ref(x, ring_cpu, w, b, out_full_ref, T_FULL, IC, OC, K, DIL, false, false)

	bx, _ := vk_buffer_create(ctx, u64(len(x)) * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bw, _ := vk_buffer_create(ctx, u64(len(w)) * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bb, _ := vk_buffer_create(ctx, u64(len(b)) * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	br, _ := vk_buffer_create(ctx, L * IC * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bscr, _ := vk_buffer_create(ctx, L * IC * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bo, _ := vk_buffer_create(ctx, T_FULL * OC * 4, {.STORAGE_BUFFER, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	defer {
		vk_buffer_destroy(ctx, &bx); vk_buffer_destroy(ctx, &bw); vk_buffer_destroy(ctx, &bb)
		vk_buffer_destroy(ctx, &br); vk_buffer_destroy(ctx, &bscr); vk_buffer_destroy(ctx, &bo)
	}
	_ = vk_copy_to_device(ctx, bw.handle, 0, mem.slice_to_bytes(w))
	_ = vk_copy_to_device(ctx, bb.handle, 0, mem.slice_to_bytes(b))
	_ = vk_fill_zero(ctx, br.handle, 0, br.size)

	// Chunked 3 x 4 frames GPU run exercising T < L ring shift!
	out_chunk_got := make([]f32, T_FULL * OC, context.temp_allocator)
	C_Job :: struct { pc, pr: vk.Pipeline, l: vk.PipelineLayout, xa, ra, sa, wa, ba, oa: u64, sg: u32 }
	for ci in 0 ..< 3 {
		_ = vk_copy_to_device(ctx, bx.handle, 0, mem.slice_to_bytes(x[ci * CHUNK * IC : (ci + 1) * CHUNK * IC]))
		cj := C_Job{pipes.pipelines[.Conv1D], pipes.pipelines[.Ring_Update], pipes.layout, bx.addr, br.addr, bscr.addr, bw.addr, bb.addr, bo.addr, ctx.caps.subgroup_size}
		testing.expect_value(t, run_cb(ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
			j := (^C_Job)(ud)
			pc := PC_Conv1D{x_addr = j.xa, ring_addr = j.ra, w_addr = j.wa, b_addr = j.ba, out_addr = j.oa, t_frames = CHUNK, in_ch = IC, out_ch = OC, k_size = K, dilation = DIL, mode = 0, w_dtype = 0}
			vk.CmdBindPipeline(cmd, .COMPUTE, j.pc)
			vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
			rpw := max(u32(128) / max(j.sg, 1), 1)
			vk.CmdDispatch(cmd, CHUNK, (OC + rpw - 1) / rpw, 1)
			vk_barrier_compute(cmd)
			pu0 := PC_Ring_Update{ring_addr = j.ra, x_addr = j.xa, dst_addr = j.sa, left_ctx = L, t_frames = CHUNK, channels = IC, phase = 0}
			vk.CmdBindPipeline(cmd, .COMPUTE, j.pr)
			vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pu0)), &pu0)
			vk.CmdDispatch(cmd, (L * IC + 127) / 128, 1, 1)
			vk_barrier_compute(cmd)
			pu1 := PC_Ring_Update{ring_addr = j.ra, x_addr = j.sa, dst_addr = j.ra, left_ctx = L, t_frames = CHUNK, channels = IC, phase = 1}
			vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pu1)), &pu1)
			vk.CmdDispatch(cmd, (L * IC + 127) / 128, 1, 1)
		}, &cj), Audio_Error.None)
		_ = vk_copy_from_device(ctx, bo.handle, 0, mem.slice_to_bytes(out_chunk_got[ci * CHUNK * OC : (ci + 1) * CHUNK * OC]))
	}
	max_c1: f32 = 0
	for i in 0 ..< T_FULL * OC do max_c1 = max(max_c1, abs(out_chunk_got[i] - out_full_ref[i]))
	log.infof("causal_conv1d dilated chunked(3x4) vs full CPU max_err=%.6f", max_c1)
	testing.expectf(t, max_c1 <= 1e-4, "conv1d stream err %g", max_c1)

	// 2. Causal ConvTranspose1d (k=16, s=8, 3x4 chunked carry vs full CPU!)
	STRIDE :: 8; KT :: 16; TRIM :: KT - STRIDE; T_IN :: 12; CH_T :: 4
	xt := make([]f32, T_IN * IC, context.temp_allocator)
	wt := make([]f32, OC * KT * IC, context.temp_allocator)
	for &v in xt do v = rng_f32(&rng) * 0.5
	for &v in wt do v = rng_f32(&rng) * 0.1
	carry_cpu := make([]f32, TRIM * OC, context.temp_allocator)
	out_t_ref := make([]f32, T_IN * STRIDE * OC, context.temp_allocator)
	causal_conv_transpose1d_cpu_ref(xt, carry_cpu, wt, b, out_t_ref, T_IN, IC, OC, KT, STRIDE, false)

	bwt, _ := vk_buffer_create(ctx, u64(len(wt)) * 4, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	bc, _ := vk_buffer_create(ctx, TRIM * OC * 4, {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	btail, _ := vk_buffer_create(ctx, TRIM * OC * 4, {.STORAGE_BUFFER, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	bot, _ := vk_buffer_create(ctx, CH_T * STRIDE * OC * 4, {.STORAGE_BUFFER, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true)
	defer {
		vk_buffer_destroy(ctx, &bwt); vk_buffer_destroy(ctx, &bc); vk_buffer_destroy(ctx, &btail); vk_buffer_destroy(ctx, &bot)
	}
	_ = vk_copy_to_device(ctx, bwt.handle, 0, mem.slice_to_bytes(wt))
	_ = vk_fill_zero(ctx, bc.handle, 0, bc.size)

	out_t_got := make([]f32, T_IN * STRIDE * OC, context.temp_allocator)
	Ct_Job :: struct { p: vk.Pipeline, l: vk.PipelineLayout, th, ch: vk.Buffer, xa, ca, wa, ba, oa, ta: u64, sg: u32 }
	for ci in 0 ..< 3 {
		_ = vk_copy_to_device(ctx, bx.handle, 0, mem.slice_to_bytes(xt[ci * CH_T * IC : (ci + 1) * CH_T * IC]))
		tj := Ct_Job{pipes.pipelines[.ConvT1D], pipes.layout, btail.handle, bc.handle, bx.addr, bc.addr, bwt.addr, bb.addr, bot.addr, btail.addr, ctx.caps.subgroup_size}
		testing.expect_value(t, run_cb(ctx, proc(cmd: vk.CommandBuffer, ud: rawptr) {
			j := (^Ct_Job)(ud)
			pc := PC_ConvT1D{x_addr = j.xa, carry_addr = j.ca, w_addr = j.wa, b_addr = j.ba, out_addr = j.oa, tail_addr = j.ta, t_frames = CH_T, in_ch = IC, out_ch = OC, k_size = KT, stride = STRIDE, w_dtype = 0}
			vk.CmdBindPipeline(cmd, .COMPUTE, j.p)
			vk.CmdPushConstants(cmd, j.l, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
			rpw := max(u32(128) / max(j.sg, 1), 1)
			vk.CmdDispatch(cmd, CH_T * STRIDE + TRIM, (OC + rpw - 1) / rpw, 1)
			vk_barrier_compute(cmd)
			reg := vk.BufferCopy{srcOffset = 0, dstOffset = 0, size = TRIM * OC * 4}
			vk.CmdCopyBuffer(cmd, j.th, j.ch, 1, &reg)
		}, &tj), Audio_Error.None)
		_ = vk_copy_from_device(ctx, bot.handle, 0, mem.slice_to_bytes(out_t_got[ci * CH_T * STRIDE * OC : (ci + 1) * CH_T * STRIDE * OC]))
	}
	max_ct: f32 = 0
	for i in 0 ..< T_IN * STRIDE * OC do max_ct = max(max_ct, abs(out_t_got[i] - out_t_ref[i]))
	log.infof("causal_conv_transpose1d chunked(3x4) vs full CPU max_err=%.6f", max_ct)
	testing.expectf(t, max_ct <= 1e-4, "convt1d stream err %g", max_ct)
	testing.expect_value(t, vk_validation_errors(), u32(0))
}

@(test)
test_real_qwen12hz_vocoder_streaming_vs_singlepass :: proc(t: ^testing.T) {
	if !os.exists(QWEN_TOK_PATH) || !os.exists(REAL_QWEN_VOICE) {
		log.warn("local vocoder/voice missing; skipping")
		return
	}
	qv, qerr := voice_open_file(REAL_QWEN_VOICE)
	if !testing.expect_value(t, qerr, Audio_Error.None) do return
	defer voice_asset_destroy(&qv)

	n_frames := min(qv.frames, 64)
	codes := make([]i32, n_frames * 16)
	defer delete(codes)
	testing.expect_value(t, voice_to_canonical_frame_major(&qv, codes, n_frames), n_frames)

	ctx, err := vk_context_init(true)
	if !testing.expect_value(t, err, Audio_Error.None) do return
	defer vk_context_destroy(ctx)
	pipes, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Audio_Error.None) do return
	defer pipelines_destroy(ctx, &pipes)

	eng, eerr := vocoder_init(ctx, pipes, QWEN_TOK_PATH, 64)
	if !testing.expect_value(t, eerr, Audio_Error.None) do return
	defer vocoder_destroy(eng)

	n_samples := n_frames * HOP_LENGTH
	pcm_full := make([]i16, n_samples)
	f32_full := make([]f32, n_samples)
	pcm_str  := make([]i16, n_samples)
	f32_str  := make([]f32, n_samples)
	defer { delete(pcm_full); delete(f32_full); delete(pcm_str); delete(f32_str) }

	// Single-pass decode
	testing.expect_value(t, vocoder_reset_state(eng), Audio_Error.None)
	testing.expect_value(t, vocoder_decode_chunk(eng, codes, n_frames, pcm_full, f32_full), Audio_Error.None)

	// 4-frame causal streaming decode
	testing.expect_value(t, vocoder_reset_state(eng), Audio_Error.None)
	prof: Chunk_Profile
	for f0 := 0; f0 < n_frames; f0 += MAX_CHUNK_FRAMES {
		cnt := min(MAX_CHUNK_FRAMES, n_frames - f0)
		s0 := f0 * HOP_LENGTH
		s1 := (f0 + cnt) * HOP_LENGTH
		testing.expect_value(t, vocoder_decode_chunk(eng, codes[f0 * 16:], cnt, pcm_str[s0:s1], f32_str[s0:s1], &prof), Audio_Error.None)
	}

	for s in f32_str {
		testing.expect(t, !math.is_nan(s) && !math.is_inf(s))
	}
	rms := compute_rms_f32(f32_str)
	snr := compute_snr_db(f32_full, f32_str)
	log.infof("12Hz real voice (%d frames = %d samples): rms=%.5f stream_vs_full_snr=%.2f dB last_chunk=%.2f ms (RTF=%.2fx) val_errs=%d",
		n_frames, n_samples, rms, snr, prof.total_gpu_ms,
		prof.total_gpu_ms > 0 ? (f64(MAX_CHUNK_FRAMES) * 80.0) / prof.total_gpu_ms : 0,
		vk_validation_errors())
	testing.expect(t, rms > 0.005)
	testing.expect(t, snr >= 40.0)
	testing.expect_value(t, vk_validation_errors(), u32(0))
}

@(test)
test_vocoder_100_warm_chunks_zero_allocs :: proc(t: ^testing.T) {
	if !os.exists(QWEN_TOK_PATH) || !os.exists(REAL_QWEN_VOICE) {
		log.warn("local vocoder/voice missing; skipping")
		return
	}
	qv, qerr := voice_open_file(REAL_QWEN_VOICE)
	if !testing.expect_value(t, qerr, Audio_Error.None) do return
	defer voice_asset_destroy(&qv)
	codes := make([]i32, 4 * 16)
	defer delete(codes)
	_ = voice_to_canonical_frame_major(&qv, codes, 4)

	ctx, err := vk_context_init(false)
	if !testing.expect_value(t, err, Audio_Error.None) do return
	defer vk_context_destroy(ctx)
	pipes, perr := pipelines_init(ctx)
	if !testing.expect_value(t, perr, Audio_Error.None) do return
	defer pipelines_destroy(ctx, &pipes)
	eng, eerr := vocoder_init(ctx, pipes, QWEN_TOK_PATH, MAX_CHUNK_FRAMES)
	if !testing.expect_value(t, eerr, Audio_Error.None) do return
	defer vocoder_destroy(eng)

	pcm := make([]i16, MAX_CHUNK_FRAMES * HOP_LENGTH)
	defer delete(pcm)
	// Warmup
	_ = vocoder_decode_chunk(eng, codes, MAX_CHUNK_FRAMES, pcm)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	prev := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	for _ in 0 ..< 100 {
		if derr := vocoder_decode_chunk(eng, codes, MAX_CHUNK_FRAMES, pcm); derr != .None {
			context.allocator = prev
			testing.expect_value(t, derr, Audio_Error.None)
			return
		}
	}
	context.allocator = prev
	testing.expect_value(t, track.total_allocation_count, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	log.infof("100 warm 4-frame streaming chunks: allocs=%d leaks=%d bad_frees=%d",
		track.total_allocation_count, len(track.allocation_map), len(track.bad_free_array))
}
