package bionic_audio

import "base:runtime"
import "core:math"
import "core:mem"
import vk "vendor:vulkan"

// Shared raw-Vulkan 1.3 Qwen3-TTS-Tokenizer-12Hz streaming vocoder.
// Supports both Qwen standalone GGUF (tok_dec.*) and Breeze 2 bundled codec naming (codec.d*).
// Single command buffer submission per chunk, persistent causal left-context rings,
// persistent ConvTranspose1d overlap carries, sliding-window KV ring, 0 warm host allocs.

VOC_NUM_SEM       :: 1
VOC_NUM_ACO       :: 15
VOC_NUM_BOOKS     :: 16
VOC_CB_DIM        :: 256
VOC_TFM_HIDDEN    :: 512
VOC_TFM_FFN       :: 1024
VOC_TFM_HEADS     :: 16
VOC_TFM_KV_HEADS  :: 16
VOC_TFM_HEAD_DIM  :: 64
VOC_TFM_LAYERS    :: 8
VOC_TFM_WINDOW    :: 72
VOC_LATENT_DIM    :: 1024
VOC_DECODER_DIM   :: 1536
VOC_RMS_EPS       :: f32(1e-5)
VOC_LN_EPS        :: f32(1e-6)
VOC_ROPE_THETA    :: f32(10000.0)
VOC_UP_BLOCKS     :: 2
VOC_DAC_BLOCKS    :: 4
VOC_RES_UNITS     :: 3

VOC_UP_STRIDES    :: [VOC_UP_BLOCKS]u32{2, 2}
VOC_DAC_STRIDES   :: [VOC_DAC_BLOCKS]u32{8, 5, 4, 3}
VOC_DAC_CHS       :: [VOC_DAC_BLOCKS + 1]u32{1536, 768, 384, 192, 96}
VOC_RES_DILATIONS :: [VOC_RES_UNITS]u32{1, 3, 9}

Gpu_Tensor :: struct {
	addr:   u64,
	qtype:  Ggml_Type,
	rows:   u32,
	cols:   u32,
	k_size: u32,
}

Gpu_Snake :: struct {
	a_addr:     u64,
	inv_b_addr: u64,
}

Gpu_Tfm_Layer :: struct {
	attn_norm:  u64,
	q_w:        Gpu_Tensor,
	k_w:        Gpu_Tensor,
	v_w:        Gpu_Tensor,
	o_w:        Gpu_Tensor,
	attn_scale: u64,
	ffn_norm:   u64,
	gate_w:     Gpu_Tensor,
	up_w:       Gpu_Tensor,
	down_w:     Gpu_Tensor,
	ffn_scale:  u64,
}

Gpu_Upsample_Block :: struct {
	conv_t_w:  Gpu_Tensor,
	conv_t_b:  u64,
	dw_w:      Gpu_Tensor,
	dw_b:      u64,
	norm_w:    u64,
	norm_b:    u64,
	pw1_w:     Gpu_Tensor,
	pw1_b:     u64,
	pw2_w:     Gpu_Tensor,
	pw2_b:     u64,
	gamma:     u64,
}

Gpu_Res_Unit :: struct {
	act1:     Gpu_Snake,
	c1_w:     Gpu_Tensor,
	c1_b:     u64,
	act2:     Gpu_Snake,
	c2_w:     Gpu_Tensor,
	c2_b:     u64,
	dilation: u32,
}

Gpu_Dac_Block :: struct {
	snake:    Gpu_Snake,
	conv_t_w: Gpu_Tensor,
	conv_t_b: u64,
	res:      [VOC_RES_UNITS]Gpu_Res_Unit,
	in_ch:    u32,
	out_ch:   u32,
	stride:   u32,
	k_size:   u32,
}

Vocoder_Weights :: struct {
	cb_ptrs_addr: u64, // device array of 16 uint64_t BDA codebook addresses
	cb_addrs:     [VOC_NUM_BOOKS]u64,
	vq_first_proj: Gpu_Tensor,
	vq_rest_proj:  Gpu_Tensor,

	pre_conv_w: Gpu_Tensor,
	pre_conv_b: u64,

	tfm_in_w:   Gpu_Tensor,
	tfm_in_b:   u64,
	tfm_layers: [VOC_TFM_LAYERS]Gpu_Tfm_Layer,
	tfm_norm:   u64,
	tfm_out_w:  Gpu_Tensor,
	tfm_out_b:  u64,

	upsample:   [VOC_UP_BLOCKS]Gpu_Upsample_Block,

	dec_pre_w:  Gpu_Tensor,
	dec_pre_b:  u64,
	dec_blocks: [VOC_DAC_BLOCKS]Gpu_Dac_Block,
	dec_snake_post: Gpu_Snake,
	dec_post_w: Gpu_Tensor,
	dec_post_b: u64,

	slab:           Vk_Slab,
	uploaded_bytes: u64,
}

Ring_Ref :: struct {
	addr:     u64,
	left_ctx: u32,
	channels: u32,
}

Vocoder_Engine :: struct {
	ctx:              ^Vk_Context,
	pipes:            Pipeline_Set,
	w:                Vocoder_Weights,

	max_batch_frames: u32,
	kv_ring_slots:    u32,
	pos:              u32,

	// Persistent state buffer (zeroed on reset)
	state_buf:        Vk_Buffer,
	pre_conv_ring:    Ring_Ref,
	up_dw_ring:       [VOC_UP_BLOCKS]Ring_Ref,
	dec_pre_ring:     Ring_Ref,
	dec_carry:        [VOC_DAC_BLOCKS]Ring_Ref,
	dec_ru_ring:      [VOC_DAC_BLOCKS][VOC_RES_UNITS]Ring_Ref,
	dec_post_ring:    Ring_Ref,
	k_ring_base:      u64,
	v_ring_base:      u64,
	kv_layer_stride:  u64,

	// Scratch activation buffer (DEVICE_LOCAL, BDA)
	act_buf:          Vk_Buffer,
	codes_dev_addr:   u64,
	buf_a_addr:       u64,
	buf_b_addr:       u64,
	buf_skip_addr:    u64,
	buf_tmp_addr:     u64,
	buf_aux_addr:     u64,
	buf_q_addr:       u64,
	buf_k_addr:       u64,
	buf_v_addr:       u64,
	buf_q8_addr:      u64,
	buf_ring_scr_addr: u64,
	buf_tail_addr:    u64,
	buf_pcm_addr:     u64,

	// Host-visible pre-mapped I/O buffers (0 allocs per chunk)
	codes_host:       Vk_Buffer,
	pcm_host:         Vk_Buffer,
	f32_host:         Vk_Buffer,
}

@(private = "file")
slab_upload_bytes :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, raw: []u8) -> (addr: u64, err: Audio_Error) {
	off := align_up(slab.used, 256)
	if off + u64(len(raw)) > slab.buf.size do return 0, .Vulkan_Alloc
	if err = vk_copy_to_device(ctx, slab.buf.handle, off, raw); err != .None do return 0, err
	slab.used = off + u64(len(raw))
	return slab.buf.addr + off, .None
}

@(private = "file")
read_tensor_raw :: proc(r: ^File_Reader, g: ^Gguf_Info, name: string) -> (td: ^Gguf_Tensor_Desc, raw: []u8, err: Audio_Error) {
	idx, ok := g.tensor_map[name]
	if !ok do return nil, nil, .Missing_Tensor
	td = &g.tensors[idx]
	raw = make([]u8, int(td.n_bytes))
	if rerr := file_read_at_raw(r.handle, r.event, g.data_offset + td.offset, raw_data(raw), td.n_bytes); rerr != .None {
		delete(raw)
		return nil, nil, rerr
	}
	return td, raw, .None
}

// Repack GGML Conv1d [K, IC, OC] -> coalesced [OC, K, IC] keeping F16/F32 dtype.
@(private = "file")
upload_conv1d_repacked :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, name: string, out_ch_expect, in_ch_expect, k_expect: u32) -> (gt: Gpu_Tensor, err: Audio_Error) {
	td, raw, rerr := read_tensor_raw(r, g, name)
	if rerr != .None do return {}, rerr
	defer delete(raw)
	k := td.dims[0]
	ic := td.dims[1]
	oc := td.n_dims >= 3 ? td.dims[2] : 1
	if u32(oc) != out_ch_expect || u32(ic) != in_ch_expect || u32(k) != k_expect {
		return {}, .Bad_Gguf
	}
	packed := make([]u8, len(raw))
	defer delete(packed)
	if td.qtype == .F16 {
		src := (cast([^]u16)raw_data(raw))[:oc * ic * k]
		dst := (cast([^]u16)raw_data(packed))[:oc * ic * k]
		for o in 0 ..< oc {
			for i in 0 ..< ic {
				for kk in 0 ..< k {
					dst[(o * k + kk) * ic + i] = src[(o * ic + i) * k + kk]
				}
			}
		}
	} else if td.qtype == .F32 {
		src := (cast([^]u32)raw_data(raw))[:oc * ic * k]
		dst := (cast([^]u32)raw_data(packed))[:oc * ic * k]
		for o in 0 ..< oc {
			for i in 0 ..< ic {
				for kk in 0 ..< k {
					dst[(o * k + kk) * ic + i] = src[(o * ic + i) * k + kk]
				}
			}
		}
	} else {
		return {}, .Unsupported_Quant
	}
	addr, uerr := slab_upload_bytes(ctx, slab, packed)
	if uerr != .None do return {}, uerr
	return Gpu_Tensor{addr = addr, qtype = td.qtype, rows = u32(oc), cols = u32(ic), k_size = u32(k)}, .None
}

// Repack GGML ConvTranspose1d [K, OC, IC] -> coalesced [OC, K, IC] keeping F16/F32 dtype.
@(private = "file")
upload_convt1d_repacked :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, name: string, out_ch_expect, in_ch_expect, k_expect: u32) -> (gt: Gpu_Tensor, err: Audio_Error) {
	td, raw, rerr := read_tensor_raw(r, g, name)
	if rerr != .None do return {}, rerr
	defer delete(raw)
	k := td.dims[0]
	oc := td.dims[1]
	ic := td.dims[2]
	if u32(oc) != out_ch_expect || u32(ic) != in_ch_expect || u32(k) != k_expect {
		return {}, .Bad_Gguf
	}
	packed := make([]u8, len(raw))
	defer delete(packed)
	if td.qtype == .F16 {
		src := (cast([^]u16)raw_data(raw))[:oc * ic * k]
		dst := (cast([^]u16)raw_data(packed))[:oc * ic * k]
		for i in 0 ..< ic {
			for o in 0 ..< oc {
				for kk in 0 ..< k {
					dst[(o * k + kk) * ic + i] = src[(i * oc + o) * k + kk]
				}
			}
		}
	} else if td.qtype == .F32 {
		src := (cast([^]u32)raw_data(raw))[:oc * ic * k]
		dst := (cast([^]u32)raw_data(packed))[:oc * ic * k]
		for i in 0 ..< ic {
			for o in 0 ..< oc {
				for kk in 0 ..< k {
					dst[(o * k + kk) * ic + i] = src[(i * oc + o) * k + kk]
				}
			}
		}
	} else {
		return {}, .Unsupported_Quant
	}
	addr, uerr := slab_upload_bytes(ctx, slab, packed)
	if uerr != .None do return {}, uerr
	return Gpu_Tensor{addr = addr, qtype = td.qtype, rows = u32(oc), cols = u32(ic), k_size = u32(k)}, .None
}

@(private = "file")
upload_linear :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, name: string) -> (gt: Gpu_Tensor, err: Audio_Error) {
	td, raw, rerr := read_tensor_raw(r, g, name)
	if rerr != .None do return {}, rerr
	defer delete(raw)
	if td.qtype != .Q8_0 && td.qtype != .F32 && td.qtype != .F16 do return {}, .Unsupported_Quant
	cols := td.n_dims == 3 && td.dims[0] == 1 ? td.dims[1] : td.dims[0]
	rows := td.n_dims == 3 && td.dims[0] == 1 ? td.dims[2] : td.dims[1]
	addr, uerr := slab_upload_bytes(ctx, slab, raw)
	if uerr != .None do return {}, uerr
	return Gpu_Tensor{addr = addr, qtype = td.qtype, rows = u32(rows), cols = u32(cols), k_size = 1}, .None
}

@(private = "file")
upload_f32_vec :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, name: string) -> (addr: u64, err: Audio_Error) {
	td, raw, rerr := read_tensor_raw(r, g, name)
	if rerr != .None do return 0, rerr
	defer delete(raw)
	if td.qtype != .F32 do return 0, .Unsupported_Quant
	return slab_upload_bytes(ctx, slab, raw)
}

@(private = "file")
upload_snake :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, alpha_name, beta_name: string) -> (s: Gpu_Snake, err: Audio_Error) {
	ta, raw_a, ea := read_tensor_raw(r, g, alpha_name)
	if ea != .None do return {}, ea
	defer delete(raw_a)
	tb, raw_b, eb := read_tensor_raw(r, g, beta_name)
	if eb != .None do return {}, eb
	defer delete(raw_b)
	if ta.qtype != .F32 || tb.qtype != .F32 || ta.dims[0] != tb.dims[0] do return {}, .Bad_Gguf

	c := int(ta.dims[0])
	sa := (cast([^]f32)raw_data(raw_a))[:c]
	sb := (cast([^]f32)raw_data(raw_b))[:c]
	fa := make([]f32, c)
	defer delete(fa)
	fb := make([]f32, c)
	defer delete(fb)
	for i in 0 ..< c {
		fa[i] = math.exp(sa[i])
		fb[i] = 1.0 / (math.exp(sb[i]) + 1e-9)
	}
	a_addr, e1 := slab_upload_bytes(ctx, slab, mem.slice_to_bytes(fa))
	if e1 != .None do return {}, e1
	b_addr, e2 := slab_upload_bytes(ctx, slab, mem.slice_to_bytes(fb))
	if e2 != .None do return {}, e2
	return Gpu_Snake{a_addr = a_addr, inv_b_addr = b_addr}, .None
}

// Loads Qwen3-TTS-Tokenizer-12Hz decoder weights (tok_dec.*) via zero-mmap OVERLAPPED ReadFile.
vocoder_init :: proc(ctx: ^Vk_Context, pipes: Pipeline_Set, gguf_path: string, max_batch_frames: u32 = 64) -> (eng: ^Vocoder_Engine, err: Audio_Error) {
	g, gerr := gguf_probe_file(gguf_path)
	if gerr != .None do return nil, gerr
	defer gguf_info_destroy(&g)

	r, oerr := file_reader_open(gguf_path)
	if oerr != .None do return nil, oerr
	defer file_reader_close(&r)

	eng = new(Vocoder_Engine)
	eng.ctx = ctx
	eng.pipes = pipes
	eng.max_batch_frames = max_batch_frames
	eng.kv_ring_slots = max(u32(80), max_batch_frames + 8)
	defer if err != .None {
		vocoder_destroy(eng)
		eng = nil
	}

	// Calculate total decoder tensor bytes (tok_dec.* only) + alignment slack.
	total_dec_bytes: u64 = 0
	for &t in g.tensors {
		if len(t.name) > 8 && t.name[:8] == "tok_dec." {
			total_dec_bytes += align_up(t.n_bytes, 256)
		}
	}
	if total_dec_bytes == 0 do return eng, .Missing_Tensor
	slab_cap := align_up(total_dec_bytes + 4 * 1024 * 1024, 4096)
	sb, serr := vk_buffer_create(ctx, slab_cap, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	if serr != .None do return eng, serr
	eng.w.slab = Vk_Slab{buf = sb, used = 0}

	import_fmt_buf: [160]u8
	fmt_name :: proc(buf: []u8, prefix: string, idx: int, suffix: string) -> string {
		pos := 0
		copy(buf[pos:], prefix); pos += len(prefix)
		if idx >= 0 {
			tmp: [16]u8
			ti := 0
			v := idx
			if v == 0 { tmp[ti] = '0'; ti += 1 }
			for v > 0 { tmp[ti] = u8('0' + (v % 10)); ti += 1; v /= 10 }
			for j := ti - 1; j >= 0; j -= 1 { buf[pos] = tmp[j]; pos += 1 }
		}
		copy(buf[pos:], suffix); pos += len(suffix)
		return string(buf[:pos])
	}
	fmt_name2 :: proc(buf: []u8, p1: string, i1: int, p2: string, i2: int, p3: string) -> string {
		s1 := fmt_name(buf, p1, i1, p2)
		pos := len(s1)
		tmp: [16]u8
		ti := 0
		v := i2
		if v == 0 { tmp[ti] = '0'; ti += 1 }
		for v > 0 { tmp[ti] = u8('0' + (v % 10)); ti += 1; v /= 10 }
		for j := ti - 1; j >= 0; j -= 1 { buf[pos] = tmp[j]; pos += 1 }
		copy(buf[pos:], p3); pos += len(p3)
		return string(buf[:pos])
	}

	// 1. Split RVQ codebooks & projections
	if eng.w.cb_addrs[0], err = upload_f32_vec(ctx, &eng.w.slab, &r, &g, "tok_dec.vq_first.0.codebook"); err != .None do return eng, err
	for k in 0 ..< VOC_NUM_ACO {
		nm := fmt_name(import_fmt_buf[:], "tok_dec.vq_rest.", k, ".codebook")
		if eng.w.cb_addrs[1 + k], err = upload_f32_vec(ctx, &eng.w.slab, &r, &g, nm); err != .None do return eng, err
	}
	if eng.w.cb_ptrs_addr, err = slab_upload_bytes(ctx, &eng.w.slab, mem.slice_to_bytes(eng.w.cb_addrs[:])); err != .None do return eng, err
	if eng.w.vq_first_proj, err = upload_linear(ctx, &eng.w.slab, &r, &g, "tok_dec.vq_first.output_proj.weight"); err != .None do return eng, err
	if eng.w.vq_rest_proj, err  = upload_linear(ctx, &eng.w.slab, &r, &g, "tok_dec.vq_rest.output_proj.weight"); err != .None do return eng, err

	// 2. pre_conv (k=3, 512 -> 1024)
	if eng.w.pre_conv_w, err = upload_conv1d_repacked(ctx, &eng.w.slab, &r, &g, "tok_dec.pre_conv.weight", VOC_LATENT_DIM, VOC_TFM_HIDDEN, 3); err != .None do return eng, err
	if eng.w.pre_conv_b, err = upload_f32_vec(ctx, &eng.w.slab, &r, &g, "tok_dec.pre_conv.bias"); err != .None do return eng, err

	// 3. 8L pre_tfm
	if eng.w.tfm_in_w, err  = upload_linear(ctx, &eng.w.slab, &r, &g, "tok_dec.pre_tfm.input_proj.weight"); err != .None do return eng, err
	if eng.w.tfm_in_b, err  = upload_f32_vec(ctx, &eng.w.slab, &r, &g, "tok_dec.pre_tfm.input_proj.bias"); err != .None do return eng, err
	if eng.w.tfm_norm, err  = upload_f32_vec(ctx, &eng.w.slab, &r, &g, "tok_dec.pre_tfm.norm.weight"); err != .None do return eng, err
	if eng.w.tfm_out_w, err = upload_linear(ctx, &eng.w.slab, &r, &g, "tok_dec.pre_tfm.output_proj.weight"); err != .None do return eng, err
	if eng.w.tfm_out_b, err = upload_f32_vec(ctx, &eng.w.slab, &r, &g, "tok_dec.pre_tfm.output_proj.bias"); err != .None do return eng, err

	for li in 0 ..< VOC_TFM_LAYERS {
		l := &eng.w.tfm_layers[li]
		if l.attn_norm, err  = upload_f32_vec(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.pre_tfm.blk.", li, ".attn_norm.weight")); err != .None do return eng, err
		if l.q_w, err        = upload_linear(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.pre_tfm.blk.", li, ".attn_q.weight")); err != .None do return eng, err
		if l.k_w, err        = upload_linear(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.pre_tfm.blk.", li, ".attn_k.weight")); err != .None do return eng, err
		if l.v_w, err        = upload_linear(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.pre_tfm.blk.", li, ".attn_v.weight")); err != .None do return eng, err
		if l.o_w, err        = upload_linear(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.pre_tfm.blk.", li, ".attn_output.weight")); err != .None do return eng, err
		if l.attn_scale, err = upload_f32_vec(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.pre_tfm.blk.", li, ".attn_scale")); err != .None do return eng, err
		if l.ffn_norm, err   = upload_f32_vec(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.pre_tfm.blk.", li, ".ffn_norm.weight")); err != .None do return eng, err
		if l.gate_w, err     = upload_linear(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.pre_tfm.blk.", li, ".ffn_gate.weight")); err != .None do return eng, err
		if l.up_w, err       = upload_linear(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.pre_tfm.blk.", li, ".ffn_up.weight")); err != .None do return eng, err
		if l.down_w, err     = upload_linear(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.pre_tfm.blk.", li, ".ffn_down.weight")); err != .None do return eng, err
		if l.ffn_scale, err  = upload_f32_vec(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.pre_tfm.blk.", li, ".ffn_scale")); err != .None do return eng, err
	}

	// 4. Upsample 2x (TransConv k=2,s=2 + ConvNeXt dw k=7)
	for ui in 0 ..< VOC_UP_BLOCKS {
		u := &eng.w.upsample[ui]
		if u.conv_t_w, err = upload_convt1d_repacked(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.upsample.", ui, ".conv.weight"), VOC_LATENT_DIM, VOC_LATENT_DIM, 2); err != .None do return eng, err
		if u.conv_t_b, err = upload_f32_vec(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.upsample.", ui, ".conv.bias")); err != .None do return eng, err
		// dwconv weight is [7, 1, 1024] in GGML = already [1024, 7]
		td, raw, rerr := read_tensor_raw(&r, &g, fmt_name(import_fmt_buf[:], "tok_dec.upsample.", ui, ".dwconv.weight"))
		if rerr != .None do return eng, rerr
		if td.qtype != .F16 && td.qtype != .F32 { delete(raw); return eng, .Unsupported_Quant }
		dw_addr, uerr := slab_upload_bytes(ctx, &eng.w.slab, raw)
		delete(raw)
		if uerr != .None do return eng, uerr
		u.dw_w = Gpu_Tensor{addr = dw_addr, qtype = td.qtype, rows = VOC_LATENT_DIM, cols = 1, k_size = 7}
		if u.dw_b, err   = upload_f32_vec(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.upsample.", ui, ".dwconv.bias")); err != .None do return eng, err
		if u.norm_w, err = upload_f32_vec(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.upsample.", ui, ".norm.weight")); err != .None do return eng, err
		if u.norm_b, err = upload_f32_vec(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.upsample.", ui, ".norm.bias")); err != .None do return eng, err
		if u.pw1_w, err  = upload_linear(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.upsample.", ui, ".pwconv1.weight")); err != .None do return eng, err
		if u.pw1_b, err  = upload_f32_vec(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.upsample.", ui, ".pwconv1.bias")); err != .None do return eng, err
		if u.pw2_w, err  = upload_linear(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.upsample.", ui, ".pwconv2.weight")); err != .None do return eng, err
		if u.pw2_b, err  = upload_f32_vec(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.upsample.", ui, ".pwconv2.bias")); err != .None do return eng, err
		if u.gamma, err  = upload_f32_vec(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.upsample.", ui, ".gamma")); err != .None do return eng, err
	}

	// 5. DAC SeaNet Decoder (1024 -> 1536 -> 768 -> 384 -> 192 -> 96 -> 1)
	if eng.w.dec_pre_w, err = upload_conv1d_repacked(ctx, &eng.w.slab, &r, &g, "tok_dec.dec.0.conv.weight", VOC_DECODER_DIM, VOC_LATENT_DIM, 7); err != .None do return eng, err
	if eng.w.dec_pre_b, err = upload_f32_vec(ctx, &eng.w.slab, &r, &g, "tok_dec.dec.0.conv.bias"); err != .None do return eng, err

	strides := VOC_DAC_STRIDES
	chs := VOC_DAC_CHS
	dils := VOC_RES_DILATIONS
	for bi in 0 ..< VOC_DAC_BLOCKS {
		b := &eng.w.dec_blocks[bi]
		b.in_ch = chs[bi]
		b.out_ch = chs[bi + 1]
		b.stride = strides[bi]
		b.k_size = 2 * strides[bi]
		py := bi + 1

		a_nm := fmt_name(import_fmt_buf[:], "tok_dec.dec.", py, ".snake.alpha")
		b_buf2: [160]u8
		b_nm := fmt_name(b_buf2[:], "tok_dec.dec.", py, ".snake.beta")
		if b.snake, err = upload_snake(ctx, &eng.w.slab, &r, &g, a_nm, b_nm); err != .None do return eng, err
		if b.conv_t_w, err = upload_convt1d_repacked(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.dec.", py, ".conv_t.weight"), b.out_ch, b.in_ch, b.k_size); err != .None do return eng, err
		if b.conv_t_b, err = upload_f32_vec(ctx, &eng.w.slab, &r, &g, fmt_name(import_fmt_buf[:], "tok_dec.dec.", py, ".conv_t.bias")); err != .None do return eng, err

		for ri in 0 ..< VOC_RES_UNITS {
			ru := &b.res[ri]
			ru.dilation = dils[ri]
			an1 := fmt_name2(import_fmt_buf[:], "tok_dec.dec.", py, ".res.", ri, ".act1.alpha")
			bn1 := fmt_name2(b_buf2[:], "tok_dec.dec.", py, ".res.", ri, ".act1.beta")
			if ru.act1, err = upload_snake(ctx, &eng.w.slab, &r, &g, an1, bn1); err != .None do return eng, err
			if ru.c1_w, err = upload_conv1d_repacked(ctx, &eng.w.slab, &r, &g, fmt_name2(import_fmt_buf[:], "tok_dec.dec.", py, ".res.", ri, ".conv1.weight"), b.out_ch, b.out_ch, 7); err != .None do return eng, err
			if ru.c1_b, err = upload_f32_vec(ctx, &eng.w.slab, &r, &g, fmt_name2(import_fmt_buf[:], "tok_dec.dec.", py, ".res.", ri, ".conv1.bias")); err != .None do return eng, err
			an2 := fmt_name2(import_fmt_buf[:], "tok_dec.dec.", py, ".res.", ri, ".act2.alpha")
			bn2 := fmt_name2(b_buf2[:], "tok_dec.dec.", py, ".res.", ri, ".act2.beta")
			if ru.act2, err = upload_snake(ctx, &eng.w.slab, &r, &g, an2, bn2); err != .None do return eng, err
			if ru.c2_w, err = upload_linear(ctx, &eng.w.slab, &r, &g, fmt_name2(import_fmt_buf[:], "tok_dec.dec.", py, ".res.", ri, ".conv2.weight")); err != .None do return eng, err
			if ru.c2_b, err = upload_f32_vec(ctx, &eng.w.slab, &r, &g, fmt_name2(import_fmt_buf[:], "tok_dec.dec.", py, ".res.", ri, ".conv2.bias")); err != .None do return eng, err
		}
	}
	if eng.w.dec_snake_post, err = upload_snake(ctx, &eng.w.slab, &r, &g, "tok_dec.dec.5.snake.alpha", "tok_dec.dec.5.snake.beta"); err != .None do return eng, err
	if eng.w.dec_post_w, err = upload_conv1d_repacked(ctx, &eng.w.slab, &r, &g, "tok_dec.dec.6.conv.weight", 1, 96, 7); err != .None do return eng, err
	if eng.w.dec_post_b, err = upload_f32_vec(ctx, &eng.w.slab, &r, &g, "tok_dec.dec.6.conv.bias"); err != .None do return eng, err
	eng.w.uploaded_bytes = eng.w.slab.used

	// 6. Persistent causal streaming state buffer
	alloc_sub :: proc(off: ^u64, bytes: u64) -> u64 {
		at := align_up(off^, 256)
		off^ = at + bytes
		return at
	}
	s_off: u64 = 0
	pre_r := alloc_sub(&s_off, 2 * VOC_TFM_HIDDEN * 4)
	up_r: [VOC_UP_BLOCKS]u64
	for ui in 0 ..< VOC_UP_BLOCKS do up_r[ui] = alloc_sub(&s_off, 6 * VOC_LATENT_DIM * 4)
	dec_pre_r := alloc_sub(&s_off, 6 * VOC_LATENT_DIM * 4)
	dec_carry_r: [VOC_DAC_BLOCKS]u64
	dec_ru_r: [VOC_DAC_BLOCKS][VOC_RES_UNITS]u64
	for bi in 0 ..< VOC_DAC_BLOCKS {
		dec_carry_r[bi] = alloc_sub(&s_off, u64(strides[bi]) * u64(chs[bi + 1]) * 4)
		for ri in 0 ..< VOC_RES_UNITS {
			lctx := u64(6 * dils[ri])
			dec_ru_r[bi][ri] = alloc_sub(&s_off, lctx * u64(chs[bi + 1]) * 4)
		}
	}
	dec_post_r := alloc_sub(&s_off, 6 * 96 * 4)
	eng.kv_layer_stride = u64(eng.kv_ring_slots) * (VOC_TFM_KV_HEADS * VOC_TFM_HEAD_DIM) * 4
	k_ring_off := alloc_sub(&s_off, eng.kv_layer_stride * VOC_TFM_LAYERS)
	v_ring_off := alloc_sub(&s_off, eng.kv_layer_stride * VOC_TFM_LAYERS)

	if eng.state_buf, err = vk_buffer_create(ctx, s_off, {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true); err != .None do return eng, err
	sb_base := eng.state_buf.addr
	eng.pre_conv_ring = Ring_Ref{addr = sb_base + pre_r, left_ctx = 2, channels = VOC_TFM_HIDDEN}
	for ui in 0 ..< VOC_UP_BLOCKS do eng.up_dw_ring[ui] = Ring_Ref{addr = sb_base + up_r[ui], left_ctx = 6, channels = VOC_LATENT_DIM}
	eng.dec_pre_ring = Ring_Ref{addr = sb_base + dec_pre_r, left_ctx = 6, channels = VOC_LATENT_DIM}
	for bi in 0 ..< VOC_DAC_BLOCKS {
		eng.dec_carry[bi] = Ring_Ref{addr = sb_base + dec_carry_r[bi], left_ctx = strides[bi], channels = chs[bi + 1]}
		for ri in 0 ..< VOC_RES_UNITS {
			eng.dec_ru_ring[bi][ri] = Ring_Ref{addr = sb_base + dec_ru_r[bi][ri], left_ctx = 6 * dils[ri], channels = chs[bi + 1]}
		}
	}
	eng.dec_post_ring = Ring_Ref{addr = sb_base + dec_post_r, left_ctx = 6, channels = 96}
	eng.k_ring_base = sb_base + k_ring_off
	eng.v_ring_base = sb_base + v_ring_off

	// 7. Activation scratch buffer (sized for max_batch_frames)
	// Peak intermediate at dec.4 = max_batch_frames * 1920 * 96 floats
	max_act_floats := u64(max_batch_frames) * HOP_LENGTH * 96
	max_up_floats  := u64(max_batch_frames) * 4 * 4096 // pwconv1
	main_bytes     := max(max_act_floats, max_up_floats) * 4
	tfm_bytes      := u64(max_batch_frames) * 1024 * 4
	q8_bytes       := u64(max_batch_frames) * 4 * (4096 / 32) * 36
	pcm_bytes      := align_up(u64(max_batch_frames) * HOP_LENGTH * 2, 4)

	a_off: u64 = 0
	codes_o := alloc_sub(&a_off, u64(max_batch_frames) * VOC_NUM_BOOKS * 4)
	ba_o    := alloc_sub(&a_off, main_bytes)
	bb_o    := alloc_sub(&a_off, main_bytes)
	bs_o    := alloc_sub(&a_off, main_bytes)
	bt_o    := alloc_sub(&a_off, max_up_floats * 4)
	baux_o  := alloc_sub(&a_off, max_up_floats * 4)
	bq_o    := alloc_sub(&a_off, tfm_bytes)
	bk_o    := alloc_sub(&a_off, tfm_bytes)
	bv_o    := alloc_sub(&a_off, tfm_bytes)
	bq8_o   := alloc_sub(&a_off, q8_bytes)
	brs_o   := alloc_sub(&a_off, 54 * 768 * 4) // largest ring update scratch (dec.1.res.2 = 54*768? wait: dec.1 is 768 ch, L=54 => 162 KiB)
	btail_o := alloc_sub(&a_off, 8 * 768 * 4)  // largest ConvT tail (dec.1 = 8*768)
	bpcm_o  := alloc_sub(&a_off, pcm_bytes)

	if eng.act_buf, err = vk_buffer_create(ctx, a_off, {.STORAGE_BUFFER, .TRANSFER_DST, .TRANSFER_SRC}, {.DEVICE_LOCAL}, true); err != .None do return eng, err
	ab := eng.act_buf.addr
	eng.codes_dev_addr    = ab + codes_o
	eng.buf_a_addr        = ab + ba_o
	eng.buf_b_addr        = ab + bb_o
	eng.buf_skip_addr     = ab + bs_o
	eng.buf_tmp_addr      = ab + bt_o
	eng.buf_aux_addr      = ab + baux_o
	eng.buf_q_addr        = ab + bq_o
	eng.buf_k_addr        = ab + bk_o
	eng.buf_v_addr        = ab + bv_o
	eng.buf_q8_addr       = ab + bq8_o
	eng.buf_ring_scr_addr = ab + brs_o
	eng.buf_tail_addr     = ab + btail_o
	eng.buf_pcm_addr      = ab + bpcm_o

	// 8. Pre-mapped host-visible I/O buffers (0 allocs during steady-state streaming)
	c_host_sz := max(u64(max_batch_frames) * VOC_NUM_BOOKS * 4, u64(256))
	p_host_sz := max(pcm_bytes, u64(256))
	f_host_sz := max(u64(max_batch_frames) * HOP_LENGTH * 4, u64(256))
	if eng.codes_host, err = vk_buffer_create(ctx, c_host_sz, {.TRANSFER_SRC}, {.HOST_VISIBLE, .HOST_COHERENT}, false); err != .None do return eng, err
	if eng.pcm_host, err   = vk_buffer_create(ctx, p_host_sz, {.TRANSFER_DST}, {.HOST_VISIBLE, .HOST_COHERENT}, false); err != .None do return eng, err
	if eng.f32_host, err   = vk_buffer_create(ctx, f_host_sz, {.TRANSFER_DST}, {.HOST_VISIBLE, .HOST_COHERENT}, false); err != .None do return eng, err

	mp: rawptr
	if vk.MapMemory(ctx.device, eng.codes_host.memory, 0, vk.DeviceSize(c_host_sz), {}, &mp) != .SUCCESS do return eng, .Vulkan_Alloc
	eng.codes_host.mapped = cast([^]u8)mp
	if vk.MapMemory(ctx.device, eng.pcm_host.memory, 0, vk.DeviceSize(p_host_sz), {}, &mp) != .SUCCESS do return eng, .Vulkan_Alloc
	eng.pcm_host.mapped = cast([^]u8)mp
	if vk.MapMemory(ctx.device, eng.f32_host.memory, 0, vk.DeviceSize(f_host_sz), {}, &mp) != .SUCCESS do return eng, .Vulkan_Alloc
	eng.f32_host.mapped = cast([^]u8)mp

	if err = vocoder_reset_state(eng); err != .None do return eng, err
	return eng, .None
}

vocoder_destroy :: proc(eng: ^Vocoder_Engine) {
	if eng == nil do return
	ctx := eng.ctx
	if ctx != nil && ctx.device != nil {
		_ = vk.DeviceWaitIdle(ctx.device)
		vk_buffer_destroy(ctx, &eng.f32_host)
		vk_buffer_destroy(ctx, &eng.pcm_host)
		vk_buffer_destroy(ctx, &eng.codes_host)
		vk_buffer_destroy(ctx, &eng.act_buf)
		vk_buffer_destroy(ctx, &eng.state_buf)
		vk_buffer_destroy(ctx, &eng.w.slab.buf)
	}
	free(eng)
}

vocoder_reset_state :: proc(eng: ^Vocoder_Engine) -> Audio_Error {
	eng.pos = 0
	return vk_fill_zero(eng.ctx, eng.state_buf.handle, 0, eng.state_buf.size)
}

@(private = "file")
emit_linear :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, sg: u32, w: Gpu_Tensor, x_addr, bias_addr, scale_addr, out_addr: u64, t_frames: u32, add_out := false) {
	kind: Shader_Kind
	#partial switch w.qtype {
	case .Q8_0: kind = .Linear_Q8_0
	case .F32:  kind = .Linear_F32
	case .F16:  kind = .Linear_F16
	}
	pc := PC_Linear{
		w_addr     = w.addr,
		x_addr     = x_addr,
		bias_addr  = bias_addr,
		scale_addr = scale_addr,
		out_addr   = out_addr,
		cols       = w.cols,
		rows       = w.rows,
		t_frames   = t_frames,
		add_out    = add_out ? 1 : 0,
	}
	rpw := max(u32(128) / max(sg, 1), 1)
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[kind])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, t_frames, (w.rows + rpw - 1) / rpw, 1)
}

@(private = "file")
emit_quant_q8_1 :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, x_addr, out_addr: u64, n: u32) {
	pc := PC_Quant_Q8_1{x_addr = x_addr, out_addr = out_addr, n = n}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Quant_Q8_1])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	n_blks := n >> 5
	vk.CmdDispatch(cmd, (n_blks + 3) / 4, 1, 1)
}

@(private = "file")
emit_rmsnorm_q8_1 :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, x_addr, w_addr, out_q8_addr: u64, n, num_vecs: u32, eps: f32) {
	pc := PC_RMSNorm_Q8_1{x_addr = x_addr, w_addr = w_addr, out_f32_addr = 0, out_q8_addr = out_q8_addr, n = n, num_vecs = num_vecs, eps = eps}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.RMSNorm_Q8_1])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, num_vecs, 1, 1)
}

@(private = "file")
emit_causal_conv1d_and_update :: proc(
	cmd: vk.CommandBuffer,
	ps: ^Pipeline_Set,
	sg: u32,
	x_addr: u64,
	ring: Ring_Ref,
	ring_scr_addr: u64,
	w: Gpu_Tensor,
	b_addr: u64,
	out_addr: u64,
	t_frames: u32,
	dilation: u32,
	depthwise: bool,
) {
	pc := PC_Conv1D{
		x_addr    = x_addr,
		ring_addr = ring.addr,
		w_addr    = w.addr,
		b_addr    = b_addr,
		out_addr  = out_addr,
		t_frames  = t_frames,
		in_ch     = ring.channels,
		out_ch    = w.rows,
		k_size    = w.k_size,
		dilation  = dilation,
		mode      = depthwise ? 1 : 0,
		w_dtype   = w.qtype == .F16 ? 1 : 0,
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Conv1D])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	if depthwise {
		vk.CmdDispatch(cmd, t_frames, (w.rows + 127) / 128, 1)
	} else {
		rpw := max(u32(128) / max(sg, 1), 1)
		vk.CmdDispatch(cmd, t_frames, (w.rows + rpw - 1) / rpw, 1)
	}
	vk_barrier_compute(cmd)

	if ring.left_ctx > 0 {
		total := ring.left_ctx * ring.channels
		groups := (total + 127) / 128
		if t_frames >= ring.left_ctx {
			// Safe direct overwrite: no element of old ring is read!
			pu := PC_Ring_Update{ring_addr = ring.addr, x_addr = x_addr, dst_addr = ring.addr, left_ctx = ring.left_ctx, t_frames = t_frames, channels = ring.channels, phase = 0}
			vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Ring_Update])
			vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pu)), &pu)
			vk.CmdDispatch(cmd, groups, 1, 1)
		} else {
			pu0 := PC_Ring_Update{ring_addr = ring.addr, x_addr = x_addr, dst_addr = ring_scr_addr, left_ctx = ring.left_ctx, t_frames = t_frames, channels = ring.channels, phase = 0}
			vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Ring_Update])
			vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pu0)), &pu0)
			vk.CmdDispatch(cmd, groups, 1, 1)
			vk_barrier_compute(cmd)
			pu1 := PC_Ring_Update{ring_addr = ring.addr, x_addr = ring_scr_addr, dst_addr = ring.addr, left_ctx = ring.left_ctx, t_frames = t_frames, channels = ring.channels, phase = 1}
			vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pu1)), &pu1)
			vk.CmdDispatch(cmd, groups, 1, 1)
		}
		vk_barrier_compute(cmd)
	}
}

@(private = "file")
emit_convt1d_and_carry :: proc(
	cmd: vk.CommandBuffer,
	ps: ^Pipeline_Set,
	sg: u32,
	state_buf_handle: vk.Buffer,
	state_buf_base: u64,
	act_buf_handle: vk.Buffer,
	act_buf_base: u64,
	x_addr: u64,
	carry: Ring_Ref,
	tail_addr: u64,
	w: Gpu_Tensor,
	b_addr: u64,
	out_addr: u64,
	t_frames: u32,
	stride: u32,
) {
	trim := w.k_size - stride
	emit := t_frames * stride
	pc := PC_ConvT1D{
		x_addr     = x_addr,
		carry_addr = trim > 0 ? carry.addr : 0,
		w_addr     = w.addr,
		b_addr     = b_addr,
		out_addr   = out_addr,
		tail_addr  = trim > 0 ? tail_addr : 0,
		t_frames   = t_frames,
		in_ch      = w.cols,
		out_ch     = w.rows,
		k_size     = w.k_size,
		stride     = stride,
		w_dtype    = w.qtype == .F16 ? 1 : 0,
	}
	rpw := max(u32(128) / max(sg, 1), 1)
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.ConvT1D])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, emit + trim, (w.rows + rpw - 1) / rpw, 1)
	vk_barrier_compute(cmd)

	if trim > 0 {
		reg := vk.BufferCopy{
			srcOffset = vk.DeviceSize(tail_addr - act_buf_base),
			dstOffset = vk.DeviceSize(carry.addr - state_buf_base),
			size      = vk.DeviceSize(u64(trim) * u64(w.rows) * 4),
		}
		vk.CmdCopyBuffer(cmd, act_buf_handle, state_buf_handle, 1, &reg)
		vk_barrier_compute(cmd)
	}
}

@(private = "file")
emit_snake :: #force_inline proc(cmd: vk.CommandBuffer, ps: ^Pipeline_Set, x_addr: u64, s: Gpu_Snake, out_addr: u64, t_frames, channels: u32) {
	n := t_frames * channels
	pc := PC_Snake_PCM{x_addr = x_addr, a_addr = s.a_addr, inv_b_addr = s.inv_b_addr, out_addr = out_addr, n_elems = n, channels = channels, mode = 0}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Snake_PCM])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc)), &pc)
	vk.CmdDispatch(cmd, (n + 255) / 256, 1, 1)
}

@(private = "file")
stamp_ts :: #force_inline proc(ctx: ^Vk_Context, cmd: vk.CommandBuffer, slot: u32) {
	if ctx.query_pool != 0 && slot < ctx.query_cap {
		vk.CmdWriteTimestamp(cmd, {.BOTTOM_OF_PIPE}, ctx.query_pool, slot)
	}
}

// Decodes n_frames (1..max_batch_frames) of canonical [frame][16] i32 codes into PCM16 (and optional F32).
// Single Vulkan command buffer submit, zero host heap allocations during steady state.
vocoder_decode_chunk :: proc(
	eng: ^Vocoder_Engine,
	codes_frame_major: []i32,
	n_frames: int,
	out_pcm16: []i16,
	out_f32: []f32 = nil,
	prof: ^Chunk_Profile = nil,
) -> Audio_Error {
	if n_frames <= 0 || u32(n_frames) > eng.max_batch_frames do return .Invalid_Arg
	if len(codes_frame_major) < n_frames * VOC_NUM_BOOKS do return .Invalid_Arg
	n_samples := n_frames * HOP_LENGTH
	if len(out_pcm16) < n_samples do return .Invalid_Arg

	ctx := eng.ctx
	ps := &eng.pipes
	sg := ctx.caps.subgroup_size
	cmd := ctx.cmd_buf
	T := u32(n_frames)

	// Copy codes into pre-mapped host staging buffer (0 heap allocs)
	runtime.mem_copy(eng.codes_host.mapped, raw_data(codes_frame_major), n_frames * VOC_NUM_BOOKS * 4)

	_ = vk.ResetCommandBuffer(cmd, {})
	bi := vk.CommandBufferBeginInfo{sType = .COMMAND_BUFFER_BEGIN_INFO, flags = {.ONE_TIME_SUBMIT}}
	if vk.BeginCommandBuffer(cmd, &bi) != .SUCCESS do return .Vulkan_Submit

	track_prof := prof != nil && ctx.query_pool != 0 && ctx.query_cap >= 8
	if track_prof {
		vk.CmdResetQueryPool(cmd, ctx.query_pool, 0, 8)
		vk.CmdWriteTimestamp(cmd, {.TOP_OF_PIPE}, ctx.query_pool, 0)
	}

	// Upload codes -> codes_dev_addr
	creg := vk.BufferCopy{
		srcOffset = 0,
		dstOffset = vk.DeviceSize(eng.codes_dev_addr - eng.act_buf.addr),
		size      = vk.DeviceSize(u64(T) * VOC_NUM_BOOKS * 4),
	}
	vk.CmdCopyBuffer(cmd, eng.codes_host.handle, eng.act_buf.handle, 1, &creg)
	vk_barrier_compute(cmd)

	// 1. Split RVQ sum + output_proj -> buf_a [T, 512]
	pc_rvq := PC_RVQ_Sum{
		codes_addr   = eng.codes_dev_addr,
		tables_addr  = eng.w.cb_ptrs_addr,
		sem_out_addr = eng.buf_tmp_addr,
		aco_out_addr = eng.buf_aux_addr,
		t_frames     = T,
		dim          = VOC_CB_DIM,
		n_sem        = VOC_NUM_SEM,
		n_aco        = VOC_NUM_ACO,
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.RVQ_Sum])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_rvq)), &pc_rvq)
	vk.CmdDispatch(cmd, (VOC_CB_DIM + 127) / 128, T, 1)
	vk_barrier_compute(cmd)

	emit_linear(cmd, ps, sg, eng.w.vq_first_proj, eng.buf_tmp_addr, 0, 0, eng.buf_a_addr, T, false)
	vk_barrier_compute(cmd)
	emit_linear(cmd, ps, sg, eng.w.vq_rest_proj, eng.buf_aux_addr, 0, 0, eng.buf_a_addr, T, true)
	vk_barrier_compute(cmd)
	if track_prof do stamp_ts(ctx, cmd, 1)

	// 2. pre_conv (k=3, 512 -> 1024, causal) -> buf_b [T, 1024]
	emit_causal_conv1d_and_update(cmd, ps, sg, eng.buf_a_addr, eng.pre_conv_ring, eng.buf_ring_scr_addr, eng.w.pre_conv_w, eng.w.pre_conv_b, eng.buf_b_addr, T, 1, false)
	if track_prof do stamp_ts(ctx, cmd, 2)

	// 3. 8-layer Qwen3 local-causal pre_transformer (sliding window 72)
	emit_quant_q8_1(cmd, ps, eng.buf_b_addr, eng.buf_q8_addr, T * VOC_LATENT_DIM)
	vk_barrier_compute(cmd)
	emit_linear(cmd, ps, sg, eng.w.tfm_in_w, eng.buf_q8_addr, eng.w.tfm_in_b, 0, eng.buf_a_addr, T, false)
	vk_barrier_compute(cmd)

	attn_scale := 1.0 / math.sqrt(f32(VOC_TFM_HEAD_DIM))
	q_dim := u32(VOC_TFM_HEADS * VOC_TFM_HEAD_DIM)
	for li in 0 ..< VOC_TFM_LAYERS {
		l := &eng.w.tfm_layers[li]
		kr := eng.k_ring_base + u64(li) * eng.kv_layer_stride
		vr := eng.v_ring_base + u64(li) * eng.kv_layer_stride

		emit_rmsnorm_q8_1(cmd, ps, eng.buf_a_addr, l.attn_norm, eng.buf_q8_addr, VOC_TFM_HIDDEN, T, VOC_RMS_EPS)
		vk_barrier_compute(cmd)

		emit_linear(cmd, ps, sg, l.q_w, eng.buf_q8_addr, 0, 0, eng.buf_q_addr, T, false)
		emit_linear(cmd, ps, sg, l.k_w, eng.buf_q8_addr, 0, 0, eng.buf_k_addr, T, false)
		emit_linear(cmd, ps, sg, l.v_w, eng.buf_q8_addr, 0, 0, eng.buf_v_addr, T, false)
		vk_barrier_compute(cmd)

		pc_rope := PC_RoPE_Ring{
			q_addr      = eng.buf_q_addr,
			k_addr      = eng.buf_k_addr,
			v_addr      = eng.buf_v_addr,
			k_ring_addr = kr,
			v_ring_addr = vr,
			t_frames    = T,
			n_heads     = VOC_TFM_HEADS,
			n_kv_heads  = VOC_TFM_KV_HEADS,
			head_dim    = VOC_TFM_HEAD_DIM,
			pos0        = eng.pos,
			ring        = eng.kv_ring_slots,
			freq_base   = VOC_ROPE_THETA,
		}
		vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.RoPE_Ring])
		vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_rope)), &pc_rope)
		vk.CmdDispatch(cmd, VOC_TFM_HEADS + VOC_TFM_KV_HEADS, T, 1)
		vk_barrier_compute(cmd)

		pc_att := PC_Sliding_Attn{
			q_addr      = eng.buf_q_addr,
			k_ring_addr = kr,
			v_ring_addr = vr,
			out_addr    = eng.buf_tmp_addr,
			t_frames    = T,
			n_heads     = VOC_TFM_HEADS,
			n_kv_heads  = VOC_TFM_KV_HEADS,
			head_dim    = VOC_TFM_HEAD_DIM,
			pos0        = eng.pos,
			window      = VOC_TFM_WINDOW,
			ring        = eng.kv_ring_slots,
			scale       = attn_scale,
		}
		vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Sliding_Attn])
		vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_att)), &pc_att)
		vk.CmdDispatch(cmd, VOC_TFM_HEADS, T, 1)
		vk_barrier_compute(cmd)

		emit_quant_q8_1(cmd, ps, eng.buf_tmp_addr, eng.buf_q8_addr, T * q_dim)
		vk_barrier_compute(cmd)
		emit_linear(cmd, ps, sg, l.o_w, eng.buf_q8_addr, 0, l.attn_scale, eng.buf_a_addr, T, true)
		vk_barrier_compute(cmd)

		emit_rmsnorm_q8_1(cmd, ps, eng.buf_a_addr, l.ffn_norm, eng.buf_q8_addr, VOC_TFM_HIDDEN, T, VOC_RMS_EPS)
		vk_barrier_compute(cmd)
		emit_linear(cmd, ps, sg, l.gate_w, eng.buf_q8_addr, 0, 0, eng.buf_tmp_addr, T, false)
		emit_linear(cmd, ps, sg, l.up_w,   eng.buf_q8_addr, 0, 0, eng.buf_aux_addr, T, false)
		vk_barrier_compute(cmd)

		pc_sw := PC_SwiGLU{gate_addr = eng.buf_tmp_addr, up_addr = eng.buf_aux_addr, out_addr = eng.buf_b_addr, n = T * VOC_TFM_FFN}
		vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.SwiGLU])
		vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_sw)), &pc_sw)
		vk.CmdDispatch(cmd, (T * VOC_TFM_FFN + 255) / 256, 1, 1)
		vk_barrier_compute(cmd)

		emit_quant_q8_1(cmd, ps, eng.buf_b_addr, eng.buf_q8_addr, T * VOC_TFM_FFN)
		vk_barrier_compute(cmd)
		emit_linear(cmd, ps, sg, l.down_w, eng.buf_q8_addr, 0, l.ffn_scale, eng.buf_a_addr, T, true)
		vk_barrier_compute(cmd)
	}

	emit_rmsnorm_q8_1(cmd, ps, eng.buf_a_addr, eng.w.tfm_norm, eng.buf_q8_addr, VOC_TFM_HIDDEN, T, VOC_RMS_EPS)
	vk_barrier_compute(cmd)
	emit_linear(cmd, ps, sg, eng.w.tfm_out_w, eng.buf_q8_addr, eng.w.tfm_out_b, 0, eng.buf_b_addr, T, false)
	vk_barrier_compute(cmd)
	if track_prof do stamp_ts(ctx, cmd, 3)

	// 4. Upsample 2x blocks (ConvTrans k=2,s=2 + ConvNeXt dw k=7)
	cur_t := T
	cur_addr := eng.buf_b_addr
	alt_addr := eng.buf_a_addr
	for ui in 0 ..< VOC_UP_BLOCKS {
		u := &eng.w.upsample[ui]
		dummy_carry: Ring_Ref
		emit_convt1d_and_carry(cmd, ps, sg, eng.state_buf.handle, eng.state_buf.addr, eng.act_buf.handle, eng.act_buf.addr, cur_addr, dummy_carry, eng.buf_tail_addr, u.conv_t_w, u.conv_t_b, alt_addr, cur_t, 2)
		cur_t *= 2
		// alt_addr holds residual x [cur_t, 1024]
		emit_causal_conv1d_and_update(cmd, ps, sg, alt_addr, eng.up_dw_ring[ui], eng.buf_ring_scr_addr, u.dw_w, u.dw_b, eng.buf_tmp_addr, cur_t, 1, true)

		pc_ln := PC_LayerNorm{x_addr = eng.buf_tmp_addr, w_addr = u.norm_w, b_addr = u.norm_b, out_addr = eng.buf_aux_addr, n = VOC_LATENT_DIM, num_vecs = cur_t, eps = VOC_LN_EPS}
		vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.LayerNorm])
		vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_ln)), &pc_ln)
		vk.CmdDispatch(cmd, cur_t, 1, 1)
		vk_barrier_compute(cmd)

		emit_quant_q8_1(cmd, ps, eng.buf_aux_addr, eng.buf_q8_addr, cur_t * VOC_LATENT_DIM)
		vk_barrier_compute(cmd)
		emit_linear(cmd, ps, sg, u.pw1_w, eng.buf_q8_addr, u.pw1_b, 0, eng.buf_tmp_addr, cur_t, false)
		vk_barrier_compute(cmd)

		pc_g := PC_Gelu{x_addr = eng.buf_tmp_addr, out_addr = eng.buf_aux_addr, n = cur_t * 4096}
		vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Gelu])
		vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_g)), &pc_g)
		vk.CmdDispatch(cmd, (cur_t * 4096 + 255) / 256, 1, 1)
		vk_barrier_compute(cmd)

		emit_quant_q8_1(cmd, ps, eng.buf_aux_addr, eng.buf_q8_addr, cur_t * 4096)
		vk_barrier_compute(cmd)
		emit_linear(cmd, ps, sg, u.pw2_w, eng.buf_q8_addr, u.pw2_b, u.gamma, alt_addr, cur_t, true)
		vk_barrier_compute(cmd)

		cur_addr, alt_addr = alt_addr, cur_addr
	}
	if track_prof do stamp_ts(ctx, cmd, 4)

	// 5. DAC pre conv (1024 -> 1536, k=7, causal)
	emit_causal_conv1d_and_update(cmd, ps, sg, cur_addr, eng.dec_pre_ring, eng.buf_ring_scr_addr, eng.w.dec_pre_w, eng.w.dec_pre_b, alt_addr, cur_t, 1, false)
	cur_addr, alt_addr = alt_addr, cur_addr
	if track_prof do stamp_ts(ctx, cmd, 5)

	// 6. DAC blocks 1..4 (strides 8, 5, 4, 3 -> 480x)
	for bi in 0 ..< VOC_DAC_BLOCKS {
		b := &eng.w.dec_blocks[bi]
		emit_snake(cmd, ps, cur_addr, b.snake, alt_addr, cur_t, b.in_ch)
		vk_barrier_compute(cmd)
		cur_addr, alt_addr = alt_addr, cur_addr

		emit_convt1d_and_carry(cmd, ps, sg, eng.state_buf.handle, eng.state_buf.addr, eng.act_buf.handle, eng.act_buf.addr, cur_addr, eng.dec_carry[bi], eng.buf_tail_addr, b.conv_t_w, b.conv_t_b, alt_addr, cur_t, b.stride)
		cur_t *= b.stride
		cur_addr, alt_addr = alt_addr, cur_addr

		for ri in 0 ..< VOC_RES_UNITS {
			ru := &b.res[ri]
			// Save skip into buf_skip_addr? Better: keep cur_addr intact, run snake->buf_skip, conv1->alt, snake->buf_skip, conv2(add_out)->cur_addr!
			emit_snake(cmd, ps, cur_addr, ru.act1, eng.buf_skip_addr, cur_t, b.out_ch)
			vk_barrier_compute(cmd)
			emit_causal_conv1d_and_update(cmd, ps, sg, eng.buf_skip_addr, eng.dec_ru_ring[bi][ri], eng.buf_ring_scr_addr, ru.c1_w, ru.c1_b, alt_addr, cur_t, ru.dilation, false)
			emit_snake(cmd, ps, alt_addr, ru.act2, eng.buf_skip_addr, cur_t, b.out_ch)
			vk_barrier_compute(cmd)
			emit_linear(cmd, ps, sg, ru.c2_w, eng.buf_skip_addr, ru.c2_b, 0, cur_addr, cur_t, true)
			vk_barrier_compute(cmd)
		}
	}
	if track_prof do stamp_ts(ctx, cmd, 6)

	// 7. Final snake_post -> conv_post (96 -> 1, k=7, causal) -> clamp + s16le
	emit_snake(cmd, ps, cur_addr, eng.w.dec_snake_post, alt_addr, cur_t, 96)
	vk_barrier_compute(cmd)
	emit_causal_conv1d_and_update(cmd, ps, sg, alt_addr, eng.dec_post_ring, eng.buf_ring_scr_addr, eng.w.dec_post_w, eng.w.dec_post_b, cur_addr, cur_t, 1, false)

	n_samp_u := cur_t
	pc_pcm := PC_Snake_PCM{
		x_addr   = cur_addr,
		out_addr = len(out_f32) >= int(n_samp_u) ? alt_addr : 0,
		pcm_addr = eng.buf_pcm_addr,
		n_elems  = n_samp_u,
		mode     = 1,
	}
	vk.CmdBindPipeline(cmd, .COMPUTE, ps.pipelines[.Snake_PCM])
	vk.CmdPushConstants(cmd, ps.layout, {.COMPUTE}, 0, u32(size_of(pc_pcm)), &pc_pcm)
	vk.CmdDispatch(cmd, ((n_samp_u + 1) / 2 + 255) / 256, 1, 1)

	mb_xfer := vk.MemoryBarrier2{
		sType         = .MEMORY_BARRIER_2,
		srcStageMask  = {.COMPUTE_SHADER},
		srcAccessMask = {.SHADER_WRITE},
		dstStageMask  = {.COPY},
		dstAccessMask = {.TRANSFER_READ},
	}
	dep_xfer := vk.DependencyInfo{sType = .DEPENDENCY_INFO, memoryBarrierCount = 1, pMemoryBarriers = &mb_xfer}
	vk.CmdPipelineBarrier2(cmd, &dep_xfer)

	pcm_reg := vk.BufferCopy{
		srcOffset = vk.DeviceSize(eng.buf_pcm_addr - eng.act_buf.addr),
		dstOffset = 0,
		size      = vk.DeviceSize(align_up(u64(n_samp_u) * 2, 4)),
	}
	vk.CmdCopyBuffer(cmd, eng.act_buf.handle, eng.pcm_host.handle, 1, &pcm_reg)
	if len(out_f32) >= int(n_samp_u) {
		f_reg := vk.BufferCopy{
			srcOffset = vk.DeviceSize(alt_addr - eng.act_buf.addr),
			dstOffset = 0,
			size      = vk.DeviceSize(u64(n_samp_u) * 4),
		}
		vk.CmdCopyBuffer(cmd, eng.act_buf.handle, eng.f32_host.handle, 1, &f_reg)
	}
	if track_prof do stamp_ts(ctx, cmd, 7)

	if vk.EndCommandBuffer(cmd) != .SUCCESS do return .Vulkan_Submit
	if err := vk_submit_and_wait(ctx, cmd); err != .None do return err

	runtime.mem_copy(raw_data(out_pcm16), eng.pcm_host.mapped, n_samples * 2)
	if len(out_f32) >= n_samples {
		runtime.mem_copy(raw_data(out_f32), eng.f32_host.mapped, n_samples * 4)
	}
	eng.pos += T

	if track_prof {
		ts: [8]u64
		if vk.GetQueryPoolResults(ctx.device, ctx.query_pool, 0, 8, 64, &ts[0], 8, {._64, .WAIT}) == .SUCCESS {
			to_ms := f64(ctx.caps.timestamp_period_ns) / 1e6
			prof^ = {}
			prof.stage_ms[.RVQ]          = f64(ts[1] - ts[0]) * to_ms
			prof.stage_ms[.Pre_Conv]     = f64(ts[2] - ts[1]) * to_ms
			prof.stage_ms[.Pre_Tfm]      = f64(ts[3] - ts[2]) * to_ms
			prof.stage_ms[.Upsample]     = f64(ts[4] - ts[3]) * to_ms
			prof.stage_ms[.DAC_Pre]      = f64(ts[5] - ts[4]) * to_ms
			prof.stage_ms[.DAC_Blocks]   = f64(ts[6] - ts[5]) * to_ms
			prof.stage_ms[.DAC_Post_PCM] = f64(ts[7] - ts[6]) * to_ms
			prof.total_gpu_ms          = f64(ts[7] - ts[0]) * to_ms
		}
	}
	return .None
}
