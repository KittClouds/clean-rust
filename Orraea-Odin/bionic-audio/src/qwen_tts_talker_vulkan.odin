package bionic_audio

import "base:runtime"
import "core:math"
import "core:mem"
import "core:time"
import vk "vendor:vulkan"

// Shared raw-Vulkan 1.3 Qwen3-TTS 0.6B Base Talker (28L) + Code Predictor (5L x 15)
// running on the exact same Vk_Context / vk.Device / queue as a001's 12Hz streaming vocoder.
// Zero mmap, zero CUDA/ONNX DLLs, coop_matrix2 OFF, 0 warm host heap allocations per frame.

Qwen_Layer_Weights :: struct {
	attn_norm: u64,
	q_norm:    u64,
	k_norm:    u64,
	ffn_norm:  u64,
	q_w:       Gpu_Tensor,
	k_w:       Gpu_Tensor,
	v_w:       Gpu_Tensor,
	o_w:       Gpu_Tensor,
	gate_w:    Gpu_Tensor,
	up_w:      Gpu_Tensor,
	down_w:    Gpu_Tensor,
}

Qwen_TTS_Weights :: struct {
	text_proj_fc1_w: Gpu_Tensor,
	text_proj_fc1_b: u64,
	text_proj_fc2_w: Gpu_Tensor,
	text_proj_fc2_b: u64,

	talker_codec_embd: Gpu_Tensor,
	talker_codec_head: Gpu_Tensor,
	talker_out_norm:   u64,
	talker_layers:     [QWEN_TALKER_LAYERS]Qwen_Layer_Weights,

	cp_out_norm:       u64,
	cp_codec_embd:     [QWEN_NUM_ACOUSTIC]Gpu_Tensor,
	cp_lm_head:        [QWEN_NUM_ACOUSTIC]Gpu_Tensor,
	cp_layers:         [QWEN_CP_LAYERS]Qwen_Layer_Weights,

	cb_tables_addr:    u64, // device [16]u64 BDA pointers: [0]=talker.codec_embd, [1..15]=cp.codec_embd[0..14]

	slab:              Vk_Slab,
	uploaded_bytes:    u64,
}

Qwen_TTS_Engine :: struct {
	ctx:                 ^Vk_Context,
	tp:                  Talker_Pipelines,
	w:                   Qwen_TTS_Weights,
	tok:                 Qwen_Tokenizer,
	reader:              File_Reader,
	text_embd_file_off:  u64,
	codec_embd_file_off: [NUM_CODEBOOKS]u64,

	max_ctx:             u32,
	talker_pos:          u32,

	// KV caches (DEVICE_LOCAL, BDA)
	kv_buf:              Vk_Buffer,
	t_k_base:            u64,
	t_v_base:            u64,
	t_kv_layer_stride:   u64,
	cp_k_base:           u64,
	cp_v_base:           u64,
	cp_kv_layer_stride:  u64,

	// Activation scratch (DEVICE_LOCAL, BDA) sized for max_ctx
	act_buf:             Vk_Buffer,
	buf_x:               u64,
	buf_xn:              u64,
	buf_q:               u64,
	buf_k:               u64,
	buf_v:               u64,
	buf_ao:              u64,
	buf_gate:            u64,
	buf_up:              u64,
	buf_gu:              u64,
	buf_q8:              u64,
	buf_h_last:          u64,
	buf_c0_logits:       u64,
	buf_cp_logits:       u64,
	buf_cp_in:           u64,
	buf_codes_dev:       u64,
	buf_overlay_dev:     u64,
	buf_next_emb_dev:    u64,

	// Pre-mapped host-visible I/O buffers (0 allocs per frame)
	prompt_host:         Vk_Buffer, // [max_ctx * 2048] f32 (shared for text_proj input, prefill input, overlay)
	c0_logits_host:      Vk_Buffer, // [3072] f32
	codes_host:          Vk_Buffer, // [16] i32
	hidden_host:         Vk_Buffer, // [1024] f32
	cp_logits_host:      Vk_Buffer, // [2048] f32

	// Preallocated CPU scratch for zero-alloc warm synthesis loop
	sampler:             Sampler_State,
	history_buf:         []i32,
	chunk_codes:         []i32, // [MAX_CHUNK_FRAMES * 16]
	chunk_pcm:           []i16, // [MAX_CHUNK_FRAMES * HOP_LENGTH]
	chunk_f32:           []f32, // [MAX_CHUNK_FRAMES * HOP_LENGTH]
	max_history:         int,
	read_row_tmp:        []u8,  // [2048/32 * 34] bytes for codec/text row reads
}

Qwen_Synth_Params :: struct {
	seed:            u64,
	max_frames:      int,
	temperature:     f32,
	top_k:           int,
	top_p:           f32,
	rep_penalty:     f32,
	sub_temperature: f32,
	sub_top_k:       int,
	use_gpu_cp_samp: bool, // true = sample c1..c15 on GPU inside single submit
}

Qwen_Synth_Stats :: struct {
	prompt_ctx_tokens:    int,
	prompt_trailing_len:  int,
	generated_frames:     int,
	stopped_on_eos:       bool,
	nan_inf_detected:     bool,
	prefill_ms:           f64,
	ttfa_ms:              f64,
	total_wall_ms:        f64,
	talker_gpu_ms_sum:    f64,
	code_pred_gpu_ms_sum: f64,
	vocoder_gpu_ms_sum:   f64,
	talker_wall_ms_sum:   f64,
	code_pred_wall_ms_sum: f64,
	vocoder_wall_ms_sum:  f64,
	host_sample_ms_sum:   f64,
}

Pcm_Chunk_Proc :: proc(ud: rawptr, pcm_s16: []i16, pcm_f32: []f32, codes_chunk: []i32, n_frames: int)

@(private = "file")
qwen_slab_upload :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, raw: []u8) -> (addr: u64, err: Audio_Error) {
	off := align_up(slab.used, 256)
	if off + u64(len(raw)) > slab.buf.size do return 0, .Vulkan_Alloc
	if err = vk_copy_to_device(ctx, slab.buf.handle, off, raw); err != .None do return 0, err
	slab.used = off + u64(len(raw))
	return slab.buf.addr + off, .None
}

@(private = "file")
qwen_upload_linear :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, name: string) -> (gt: Gpu_Tensor, err: Audio_Error) {
	idx, ok := g.tensor_map[name]
	if !ok do return {}, .Missing_Tensor
	td := &g.tensors[idx]
	if td.qtype != .Q8_0 && td.qtype != .F32 && td.qtype != .F16 do return {}, .Unsupported_Quant
	raw := make([]u8, int(td.n_bytes))
	defer delete(raw)
	if rerr := file_read_at_raw(r.handle, r.event, g.data_offset + td.offset, raw_data(raw), td.n_bytes); rerr != .None {
		return {}, rerr
	}
	addr, uerr := qwen_slab_upload(ctx, slab, raw)
	if uerr != .None do return {}, uerr
	return Gpu_Tensor{addr = addr, qtype = td.qtype, rows = u32(td.dims[1]), cols = u32(td.dims[0]), k_size = 1}, .None
}

@(private = "file")
qwen_upload_f32 :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, name: string) -> (addr: u64, err: Audio_Error) {
	idx, ok := g.tensor_map[name]
	if !ok do return 0, .Missing_Tensor
	td := &g.tensors[idx]
	if td.qtype != .F32 do return 0, .Unsupported_Quant
	raw := make([]u8, int(td.n_bytes))
	defer delete(raw)
	if rerr := file_read_at_raw(r.handle, r.event, g.data_offset + td.offset, raw_data(raw), td.n_bytes); rerr != .None {
		return 0, rerr
	}
	return qwen_slab_upload(ctx, slab, raw)
}

@(private = "file")
fmt_layer_name :: proc(buf: []u8, prefix: string, idx: int, suffix: string) -> string {
	pos := 0
	copy(buf[pos:], prefix); pos += len(prefix)
	tmp: [16]u8
	ti := 0
	v := idx
	if v == 0 { tmp[ti] = '0'; ti += 1 }
	for v > 0 { tmp[ti] = u8('0' + (v % 10)); ti += 1; v /= 10 }
	for j := ti - 1; j >= 0; j -= 1 { buf[pos] = tmp[j]; pos += 1 }
	copy(buf[pos:], suffix); pos += len(suffix)
	return string(buf[:pos])
}

@(private = "file")
upload_qwen_layer :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, prefix: string, idx: int, l: ^Qwen_Layer_Weights) -> Audio_Error {
	nb: [160]u8
	err: Audio_Error
	if l.attn_norm, err = qwen_upload_f32(ctx, slab, r, g, fmt_layer_name(nb[:], prefix, idx, ".attn_norm.weight")); err != .None do return err
	if l.q_norm, err    = qwen_upload_f32(ctx, slab, r, g, fmt_layer_name(nb[:], prefix, idx, ".attn_q_norm.weight")); err != .None do return err
	if l.k_norm, err    = qwen_upload_f32(ctx, slab, r, g, fmt_layer_name(nb[:], prefix, idx, ".attn_k_norm.weight")); err != .None do return err
	if l.ffn_norm, err  = qwen_upload_f32(ctx, slab, r, g, fmt_layer_name(nb[:], prefix, idx, ".ffn_norm.weight")); err != .None do return err
	if l.q_w, err       = qwen_upload_linear(ctx, slab, r, g, fmt_layer_name(nb[:], prefix, idx, ".attn_q.weight")); err != .None do return err
	if l.k_w, err       = qwen_upload_linear(ctx, slab, r, g, fmt_layer_name(nb[:], prefix, idx, ".attn_k.weight")); err != .None do return err
	if l.v_w, err       = qwen_upload_linear(ctx, slab, r, g, fmt_layer_name(nb[:], prefix, idx, ".attn_v.weight")); err != .None do return err
	if l.o_w, err       = qwen_upload_linear(ctx, slab, r, g, fmt_layer_name(nb[:], prefix, idx, ".attn_output.weight")); err != .None do return err
	if l.gate_w, err    = qwen_upload_linear(ctx, slab, r, g, fmt_layer_name(nb[:], prefix, idx, ".ffn_gate.weight")); err != .None do return err
	if l.up_w, err      = qwen_upload_linear(ctx, slab, r, g, fmt_layer_name(nb[:], prefix, idx, ".ffn_up.weight")); err != .None do return err
	if l.down_w, err    = qwen_upload_linear(ctx, slab, r, g, fmt_layer_name(nb[:], prefix, idx, ".ffn_down.weight")); err != .None do return err
	return .None
}

// Loads Qwen3-TTS 0.6B Talker + Code Predictor onto the shared Vk_Context (zero mmap).
// Skips spk_enc.* and keeps talker.text_embd.weight on disk via OVERLAPPED ReadFile.
qwen_tts_init :: proc(
	ctx: ^Vk_Context,
	base_pipes: Pipeline_Set,
	gguf_path: string,
	max_ctx: u32 = QWEN_MAX_CTX,
) -> (eng: ^Qwen_TTS_Engine, err: Audio_Error) {
	if max_ctx < 64 || max_ctx > QWEN_MAX_CTX do return nil, .Invalid_Arg

	eng = new(Qwen_TTS_Engine)
	eng.ctx = ctx
	eng.max_ctx = max_ctx
	defer if err != .None {
		qwen_tts_destroy(eng)
		eng = nil
	}

	if eng.tp, err = talker_pipelines_init(ctx, base_pipes); err != .None do return eng, err
	if eng.tok, err = qwen_tokenizer_load_gguf(gguf_path); err != .None do return eng, err

	g, gerr := gguf_probe_file(gguf_path)
	if gerr != .None do return eng, gerr
	defer gguf_info_destroy(&g)

	if eng.reader, err = file_reader_open(gguf_path, 256 * 1024); err != .None do return eng, err

	// Record file offsets for CPU row lookups (zero mmap, zero VRAM waste for text_embd)
	ti_text, tok_text := g.tensor_map["talker.text_embd.weight"]
	if !tok_text do return eng, .Missing_Tensor
	eng.text_embd_file_off = g.data_offset + g.tensors[ti_text].offset

	ti_cb0, tok_cb0 := g.tensor_map["talker.codec_embd.weight"]
	if !tok_cb0 do return eng, .Missing_Tensor
	eng.codec_embd_file_off[0] = g.data_offset + g.tensors[ti_cb0].offset

	nb_buf: [160]u8
	for k in 0 ..< QWEN_NUM_ACOUSTIC {
		nm := fmt_layer_name(nb_buf[:], "code_pred.codec_embd.", k, ".weight")
		ti, ok := g.tensor_map[nm]
		if !ok do return eng, .Missing_Tensor
		eng.codec_embd_file_off[1 + k] = g.data_offset + g.tensors[ti].offset
	}

	// Size single <= 1 GiB DEVICE_LOCAL slab for talker.* (minus text_embd) + code_pred.*
	total_bytes: u64 = 0
	for &t in g.tensors {
		if t.name == "talker.text_embd.weight" do continue
		is_talker := len(t.name) > 7 && t.name[:7] == "talker."
		is_cp := len(t.name) > 10 && t.name[:10] == "code_pred."
		if is_talker || is_cp {
			total_bytes += align_up(t.n_bytes, 256)
		}
	}
	if total_bytes == 0 do return eng, .Missing_Tensor
	slab_cap := align_up(total_bytes + 4 * 1024 * 1024, 4096)
	if slab_cap > MAX_SLAB_BYTES do return eng, .Vulkan_Alloc
	sb, serr := vk_buffer_create(ctx, slab_cap, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	if serr != .None do return eng, serr
	eng.w.slab = Vk_Slab{buf = sb, used = 0}

	// Upload Talker top-level + 28 layers
	if eng.w.text_proj_fc1_w, err   = qwen_upload_linear(ctx, &eng.w.slab, &eng.reader, &g, "talker.text_proj.fc1.weight"); err != .None do return eng, err
	if eng.w.text_proj_fc1_b, err   = qwen_upload_f32(ctx, &eng.w.slab, &eng.reader, &g, "talker.text_proj.fc1.bias"); err != .None do return eng, err
	if eng.w.text_proj_fc2_w, err   = qwen_upload_linear(ctx, &eng.w.slab, &eng.reader, &g, "talker.text_proj.fc2.weight"); err != .None do return eng, err
	if eng.w.text_proj_fc2_b, err   = qwen_upload_f32(ctx, &eng.w.slab, &eng.reader, &g, "talker.text_proj.fc2.bias"); err != .None do return eng, err
	if eng.w.talker_codec_embd, err = qwen_upload_linear(ctx, &eng.w.slab, &eng.reader, &g, "talker.codec_embd.weight"); err != .None do return eng, err
	if eng.w.talker_codec_head, err = qwen_upload_linear(ctx, &eng.w.slab, &eng.reader, &g, "talker.codec_head.weight"); err != .None do return eng, err
	if eng.w.talker_out_norm, err   = qwen_upload_f32(ctx, &eng.w.slab, &eng.reader, &g, "talker.output_norm.weight"); err != .None do return eng, err

	for li in 0 ..< QWEN_TALKER_LAYERS {
		if err = upload_qwen_layer(ctx, &eng.w.slab, &eng.reader, &g, "talker.blk.", li, &eng.w.talker_layers[li]); err != .None do return eng, err
	}

	// Upload Code Predictor top-level + 5 layers
	if eng.w.cp_out_norm, err = qwen_upload_f32(ctx, &eng.w.slab, &eng.reader, &g, "code_pred.output_norm.weight"); err != .None do return eng, err
	for k in 0 ..< QWEN_NUM_ACOUSTIC {
		if eng.w.cp_codec_embd[k], err = qwen_upload_linear(ctx, &eng.w.slab, &eng.reader, &g, fmt_layer_name(nb_buf[:], "code_pred.codec_embd.", k, ".weight")); err != .None do return eng, err
		if eng.w.cp_lm_head[k], err    = qwen_upload_linear(ctx, &eng.w.slab, &eng.reader, &g, fmt_layer_name(nb_buf[:], "code_pred.lm_head.", k, ".weight")); err != .None do return eng, err
	}
	for li in 0 ..< QWEN_CP_LAYERS {
		if err = upload_qwen_layer(ctx, &eng.w.slab, &eng.reader, &g, "code_pred.blk.", li, &eng.w.cp_layers[li]); err != .None do return eng, err
	}

	// Upload [16]u64 codebook pointer table for embed_q8_0
	cb_ptrs: [NUM_CODEBOOKS]u64
	cb_ptrs[0] = eng.w.talker_codec_embd.addr
	for k in 0 ..< QWEN_NUM_ACOUSTIC do cb_ptrs[1 + k] = eng.w.cp_codec_embd[k].addr
	if eng.w.cb_tables_addr, err = qwen_slab_upload(ctx, &eng.w.slab, mem.slice_to_bytes(cb_ptrs[:])); err != .None do return eng, err
	eng.w.uploaded_bytes = eng.w.slab.used

	alloc_sub :: proc(off: ^u64, bytes: u64) -> u64 {
		at := align_up(off^, 256)
		off^ = at + bytes
		return at
	}

	// KV cache buffer (Talker 28L x max_ctx + Code Predictor 5L x 16)
	kv_off: u64 = 0
	eng.t_kv_layer_stride = u64(max_ctx) * (QWEN_KV_HEADS * QWEN_HEAD_DIM) * 4
	tk_o := alloc_sub(&kv_off, eng.t_kv_layer_stride * QWEN_TALKER_LAYERS)
	tv_o := alloc_sub(&kv_off, eng.t_kv_layer_stride * QWEN_TALKER_LAYERS)
	eng.cp_kv_layer_stride = u64(16) * (QWEN_KV_HEADS * QWEN_HEAD_DIM) * 4
	ck_o := alloc_sub(&kv_off, eng.cp_kv_layer_stride * QWEN_CP_LAYERS)
	cv_o := alloc_sub(&kv_off, eng.cp_kv_layer_stride * QWEN_CP_LAYERS)

	if eng.kv_buf, err = vk_buffer_create(ctx, kv_off, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true); err != .None do return eng, err
	kvb := eng.kv_buf.addr
	eng.t_k_base  = kvb + tk_o
	eng.t_v_base  = kvb + tv_o
	eng.cp_k_base = kvb + ck_o
	eng.cp_v_base = kvb + cv_o
	_ = vk_fill_zero(ctx, eng.kv_buf.handle, 0, eng.kv_buf.size)

	// Activation scratch sized for max_ctx (shared cleanly between text_proj, Talker, and CP)
	mc := u64(max_ctx)
	a_off: u64 = 0
	ox     := alloc_sub(&a_off, mc * QWEN_TEXT_HIDDEN * 4) // 10 MiB (fits text_proj input [mc, 2048] & Talker x [mc, 1024])
	oxn    := alloc_sub(&a_off, mc * QWEN_TEXT_HIDDEN * 4) // 10 MiB (fits text_proj mid [mc, 2048] & Talker xn [mc, 1024])
	oq     := alloc_sub(&a_off, mc * (QWEN_HEADS * QWEN_HEAD_DIM) * 4)
	ok_    := alloc_sub(&a_off, mc * (QWEN_KV_HEADS * QWEN_HEAD_DIM) * 4)
	ov     := alloc_sub(&a_off, mc * (QWEN_KV_HEADS * QWEN_HEAD_DIM) * 4)
	oao    := alloc_sub(&a_off, mc * (QWEN_HEADS * QWEN_HEAD_DIM) * 4)
	ogate  := alloc_sub(&a_off, mc * QWEN_FFN * 4)
	oup    := alloc_sub(&a_off, mc * QWEN_FFN * 4)
	ogu    := alloc_sub(&a_off, mc * QWEN_FFN * 4)
	oq8    := alloc_sub(&a_off, mc * (QWEN_FFN / 32) * 36)
	ohlast := alloc_sub(&a_off, QWEN_HIDDEN * 4)
	oc0lg  := alloc_sub(&a_off, QWEN_TALKER_VOCAB * 4)
	ocplg  := alloc_sub(&a_off, QWEN_CP_VOCAB * 4)
	ocpin  := alloc_sub(&a_off, 2 * QWEN_HIDDEN * 4)
	ocodes := alloc_sub(&a_off, NUM_CODEBOOKS * 4)
	oovl   := alloc_sub(&a_off, QWEN_HIDDEN * 4)
	onext  := alloc_sub(&a_off, QWEN_HIDDEN * 4)

	if eng.act_buf, err = vk_buffer_create(ctx, a_off, {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true); err != .None do return eng, err
	ab := eng.act_buf.addr
	eng.buf_x            = ab + ox
	eng.buf_xn           = ab + oxn
	eng.buf_q            = ab + oq
	eng.buf_k            = ab + ok_
	eng.buf_v            = ab + ov
	eng.buf_ao           = ab + oao
	eng.buf_gate         = ab + ogate
	eng.buf_up           = ab + oup
	eng.buf_gu           = ab + ogu
	eng.buf_q8           = ab + oq8
	eng.buf_h_last       = ab + ohlast
	eng.buf_c0_logits    = ab + oc0lg
	eng.buf_cp_logits    = ab + ocplg
	eng.buf_cp_in        = ab + ocpin
	eng.buf_codes_dev    = ab + ocodes
	eng.buf_overlay_dev  = ab + oovl
	eng.buf_next_emb_dev = ab + onext

	// Pre-mapped host-visible I/O buffers
	map_host :: proc(ctx: ^Vk_Context, sz: u64, usage: vk.BufferUsageFlags) -> (b: Vk_Buffer, e: Audio_Error) {
		b, e = vk_buffer_create(ctx, sz, usage, {.HOST_VISIBLE, .HOST_COHERENT}, false)
		if e != .None do return {}, e
		mp: rawptr
		if vk.MapMemory(ctx.device, b.memory, 0, vk.DeviceSize(b.size), {}, &mp) != .SUCCESS {
			vk_buffer_destroy(ctx, &b)
			return {}, .Vulkan_Alloc
		}
		b.mapped = cast([^]u8)mp
		return b, .None
	}
	if eng.prompt_host, err    = map_host(ctx, mc * QWEN_TEXT_HIDDEN * 4, {.TRANSFER_SRC, .TRANSFER_DST}); err != .None do return eng, err
	if eng.c0_logits_host, err = map_host(ctx, QWEN_TALKER_VOCAB * 4, {.TRANSFER_DST}); err != .None do return eng, err
	if eng.codes_host, err     = map_host(ctx, NUM_CODEBOOKS * 4, {.TRANSFER_SRC, .TRANSFER_DST}); err != .None do return eng, err
	if eng.hidden_host, err    = map_host(ctx, QWEN_HIDDEN * 4, {.TRANSFER_DST}); err != .None do return eng, err
	if eng.cp_logits_host, err = map_host(ctx, QWEN_CP_VOCAB * 4, {.TRANSFER_DST}); err != .None do return eng, err

	// Preallocated CPU scratch (0 warm allocs per frame)
	sampler_state_init(&eng.sampler, QWEN_TALKER_VOCAB)
	eng.max_history = int(max_ctx)
	eng.history_buf = make([]i32, eng.max_history)
	eng.chunk_codes = make([]i32, MAX_CHUNK_FRAMES * NUM_CODEBOOKS)
	eng.chunk_pcm   = make([]i16, MAX_CHUNK_FRAMES * HOP_LENGTH)
	eng.chunk_f32   = make([]f32, MAX_CHUNK_FRAMES * HOP_LENGTH)
	eng.read_row_tmp = make([]u8, (QWEN_TEXT_HIDDEN / 32) * 34)
	return eng, .None
}

qwen_tts_destroy :: proc(eng: ^Qwen_TTS_Engine) {
	if eng == nil do return
	ctx := eng.ctx
	if ctx != nil && ctx.device != nil {
		_ = vk.DeviceWaitIdle(ctx.device)
		vk_buffer_destroy(ctx, &eng.cp_logits_host)
		vk_buffer_destroy(ctx, &eng.hidden_host)
		vk_buffer_destroy(ctx, &eng.codes_host)
		vk_buffer_destroy(ctx, &eng.c0_logits_host)
		vk_buffer_destroy(ctx, &eng.prompt_host)
		vk_buffer_destroy(ctx, &eng.act_buf)
		vk_buffer_destroy(ctx, &eng.kv_buf)
		vk_buffer_destroy(ctx, &eng.w.slab.buf)
		talker_pipelines_destroy(ctx, &eng.tp)
	}
	sampler_state_destroy(&eng.sampler)
	if len(eng.history_buf) > 0 do delete(eng.history_buf)
	if len(eng.chunk_codes) > 0 do delete(eng.chunk_codes)
	if len(eng.chunk_pcm) > 0 do delete(eng.chunk_pcm)
	if len(eng.chunk_f32) > 0 do delete(eng.chunk_f32)
	if len(eng.read_row_tmp) > 0 do delete(eng.read_row_tmp)
	file_reader_close(&eng.reader)
	qwen_tokenizer_destroy(&eng.tok)
	free(eng)
}

@(private = "file")
q_emit_linear_q8_0 :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, sg: u32, w: Gpu_Tensor, x_q8, bias_addr, out_addr: u64, t_frames: u32, add_out := false) {
	pc := PC_Linear{
		w_addr    = w.addr,
		x_addr    = x_q8,
		bias_addr = bias_addr,
		out_addr  = out_addr,
		cols      = w.cols,
		rows      = w.rows,
		t_frames  = t_frames,
		add_out   = add_out ? 1 : 0,
	}
	rpw := max(u32(128) / max(sg, 1), 1)
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Linear_Q8_0])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, t_frames, (w.rows + rpw - 1) / rpw, 1)
}

@(private = "file")
q_emit_rmsnorm_q8_1 :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, x_addr, w_addr, out_f32, out_q8: u64, n, num_vecs: u32, eps: f32) {
	pc := PC_RMSNorm_Q8_1{x_addr = x_addr, w_addr = w_addr, out_f32_addr = out_f32, out_q8_addr = out_q8, n = n, num_vecs = num_vecs, eps = eps}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.RMSNorm_Q8_1])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, num_vecs, 1, 1)
}

@(private = "file")
q_emit_rmsnorm :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, x_addr, w_addr, out_addr: u64, n, num_vecs: u32, eps: f32) {
	pc := PC_RMSNorm{x_addr = x_addr, w_addr = w_addr, out_addr = out_addr, n = n, num_vecs = num_vecs, eps = eps}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.RMSNorm])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, num_vecs, 1, 1)
}

@(private = "file")
q_emit_quant_q8_1 :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, x_addr, out_addr: u64, n: u32) {
	pc := PC_Quant_Q8_1{x_addr = x_addr, out_addr = out_addr, n = n}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Quant_Q8_1])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, ((n >> 5) + 3) / 4, 1, 1)
}

@(private = "file")
q_emit_silu :: #force_inline proc(cmd: vk.CommandBuffer, tp: ^Talker_Pipelines, x_addr, out_addr: u64, n: u32) {
	pc := PC_Silu{x_addr = x_addr, out_addr = out_addr, n = n}
	vk.CmdBindPipeline(cmd, .COMPUTE, tp.pipelines[.Silu])
	vk.CmdPushConstants(cmd, tp.base.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, (n + 255) / 256, 1, 1)
}

@(private = "file")
q_emit_embed :: #force_inline proc(cmd: vk.CommandBuffer, tp: ^Talker_Pipelines, tables_addr, ids_addr, overlay_addr, out_addr: u64, dim, n_tables: u32) {
	pc := PC_Embed_Q8_0{
		tables_addr  = tables_addr,
		ids_addr     = ids_addr,
		overlay_addr = overlay_addr,
		out_addr     = out_addr,
		dim          = dim,
		n_tables     = n_tables,
		id_stride    = 1,
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, tp.pipelines[.Embed_Q8_0])
	vk.CmdPushConstants(cmd, tp.base.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, (dim + 127) / 128, 1, 1)
}

@(private = "file")
q_emit_sample_gpu :: #force_inline proc(cmd: vk.CommandBuffer, tp: ^Talker_Pipelines, logits_addr, out_ids_addr: u64, out_slot, vocab: u32, temp: f32, top_k: u32, seed: u64, subseq: u32) {
	pc := PC_Sample_GPU{
		logits_addr  = logits_addr,
		out_ids_addr = out_ids_addr,
		out_slot     = out_slot,
		vocab        = vocab,
		temperature  = temp,
		top_k        = top_k,
		seed_lo      = u32(seed & 0xFFFF_FFFF),
		seed_hi      = u32(seed >> 32),
		subseq       = subseq,
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, tp.pipelines[.Sample_GPU])
	vk.CmdPushConstants(cmd, tp.base.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, 1, 1, 1)
}

@(private = "file")
q_emit_layer :: proc(
	cmd: vk.CommandBuffer,
	eng: ^Qwen_TTS_Engine,
	l: ^Qwen_Layer_Weights,
	k_ring, v_ring: u64,
	t_frames, pos0, ring_cap: u32,
) {
	ps := &eng.tp.base
	sg := eng.ctx.caps.subgroup_size
	q_dim := u32(QWEN_HEADS * QWEN_HEAD_DIM)

	// 1. Pre-attn RMSNorm -> Q8_1
	q_emit_rmsnorm_q8_1(cmd, ps, eng.buf_x, l.attn_norm, 0, eng.buf_q8, QWEN_HIDDEN, t_frames, QWEN_RMS_EPS)
	vk_barrier_compute(cmd)

	// 2. Q, K, V projections
	q_emit_linear_q8_0(cmd, ps, sg, l.q_w, eng.buf_q8, 0, eng.buf_q, t_frames)
	q_emit_linear_q8_0(cmd, ps, sg, l.k_w, eng.buf_q8, 0, eng.buf_k, t_frames)
	q_emit_linear_q8_0(cmd, ps, sg, l.v_w, eng.buf_q8, 0, eng.buf_v, t_frames)
	vk_barrier_compute(cmd)

	// 3. Per-head QK-Norm (RMS over head_dim=128)
	q_emit_rmsnorm(cmd, ps, eng.buf_q, l.q_norm, eng.buf_q, QWEN_HEAD_DIM, t_frames * QWEN_HEADS, QWEN_RMS_EPS)
	q_emit_rmsnorm(cmd, ps, eng.buf_k, l.k_norm, eng.buf_k, QWEN_HEAD_DIM, t_frames * QWEN_KV_HEADS, QWEN_RMS_EPS)
	vk_barrier_compute(cmd)

	// 4. 1D NeoX RoPE + KV cache write
	pc_rope := PC_RoPE_Ring{
		q_addr      = eng.buf_q,
		k_addr      = eng.buf_k,
		v_addr      = eng.buf_v,
		k_ring_addr = k_ring,
		v_ring_addr = v_ring,
		t_frames    = t_frames,
		n_heads     = QWEN_HEADS,
		n_kv_heads  = QWEN_KV_HEADS,
		head_dim    = QWEN_HEAD_DIM,
		pos0        = pos0,
		ring        = ring_cap,
		freq_base   = QWEN_ROPE_THETA,
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.RoPE_Ring])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_rope)), &pc_rope)
	vk.CmdDispatch(cmd, QWEN_HEADS + QWEN_KV_HEADS, t_frames, 1)
	vk_barrier_compute(cmd)

	// 5. Causal GQA attention (window == ring_cap -> full causal)
	pc_attn := PC_Sliding_Attn{
		q_addr      = eng.buf_q,
		k_ring_addr = k_ring,
		v_ring_addr = v_ring,
		out_addr    = eng.buf_ao,
		t_frames    = t_frames,
		n_heads     = QWEN_HEADS,
		n_kv_heads  = QWEN_KV_HEADS,
		head_dim    = QWEN_HEAD_DIM,
		pos0        = pos0,
		window      = ring_cap,
		ring        = ring_cap,
		scale       = 1.0 / math.sqrt(f32(QWEN_HEAD_DIM)),
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Sliding_Attn])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_attn)), &pc_attn)
	vk.CmdDispatch(cmd, QWEN_HEADS, t_frames, 1)
	vk_barrier_compute(cmd)

	// 6. Quantize attn_out -> O-proj + residual add into buf_x
	q_emit_quant_q8_1(cmd, ps, eng.buf_ao, eng.buf_q8, t_frames * q_dim)
	vk_barrier_compute(cmd)
	q_emit_linear_q8_0(cmd, ps, sg, l.o_w, eng.buf_q8, 0, eng.buf_x, t_frames, true)
	vk_barrier_compute(cmd)

	// 7. Post-attn RMSNorm -> Q8_1
	q_emit_rmsnorm_q8_1(cmd, ps, eng.buf_x, l.ffn_norm, 0, eng.buf_q8, QWEN_HIDDEN, t_frames, QWEN_RMS_EPS)
	vk_barrier_compute(cmd)

	// 8. Gate / Up -> SwiGLU -> Down + residual add into buf_x
	q_emit_linear_q8_0(cmd, ps, sg, l.gate_w, eng.buf_q8, 0, eng.buf_gate, t_frames)
	q_emit_linear_q8_0(cmd, ps, sg, l.up_w, eng.buf_q8, 0, eng.buf_up, t_frames)
	vk_barrier_compute(cmd)

	pc_sw := PC_SwiGLU{gate_addr = eng.buf_gate, up_addr = eng.buf_up, out_addr = eng.buf_gu, n = t_frames * QWEN_FFN}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.SwiGLU])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_sw)), &pc_sw)
	vk.CmdDispatch(cmd, (t_frames * QWEN_FFN + 255) / 256, 1, 1)
	vk_barrier_compute(cmd)

	q_emit_quant_q8_1(cmd, ps, eng.buf_gu, eng.buf_q8, t_frames * QWEN_FFN)
	vk_barrier_compute(cmd)
	q_emit_linear_q8_0(cmd, ps, sg, l.down_w, eng.buf_q8, 0, eng.buf_x, t_frames, true)
	vk_barrier_compute(cmd)
}

@(private = "file")
read_ts_ms :: proc(ctx: ^Vk_Context, s0, s1: u32) -> f64 {
	if ctx.query_pool == 0 || s1 >= ctx.query_cap do return 0
	vals: [2]u64
	if vk.GetQueryPoolResults(ctx.device, ctx.query_pool, s0, 2, size_of(vals), &vals[0], 8, {.WAIT, ._64}) != .SUCCESS {
		return 0
	}
	if vals[1] < vals[0] do return 0
	return f64(vals[1] - vals[0]) * f64(ctx.caps.timestamp_period_ns) * 1e-6
}

// GPU 2-layer text projection MLP: text_ids -> OVERLAPPED ReadFile Q8_0 rows -> fc1 -> SiLU -> fc2.
qwen_tts_text_proj_gpu :: proc(eng: ^Qwen_TTS_Engine, text_ids: []i32, out_f32: []f32) -> Audio_Error {
	n := len(text_ids)
	if n == 0 do return .None
	if n > int(eng.max_ctx) || len(out_f32) < n * QWEN_HIDDEN do return .Invalid_Arg

	host_in := (cast([^]f32)eng.prompt_host.mapped)[:n * QWEN_TEXT_HIDDEN]
	if err := gguf_read_q8_0_rows_f32(&eng.reader, eng.text_embd_file_off, QWEN_TEXT_HIDDEN, QWEN_TEXT_VOCAB, text_ids, host_in); err != .None {
		return err
	}
	return qwen_tts_text_proj_f32_gpu(eng, host_in, out_f32, n)
}

// GPU 2-layer text projection MLP from already-dequantized [n, 2048] f32 inputs (used by BA2-G3 parity test).
qwen_tts_text_proj_f32_gpu :: proc(eng: ^Qwen_TTS_Engine, in_2048: []f32, out_1024: []f32, n: int) -> Audio_Error {
	if n <= 0 || n > int(eng.max_ctx) || len(in_2048) < n * QWEN_TEXT_HIDDEN || len(out_1024) < n * QWEN_HIDDEN {
		return .Invalid_Arg
	}
	ctx := eng.ctx
	ps := &eng.tp.base
	sg := ctx.caps.subgroup_size
	in_bytes := u64(n) * QWEN_TEXT_HIDDEN * 4
	out_bytes := u64(n) * QWEN_HIDDEN * 4
	if raw_data(in_2048) != cast([^]f32)eng.prompt_host.mapped {
		runtime.mem_copy(eng.prompt_host.mapped, raw_data(in_2048), int(in_bytes))
	}

	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(ctx.cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit

	reg_in := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(eng.buf_x - eng.act_buf.addr), size = vk.DeviceSize(in_bytes)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.prompt_host.handle, eng.act_buf.handle, 1, &reg_in)
	vk_barrier_compute(ctx.cmd_buf)

	q_emit_quant_q8_1(ctx.cmd_buf, ps, eng.buf_x, eng.buf_q8, u32(n) * QWEN_TEXT_HIDDEN)
	vk_barrier_compute(ctx.cmd_buf)
	q_emit_linear_q8_0(ctx.cmd_buf, ps, sg, eng.w.text_proj_fc1_w, eng.buf_q8, eng.w.text_proj_fc1_b, eng.buf_xn, u32(n))
	vk_barrier_compute(ctx.cmd_buf)
	q_emit_silu(ctx.cmd_buf, &eng.tp, eng.buf_xn, eng.buf_xn, u32(n) * QWEN_TEXT_HIDDEN)
	vk_barrier_compute(ctx.cmd_buf)
	q_emit_quant_q8_1(ctx.cmd_buf, ps, eng.buf_xn, eng.buf_q8, u32(n) * QWEN_TEXT_HIDDEN)
	vk_barrier_compute(ctx.cmd_buf)
	q_emit_linear_q8_0(ctx.cmd_buf, ps, sg, eng.w.text_proj_fc2_w, eng.buf_q8, eng.w.text_proj_fc2_b, eng.buf_x, u32(n))
	vk_barrier_compute(ctx.cmd_buf)

	reg_out := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_x - eng.act_buf.addr), dstOffset = 0, size = vk.DeviceSize(out_bytes)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.prompt_host.handle, 1, &reg_out)
	if vk.EndCommandBuffer(ctx.cmd_buf) != .SUCCESS do return .Vulkan_Submit
	if err := vk_submit_and_wait(ctx, ctx.cmd_buf); err != .None do return err

	runtime.mem_copy(raw_data(out_1024), eng.prompt_host.mapped, int(out_bytes))
	return .None
}

// Single-layer Talker or Code Predictor GPU execution helper (used directly by BA2-G3 parity test).
qwen_tts_run_single_layer_gpu :: proc(
	eng: ^Qwen_TTS_Engine,
	is_code_pred: bool,
	layer_idx: int,
	x_io: []f32,
	t_frames, pos0: int,
	reset_kv := true,
) -> Audio_Error {
	if t_frames <= 0 || t_frames > int(eng.max_ctx) || len(x_io) < t_frames * QWEN_HIDDEN do return .Invalid_Arg
	if reset_kv do _ = vk_fill_zero(eng.ctx, eng.kv_buf.handle, 0, eng.kv_buf.size)
	ctx := eng.ctx
	n_bytes := u64(t_frames) * QWEN_HIDDEN * 4
	runtime.mem_copy(eng.prompt_host.mapped, raw_data(x_io), int(n_bytes))

	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(ctx.cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
	reg_in := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(eng.buf_x - eng.act_buf.addr), size = vk.DeviceSize(n_bytes)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.prompt_host.handle, eng.act_buf.handle, 1, &reg_in)
	vk_barrier_compute(ctx.cmd_buf)

	if is_code_pred {
		l := &eng.w.cp_layers[layer_idx]
		kr := eng.cp_k_base + u64(layer_idx) * eng.cp_kv_layer_stride
		vr := eng.cp_v_base + u64(layer_idx) * eng.cp_kv_layer_stride
		q_emit_layer(ctx.cmd_buf, eng, l, kr, vr, u32(t_frames), u32(pos0), 16)
	} else {
		l := &eng.w.talker_layers[layer_idx]
		kr := eng.t_k_base + u64(layer_idx) * eng.t_kv_layer_stride
		vr := eng.t_v_base + u64(layer_idx) * eng.t_kv_layer_stride
		q_emit_layer(ctx.cmd_buf, eng, l, kr, vr, u32(t_frames), u32(pos0), eng.max_ctx)
	}

	reg_out := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_x - eng.act_buf.addr), dstOffset = 0, size = vk.DeviceSize(n_bytes)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.prompt_host.handle, 1, &reg_out)
	if vk.EndCommandBuffer(ctx.cmd_buf) != .SUCCESS do return .Vulkan_Submit
	if err := vk_submit_and_wait(ctx, ctx.cmd_buf); err != .None do return err
	runtime.mem_copy(raw_data(x_io), eng.prompt_host.mapped, int(n_bytes))
	return .None
}

// Reads one codebook embedding row from disk via OVERLAPPED ReadFile (for prompt build).
qwen_tts_read_codec_emb_cpu :: proc(eng: ^Qwen_TTS_Engine, table_idx: int, id: i32, out_f32: []f32) -> Audio_Error {
	if table_idx < 0 || table_idx >= NUM_CODEBOOKS || len(out_f32) < QWEN_HIDDEN do return .Invalid_Arg
	vocab := table_idx == 0 ? QWEN_TALKER_VOCAB : QWEN_CP_VOCAB
	if id < 0 || int(id) >= vocab do return .Invalid_Arg
	nb := QWEN_HIDDEN / 32
	row_bytes := u64(nb) * 34
	if err := file_read_at_raw(eng.reader.handle, eng.reader.event, eng.codec_embd_file_off[table_idx] + u64(id) * row_bytes, raw_data(eng.read_row_tmp), row_bytes); err != .None {
		return err
	}
	for b in 0 ..< nb {
		boff := b * 34
		d := f16_to_f32(load_u16_le(eng.read_row_tmp, boff))
		for j in 0 ..< 32 {
			out_f32[b * 32 + j] = d * f32(i8(eng.read_row_tmp[boff + 2 + j]))
		}
	}
	return .None
}

@(private = "file")
prompt_proj_cb :: proc(ud: rawptr, text_ids: []i32, out_f32: []f32) -> Audio_Error {
	return qwen_tts_text_proj_gpu((^Qwen_TTS_Engine)(ud), text_ids, out_f32)
}

@(private = "file")
prompt_codec_cb :: proc(ud: rawptr, table_idx: int, id: i32, out_f32: []f32) -> Audio_Error {
	return qwen_tts_read_codec_emb_cpu((^Qwen_TTS_Engine)(ud), table_idx, id, out_f32)
}

qwen_tts_build_prompt :: proc(eng: ^Qwen_TTS_Engine, target_text: string, voice: ^Voice_Asset) -> (Qwen_ICL_Prompt, Audio_Error) {
	return qwen_build_icl_prompt(&eng.tok, target_text, voice, eng, prompt_proj_cb, prompt_codec_cb, int(eng.max_ctx))
}

// Prefill Talker with [t_ctx, 1024] input_embed -> writes buf_h_last & copies c0 logits to c0_logits_host.
qwen_tts_talker_prefill :: proc(eng: ^Qwen_TTS_Engine, input_embed: []f32, t_ctx: int, gpu_ms_out: ^f64 = nil) -> Audio_Error {
	if t_ctx <= 0 || t_ctx > int(eng.max_ctx) || len(input_embed) < t_ctx * QWEN_HIDDEN do return .Invalid_Arg
	ctx := eng.ctx
	ps := &eng.tp.base
	sg := ctx.caps.subgroup_size
	eng.talker_pos = 0
	in_bytes := u64(t_ctx) * QWEN_HIDDEN * 4
	runtime.mem_copy(eng.prompt_host.mapped, raw_data(input_embed), int(in_bytes))

	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(ctx.cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
	if ctx.query_pool != 0 {
		vk.CmdResetQueryPool(ctx.cmd_buf, ctx.query_pool, 0, 2)
		vk.CmdWriteTimestamp(ctx.cmd_buf, {.BOTTOM_OF_PIPE}, ctx.query_pool, 0)
	}

	reg_in := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(eng.buf_x - eng.act_buf.addr), size = vk.DeviceSize(in_bytes)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.prompt_host.handle, eng.act_buf.handle, 1, &reg_in)
	vk_barrier_compute(ctx.cmd_buf)

	for li in 0 ..< QWEN_TALKER_LAYERS {
		kr := eng.t_k_base + u64(li) * eng.t_kv_layer_stride
		vr := eng.t_v_base + u64(li) * eng.t_kv_layer_stride
		q_emit_layer(ctx.cmd_buf, eng, &eng.w.talker_layers[li], kr, vr, u32(t_ctx), 0, eng.max_ctx)
	}

	// Final RMSNorm on last token only -> buf_h_last + Q8_1 -> codec_head -> buf_c0_logits
	last_x := eng.buf_x + u64(t_ctx - 1) * QWEN_HIDDEN * 4
	q_emit_rmsnorm_q8_1(ctx.cmd_buf, ps, last_x, eng.w.talker_out_norm, eng.buf_h_last, eng.buf_q8, QWEN_HIDDEN, 1, QWEN_RMS_EPS)
	vk_barrier_compute(ctx.cmd_buf)
	q_emit_linear_q8_0(ctx.cmd_buf, ps, sg, eng.w.talker_codec_head, eng.buf_q8, 0, eng.buf_c0_logits, 1)
	vk_barrier_compute(ctx.cmd_buf)

	reg_lg := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_c0_logits - eng.act_buf.addr), dstOffset = 0, size = vk.DeviceSize(QWEN_TALKER_VOCAB * 4)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.c0_logits_host.handle, 1, &reg_lg)
	if ctx.query_pool != 0 {
		vk.CmdWriteTimestamp(ctx.cmd_buf, {.BOTTOM_OF_PIPE}, ctx.query_pool, 1)
	}
	if vk.EndCommandBuffer(ctx.cmd_buf) != .SUCCESS do return .Vulkan_Submit
	if err := vk_submit_and_wait(ctx, ctx.cmd_buf); err != .None do return err
	eng.talker_pos = u32(t_ctx)
	if gpu_ms_out != nil do gpu_ms_out^ = read_ts_ms(ctx, 0, 1)
	return .None
}

// Single-submit 5L Code Predictor over all 15 acoustic codebooks (c1..c15).
// Input: c0 already chosen; buf_h_last resident on device.
// Output: out_codes_16 = [c0, c1, ..., c15]. Zero host heap allocations!
qwen_tts_code_pred_step :: proc(
	eng: ^Qwen_TTS_Engine,
	c0: i32,
	seed: u64,
	subseq_base: u32,
	sub_temp: f32,
	sub_top_k: int,
	out_codes_16: []i32,
	gpu_ms_out: ^f64 = nil,
	capture_first_logits: []f32 = nil,
) -> Audio_Error {
	if len(out_codes_16) < NUM_CODEBOOKS do return .Invalid_Arg
	ctx := eng.ctx
	ps := &eng.tp.base
	sg := ctx.caps.subgroup_size
	(cast([^]i32)eng.codes_host.mapped)[0] = c0

	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(ctx.cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
	if ctx.query_pool != 0 {
		vk.CmdResetQueryPool(ctx.cmd_buf, ctx.query_pool, 4, 2)
		vk.CmdWriteTimestamp(ctx.cmd_buf, {.BOTTOM_OF_PIPE}, ctx.query_pool, 4)
	}

	// Copy c0 -> buf_codes_dev[0]
	reg_c0 := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(eng.buf_codes_dev - eng.act_buf.addr), size = 4}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.codes_host.handle, eng.act_buf.handle, 1, &reg_c0)
	// Copy resident Talker h_last -> buf_x[0..1024)
	reg_h := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_h_last - eng.act_buf.addr), dstOffset = vk.DeviceSize(eng.buf_x - eng.act_buf.addr), size = vk.DeviceSize(QWEN_HIDDEN * 4)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.act_buf.handle, 1, &reg_h)
	vk_barrier_compute(ctx.cmd_buf)

	// Pass g = 0: T=2 prefill [h_last, talker.codec_embd[c0]] -> lm_head[0] -> c1
	q_emit_embed(ctx.cmd_buf, &eng.tp, eng.w.cb_tables_addr, eng.buf_codes_dev, 0, eng.buf_x + QWEN_HIDDEN * 4, QWEN_HIDDEN, 1)
	vk_barrier_compute(ctx.cmd_buf)
	for li in 0 ..< QWEN_CP_LAYERS {
		kr := eng.cp_k_base + u64(li) * eng.cp_kv_layer_stride
		vr := eng.cp_v_base + u64(li) * eng.cp_kv_layer_stride
		q_emit_layer(ctx.cmd_buf, eng, &eng.w.cp_layers[li], kr, vr, 2, 0, 16)
	}
	q_emit_rmsnorm_q8_1(ctx.cmd_buf, ps, eng.buf_x + QWEN_HIDDEN * 4, eng.w.cp_out_norm, 0, eng.buf_q8, QWEN_HIDDEN, 1, QWEN_RMS_EPS)
	vk_barrier_compute(ctx.cmd_buf)
	q_emit_linear_q8_0(ctx.cmd_buf, ps, sg, eng.w.cp_lm_head[0], eng.buf_q8, 0, eng.buf_cp_logits, 1)
	vk_barrier_compute(ctx.cmd_buf)
	if len(capture_first_logits) >= QWEN_CP_VOCAB {
		reg_dbg := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_cp_logits - eng.act_buf.addr), dstOffset = 0, size = vk.DeviceSize(QWEN_CP_VOCAB * 4)}
		vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.cp_logits_host.handle, 1, &reg_dbg)
	}
	q_emit_sample_gpu(ctx.cmd_buf, &eng.tp, eng.buf_cp_logits, eng.buf_codes_dev, 1, QWEN_CP_VOCAB, sub_temp, u32(max(sub_top_k, 0)), seed, subseq_base + 1)
	vk_barrier_compute(ctx.cmd_buf)

	// Passes g = 1..14: T=1 decode at pos = g + 1 -> lm_head[g] -> c_{g+1}
	for g in 1 ..< QWEN_NUM_ACOUSTIC {
		q_emit_embed(ctx.cmd_buf, &eng.tp, eng.w.cb_tables_addr + u64(g) * 8, eng.buf_codes_dev + u64(g) * 4, 0, eng.buf_x, QWEN_HIDDEN, 1)
		vk_barrier_compute(ctx.cmd_buf)
		for li in 0 ..< QWEN_CP_LAYERS {
			kr := eng.cp_k_base + u64(li) * eng.cp_kv_layer_stride
			vr := eng.cp_v_base + u64(li) * eng.cp_kv_layer_stride
			q_emit_layer(ctx.cmd_buf, eng, &eng.w.cp_layers[li], kr, vr, 1, u32(g + 1), 16)
		}
		q_emit_rmsnorm_q8_1(ctx.cmd_buf, ps, eng.buf_x, eng.w.cp_out_norm, 0, eng.buf_q8, QWEN_HIDDEN, 1, QWEN_RMS_EPS)
		vk_barrier_compute(ctx.cmd_buf)
		q_emit_linear_q8_0(ctx.cmd_buf, ps, sg, eng.w.cp_lm_head[g], eng.buf_q8, 0, eng.buf_cp_logits, 1)
		vk_barrier_compute(ctx.cmd_buf)
		q_emit_sample_gpu(ctx.cmd_buf, &eng.tp, eng.buf_cp_logits, eng.buf_codes_dev, u32(g + 1), QWEN_CP_VOCAB, sub_temp, u32(max(sub_top_k, 0)), seed, subseq_base + u32(g + 1))
		vk_barrier_compute(ctx.cmd_buf)
	}

	reg_out := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_codes_dev - eng.act_buf.addr), dstOffset = 0, size = vk.DeviceSize(NUM_CODEBOOKS * 4)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.codes_host.handle, 1, &reg_out)
	if ctx.query_pool != 0 {
		vk.CmdWriteTimestamp(ctx.cmd_buf, {.BOTTOM_OF_PIPE}, ctx.query_pool, 5)
	}
	if vk.EndCommandBuffer(ctx.cmd_buf) != .SUCCESS do return .Vulkan_Submit
	if err := vk_submit_and_wait(ctx, ctx.cmd_buf); err != .None do return err

	src := (cast([^]i32)eng.codes_host.mapped)[:NUM_CODEBOOKS]
	copy(out_codes_16[:NUM_CODEBOOKS], src)
	if len(capture_first_logits) >= QWEN_CP_VOCAB {
		runtime.mem_copy(raw_data(capture_first_logits), eng.cp_logits_host.mapped, QWEN_CP_VOCAB * 4)
	}
	if gpu_ms_out != nil do gpu_ms_out^ = read_ts_ms(ctx, 4, 5)
	return .None
}

// Single-submit Talker T=1 decode: sum 16 codebook embeddings (resident in buf_codes_dev) + overlay -> 28L -> h_last + c0 logits.
// Zero host heap allocations!
qwen_tts_talker_decode_step :: proc(eng: ^Qwen_TTS_Engine, overlay_1024: []f32, gpu_ms_out: ^f64 = nil) -> Audio_Error {
	if eng.talker_pos >= eng.max_ctx || len(overlay_1024) < QWEN_HIDDEN do return .Invalid_Arg
	ctx := eng.ctx
	ps := &eng.tp.base
	sg := ctx.caps.subgroup_size
	runtime.mem_copy(eng.prompt_host.mapped, raw_data(overlay_1024), QWEN_HIDDEN * 4)

	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(ctx.cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
	if ctx.query_pool != 0 {
		vk.CmdResetQueryPool(ctx.cmd_buf, ctx.query_pool, 2, 2)
		vk.CmdWriteTimestamp(ctx.cmd_buf, {.BOTTOM_OF_PIPE}, ctx.query_pool, 2)
	}

	reg_ov := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(eng.buf_overlay_dev - eng.act_buf.addr), size = vk.DeviceSize(QWEN_HIDDEN * 4)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.prompt_host.handle, eng.act_buf.handle, 1, &reg_ov)
	vk_barrier_compute(ctx.cmd_buf)

	q_emit_embed(ctx.cmd_buf, &eng.tp, eng.w.cb_tables_addr, eng.buf_codes_dev, eng.buf_overlay_dev, eng.buf_x, QWEN_HIDDEN, NUM_CODEBOOKS)
	vk_barrier_compute(ctx.cmd_buf)

	for li in 0 ..< QWEN_TALKER_LAYERS {
		kr := eng.t_k_base + u64(li) * eng.t_kv_layer_stride
		vr := eng.t_v_base + u64(li) * eng.t_kv_layer_stride
		q_emit_layer(ctx.cmd_buf, eng, &eng.w.talker_layers[li], kr, vr, 1, eng.talker_pos, eng.max_ctx)
	}

	q_emit_rmsnorm_q8_1(ctx.cmd_buf, ps, eng.buf_x, eng.w.talker_out_norm, eng.buf_h_last, eng.buf_q8, QWEN_HIDDEN, 1, QWEN_RMS_EPS)
	vk_barrier_compute(ctx.cmd_buf)
	q_emit_linear_q8_0(ctx.cmd_buf, ps, sg, eng.w.talker_codec_head, eng.buf_q8, 0, eng.buf_c0_logits, 1)
	vk_barrier_compute(ctx.cmd_buf)

	reg_lg := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_c0_logits - eng.act_buf.addr), dstOffset = 0, size = vk.DeviceSize(QWEN_TALKER_VOCAB * 4)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.c0_logits_host.handle, 1, &reg_lg)
	if ctx.query_pool != 0 {
		vk.CmdWriteTimestamp(ctx.cmd_buf, {.BOTTOM_OF_PIPE}, ctx.query_pool, 3)
	}
	if vk.EndCommandBuffer(ctx.cmd_buf) != .SUCCESS do return .Vulkan_Submit
	if err := vk_submit_and_wait(ctx, ctx.cmd_buf); err != .None do return err
	eng.talker_pos += 1
	if gpu_ms_out != nil do gpu_ms_out^ = read_ts_ms(ctx, 2, 3)
	return .None
}

@(private = "file")
has_non_finite_f32 :: proc "contextless" (s: []f32) -> bool {
	for v in s {
		if math.is_nan(v) || math.is_inf(v) do return true
	}
	return false
}

// Complete end-to-end streaming synthesis: prebuilt ICL prompt -> Talker + Code Predictor -> 4-frame Vulkan 12Hz vocoder!
// Zero host heap allocations inside the generation & streaming loop.
qwen_tts_synthesize_streamed :: proc(
	eng: ^Qwen_TTS_Engine,
	voc: ^Vocoder_Engine,
	prompt: ^Qwen_ICL_Prompt,
	params: Qwen_Synth_Params,
	on_chunk: Pcm_Chunk_Proc,
	cb_ud: rawptr,
	stats: ^Qwen_Synth_Stats = nil,
) -> Audio_Error {
	if prompt == nil || voc == nil || eng == nil do return .Invalid_Arg
	if prompt.t_ctx <= 0 || prompt.t_ctx >= int(eng.max_ctx) do return .Invalid_Arg
	if err := vocoder_reset_state(voc); err != .None do return err

	st: Qwen_Synth_Stats
	st.prompt_ctx_tokens = prompt.t_ctx
	st.prompt_trailing_len = prompt.t_trailing
	t_total := time.tick_now()

	max_f := params.max_frames
	if max_f <= 0 do max_f = 250
	avail := int(eng.max_ctx) - prompt.t_ctx
	if max_f > avail do max_f = avail
	if max_f > eng.max_history do max_f = eng.max_history

	t_pf := time.tick_now()
	pf_gpu := f64(0)
	if err := qwen_tts_talker_prefill(eng, prompt.input_embed, prompt.t_ctx, &pf_gpu); err != .None do return err
	st.prefill_ms = time.duration_milliseconds(time.tick_since(t_pf))
	st.talker_gpu_ms_sum += pf_gpu

	hist_len := 0
	chunk_fill := 0
	ttfa_recorded := false
	eos_id := eng.tok.specials.codec_eos_id

	for step in 0 ..< max_f {
		c0_logits := (cast([^]f32)eng.c0_logits_host.mapped)[:QWEN_TALKER_VOCAB]
		if has_non_finite_f32(c0_logits) {
			st.nan_inf_detected = true
			if stats != nil do stats^ = st
			return .Vulkan_Submit
		}

		t_hs := time.tick_now()
		c0 := sampler_sample_top_k_p(
			&eng.sampler,
			c0_logits,
			true,
			int(eos_id),
			params.temperature,
			params.top_k,
			params.top_p,
			params.rep_penalty,
			eng.history_buf[:hist_len],
			params.seed,
			u32(step * NUM_CODEBOOKS),
		)
		st.host_sample_ms_sum += time.duration_milliseconds(time.tick_since(t_hs))
		if c0 < 0 do return .Invalid_Arg
		if c0 == eos_id {
			st.stopped_on_eos = true
			break
		}

		// Code Predictor 5L x 15 acoustic steps (1 GPU submit)
		t_cp := time.tick_now()
		cp_gpu := f64(0)
		dst_codes := eng.chunk_codes[chunk_fill * NUM_CODEBOOKS : (chunk_fill + 1) * NUM_CODEBOOKS]
		sub_t := params.temperature <= 0 ? f32(0) : params.sub_temperature
		if err := qwen_tts_code_pred_step(eng, c0, params.seed, u32(step * NUM_CODEBOOKS), sub_t, params.sub_top_k, dst_codes, &cp_gpu); err != .None {
			return err
		}
		st.code_pred_wall_ms_sum += time.duration_milliseconds(time.tick_since(t_cp))
		st.code_pred_gpu_ms_sum += cp_gpu

		eng.history_buf[hist_len] = c0
		hist_len += 1
		st.generated_frames += 1
		chunk_fill += 1

		// Flush every 4 frames (320 ms) directly through a001's stateful Vulkan 12Hz vocoder!
		if chunk_fill == MAX_CHUNK_FRAMES {
			t_v := time.tick_now()
			cprof: Chunk_Profile
			if err := vocoder_decode_chunk(voc, eng.chunk_codes, MAX_CHUNK_FRAMES, eng.chunk_pcm, eng.chunk_f32, &cprof); err != .None do return err
			st.vocoder_wall_ms_sum += time.duration_milliseconds(time.tick_since(t_v))
			st.vocoder_gpu_ms_sum += cprof.total_gpu_ms
			if !ttfa_recorded {
				st.ttfa_ms = time.duration_milliseconds(time.tick_since(t_total))
				ttfa_recorded = true
			}
			if on_chunk != nil {
				on_chunk(cb_ud, eng.chunk_pcm, eng.chunk_f32, eng.chunk_codes, MAX_CHUNK_FRAMES)
			}
			chunk_fill = 0
		}

		// Prepare next Talker step if more frames are allowed
		if step + 1 < max_f {
			overlay := prompt.tts_pad_embed
			if step < prompt.t_trailing {
				overlay = prompt.trailing_text_hidden[step * QWEN_HIDDEN : (step + 1) * QWEN_HIDDEN]
			}
			t_tk := time.tick_now()
			tk_gpu := f64(0)
			if err := qwen_tts_talker_decode_step(eng, overlay, &tk_gpu); err != .None do return err
			st.talker_wall_ms_sum += time.duration_milliseconds(time.tick_since(t_tk))
			st.talker_gpu_ms_sum += tk_gpu
		}
	}

	// Flush tail (< 4 frames) on EOS or cap
	if chunk_fill > 0 {
		t_v := time.tick_now()
		cprof: Chunk_Profile
		ns := chunk_fill * HOP_LENGTH
		if err := vocoder_decode_chunk(voc, eng.chunk_codes[:chunk_fill * NUM_CODEBOOKS], chunk_fill, eng.chunk_pcm[:ns], eng.chunk_f32[:ns], &cprof); err != .None do return err
		st.vocoder_wall_ms_sum += time.duration_milliseconds(time.tick_since(t_v))
		st.vocoder_gpu_ms_sum += cprof.total_gpu_ms
		if !ttfa_recorded {
			st.ttfa_ms = time.duration_milliseconds(time.tick_since(t_total))
			ttfa_recorded = true
		}
		if on_chunk != nil {
			on_chunk(cb_ud, eng.chunk_pcm[:ns], eng.chunk_f32[:ns], eng.chunk_codes[:chunk_fill * NUM_CODEBOOKS], chunk_fill)
		}
	}

	st.total_wall_ms = time.duration_milliseconds(time.tick_since(t_total))
	if stats != nil do stats^ = st
	return .None
}
