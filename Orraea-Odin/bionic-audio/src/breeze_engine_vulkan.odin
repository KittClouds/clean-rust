package bionic_audio

import "base:runtime"
import "core:math"
import "core:mem"
import "core:strings"
import "core:time"
import vk "vendor:vulkan"

// Native pure-Odin zero-mmap raw-Vulkan 1.3 Bionic Breeze 2 engine:
//   - T5Gemma2 26L bidirectional text encoder (te.token_embd streamed per-row via OVERLAPPED ReadFile)
//   - Breeze 2 Backbone 28L (2048/6144, 16/8, hd=128, QK-Norm, SwiGLU)
//   - Breeze 2 Depth Decoder 12L x 15 (1024/8192, 8/2, hd=128, Llama3 RoPE, F32 lm_heads)
//   - Optional Classifier-Free Guidance (cfg_scale > 1.0) with fused GPU CFG depth sampling
//   - Streams every 4 frames directly into breeze_vocoder_init()'s shared 12Hz Vocoder_Engine!

Breeze_TE_Layer :: struct {
	attn_norm:      u64,
	post_attn_norm: u64,
	ffn_norm:       u64,
	post_ffn_norm:  u64,
	q_norm:         u64,
	k_norm:         u64,
	q_w:            Gpu_Tensor,
	k_w:            Gpu_Tensor,
	v_w:            Gpu_Tensor,
	o_w:            Gpu_Tensor,
	gate_w:         Gpu_Tensor,
	up_w:           Gpu_Tensor,
	down_w:         Gpu_Tensor,
}

Breeze_Layer :: struct {
	attn_norm: u64,
	q_norm:    u64, // 0 on depth decoder
	k_norm:    u64, // 0 on depth decoder
	ffn_norm:  u64,
	q_w:       Gpu_Tensor,
	k_w:       Gpu_Tensor,
	v_w:       Gpu_Tensor,
	o_w:       Gpu_Tensor,
	gate_w:    Gpu_Tensor,
	up_w:      Gpu_Tensor,
	down_w:    Gpu_Tensor,
}

Breeze_Weights :: struct {
	te_out_norm:    u64,
	te_proj_w:      Gpu_Tensor,
	te_layers:      [BREEZE_TE_LAYERS]Breeze_TE_Layer,

	audio_embd_w:   Gpu_Tensor,
	bb_out_norm:    u64,
	bb_lm_head_w:   Gpu_Tensor,
	bb_layers:      [BREEZE_BB_LAYERS]Breeze_Layer,

	dd_in_proj_w:   Gpu_Tensor,
	dd_out_norm:    u64,
	dd_heads_addr:  u64, // F32 [15, 2051, 1024]
	dd_layers:      [BREEZE_DD_LAYERS]Breeze_Layer,

	cb_tables_addr: u64, // [16]u64 offsets into audio_embd_w
	dd_ff_addr:     u64, // [64]f32 Llama3 freq_factors

	te_slab:        Vk_Slab,
	bb_slab_0:      Vk_Slab,
	bb_slab_1:      Vk_Slab,
	dd_slab:        Vk_Slab,
	uploaded_bytes: u64,
}

Breeze_Engine :: struct {
	ctx:                 ^Vk_Context,
	bp:                  Breeze_Pipelines,
	w:                   Breeze_Weights,
	tok:                 Breeze_Tokenizer,
	reader:              File_Reader,
	te_embd_file_off:    u64,
	audio_embd_file_off: u64,

	max_seq:             u32,
	bb_pos:              [2]u32,

	// Separate KV buffers per CFG branch (0 = cond, 1 = uncond)
	kv_buf:              Vk_Buffer,
	bb_k_base:           [2]u64,
	bb_v_base:           [2]u64,
	bb_kv_layer_stride:  u64,
	dd_k_base:           [2]u64,
	dd_v_base:           [2]u64,
	dd_kv_layer_stride:  u64,

	// Shared DEVICE_LOCAL activation scratch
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
	buf_h_last:          [2]u64,
	buf_bb_logits:       [2]u64,
	buf_dd_hn:           u64,
	buf_dd_logits:       [2]u64,
	buf_dd_embed:        u64,
	buf_codes_dev:       u64,
	buf_eos_codes_dev:   u64,

	// Pre-mapped host-visible I/O buffers
	io_host:             Vk_Buffer, // [max_seq * 2048] f32 (8 MiB)
	bb_logits_host:      [2]Vk_Buffer,
	codes_host:          Vk_Buffer,
	dd_logits_host:      Vk_Buffer,

	// Preallocated CPU scratch (0 warm allocs per frame)
	sampler:             Sampler_State,
	history_buf:         []i32,
	comb_logits:         []f32,
	chunk_codes:         []i32,
	chunk_pcm:           []i16,
	chunk_f32:           []f32,
	te_row_tmp:          []u8,
	bb_row_tmp:          []u8,
	tok_ids_tmp:         [dynamic]i32,
	prompt_c:            []f32,
	prompt_u:            []f32,
	te_seg_tmp:          []f32,
}

Breeze_Synth_Params :: struct {
	text:            string,
	instruction:     string,
	voice:           ^Voice_Asset, // nil = design mode
	cfg_scale:       f32,          // 1.0 = fast single branch, >1.0 = CFG
	seed:            u64,
	max_frames:      int,
	temperature:     f32,
	top_k:           int,
	top_p:           f32,
	rep_penalty:     f32,
	dd_temperature:  f32,
	dd_top_k:        int,
}

Breeze_Synth_Stats :: struct {
	prompt_cond_tokens:  int,
	prompt_unc_tokens:   int,
	generated_frames:    int,
	skipped_pad_frames:  int,
	stopped_on_eos:      bool,
	nan_inf_detected:    bool,
	encoder_ms:          f64,
	prefill_ms:          f64,
	ttfa_ms:             f64,
	total_wall_ms:       f64,
	backbone_gpu_ms_sum: f64,
	backbone_wall_ms_sum: f64,
	depth_gpu_ms_sum:    f64,
	depth_wall_ms_sum:   f64,
	vocoder_gpu_ms_sum:  f64,
	vocoder_wall_ms_sum: f64,
	host_sample_ms_sum:  f64,
}

@(private = "file")
bz_slab_up :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, raw: []u8) -> (addr: u64, err: Audio_Error) {
	off := align_up(slab.used, 256)
	if off + u64(len(raw)) > slab.buf.size do return 0, .Vulkan_Alloc
	if err = vk_copy_to_device(ctx, slab.buf.handle, off, raw); err != .None do return 0, err
	slab.used = off + u64(len(raw))
	return slab.buf.addr + off, .None
}

@(private = "file")
bz_up_lin :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, name: string) -> (gt: Gpu_Tensor, err: Audio_Error) {
	idx, ok := g.tensor_map[name]
	if !ok do return {}, .Missing_Tensor
	td := &g.tensors[idx]
	if td.qtype != .Q8_0 && td.qtype != .F32 do return {}, .Unsupported_Quant
	raw := make([]u8, int(td.n_bytes)); defer delete(raw)
	if re := file_read_at_raw(r.handle, r.event, g.data_offset + td.offset, raw_data(raw), td.n_bytes); re != .None do return {}, re
	addr, ue := bz_slab_up(ctx, slab, raw)
	if ue != .None do return {}, ue
	return Gpu_Tensor{addr = addr, qtype = td.qtype, rows = u32(td.dims[1]), cols = u32(td.dims[0]), k_size = 1}, .None
}

@(private = "file")
bz_up_f32 :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, name: string) -> (addr: u64, err: Audio_Error) {
	idx, ok := g.tensor_map[name]
	if !ok do return 0, .Missing_Tensor
	td := &g.tensors[idx]
	if td.qtype != .F32 do return 0, .Unsupported_Quant
	raw := make([]u8, int(td.n_bytes)); defer delete(raw)
	if re := file_read_at_raw(r.handle, r.event, g.data_offset + td.offset, raw_data(raw), td.n_bytes); re != .None do return 0, re
	return bz_slab_up(ctx, slab, raw)
}

@(private = "file")
bz_fmt :: proc(buf: []u8, p: string, idx: int, s: string) -> string {
	pos := 0; copy(buf[pos:], p); pos += len(p)
	tmp: [16]u8; ti := 0; v := idx
	if v == 0 { tmp[ti] = '0'; ti += 1 }
	for v > 0 { tmp[ti] = u8('0' + (v % 10)); ti += 1; v /= 10 }
	for j := ti - 1; j >= 0; j -= 1 { buf[pos] = tmp[j]; pos += 1 }
	copy(buf[pos:], s); pos += len(s)
	return string(buf[:pos])
}

@(private = "file")
bz_prefix_bytes :: proc(g: ^Gguf_Info, prefix: string, lo_blk, hi_blk: int) -> u64 {
	tot: u64 = 0
	for &t in g.tensors {
		if len(t.name) <= len(prefix) || t.name[:len(prefix)] != prefix do continue
		if lo_blk >= 0 {
			// parse integer block index right after prefix
			rest := t.name[len(prefix):]
			blk := 0; got := false
			for ch in rest {
				if ch >= '0' && ch <= '9' { blk = blk * 10 + int(ch - '0'); got = true }
				else do break
			}
			if !got || blk < lo_blk || blk > hi_blk do continue
		}
		tot += align_up(t.n_bytes, 256)
	}
	return tot
}

breeze_init :: proc(ctx: ^Vk_Context, base_pipes: Pipeline_Set, gguf_path: string, max_seq: u32 = BREEZE_MAX_SEQ) -> (eng: ^Breeze_Engine, err: Audio_Error) {
	if max_seq < 128 || max_seq > BREEZE_MAX_SEQ do return nil, .Invalid_Arg
	eng = new(Breeze_Engine)
	eng.ctx = ctx
	eng.max_seq = max_seq
	defer if err != .None {
		breeze_destroy(eng)
		eng = nil
	}

	if eng.bp, err = breeze_pipelines_init(ctx, base_pipes); err != .None do return eng, err
	if eng.tok, err = breeze_tokenizer_load_gguf(gguf_path); err != .None do return eng, err

	g, gerr := gguf_probe_file(gguf_path)
	if gerr != .None do return eng, gerr
	defer gguf_info_destroy(&g)

	if eng.reader, err = file_reader_open(gguf_path, 512 * 1024); err != .None do return eng, err

	if ti, ok := g.tensor_map["te.token_embd.weight"]; ok {
		eng.te_embd_file_off = g.data_offset + g.tensors[ti].offset
	} else do return eng, .Missing_Tensor
	if ti, ok := g.tensor_map["audio_embd.weight"]; ok {
		eng.audio_embd_file_off = g.data_offset + g.tensors[ti].offset
	} else do return eng, .Missing_Tensor

	// Allocate 4 <= 1 GiB DEVICE_LOCAL weight slabs (TE, BB0, BB1, DD)
	te_sz := align_up(bz_prefix_bytes(&g, "te.blk.", 0, 25) + 8 * 1024 * 1024, 4096)
	bb0_sz := align_up(bz_prefix_bytes(&g, "bb.blk.", 0, 13) + 96 * 1024 * 1024, 4096) // includes audio_embd + lm_head
	bb1_sz := align_up(bz_prefix_bytes(&g, "bb.blk.", 14, 27) + 8 * 1024 * 1024, 4096)
	dd_sz := align_up(bz_prefix_bytes(&g, "dd.", -1, -1) + 8 * 1024 * 1024, 4096)
	if te_sz > MAX_SLAB_BYTES || bb0_sz > MAX_SLAB_BYTES || bb1_sz > MAX_SLAB_BYTES || dd_sz > MAX_SLAB_BYTES {
		return eng, .Vulkan_Alloc
	}
	b_tmp: Vk_Buffer
	if b_tmp, err = vk_buffer_create(ctx, te_sz, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true); err != .None do return eng, err
	eng.w.te_slab = Vk_Slab{buf = b_tmp}
	if b_tmp, err = vk_buffer_create(ctx, bb0_sz, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true); err != .None do return eng, err
	eng.w.bb_slab_0 = Vk_Slab{buf = b_tmp}
	if b_tmp, err = vk_buffer_create(ctx, bb1_sz, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true); err != .None do return eng, err
	eng.w.bb_slab_1 = Vk_Slab{buf = b_tmp}
	if b_tmp, err = vk_buffer_create(ctx, dd_sz, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true); err != .None do return eng, err
	eng.w.dd_slab = Vk_Slab{buf = b_tmp}

	nb: [160]u8

	// 1. T5Gemma2 Text Encoder (te.token_embd stays on disk!)
	if eng.w.te_out_norm, err = bz_up_f32(ctx, &eng.w.te_slab, &eng.reader, &g, "te.output_norm.weight"); err != .None do return eng, err
	if eng.w.te_proj_w, err   = bz_up_lin(ctx, &eng.w.te_slab, &eng.reader, &g, "te.proj.weight"); err != .None do return eng, err
	for li in 0 ..< BREEZE_TE_LAYERS {
		l := &eng.w.te_layers[li]
		if l.attn_norm, err      = bz_up_f32(ctx, &eng.w.te_slab, &eng.reader, &g, bz_fmt(nb[:], "te.blk.", li, ".attn_norm.weight")); err != .None do return eng, err
		if l.post_attn_norm, err = bz_up_f32(ctx, &eng.w.te_slab, &eng.reader, &g, bz_fmt(nb[:], "te.blk.", li, ".post_attn_norm.weight")); err != .None do return eng, err
		if l.ffn_norm, err       = bz_up_f32(ctx, &eng.w.te_slab, &eng.reader, &g, bz_fmt(nb[:], "te.blk.", li, ".ffn_norm.weight")); err != .None do return eng, err
		if l.post_ffn_norm, err  = bz_up_f32(ctx, &eng.w.te_slab, &eng.reader, &g, bz_fmt(nb[:], "te.blk.", li, ".post_ffn_norm.weight")); err != .None do return eng, err
		if l.q_norm, err         = bz_up_f32(ctx, &eng.w.te_slab, &eng.reader, &g, bz_fmt(nb[:], "te.blk.", li, ".attn_q_norm.weight")); err != .None do return eng, err
		if l.k_norm, err         = bz_up_f32(ctx, &eng.w.te_slab, &eng.reader, &g, bz_fmt(nb[:], "te.blk.", li, ".attn_k_norm.weight")); err != .None do return eng, err
		if l.q_w, err            = bz_up_lin(ctx, &eng.w.te_slab, &eng.reader, &g, bz_fmt(nb[:], "te.blk.", li, ".attn_q.weight")); err != .None do return eng, err
		if l.k_w, err            = bz_up_lin(ctx, &eng.w.te_slab, &eng.reader, &g, bz_fmt(nb[:], "te.blk.", li, ".attn_k.weight")); err != .None do return eng, err
		if l.v_w, err            = bz_up_lin(ctx, &eng.w.te_slab, &eng.reader, &g, bz_fmt(nb[:], "te.blk.", li, ".attn_v.weight")); err != .None do return eng, err
		if l.o_w, err            = bz_up_lin(ctx, &eng.w.te_slab, &eng.reader, &g, bz_fmt(nb[:], "te.blk.", li, ".attn_output.weight")); err != .None do return eng, err
		if l.gate_w, err         = bz_up_lin(ctx, &eng.w.te_slab, &eng.reader, &g, bz_fmt(nb[:], "te.blk.", li, ".ffn_gate.weight")); err != .None do return eng, err
		if l.up_w, err           = bz_up_lin(ctx, &eng.w.te_slab, &eng.reader, &g, bz_fmt(nb[:], "te.blk.", li, ".ffn_up.weight")); err != .None do return eng, err
		if l.down_w, err         = bz_up_lin(ctx, &eng.w.te_slab, &eng.reader, &g, bz_fmt(nb[:], "te.blk.", li, ".ffn_down.weight")); err != .None do return eng, err
	}

	// 2. Backbone 28L + audio_embd + lm_head
	if eng.w.audio_embd_w, err = bz_up_lin(ctx, &eng.w.bb_slab_0, &eng.reader, &g, "audio_embd.weight"); err != .None do return eng, err
	if eng.w.bb_out_norm, err  = bz_up_f32(ctx, &eng.w.bb_slab_0, &eng.reader, &g, "bb.output_norm.weight"); err != .None do return eng, err
	if eng.w.bb_lm_head_w, err = bz_up_lin(ctx, &eng.w.bb_slab_0, &eng.reader, &g, "bb.lm_head.weight"); err != .None do return eng, err
	for li in 0 ..< BREEZE_BB_LAYERS {
		sl := li < 14 ? &eng.w.bb_slab_0 : &eng.w.bb_slab_1
		l := &eng.w.bb_layers[li]
		if l.attn_norm, err = bz_up_f32(ctx, sl, &eng.reader, &g, bz_fmt(nb[:], "bb.blk.", li, ".attn_norm.weight")); err != .None do return eng, err
		if l.q_norm, err    = bz_up_f32(ctx, sl, &eng.reader, &g, bz_fmt(nb[:], "bb.blk.", li, ".attn_q_norm.weight")); err != .None do return eng, err
		if l.k_norm, err    = bz_up_f32(ctx, sl, &eng.reader, &g, bz_fmt(nb[:], "bb.blk.", li, ".attn_k_norm.weight")); err != .None do return eng, err
		if l.ffn_norm, err  = bz_up_f32(ctx, sl, &eng.reader, &g, bz_fmt(nb[:], "bb.blk.", li, ".ffn_norm.weight")); err != .None do return eng, err
		if l.q_w, err       = bz_up_lin(ctx, sl, &eng.reader, &g, bz_fmt(nb[:], "bb.blk.", li, ".attn_q.weight")); err != .None do return eng, err
		if l.k_w, err       = bz_up_lin(ctx, sl, &eng.reader, &g, bz_fmt(nb[:], "bb.blk.", li, ".attn_k.weight")); err != .None do return eng, err
		if l.v_w, err       = bz_up_lin(ctx, sl, &eng.reader, &g, bz_fmt(nb[:], "bb.blk.", li, ".attn_v.weight")); err != .None do return eng, err
		if l.o_w, err       = bz_up_lin(ctx, sl, &eng.reader, &g, bz_fmt(nb[:], "bb.blk.", li, ".attn_output.weight")); err != .None do return eng, err
		if l.gate_w, err    = bz_up_lin(ctx, sl, &eng.reader, &g, bz_fmt(nb[:], "bb.blk.", li, ".ffn_gate.weight")); err != .None do return eng, err
		if l.up_w, err      = bz_up_lin(ctx, sl, &eng.reader, &g, bz_fmt(nb[:], "bb.blk.", li, ".ffn_up.weight")); err != .None do return eng, err
		if l.down_w, err    = bz_up_lin(ctx, sl, &eng.reader, &g, bz_fmt(nb[:], "bb.blk.", li, ".ffn_down.weight")); err != .None do return eng, err
	}

	// 3. Depth Decoder 12L + in_proj + F32 codebooks_head [15, 2051, 1024]
	if eng.w.dd_in_proj_w, err  = bz_up_lin(ctx, &eng.w.dd_slab, &eng.reader, &g, "dd.in_proj.weight"); err != .None do return eng, err
	if eng.w.dd_out_norm, err   = bz_up_f32(ctx, &eng.w.dd_slab, &eng.reader, &g, "dd.output_norm.weight"); err != .None do return eng, err
	if eng.w.dd_heads_addr, err = bz_up_f32(ctx, &eng.w.dd_slab, &eng.reader, &g, "dd.codebooks_head.weight"); err != .None do return eng, err
	for li in 0 ..< BREEZE_DD_LAYERS {
		l := &eng.w.dd_layers[li]
		if l.attn_norm, err = bz_up_f32(ctx, &eng.w.dd_slab, &eng.reader, &g, bz_fmt(nb[:], "dd.blk.", li, ".attn_norm.weight")); err != .None do return eng, err
		if l.ffn_norm, err  = bz_up_f32(ctx, &eng.w.dd_slab, &eng.reader, &g, bz_fmt(nb[:], "dd.blk.", li, ".ffn_norm.weight")); err != .None do return eng, err
		if l.q_w, err       = bz_up_lin(ctx, &eng.w.dd_slab, &eng.reader, &g, bz_fmt(nb[:], "dd.blk.", li, ".attn_q.weight")); err != .None do return eng, err
		if l.k_w, err       = bz_up_lin(ctx, &eng.w.dd_slab, &eng.reader, &g, bz_fmt(nb[:], "dd.blk.", li, ".attn_k.weight")); err != .None do return eng, err
		if l.v_w, err       = bz_up_lin(ctx, &eng.w.dd_slab, &eng.reader, &g, bz_fmt(nb[:], "dd.blk.", li, ".attn_v.weight")); err != .None do return eng, err
		if l.o_w, err       = bz_up_lin(ctx, &eng.w.dd_slab, &eng.reader, &g, bz_fmt(nb[:], "dd.blk.", li, ".attn_output.weight")); err != .None do return eng, err
		if l.gate_w, err    = bz_up_lin(ctx, &eng.w.dd_slab, &eng.reader, &g, bz_fmt(nb[:], "dd.blk.", li, ".ffn_gate.weight")); err != .None do return eng, err
		if l.up_w, err      = bz_up_lin(ctx, &eng.w.dd_slab, &eng.reader, &g, bz_fmt(nb[:], "dd.blk.", li, ".ffn_up.weight")); err != .None do return eng, err
		if l.down_w, err    = bz_up_lin(ctx, &eng.w.dd_slab, &eng.reader, &g, bz_fmt(nb[:], "dd.blk.", li, ".ffn_down.weight")); err != .None do return eng, err
	}

	// Upload [16]u64 codebook pointer table into audio_embd.weight + [64]f32 Llama3 freq_factors
	cb_ptrs: [NUM_CODEBOOKS]u64
	row_bytes_audio := u64(BREEZE_BB_HIDDEN / 32) * 34
	for cb in 0 ..< NUM_CODEBOOKS {
		cb_ptrs[cb] = eng.w.audio_embd_w.addr + u64(cb * BREEZE_AUDIO_VOCAB) * row_bytes_audio
	}
	if eng.w.cb_tables_addr, err = bz_slab_up(ctx, &eng.w.dd_slab, mem.slice_to_bytes(cb_ptrs[:])); err != .None do return eng, err
	ff: [BREEZE_DD_HEAD_DIM / 2]f32
	cpu_llama3_freq_factors(ff[:])
	if eng.w.dd_ff_addr, err = bz_slab_up(ctx, &eng.w.dd_slab, mem.slice_to_bytes(ff[:])); err != .None do return eng, err
	eng.w.uploaded_bytes = eng.w.te_slab.used + eng.w.bb_slab_0.used + eng.w.bb_slab_1.used + eng.w.dd_slab.used

	alloc_sub :: proc(off: ^u64, bytes: u64) -> u64 {
		at := align_up(off^, 256); off^ = at + bytes; return at
	}

	// 4. Separate KV caches for cond (0) & uncond (1) CFG branches
	kv_off: u64 = 0
	eng.bb_kv_layer_stride = u64(max_seq) * (BREEZE_BB_KV_HEADS * BREEZE_BB_HEAD_DIM) * 4
	eng.dd_kv_layer_stride = u64(18) * (BREEZE_DD_KV_HEADS * BREEZE_DD_HEAD_DIM) * 4
	bb_k_o: [2]u64; bb_v_o: [2]u64; dd_k_o: [2]u64; dd_v_o: [2]u64
	for br in 0 ..< 2 {
		bb_k_o[br] = alloc_sub(&kv_off, eng.bb_kv_layer_stride * BREEZE_BB_LAYERS)
		bb_v_o[br] = alloc_sub(&kv_off, eng.bb_kv_layer_stride * BREEZE_BB_LAYERS)
		dd_k_o[br] = alloc_sub(&kv_off, eng.dd_kv_layer_stride * BREEZE_DD_LAYERS)
		dd_v_o[br] = alloc_sub(&kv_off, eng.dd_kv_layer_stride * BREEZE_DD_LAYERS)
	}
	if eng.kv_buf, err = vk_buffer_create(ctx, kv_off, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true); err != .None do return eng, err
	kvb := eng.kv_buf.addr
	for br in 0 ..< 2 {
		eng.bb_k_base[br] = kvb + bb_k_o[br]
		eng.bb_v_base[br] = kvb + bb_v_o[br]
		eng.dd_k_base[br] = kvb + dd_k_o[br]
		eng.dd_v_base[br] = kvb + dd_v_o[br]
	}
	_ = vk_fill_zero(ctx, eng.kv_buf.handle, 0, eng.kv_buf.size)

	// 5. Shared activation scratch
	ms := u64(max_seq)
	a_off: u64 = 0
	ox     := alloc_sub(&a_off, ms * BREEZE_BB_HIDDEN * 4)
	oxn    := alloc_sub(&a_off, ms * BREEZE_BB_HIDDEN * 4)
	oq     := alloc_sub(&a_off, ms * BREEZE_BB_HIDDEN * 4)
	ok_    := alloc_sub(&a_off, ms * (BREEZE_BB_KV_HEADS * BREEZE_BB_HEAD_DIM) * 4)
	ov     := alloc_sub(&a_off, ms * (BREEZE_BB_KV_HEADS * BREEZE_BB_HEAD_DIM) * 4)
	oao    := alloc_sub(&a_off, ms * BREEZE_BB_HIDDEN * 4)
	ogate  := alloc_sub(&a_off, ms * BREEZE_BB_FFN * 4)
	oup    := alloc_sub(&a_off, ms * BREEZE_BB_FFN * 4)
	ogu    := alloc_sub(&a_off, ms * BREEZE_BB_FFN * 4)
	oq8    := alloc_sub(&a_off, ms * (BREEZE_BB_FFN / 32) * 36)
	ohl0   := alloc_sub(&a_off, BREEZE_BB_HIDDEN * 4)
	ohl1   := alloc_sub(&a_off, BREEZE_BB_HIDDEN * 4)
	obblg0 := alloc_sub(&a_off, BREEZE_BB_VOCAB * 4)
	obblg1 := alloc_sub(&a_off, BREEZE_BB_VOCAB * 4)
	oddhn  := alloc_sub(&a_off, BREEZE_DD_HIDDEN * 4)
	oddlg0 := alloc_sub(&a_off, BREEZE_AUDIO_VOCAB * 4)
	oddlg1 := alloc_sub(&a_off, BREEZE_AUDIO_VOCAB * 4)
	oddem  := alloc_sub(&a_off, 2 * BREEZE_BB_HIDDEN * 4)
	ocodes := alloc_sub(&a_off, NUM_CODEBOOKS * 4)
	oeos   := alloc_sub(&a_off, NUM_CODEBOOKS * 4)

	if eng.act_buf, err = vk_buffer_create(ctx, a_off, {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true); err != .None do return eng, err
	ab := eng.act_buf.addr
	eng.buf_x = ab + ox; eng.buf_xn = ab + oxn
	eng.buf_q = ab + oq; eng.buf_k = ab + ok_; eng.buf_v = ab + ov; eng.buf_ao = ab + oao
	eng.buf_gate = ab + ogate; eng.buf_up = ab + oup; eng.buf_gu = ab + ogu; eng.buf_q8 = ab + oq8
	eng.buf_h_last[0] = ab + ohl0; eng.buf_h_last[1] = ab + ohl1
	eng.buf_bb_logits[0] = ab + obblg0; eng.buf_bb_logits[1] = ab + obblg1
	eng.buf_dd_hn = ab + oddhn
	eng.buf_dd_logits[0] = ab + oddlg0; eng.buf_dd_logits[1] = ab + oddlg1
	eng.buf_dd_embed = ab + oddem
	eng.buf_codes_dev = ab + ocodes
	eng.buf_eos_codes_dev = ab + oeos
	_ = vk_fill_zero(ctx, eng.act_buf.handle, oeos, NUM_CODEBOOKS * 4)

	// 6. Pre-mapped host-visible I/O buffers
	map_h :: proc(ctx: ^Vk_Context, sz: u64, usage: vk.BufferUsageFlags) -> (b: Vk_Buffer, e: Audio_Error) {
		b, e = vk_buffer_create(ctx, sz, usage, {.HOST_VISIBLE, .HOST_COHERENT}, false)
		if e != .None do return {}, e
		mp: rawptr
		if vk.MapMemory(ctx.device, b.memory, 0, vk.DeviceSize(b.size), {}, &mp) != .SUCCESS {
			vk_buffer_destroy(ctx, &b); return {}, .Vulkan_Alloc
		}
		b.mapped = cast([^]u8)mp
		return b, .None
	}
	if eng.io_host, err           = map_h(ctx, ms * BREEZE_BB_HIDDEN * 4, {.TRANSFER_SRC, .TRANSFER_DST}); err != .None do return eng, err
	if eng.bb_logits_host[0], err = map_h(ctx, BREEZE_BB_VOCAB * 4, {.TRANSFER_DST}); err != .None do return eng, err
	if eng.bb_logits_host[1], err = map_h(ctx, BREEZE_BB_VOCAB * 4, {.TRANSFER_DST}); err != .None do return eng, err
	if eng.codes_host, err        = map_h(ctx, NUM_CODEBOOKS * 4, {.TRANSFER_SRC, .TRANSFER_DST}); err != .None do return eng, err
	if eng.dd_logits_host, err    = map_h(ctx, BREEZE_AUDIO_VOCAB * 4, {.TRANSFER_DST}); err != .None do return eng, err

	// 7. Preallocated CPU scratch (0 warm allocs per frame)
	sampler_state_init(&eng.sampler, BREEZE_BB_VOCAB)
	eng.history_buf = make([]i32, int(max_seq))
	eng.comb_logits = make([]f32, BREEZE_BB_VOCAB)
	eng.chunk_codes = make([]i32, MAX_CHUNK_FRAMES * NUM_CODEBOOKS)
	eng.chunk_pcm   = make([]i16, MAX_CHUNK_FRAMES * HOP_LENGTH)
	eng.chunk_f32   = make([]f32, MAX_CHUNK_FRAMES * HOP_LENGTH)
	eng.te_row_tmp  = make([]u8, (BREEZE_TE_HIDDEN / 32) * 34)
	eng.bb_row_tmp  = make([]u8, (BREEZE_BB_HIDDEN / 32) * 34)
	eng.tok_ids_tmp = make([dynamic]i32, 0, BREEZE_TE_MAX_SEQ)
	eng.prompt_c    = make([]f32, int(max_seq) * BREEZE_BB_HIDDEN)
	eng.prompt_u    = make([]f32, int(max_seq) * BREEZE_BB_HIDDEN)
	eng.te_seg_tmp  = make([]f32, BREEZE_TE_MAX_SEQ * BREEZE_BB_HIDDEN)
	return eng, .None
}

breeze_destroy :: proc(eng: ^Breeze_Engine) {
	if eng == nil do return
	ctx := eng.ctx
	if ctx != nil && ctx.device != nil {
		_ = vk.DeviceWaitIdle(ctx.device)
		vk_buffer_destroy(ctx, &eng.dd_logits_host)
		vk_buffer_destroy(ctx, &eng.codes_host)
		vk_buffer_destroy(ctx, &eng.bb_logits_host[1])
		vk_buffer_destroy(ctx, &eng.bb_logits_host[0])
		vk_buffer_destroy(ctx, &eng.io_host)
		vk_buffer_destroy(ctx, &eng.act_buf)
		vk_buffer_destroy(ctx, &eng.kv_buf)
		vk_buffer_destroy(ctx, &eng.w.dd_slab.buf)
		vk_buffer_destroy(ctx, &eng.w.bb_slab_1.buf)
		vk_buffer_destroy(ctx, &eng.w.bb_slab_0.buf)
		vk_buffer_destroy(ctx, &eng.w.te_slab.buf)
		breeze_pipelines_destroy(ctx, &eng.bp)
	}
	sampler_state_destroy(&eng.sampler)
	if len(eng.history_buf) > 0 do delete(eng.history_buf)
	if len(eng.comb_logits) > 0 do delete(eng.comb_logits)
	if len(eng.chunk_codes) > 0 do delete(eng.chunk_codes)
	if len(eng.chunk_pcm) > 0 do delete(eng.chunk_pcm)
	if len(eng.chunk_f32) > 0 do delete(eng.chunk_f32)
	if len(eng.te_row_tmp) > 0 do delete(eng.te_row_tmp)
	if len(eng.bb_row_tmp) > 0 do delete(eng.bb_row_tmp)
	delete(eng.tok_ids_tmp)
	if len(eng.prompt_c) > 0 do delete(eng.prompt_c)
	if len(eng.prompt_u) > 0 do delete(eng.prompt_u)
	if len(eng.te_seg_tmp) > 0 do delete(eng.te_seg_tmp)
	file_reader_close(&eng.reader)
	breeze_tokenizer_destroy(&eng.tok)
	free(eng)
}

@(private = "file")
bz_lin_q8 :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, sg: u32, w: Gpu_Tensor, x_q8, out_addr: u64, t_frames: u32, add_out := false) {
	pc := PC_Linear{w_addr = w.addr, x_addr = x_q8, out_addr = out_addr, cols = w.cols, rows = w.rows, t_frames = t_frames, add_out = add_out ? 1 : 0}
	rpw := max(u32(128) / max(sg, 1), 1)
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Linear_Q8_0])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, t_frames, (w.rows + rpw - 1) / rpw, 1)
}

@(private = "file")
bz_lin_f32 :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, sg: u32, w_addr, x_addr, out_addr: u64, rows, cols, t_frames: u32) {
	pc := PC_Linear{w_addr = w_addr, x_addr = x_addr, out_addr = out_addr, cols = cols, rows = rows, t_frames = t_frames}
	rpw := max(u32(128) / max(sg, 1), 1)
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Linear_F32])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, t_frames, (rows + rpw - 1) / rpw, 1)
}

@(private = "file")
bz_rms_q8 :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, x_addr, w_addr, out_f32, out_q8: u64, n, num_vecs: u32, eps: f32) {
	pc := PC_RMSNorm_Q8_1{x_addr = x_addr, w_addr = w_addr, out_f32_addr = out_f32, out_q8_addr = out_q8, n = n, num_vecs = num_vecs, eps = eps}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.RMSNorm_Q8_1])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, num_vecs, 1, 1)
}

@(private = "file")
bz_rms :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, x_addr, w_addr, out_addr: u64, n, num_vecs: u32, eps: f32) {
	pc := PC_RMSNorm{x_addr = x_addr, w_addr = w_addr, out_addr = out_addr, n = n, num_vecs = num_vecs, eps = eps}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.RMSNorm])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, num_vecs, 1, 1)
}

@(private = "file")
bz_quant_q8 :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, x_addr, out_addr: u64, n: u32) {
	pc := PC_Quant_Q8_1{x_addr = x_addr, out_addr = out_addr, n = n}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Quant_Q8_1])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, ((n >> 5) + 3) / 4, 1, 1)
}

@(private = "file")
bz_add :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, out_addr, a_addr: u64, n: u32) {
	pc := PC_Elem_Add{out_addr = out_addr, a_addr = a_addr, n = n}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Elem_Add])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, (n + 255) / 256, 1, 1)
}

@(private = "file")
bz_embed_q8 :: #force_inline proc(cmd: vk.CommandBuffer, bp: ^Breeze_Pipelines, tables_addr, ids_addr, out_addr: u64, dim, n_tables: u32) {
	pc := PC_Embed_Q8_0{tables_addr = tables_addr, ids_addr = ids_addr, out_addr = out_addr, dim = dim, n_tables = n_tables, id_stride = 1}
	vk.CmdBindPipeline(cmd, .COMPUTE, bp.embed_q8)
	vk.CmdPushConstants(cmd, bp.base.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, (dim + 127) / 128, 1, 1)
}

@(private = "file")
bz_emit_te_layer :: proc(cmd: vk.CommandBuffer, eng: ^Breeze_Engine, l: ^Breeze_TE_Layer, t_frames: u32, is_full: bool) {
	ps := &eng.bp.base; sg := eng.ctx.caps.subgroup_size
	H := u32(BREEZE_TE_HIDDEN); F := u32(BREEZE_TE_FFN); HD := u32(BREEZE_TE_HEAD_DIM)
	QD := u32(BREEZE_TE_HEADS * BREEZE_TE_HEAD_DIM)

	bz_rms_q8(cmd, ps, eng.buf_x, l.attn_norm, 0, eng.buf_q8, H, t_frames, BREEZE_TE_RMS_EPS); vk_barrier_compute(cmd)
	bz_lin_q8(cmd, ps, sg, l.q_w, eng.buf_q8, eng.buf_q, t_frames)
	bz_lin_q8(cmd, ps, sg, l.k_w, eng.buf_q8, eng.buf_k, t_frames)
	bz_lin_q8(cmd, ps, sg, l.v_w, eng.buf_q8, eng.buf_v, t_frames)
	vk_barrier_compute(cmd)

	bz_rms(cmd, ps, eng.buf_q, l.q_norm, eng.buf_q, HD, t_frames * BREEZE_TE_HEADS, BREEZE_TE_RMS_EPS)
	bz_rms(cmd, ps, eng.buf_k, l.k_norm, eng.buf_k, HD, t_frames * BREEZE_TE_KV_HEADS, BREEZE_TE_RMS_EPS)
	vk_barrier_compute(cmd)

	pc_r := PC_RoPE_Ext{
		q_addr = eng.buf_q, k_addr = eng.buf_k,
		t_frames = t_frames, n_heads = BREEZE_TE_HEADS, n_kv_heads = BREEZE_TE_KV_HEADS, head_dim = HD,
		freq_base = is_full ? BREEZE_TE_ROPE_FULL : BREEZE_TE_ROPE_SLID,
		freq_scale = is_full ? BREEZE_TE_FS_FULL : 1.0,
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, eng.bp.pipelines[.RoPE_Ext_Ring])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_r)), &pc_r)
	vk.CmdDispatch(cmd, BREEZE_TE_HEADS + BREEZE_TE_KV_HEADS, t_frames, 1)
	vk_barrier_compute(cmd)

	pc_a := PC_Bidir_Attn{
		q_addr = eng.buf_q, k_addr = eng.buf_k, v_addr = eng.buf_v, out_addr = eng.buf_ao,
		t_frames = t_frames, n_heads = BREEZE_TE_HEADS, n_kv_heads = BREEZE_TE_KV_HEADS, head_dim = HD,
		sliding_window = is_full ? 0 : BREEZE_TE_WINDOW,
		scale = 1.0 / math.sqrt(f32(BREEZE_TE_HEAD_DIM)),
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, eng.bp.pipelines[.Bidir_Attn])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_a)), &pc_a)
	vk.CmdDispatch(cmd, BREEZE_TE_HEADS, t_frames, 1)
	vk_barrier_compute(cmd)

	bz_quant_q8(cmd, ps, eng.buf_ao, eng.buf_q8, t_frames * QD); vk_barrier_compute(cmd)
	bz_lin_q8(cmd, ps, sg, l.o_w, eng.buf_q8, eng.buf_xn, t_frames); vk_barrier_compute(cmd)
	bz_rms(cmd, ps, eng.buf_xn, l.post_attn_norm, eng.buf_xn, H, t_frames, BREEZE_TE_RMS_EPS); vk_barrier_compute(cmd)
	bz_add(cmd, ps, eng.buf_x, eng.buf_xn, t_frames * H); vk_barrier_compute(cmd)

	bz_rms_q8(cmd, ps, eng.buf_x, l.ffn_norm, 0, eng.buf_q8, H, t_frames, BREEZE_TE_RMS_EPS); vk_barrier_compute(cmd)
	bz_lin_q8(cmd, ps, sg, l.gate_w, eng.buf_q8, eng.buf_gate, t_frames)
	bz_lin_q8(cmd, ps, sg, l.up_w, eng.buf_q8, eng.buf_up, t_frames)
	vk_barrier_compute(cmd)

	pc_gg := PC_GeGLU{gate_addr = eng.buf_gate, up_addr = eng.buf_up, out_addr = eng.buf_gu, n = t_frames * F}
	vk.CmdBindPipeline(cmd, .COMPUTE, eng.bp.pipelines[.GeGLU])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_gg)), &pc_gg)
	vk.CmdDispatch(cmd, (t_frames * F + 255) / 256, 1, 1)
	vk_barrier_compute(cmd)

	bz_quant_q8(cmd, ps, eng.buf_gu, eng.buf_q8, t_frames * F); vk_barrier_compute(cmd)
	bz_lin_q8(cmd, ps, sg, l.down_w, eng.buf_q8, eng.buf_xn, t_frames); vk_barrier_compute(cmd)
	bz_rms(cmd, ps, eng.buf_xn, l.post_ffn_norm, eng.buf_xn, H, t_frames, BREEZE_TE_RMS_EPS); vk_barrier_compute(cmd)
	bz_add(cmd, ps, eng.buf_x, eng.buf_xn, t_frames * H); vk_barrier_compute(cmd)
}

@(private = "file")
bz_emit_causal_layer :: proc(
	cmd: vk.CommandBuffer,
	eng: ^Breeze_Engine,
	l: ^Breeze_Layer,
	k_ring, v_ring: u64,
	t_frames, pos0, ring_cap: u32,
	h, f, n_heads, n_kv, hd: u32,
	eps, rope_base: f32,
	freq_factors_addr: u64,
) {
	ps := &eng.bp.base; sg := eng.ctx.caps.subgroup_size
	qd := n_heads * hd

	bz_rms_q8(cmd, ps, eng.buf_x, l.attn_norm, 0, eng.buf_q8, h, t_frames, eps); vk_barrier_compute(cmd)
	bz_lin_q8(cmd, ps, sg, l.q_w, eng.buf_q8, eng.buf_q, t_frames)
	bz_lin_q8(cmd, ps, sg, l.k_w, eng.buf_q8, eng.buf_k, t_frames)
	bz_lin_q8(cmd, ps, sg, l.v_w, eng.buf_q8, eng.buf_v, t_frames)
	vk_barrier_compute(cmd)

	if l.q_norm != 0 && l.k_norm != 0 {
		bz_rms(cmd, ps, eng.buf_q, l.q_norm, eng.buf_q, hd, t_frames * n_heads, eps)
		bz_rms(cmd, ps, eng.buf_k, l.k_norm, eng.buf_k, hd, t_frames * n_kv, eps)
		vk_barrier_compute(cmd)
	}

	pc_r := PC_RoPE_Ext{
		q_addr = eng.buf_q, k_addr = eng.buf_k, v_addr = eng.buf_v,
		k_ring_addr = k_ring, v_ring_addr = v_ring, freq_factors_addr = freq_factors_addr,
		t_frames = t_frames, n_heads = n_heads, n_kv_heads = n_kv, head_dim = hd,
		pos0 = pos0, ring = ring_cap, freq_base = rope_base, freq_scale = 1.0,
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, eng.bp.pipelines[.RoPE_Ext_Ring])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_r)), &pc_r)
	vk.CmdDispatch(cmd, n_heads + n_kv, t_frames, 1)
	vk_barrier_compute(cmd)

	pc_a := PC_Sliding_Attn{
		q_addr = eng.buf_q, k_ring_addr = k_ring, v_ring_addr = v_ring, out_addr = eng.buf_ao,
		t_frames = t_frames, n_heads = n_heads, n_kv_heads = n_kv, head_dim = hd,
		pos0 = pos0, window = ring_cap, ring = ring_cap, scale = 1.0 / math.sqrt(f32(hd)),
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Sliding_Attn])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_a)), &pc_a)
	vk.CmdDispatch(cmd, n_heads, t_frames, 1)
	vk_barrier_compute(cmd)

	bz_quant_q8(cmd, ps, eng.buf_ao, eng.buf_q8, t_frames * qd); vk_barrier_compute(cmd)
	bz_lin_q8(cmd, ps, sg, l.o_w, eng.buf_q8, eng.buf_x, t_frames, true); vk_barrier_compute(cmd)

	bz_rms_q8(cmd, ps, eng.buf_x, l.ffn_norm, 0, eng.buf_q8, h, t_frames, eps); vk_barrier_compute(cmd)
	bz_lin_q8(cmd, ps, sg, l.gate_w, eng.buf_q8, eng.buf_gate, t_frames)
	bz_lin_q8(cmd, ps, sg, l.up_w, eng.buf_q8, eng.buf_up, t_frames)
	vk_barrier_compute(cmd)

	pc_sw := PC_SwiGLU{gate_addr = eng.buf_gate, up_addr = eng.buf_up, out_addr = eng.buf_gu, n = t_frames * f}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.SwiGLU])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_sw)), &pc_sw)
	vk.CmdDispatch(cmd, (t_frames * f + 255) / 256, 1, 1)
	vk_barrier_compute(cmd)

	bz_quant_q8(cmd, ps, eng.buf_gu, eng.buf_q8, t_frames * f); vk_barrier_compute(cmd)
	bz_lin_q8(cmd, ps, sg, l.down_w, eng.buf_q8, eng.buf_x, t_frames, true); vk_barrier_compute(cmd)
}

@(private = "file")
bz_read_ts_ms :: proc(ctx: ^Vk_Context, s0, s1: u32) -> f64 {
	if ctx.query_pool == 0 || s1 >= ctx.query_cap do return 0
	vals: [2]u64
	if vk.GetQueryPoolResults(ctx.device, ctx.query_pool, s0, 2, size_of(vals), &vals[0], 8, {.WAIT, ._64}) != .SUCCESS do return 0
	if vals[1] < vals[0] do return 0
	return f64(vals[1] - vals[0]) * f64(ctx.caps.timestamp_period_ns) * 1e-6
}

// Single-layer GPU helpers for BA3-G3 parity tests.
breeze_run_te_layer_gpu :: proc(eng: ^Breeze_Engine, li: int, x_io: []f32, t_frames: int) -> Audio_Error {
	if t_frames <= 0 || t_frames > BREEZE_TE_MAX_SEQ || len(x_io) < t_frames * BREEZE_TE_HIDDEN do return .Invalid_Arg
	ctx := eng.ctx; nb := u64(t_frames) * BREEZE_TE_HIDDEN * 4
	runtime.mem_copy(eng.io_host.mapped, raw_data(x_io), int(nb))
	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(ctx.cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
	ri := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(eng.buf_x - eng.act_buf.addr), size = vk.DeviceSize(nb)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.io_host.handle, eng.act_buf.handle, 1, &ri)
	vk_barrier_compute(ctx.cmd_buf)
	is_full := BREEZE_TE_IS_FULL
	bz_emit_te_layer(ctx.cmd_buf, eng, &eng.w.te_layers[li], u32(t_frames), is_full[li])
	ro := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_x - eng.act_buf.addr), dstOffset = 0, size = vk.DeviceSize(nb)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.io_host.handle, 1, &ro)
	if vk.EndCommandBuffer(ctx.cmd_buf) != .SUCCESS do return .Vulkan_Submit
	if err := vk_submit_and_wait(ctx, ctx.cmd_buf); err != .None do return err
	runtime.mem_copy(raw_data(x_io), eng.io_host.mapped, int(nb))
	return .None
}

breeze_run_bb_layer_gpu :: proc(eng: ^Breeze_Engine, li: int, x_io: []f32, t_frames, pos0: int) -> Audio_Error {
	if t_frames <= 0 || t_frames > int(eng.max_seq) || len(x_io) < t_frames * BREEZE_BB_HIDDEN do return .Invalid_Arg
	_ = vk_fill_zero(eng.ctx, eng.kv_buf.handle, 0, eng.kv_buf.size)
	ctx := eng.ctx; nb := u64(t_frames) * BREEZE_BB_HIDDEN * 4
	runtime.mem_copy(eng.io_host.mapped, raw_data(x_io), int(nb))
	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(ctx.cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
	ri := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(eng.buf_x - eng.act_buf.addr), size = vk.DeviceSize(nb)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.io_host.handle, eng.act_buf.handle, 1, &ri)
	vk_barrier_compute(ctx.cmd_buf)
	kr := eng.bb_k_base[0] + u64(li) * eng.bb_kv_layer_stride
	vr := eng.bb_v_base[0] + u64(li) * eng.bb_kv_layer_stride
	bz_emit_causal_layer(ctx.cmd_buf, eng, &eng.w.bb_layers[li], kr, vr, u32(t_frames), u32(pos0), eng.max_seq,
		BREEZE_BB_HIDDEN, BREEZE_BB_FFN, BREEZE_BB_HEADS, BREEZE_BB_KV_HEADS, BREEZE_BB_HEAD_DIM,
		BREEZE_BB_RMS_EPS, BREEZE_BB_ROPE_BASE, 0)
	ro := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_x - eng.act_buf.addr), dstOffset = 0, size = vk.DeviceSize(nb)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.io_host.handle, 1, &ro)
	if vk.EndCommandBuffer(ctx.cmd_buf) != .SUCCESS do return .Vulkan_Submit
	if err := vk_submit_and_wait(ctx, ctx.cmd_buf); err != .None do return err
	runtime.mem_copy(raw_data(x_io), eng.io_host.mapped, int(nb))
	return .None
}

breeze_run_dd_layer_gpu :: proc(eng: ^Breeze_Engine, li: int, x_io: []f32, t_frames, pos0: int) -> Audio_Error {
	if t_frames <= 0 || t_frames > 18 || len(x_io) < t_frames * BREEZE_DD_HIDDEN do return .Invalid_Arg
	if pos0 == 0 do _ = vk_fill_zero(eng.ctx, eng.kv_buf.handle, u64(eng.dd_k_base[0] - eng.kv_buf.addr), eng.dd_kv_layer_stride * BREEZE_DD_LAYERS)
	if pos0 == 0 do _ = vk_fill_zero(eng.ctx, eng.kv_buf.handle, u64(eng.dd_v_base[0] - eng.kv_buf.addr), eng.dd_kv_layer_stride * BREEZE_DD_LAYERS)
	ctx := eng.ctx; nb := u64(t_frames) * BREEZE_DD_HIDDEN * 4
	runtime.mem_copy(eng.io_host.mapped, raw_data(x_io), int(nb))
	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(ctx.cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
	ri := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(eng.buf_x - eng.act_buf.addr), size = vk.DeviceSize(nb)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.io_host.handle, eng.act_buf.handle, 1, &ri)
	vk_barrier_compute(ctx.cmd_buf)
	kr := eng.dd_k_base[0] + u64(li) * eng.dd_kv_layer_stride
	vr := eng.dd_v_base[0] + u64(li) * eng.dd_kv_layer_stride
	bz_emit_causal_layer(ctx.cmd_buf, eng, &eng.w.dd_layers[li], kr, vr, u32(t_frames), u32(pos0), 18,
		BREEZE_DD_HIDDEN, BREEZE_DD_FFN, BREEZE_DD_HEADS, BREEZE_DD_KV_HEADS, BREEZE_DD_HEAD_DIM,
		BREEZE_DD_RMS_EPS, BREEZE_DD_ROPE_BASE, eng.w.dd_ff_addr)
	ro := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_x - eng.act_buf.addr), dstOffset = 0, size = vk.DeviceSize(nb)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.io_host.handle, 1, &ro)
	if vk.EndCommandBuffer(ctx.cmd_buf) != .SUCCESS do return .Vulkan_Submit
	if err := vk_submit_and_wait(ctx, ctx.cmd_buf); err != .None do return err
	runtime.mem_copy(raw_data(x_io), eng.io_host.mapped, int(nb))
	return .None
}

// Runs T5Gemma2 26L bidirectional encoder -> output_norm -> te.proj -> out_2048 [T, 2048].
breeze_text_encoder_forward :: proc(eng: ^Breeze_Engine, tokens: []i32, out_2048: []f32) -> Audio_Error {
	n := len(tokens)
	if n <= 0 || n > BREEZE_TE_MAX_SEQ || len(out_2048) < n * BREEZE_BB_HIDDEN do return .Invalid_Arg
	// Read te.token_embd rows via OVERLAPPED ReadFile & scale by embed_scale (33.941124)
	host_in := (cast([^]f32)eng.io_host.mapped)[:n * BREEZE_TE_HIDDEN]
	if err := gguf_read_q8_0_rows_f32(&eng.reader, eng.te_embd_file_off, BREEZE_TE_HIDDEN, BREEZE_TE_VOCAB, tokens, host_in); err != .None {
		return err
	}
	for i in 0 ..< n * BREEZE_TE_HIDDEN do host_in[i] *= BREEZE_TE_EMB_SCALE

	ctx := eng.ctx; ps := &eng.bp.base; sg := ctx.caps.subgroup_size
	in_bytes := u64(n) * BREEZE_TE_HIDDEN * 4
	out_bytes := u64(n) * BREEZE_BB_HIDDEN * 4
	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(ctx.cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
	ri := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(eng.buf_x - eng.act_buf.addr), size = vk.DeviceSize(in_bytes)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.io_host.handle, eng.act_buf.handle, 1, &ri)
	vk_barrier_compute(ctx.cmd_buf)

	is_full := BREEZE_TE_IS_FULL
	for li in 0 ..< BREEZE_TE_LAYERS {
		bz_emit_te_layer(ctx.cmd_buf, eng, &eng.w.te_layers[li], u32(n), is_full[li])
	}
	bz_rms_q8(ctx.cmd_buf, ps, eng.buf_x, eng.w.te_out_norm, 0, eng.buf_q8, BREEZE_TE_HIDDEN, u32(n), BREEZE_TE_RMS_EPS); vk_barrier_compute(cmd_or(ctx.cmd_buf))
	bz_lin_q8(ctx.cmd_buf, ps, sg, eng.w.te_proj_w, eng.buf_q8, eng.buf_ao, u32(n)); vk_barrier_compute(ctx.cmd_buf)

	ro := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_ao - eng.act_buf.addr), dstOffset = 0, size = vk.DeviceSize(out_bytes)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.io_host.handle, 1, &ro)
	if vk.EndCommandBuffer(ctx.cmd_buf) != .SUCCESS do return .Vulkan_Submit
	if err := vk_submit_and_wait(ctx, ctx.cmd_buf); err != .None do return err
	runtime.mem_copy(raw_data(out_2048), eng.io_host.mapped, int(out_bytes))
	return .None
}

@(private = "file")
cmd_or :: #force_inline proc "contextless" (c: vk.CommandBuffer) -> vk.CommandBuffer { return c }

// CPU audio_embd sum for reference prompt frames (via OVERLAPPED ReadFile).
@(private = "file")
bz_append_audio_emb_cpu :: proc(eng: ^Breeze_Engine, codes_frame_major: []i32, n_frames: int, dst: []f32, cursor: ^int) -> Audio_Error {
	H := BREEZE_BB_HIDDEN
	nb := H / 32
	row_bytes := u64(nb) * 34
	for f in 0 ..< n_frames {
		if cursor^ >= int(eng.max_seq) do return .Invalid_Arg
		out := dst[cursor^ * H : (cursor^ + 1) * H]
		for d in 0 ..< H do out[d] = 0
		for cb in 0 ..< NUM_CODEBOOKS {
			cid := codes_frame_major[f * NUM_CODEBOOKS + cb]
			if cid < 0 || cid >= BREEZE_AUDIO_VOCAB do return .Invalid_Arg
			row_id := u64(int(cid) + cb * BREEZE_AUDIO_VOCAB)
			if err := file_read_at_raw(eng.reader.handle, eng.reader.event, eng.audio_embd_file_off + row_id * row_bytes, raw_data(eng.bb_row_tmp), row_bytes); err != .None {
				return err
			}
			for b in 0 ..< nb {
				boff := b * 34
				d := f16_to_f32(load_u16_le(eng.bb_row_tmp, boff))
				for j in 0 ..< 32 do out[b * 32 + j] += d * f32(i8(eng.bb_row_tmp[boff + 2 + j]))
			}
		}
		cursor^ += 1
	}
	return .None
}

// Assemble conditional (and optional unconditional) prompt embeddings matching generation.cpp verbatim.
breeze_build_prompt :: proc(eng: ^Breeze_Engine, text, instruction: string, voice: ^Voice_Asset, cond: bool, dst: []f32) -> (total_toks: int, err: Audio_Error) {
	H := BREEZE_BB_HIDDEN
	cursor := 0
	if voice != nil {
		if voice.engine != .Breeze_BRZV do return 0, .Invalid_Arg
		ref_s := strings.concatenate({"[S0]", voice_transcript(voice)}, context.temp_allocator)
		breeze_bpe_encode(&eng.tok, ref_s, &eng.tok_ids_tmp, true)
		nt := len(eng.tok_ids_tmp)
		if nt == 0 || nt > BREEZE_TE_MAX_SEQ || cursor + nt > int(eng.max_seq) do return 0, .Invalid_Arg
		if err = breeze_text_encoder_forward(eng, eng.tok_ids_tmp[:], dst[cursor * H:]); err != .None do return 0, err
		cursor += nt

		// Reference BRZV codes (already [frame][book]) + EOS frame ([0; 16])
		ref_codes := make([]i32, voice.frames * NUM_CODEBOOKS, context.temp_allocator)
		_ = voice_to_canonical_frame_major(voice, ref_codes, voice.frames)
		if err = bz_append_audio_emb_cpu(eng, ref_codes, voice.frames, dst, &cursor); err != .None do return 0, err
		eos_frame: [NUM_CODEBOOKS]i32 // codebook_eos_token_id = 0
		if err = bz_append_audio_emb_cpu(eng, eos_frame[:], 1, dst, &cursor); err != .None do return 0, err
	}

	tail_s := cond ? strings.concatenate({"[S0]<ins_bos>", instruction, "<ins_eos>", text}, context.temp_allocator) : strings.concatenate({"[S0]", text}, context.temp_allocator)
	breeze_bpe_encode(&eng.tok, tail_s, &eng.tok_ids_tmp, true)
	nt := len(eng.tok_ids_tmp)
	if nt == 0 || nt > BREEZE_TE_MAX_SEQ || cursor + nt > int(eng.max_seq) do return 0, .Invalid_Arg
	if err = breeze_text_encoder_forward(eng, eng.tok_ids_tmp[:], dst[cursor * H:]); err != .None do return 0, err
	cursor += nt
	return cursor, .None
}

// Backbone prefill for branch br (0 = cond, 1 = uncond).
breeze_bb_prefill :: proc(eng: ^Breeze_Engine, br: int, embeds: []f32, t_ctx: int, gpu_ms_out: ^f64 = nil) -> Audio_Error {
	if t_ctx <= 0 || t_ctx > int(eng.max_seq) || len(embeds) < t_ctx * BREEZE_BB_HIDDEN do return .Invalid_Arg
	ctx := eng.ctx; ps := &eng.bp.base; sg := ctx.caps.subgroup_size
	eng.bb_pos[br] = 0
	in_bytes := u64(t_ctx) * BREEZE_BB_HIDDEN * 4
	runtime.mem_copy(eng.io_host.mapped, raw_data(embeds), int(in_bytes))

	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(ctx.cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
	if ctx.query_pool != 0 {
		vk.CmdResetQueryPool(ctx.cmd_buf, ctx.query_pool, 0, 2)
		vk.CmdWriteTimestamp(ctx.cmd_buf, {.BOTTOM_OF_PIPE}, ctx.query_pool, 0)
	}
	ri := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(eng.buf_x - eng.act_buf.addr), size = vk.DeviceSize(in_bytes)}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.io_host.handle, eng.act_buf.handle, 1, &ri)
	vk_barrier_compute(ctx.cmd_buf)

	for li in 0 ..< BREEZE_BB_LAYERS {
		kr := eng.bb_k_base[br] + u64(li) * eng.bb_kv_layer_stride
		vr := eng.bb_v_base[br] + u64(li) * eng.bb_kv_layer_stride
		bz_emit_causal_layer(ctx.cmd_buf, eng, &eng.w.bb_layers[li], kr, vr, u32(t_frames_val(t_ctx)), 0, eng.max_seq,
			BREEZE_BB_HIDDEN, BREEZE_BB_FFN, BREEZE_BB_HEADS, BREEZE_BB_KV_HEADS, BREEZE_BB_HEAD_DIM,
			BREEZE_BB_RMS_EPS, BREEZE_BB_ROPE_BASE, 0)
	}
	last_x := eng.buf_x + u64(t_ctx - 1) * BREEZE_BB_HIDDEN * 4
	bz_rms_q8(ctx.cmd_buf, ps, last_x, eng.w.bb_out_norm, eng.buf_h_last[br], eng.buf_q8, BREEZE_BB_HIDDEN, 1, BREEZE_BB_RMS_EPS); vk_barrier_compute(ctx.cmd_buf)
	bz_lin_q8(ctx.cmd_buf, ps, sg, eng.w.bb_lm_head_w, eng.buf_q8, eng.buf_bb_logits[br], 1); vk_barrier_compute(ctx.cmd_buf)

	rl := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_bb_logits[br] - eng.act_buf.addr), dstOffset = 0, size = BREEZE_BB_VOCAB * 4}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.bb_logits_host[br].handle, 1, &rl)
	if ctx.query_pool != 0 do vk.CmdWriteTimestamp(ctx.cmd_buf, {.BOTTOM_OF_PIPE}, ctx.query_pool, 1)
	if vk.EndCommandBuffer(ctx.cmd_buf) != .SUCCESS do return .Vulkan_Submit
	if err := vk_submit_and_wait(ctx, ctx.cmd_buf); err != .None do return err
	eng.bb_pos[br] = u32(t_ctx)
	if gpu_ms_out != nil do gpu_ms_out^ = bz_read_ts_ms(ctx, 0, 1)
	return .None
}

@(private = "file")
t_frames_val :: #force_inline proc "contextless" (v: int) -> int { return v }

// Single-submit Depth Decoder (12L x 15 codebooks) with optional CFG fused directly on GPU!
breeze_depth_step :: proc(
	eng: ^Breeze_Engine,
	cb0: i32,
	use_cfg: bool,
	cfg_scale: f32,
	seed: u64,
	subseq_base: u32,
	dd_temp: f32,
	dd_top_k: int,
	out_codes_16: []i32,
	gpu_ms_out: ^f64 = nil,
	capture_first_logits: []f32 = nil,
) -> Audio_Error {
	if len(out_codes_16) < NUM_CODEBOOKS do return .Invalid_Arg
	ctx := eng.ctx; ps := &eng.bp.base; sg := ctx.caps.subgroup_size
	(cast([^]i32)eng.codes_host.mapped)[0] = cb0
	n_br := use_cfg ? 2 : 1

	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(ctx.cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
	if ctx.query_pool != 0 {
		vk.CmdResetQueryPool(ctx.cmd_buf, ctx.query_pool, 4, 2)
		vk.CmdWriteTimestamp(ctx.cmd_buf, {.BOTTOM_OF_PIPE}, ctx.query_pool, 4)
	}

	rc0 := vk.BufferCopy{srcOffset = 0, dstOffset = vk.DeviceSize(eng.buf_codes_dev - eng.act_buf.addr), size = 4}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.codes_host.handle, eng.act_buf.handle, 1, &rc0)
	vk_barrier_compute(ctx.cmd_buf)

	head_stride := u64(BREEZE_AUDIO_VOCAB) * BREEZE_DD_HIDDEN * 4
	for g in 0 ..< QWEN_NUM_ACOUSTIC {
		t_n := u32(g == 0 ? 2 : 1)
		p0  := u32(g == 0 ? 0 : g + 1)

		for br in 0 ..< n_br {
			if g == 0 {
				// [bb_h_last[br], audio_embd[cb0]] -> dd.in_proj -> buf_x [2, 1024]
				rh := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_h_last[br] - eng.act_buf.addr), dstOffset = vk.DeviceSize(eng.buf_dd_embed - eng.act_buf.addr), size = BREEZE_BB_HIDDEN * 4}
				vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.act_buf.handle, 1, &rh)
				bz_embed_q8(ctx.cmd_buf, &eng.bp, eng.w.cb_tables_addr, eng.buf_codes_dev, eng.buf_dd_embed + BREEZE_BB_HIDDEN * 4, BREEZE_BB_HIDDEN, 1)
				vk_barrier_compute(ctx.cmd_buf)
				bz_quant_q8(ctx.cmd_buf, ps, eng.buf_dd_embed, eng.buf_q8, 2 * BREEZE_BB_HIDDEN); vk_barrier_compute(ctx.cmd_buf)
				bz_lin_q8(ctx.cmd_buf, ps, sg, eng.w.dd_in_proj_w, eng.buf_q8, eng.buf_x, 2); vk_barrier_compute(ctx.cmd_buf)
			} else {
				// audio_embd[cb_g + g * 2051] -> dd.in_proj -> buf_x [1, 1024]
				bz_embed_q8(ctx.cmd_buf, &eng.bp, eng.w.cb_tables_addr + u64(g) * 8, eng.buf_codes_dev + u64(g) * 4, eng.buf_dd_embed, BREEZE_BB_HIDDEN, 1)
				vk_barrier_compute(ctx.cmd_buf)
				bz_quant_q8(ctx.cmd_buf, ps, eng.buf_dd_embed, eng.buf_q8, BREEZE_BB_HIDDEN); vk_barrier_compute(ctx.cmd_buf)
				bz_lin_q8(ctx.cmd_buf, ps, sg, eng.w.dd_in_proj_w, eng.buf_q8, eng.buf_x, 1); vk_barrier_compute(ctx.cmd_buf)
			}

			for li in 0 ..< BREEZE_DD_LAYERS {
				kr := eng.dd_k_base[br] + u64(li) * eng.dd_kv_layer_stride
				vr := eng.dd_v_base[br] + u64(li) * eng.dd_kv_layer_stride
				bz_emit_causal_layer(ctx.cmd_buf, eng, &eng.w.dd_layers[li], kr, vr, t_n, p0, 18,
					BREEZE_DD_HIDDEN, BREEZE_DD_FFN, BREEZE_DD_HEADS, BREEZE_DD_KV_HEADS, BREEZE_DD_HEAD_DIM,
					BREEZE_DD_RMS_EPS, BREEZE_DD_ROPE_BASE, eng.w.dd_ff_addr)
			}
			last_x := eng.buf_x + u64(t_n - 1) * BREEZE_DD_HIDDEN * 4
			bz_rms(ctx.cmd_buf, ps, last_x, eng.w.dd_out_norm, eng.buf_dd_hn, BREEZE_DD_HIDDEN, 1, BREEZE_DD_RMS_EPS); vk_barrier_compute(ctx.cmd_buf)
			bz_lin_f32(ctx.cmd_buf, ps, sg, eng.w.dd_heads_addr + u64(g) * head_stride, eng.buf_dd_hn, eng.buf_dd_logits[br], BREEZE_AUDIO_VOCAB, BREEZE_DD_HIDDEN, 1); vk_barrier_compute(ctx.cmd_buf)
		}

		if g == 0 && len(capture_first_logits) >= BREEZE_AUDIO_VOCAB {
			rd := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_dd_logits[0] - eng.act_buf.addr), dstOffset = 0, size = BREEZE_AUDIO_VOCAB * 4}
			vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.dd_logits_host.handle, 1, &rd)
		}

		pc_s := PC_Breeze_Sample_CFG{
			logits_c_addr = eng.buf_dd_logits[0],
			logits_u_addr = use_cfg ? eng.buf_dd_logits[1] : 0,
			out_ids_addr  = eng.buf_codes_dev,
			out_slot      = u32(g + 1),
			vocab         = BREEZE_AUDIO_VOCAB,
			cfg_scale     = cfg_scale,
			temperature   = dd_temp,
			top_k         = u32(max(dd_top_k, 0)),
			seed_lo       = u32(seed & 0xFFFF_FFFF),
			seed_hi       = u32(seed >> 32),
			subseq        = subseq_base + u32(g + 1),
		}
		vk.CmdBindPipeline(ctx.cmd_buf, .COMPUTE, eng.bp.pipelines[.Sample_CFG])
		vk.CmdPushConstants(ctx.cmd_buf, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_s)), &pc_s)
		vk.CmdDispatch(ctx.cmd_buf, 1, 1, 1)
		vk_barrier_compute(ctx.cmd_buf)
	}

	ro := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_codes_dev - eng.act_buf.addr), dstOffset = 0, size = NUM_CODEBOOKS * 4}
	vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.codes_host.handle, 1, &ro)
	if ctx.query_pool != 0 do vk.CmdWriteTimestamp(ctx.cmd_buf, {.BOTTOM_OF_PIPE}, ctx.query_pool, 5)
	if vk.EndCommandBuffer(ctx.cmd_buf) != .SUCCESS do return .Vulkan_Submit
	if err := vk_submit_and_wait(ctx, ctx.cmd_buf); err != .None do return err

	src := (cast([^]i32)eng.codes_host.mapped)[:NUM_CODEBOOKS]
	copy(out_codes_16[:NUM_CODEBOOKS], src)
	if len(capture_first_logits) >= BREEZE_AUDIO_VOCAB {
		runtime.mem_copy(raw_data(capture_first_logits), eng.dd_logits_host.mapped, BREEZE_AUDIO_VOCAB * 4)
	}
	if gpu_ms_out != nil do gpu_ms_out^ = bz_read_ts_ms(ctx, 4, 5)
	return .None
}

// Single-submit Backbone T=1 decode (runs 1 or 2 CFG branches) over resident buf_codes_dev[0..15]!
breeze_bb_decode_step :: proc(eng: ^Breeze_Engine, use_cfg: bool, gpu_ms_out: ^f64 = nil) -> Audio_Error {
	n_br := use_cfg ? 2 : 1
	for br in 0 ..< n_br {
		if eng.bb_pos[br] >= eng.max_seq do return .Invalid_Arg
	}
	ctx := eng.ctx; ps := &eng.bp.base; sg := ctx.caps.subgroup_size
	_ = vk.ResetCommandBuffer(ctx.cmd_buf, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(ctx.cmd_buf, &bi) != .SUCCESS do return .Vulkan_Submit
	if ctx.query_pool != 0 {
		vk.CmdResetQueryPool(ctx.cmd_buf, ctx.query_pool, 2, 2)
		vk.CmdWriteTimestamp(ctx.cmd_buf, {.BOTTOM_OF_PIPE}, ctx.query_pool, 2)
	}

	// Build summed 16-book audio embedding once into buf_dd_embed (shared by both CFG branches)
	bz_embed_q8(ctx.cmd_buf, &eng.bp, eng.w.cb_tables_addr, eng.buf_codes_dev, eng.buf_dd_embed, BREEZE_BB_HIDDEN, NUM_CODEBOOKS)
	vk_barrier_compute(ctx.cmd_buf)

	for br in 0 ..< n_br {
		rc := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_dd_embed - eng.act_buf.addr), dstOffset = vk.DeviceSize(eng.buf_x - eng.act_buf.addr), size = BREEZE_BB_HIDDEN * 4}
		vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.act_buf.handle, 1, &rc)
		vk_barrier_compute(ctx.cmd_buf)

		for li in 0 ..< BREEZE_BB_LAYERS {
			kr := eng.bb_k_base[br] + u64(li) * eng.bb_kv_layer_stride
			vr := eng.bb_v_base[br] + u64(li) * eng.bb_kv_layer_stride
			bz_emit_causal_layer(ctx.cmd_buf, eng, &eng.w.bb_layers[li], kr, vr, 1, eng.bb_pos[br], eng.max_seq,
				BREEZE_BB_HIDDEN, BREEZE_BB_FFN, BREEZE_BB_HEADS, BREEZE_BB_KV_HEADS, BREEZE_BB_HEAD_DIM,
				BREEZE_BB_RMS_EPS, BREEZE_BB_ROPE_BASE, 0)
		}
		bz_rms_q8(ctx.cmd_buf, ps, eng.buf_x, eng.w.bb_out_norm, eng.buf_h_last[br], eng.buf_q8, BREEZE_BB_HIDDEN, 1, BREEZE_BB_RMS_EPS); vk_barrier_compute(ctx.cmd_buf)
		bz_lin_q8(ctx.cmd_buf, ps, sg, eng.w.bb_lm_head_w, eng.buf_q8, eng.buf_bb_logits[br], 1); vk_barrier_compute(ctx.cmd_buf)
		rl := vk.BufferCopy{srcOffset = vk.DeviceSize(eng.buf_bb_logits[br] - eng.act_buf.addr), dstOffset = 0, size = BREEZE_BB_VOCAB * 4}
		vk.CmdCopyBuffer(ctx.cmd_buf, eng.act_buf.handle, eng.bb_logits_host[br].handle, 1, &rl)
	}
	if ctx.query_pool != 0 do vk.CmdWriteTimestamp(ctx.cmd_buf, {.BOTTOM_OF_PIPE}, ctx.query_pool, 3)
	if vk.EndCommandBuffer(ctx.cmd_buf) != .SUCCESS do return .Vulkan_Submit
	if err := vk_submit_and_wait(ctx, ctx.cmd_buf); err != .None do return err
	for br in 0 ..< n_br do eng.bb_pos[br] += 1
	if gpu_ms_out != nil do gpu_ms_out^ = bz_read_ts_ms(ctx, 2, 3)
	return .None
}

// Pre-encodes prompt(s) so warm synthesis loop can run with 0 host heap allocations under Tracking_Allocator!
breeze_prepare_prompts :: proc(eng: ^Breeze_Engine, params: Breeze_Synth_Params) -> (n_cond, n_unc: int, enc_ms: f64, err: Audio_Error) {
	t0 := time.tick_now()
	n_cond, err = breeze_build_prompt(eng, params.text, params.instruction, params.voice, true, eng.prompt_c)
	if err != .None do return 0, 0, 0, err
	if params.cfg_scale != 1.0 {
		n_unc, err = breeze_build_prompt(eng, params.text, params.instruction, params.voice, false, eng.prompt_u)
		if err != .None do return 0, 0, 0, err
	}
	return n_cond, n_unc, time.duration_milliseconds(time.tick_since(t0)), .None
}

@(private = "file")
bz_has_non_finite :: proc "contextless" (s: []f32) -> bool {
	for v in s {
		if math.is_nan(v) || math.is_inf(v) do return true
	}
	return false
}

// Executes prefill + autoregressive loop + 4-frame streaming bundled 12Hz vocoder with 0 warm frame allocs!
breeze_synthesize_prepared_streamed :: proc(
	eng: ^Breeze_Engine,
	voc: ^Vocoder_Engine,
	n_cond, n_unc: int,
	params: Breeze_Synth_Params,
	on_chunk: Pcm_Chunk_Proc,
	cb_ud: rawptr,
	stats: ^Breeze_Synth_Stats = nil,
) -> Audio_Error {
	if eng == nil || voc == nil || n_cond <= 0 do return .Invalid_Arg
	use_cfg := params.cfg_scale != 1.0
	if use_cfg && n_unc <= 0 do return .Invalid_Arg
	if err := vocoder_reset_state(voc); err != .None do return err

	st: Breeze_Synth_Stats
	st.prompt_cond_tokens = n_cond
	st.prompt_unc_tokens = n_unc
	t_total := time.tick_now()

	max_f := params.max_frames
	if max_f <= 0 do max_f = int(eng.tok.cfg.max_tokens)
	avail := int(eng.max_seq) - max(n_cond, n_unc)
	if max_f > avail do max_f = avail
	if max_f <= 0 do return .Invalid_Arg

	t_pf := time.tick_now()
	g_pf := f64(0)
	if err := breeze_bb_prefill(eng, 0, eng.prompt_c[:n_cond * BREEZE_BB_HIDDEN], n_cond, &g_pf); err != .None do return err
	st.backbone_gpu_ms_sum += g_pf
	if use_cfg {
		g_pfu := f64(0)
		if err := breeze_bb_prefill(eng, 1, eng.prompt_u[:n_unc * BREEZE_BB_HIDDEN], n_unc, &g_pfu); err != .None do return err
		st.backbone_gpu_ms_sum += g_pfu
	}
	st.prefill_ms = time.duration_milliseconds(time.tick_since(t_pf))

	hist_len := 0
	chunk_fill := 0
	ttfa_done := false

	sample_bb :: proc(eng: ^Breeze_Engine, use_cfg: bool, p: Breeze_Synth_Params, hist: []i32, subseq: u32) -> (i32, bool) {
		lc := (cast([^]f32)eng.bb_logits_host[0].mapped)[:BREEZE_BB_VOCAB]
		if bz_has_non_finite(lc) do return -1, true
		if use_cfg {
			lu := (cast([^]f32)eng.bb_logits_host[1].mapped)[:BREEZE_BB_VOCAB]
			if bz_has_non_finite(lu) do return -1, true
			for i in 0 ..< BREEZE_BB_VOCAB do eng.comb_logits[i] = lu[i] + p.cfg_scale * (lc[i] - lu[i])
		} else {
			copy(eng.comb_logits, lc)
		}
		// Suppress [2048, 2051), leaving 2051 (backbone EOS) enabled!
		neg_inf := math.inf_f32(-1)
		for i in BREEZE_CB_CODEBOOK ..< BREEZE_AUDIO_VOCAB do eng.comb_logits[i] = neg_inf
		tok := sampler_sample_top_k_p(
			&eng.sampler,
			eng.comb_logits,
			false,
			BREEZE_BB_EOS,
			p.temperature,
			p.top_k,
			p.top_p,
			p.rep_penalty,
			hist,
			p.seed,
			subseq,
		)
		return tok, false
	}

	t_hs := time.tick_now()
	cb0, nf := sample_bb(eng, use_cfg, params, eng.history_buf[:hist_len], 0)
	st.host_sample_ms_sum += time.duration_milliseconds(time.tick_since(t_hs))
	if nf { st.nan_inf_detected = true; if stats != nil do stats^ = st; return .Vulkan_Submit }
	if cb0 < 0 do return .Invalid_Arg

	for step in 0 ..< max_f {
		if cb0 == BREEZE_BB_EOS {
			st.stopped_on_eos = true
			break
		}

		t_d := time.tick_now()
		dg := f64(0)
		dst_c := eng.chunk_codes[chunk_fill * NUM_CODEBOOKS : (chunk_fill + 1) * NUM_CODEBOOKS]
		dd_t := params.temperature <= 0 ? f32(0) : params.dd_temperature
		if err := breeze_depth_step(eng, cb0, use_cfg, params.cfg_scale, params.seed, u32(step * NUM_CODEBOOKS), dd_t, params.dd_top_k, dst_c, &dg); err != .None {
			return err
		}
		st.depth_wall_ms_sum += time.duration_milliseconds(time.tick_since(t_d))
		st.depth_gpu_ms_sum += dg

		all_pad := true
		for c in dst_c {
			if c != BREEZE_CB_PAD { all_pad = false; break }
		}
		if all_pad {
			st.skipped_pad_frames += 1
		} else {
			st.generated_frames += 1
			chunk_fill += 1
			if chunk_fill == MAX_CHUNK_FRAMES {
				t_v := time.tick_now()
				cprof: Chunk_Profile
				if err := vocoder_decode_chunk(voc, eng.chunk_codes, MAX_CHUNK_FRAMES, eng.chunk_pcm, eng.chunk_f32, &cprof); err != .None do return err
				st.vocoder_wall_ms_sum += time.duration_milliseconds(time.tick_since(t_v))
				st.vocoder_gpu_ms_sum += cprof.total_gpu_ms
				if !ttfa_done {
					st.ttfa_ms = time.duration_milliseconds(time.tick_since(t_total))
					ttfa_done = true
				}
				if on_chunk != nil do on_chunk(cb_ud, eng.chunk_pcm, eng.chunk_f32, eng.chunk_codes, MAX_CHUNK_FRAMES)
				chunk_fill = 0
			}
		}

		eng.history_buf[hist_len] = cb0
		hist_len += 1

		if step + 1 < max_f {
			t_b := time.tick_now()
			bg := f64(0)
			if err := breeze_bb_decode_step(eng, use_cfg, &bg); err != .None do return err
			st.backbone_wall_ms_sum += time.duration_milliseconds(time.tick_since(t_b))
			st.backbone_gpu_ms_sum += bg

			t_hs = time.tick_now()
			cb0, nf = sample_bb(eng, use_cfg, params, eng.history_buf[:hist_len], u32((step + 1) * NUM_CODEBOOKS))
			st.host_sample_ms_sum += time.duration_milliseconds(time.tick_since(t_hs))
			if nf { st.nan_inf_detected = true; if stats != nil do stats^ = st; return .Vulkan_Submit }
			if cb0 < 0 do return .Invalid_Arg
		}
	}

	if chunk_fill > 0 {
		t_v := time.tick_now()
		cprof: Chunk_Profile
		ns := chunk_fill * HOP_LENGTH
		if err := vocoder_decode_chunk(voc, eng.chunk_codes[:chunk_fill * NUM_CODEBOOKS], chunk_fill, eng.chunk_pcm[:ns], eng.chunk_f32[:ns], &cprof); err != .None do return err
		st.vocoder_wall_ms_sum += time.duration_milliseconds(time.tick_since(t_v))
		st.vocoder_gpu_ms_sum += cprof.total_gpu_ms
		if !ttfa_done {
			st.ttfa_ms = time.duration_milliseconds(time.tick_since(t_total))
			ttfa_done = true
		}
		if on_chunk != nil do on_chunk(cb_ud, eng.chunk_pcm[:ns], eng.chunk_f32[:ns], eng.chunk_codes[:chunk_fill * NUM_CODEBOOKS], chunk_fill)
	}

	st.total_wall_ms = time.duration_milliseconds(time.tick_since(t_total))
	if stats != nil do stats^ = st
	return .None
}

// Convenience wrapper: prepares prompts + synthesizes streamed audio end-to-end.
breeze_synthesize_streamed :: proc(
	eng: ^Breeze_Engine,
	voc: ^Vocoder_Engine,
	params: Breeze_Synth_Params,
	on_chunk: Pcm_Chunk_Proc,
	cb_ud: rawptr,
	stats: ^Breeze_Synth_Stats = nil,
) -> Audio_Error {
	n_c, n_u, enc_ms, perr := breeze_prepare_prompts(eng, params)
	if perr != .None do return perr
	err := breeze_synthesize_prepared_streamed(eng, voc, n_c, n_u, params, on_chunk, cb_ud, stats)
	if stats != nil {
		stats.encoder_ms = enc_ms
		stats.ttfa_ms += enc_ms
		stats.total_wall_ms += enc_ms
	}
	return err
}
