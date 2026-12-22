package bionic_audio

import "core:math"
import "core:mem"
import vk "vendor:vulkan"

// Bundled Breeze 2 codec adapter over a001's untouched Vocoder_Engine.
// Maps all 253 codec.{dq,dpre,dtf,dup,dhead,dblk,dfin}.* tensors from breeze-tts-2-q8_0.gguf
// into the exact same Vulkan 12Hz streaming vocoder with zero duplicate vocoder shaders.

@(private = "file")
bc_slab_upload :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, raw: []u8) -> (addr: u64, err: Audio_Error) {
	off := align_up(slab.used, 256)
	if off + u64(len(raw)) > slab.buf.size do return 0, .Vulkan_Alloc
	if err = vk_copy_to_device(ctx, slab.buf.handle, off, raw); err != .None do return 0, err
	slab.used = off + u64(len(raw))
	return slab.buf.addr + off, .None
}

@(private = "file")
bc_read_raw :: proc(r: ^File_Reader, g: ^Gguf_Info, name: string) -> (td: ^Gguf_Tensor_Desc, raw: []u8, err: Audio_Error) {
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

// Lossless Q8_0 -> F32 upload for Breeze's two RVQ output_proj weights (512 KiB each),
// so a001's vocoder_decode_chunk runs verbatim without modifying any a001 code!
@(private = "file")
bc_upload_linear_f32_from_q8_or_f32 :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, name: string) -> (gt: Gpu_Tensor, err: Audio_Error) {
	td, raw, rerr := bc_read_raw(r, g, name)
	if rerr != .None do return {}, rerr
	defer delete(raw)
	cols := int(td.dims[0])
	rows := int(td.dims[1])
	if td.qtype == .F32 {
		addr, uerr := bc_slab_upload(ctx, slab, raw)
		if uerr != .None do return {}, uerr
		return Gpu_Tensor{addr = addr, qtype = .F32, rows = u32(rows), cols = u32(cols), k_size = 1}, .None
	}
	if td.qtype == .Q8_0 {
		fbuf := make([]f32, rows * cols)
		defer delete(fbuf)
		nb := cols / 32
		rb := nb * 34
		for rr in 0 ..< rows {
			rbase := rr * rb
			dst := fbuf[rr * cols : (rr + 1) * cols]
			for b in 0 ..< nb {
				boff := rbase + b * 34
				d := f16_to_f32(load_u16_le(raw, boff))
				for j in 0 ..< 32 {
					dst[b * 32 + j] = d * f32(i8(raw[boff + 2 + j]))
				}
			}
		}
		addr, uerr := bc_slab_upload(ctx, slab, mem.slice_to_bytes(fbuf))
		if uerr != .None do return {}, uerr
		return Gpu_Tensor{addr = addr, qtype = .F32, rows = u32(rows), cols = u32(cols), k_size = 1}, .None
	}
	return {}, .Unsupported_Quant
}

@(private = "file")
bc_upload_linear :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, name: string) -> (gt: Gpu_Tensor, err: Audio_Error) {
	td, raw, rerr := bc_read_raw(r, g, name)
	if rerr != .None do return {}, rerr
	defer delete(raw)
	if td.qtype != .Q8_0 && td.qtype != .F32 && td.qtype != .F16 do return {}, .Unsupported_Quant
	cols := td.n_dims == 3 && td.dims[0] == 1 ? td.dims[1] : td.dims[0]
	rows := td.n_dims == 3 && td.dims[0] == 1 ? td.dims[2] : td.dims[1]
	addr, uerr := bc_slab_upload(ctx, slab, raw)
	if uerr != .None do return {}, uerr
	return Gpu_Tensor{addr = addr, qtype = td.qtype, rows = u32(rows), cols = u32(cols), k_size = 1}, .None
}

@(private = "file")
bc_upload_f32 :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, name: string) -> (addr: u64, err: Audio_Error) {
	td, raw, rerr := bc_read_raw(r, g, name)
	if rerr != .None do return 0, rerr
	defer delete(raw)
	if td.qtype != .F32 do return 0, .Unsupported_Quant
	return bc_slab_upload(ctx, slab, raw)
}

@(private = "file")
bc_upload_conv1d_repacked :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, name: string, out_ch_expect, in_ch_expect, k_expect: u32) -> (gt: Gpu_Tensor, err: Audio_Error) {
	td, raw, rerr := bc_read_raw(r, g, name)
	if rerr != .None do return {}, rerr
	defer delete(raw)
	k := td.dims[0]
	ic := td.dims[1]
	oc := td.n_dims >= 3 ? td.dims[2] : 1
	if u32(oc) != out_ch_expect || u32(ic) != in_ch_expect || u32(k) != k_expect || td.qtype != .F32 {
		return {}, .Bad_Gguf
	}
	packed := make([]u8, len(raw))
	defer delete(packed)
	src := (cast([^]u32)raw_data(raw))[:oc * ic * k]
	dst := (cast([^]u32)raw_data(packed))[:oc * ic * k]
	for o in 0 ..< oc {
		for i in 0 ..< ic {
			for kk in 0 ..< k {
				dst[(o * k + kk) * ic + i] = src[(o * ic + i) * k + kk]
			}
		}
	}
	addr, uerr := bc_slab_upload(ctx, slab, packed)
	if uerr != .None do return {}, uerr
	return Gpu_Tensor{addr = addr, qtype = .F32, rows = u32(oc), cols = u32(ic), k_size = u32(k)}, .None
}

@(private = "file")
bc_upload_convt1d_repacked :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, name: string, out_ch_expect, in_ch_expect, k_expect: u32) -> (gt: Gpu_Tensor, err: Audio_Error) {
	td, raw, rerr := bc_read_raw(r, g, name)
	if rerr != .None do return {}, rerr
	defer delete(raw)
	k := td.dims[0]
	oc := td.dims[1]
	ic := td.dims[2]
	if u32(oc) != out_ch_expect || u32(ic) != in_ch_expect || u32(k) != k_expect || td.qtype != .F32 {
		return {}, .Bad_Gguf
	}
	packed := make([]u8, len(raw))
	defer delete(packed)
	src := (cast([^]u32)raw_data(raw))[:oc * ic * k]
	dst := (cast([^]u32)raw_data(packed))[:oc * ic * k]
	for i in 0 ..< ic {
		for o in 0 ..< oc {
			for kk in 0 ..< k {
				dst[(o * k + kk) * ic + i] = src[(i * oc + o) * k + kk]
			}
		}
	}
	addr, uerr := bc_slab_upload(ctx, slab, packed)
	if uerr != .None do return {}, uerr
	return Gpu_Tensor{addr = addr, qtype = .F32, rows = u32(oc), cols = u32(ic), k_size = u32(k)}, .None
}

// Breeze stores ConvNeXt dw.weight as GGML [C, K] (src[k*C + c]); transpose to [C, K] row-major (dst[c*K + k]).
@(private = "file")
bc_upload_dw_transposed :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, name: string, c_expect, k_expect: u32) -> (gt: Gpu_Tensor, err: Audio_Error) {
	td, raw, rerr := bc_read_raw(r, g, name)
	if rerr != .None do return {}, rerr
	defer delete(raw)
	c := td.dims[0]
	k := td.dims[1]
	if u32(c) != c_expect || u32(k) != k_expect || td.qtype != .F32 do return {}, .Bad_Gguf
	packed := make([]u8, len(raw))
	defer delete(packed)
	src := (cast([^]u32)raw_data(raw))[:c * k]
	dst := (cast([^]u32)raw_data(packed))[:c * k]
	for kk in 0 ..< k {
		for ch in 0 ..< c {
			dst[ch * k + kk] = src[kk * c + ch]
		}
	}
	addr, uerr := bc_slab_upload(ctx, slab, packed)
	if uerr != .None do return {}, uerr
	return Gpu_Tensor{addr = addr, qtype = .F32, rows = u32(c), cols = 1, k_size = u32(k)}, .None
}

@(private = "file")
bc_upload_snake :: proc(ctx: ^Vk_Context, slab: ^Vk_Slab, r: ^File_Reader, g: ^Gguf_Info, alpha_name, beta_name: string) -> (s: Gpu_Snake, err: Audio_Error) {
	ta, raw_a, ea := bc_read_raw(r, g, alpha_name)
	if ea != .None do return {}, ea
	defer delete(raw_a)
	tb, raw_b, eb := bc_read_raw(r, g, beta_name)
	if eb != .None do return {}, eb
	defer delete(raw_b)
	if ta.qtype != .F32 || tb.qtype != .F32 || ta.dims[0] != tb.dims[0] do return {}, .Bad_Gguf
	c := int(ta.dims[0])
	sa := (cast([^]f32)raw_data(raw_a))[:c]
	sb := (cast([^]f32)raw_data(raw_b))[:c]
	fa := make([]f32, c); defer delete(fa)
	fb := make([]f32, c); defer delete(fb)
	for i in 0 ..< c {
		fa[i] = math.exp(sa[i])
		fb[i] = 1.0 / (math.exp(sb[i]) + 1e-9)
	}
	a_addr, e1 := bc_slab_upload(ctx, slab, mem.slice_to_bytes(fa))
	if e1 != .None do return {}, e1
	b_addr, e2 := bc_slab_upload(ctx, slab, mem.slice_to_bytes(fb))
	if e2 != .None do return {}, e2
	return Gpu_Snake{a_addr = a_addr, inv_b_addr = b_addr}, .None
}

@(private = "file")
bc_fmt1 :: proc(buf: []u8, p: string, i: int, s: string) -> string {
	pos := 0
	copy(buf[pos:], p); pos += len(p)
	tmp: [16]u8; ti := 0; v := i
	if v == 0 { tmp[ti] = '0'; ti += 1 }
	for v > 0 { tmp[ti] = u8('0' + (v % 10)); ti += 1; v /= 10 }
	for j := ti - 1; j >= 0; j -= 1 { buf[pos] = tmp[j]; pos += 1 }
	copy(buf[pos:], s); pos += len(s)
	return string(buf[:pos])
}

@(private = "file")
bc_fmt2 :: proc(buf: []u8, p1: string, i1: int, p2: string, i2: int, p3: string) -> string {
	s1 := bc_fmt1(buf, p1, i1, p2)
	pos := len(s1)
	tmp: [16]u8; ti := 0; v := i2
	if v == 0 { tmp[ti] = '0'; ti += 1 }
	for v > 0 { tmp[ti] = u8('0' + (v % 10)); ti += 1; v /= 10 }
	for j := ti - 1; j >= 0; j -= 1 { buf[pos] = tmp[j]; pos += 1 }
	copy(buf[pos:], p3); pos += len(p3)
	return string(buf[:pos])
}

// Loads Breeze 2's bundled 253 codec.d* decoder tensors straight into a001's exact Vocoder_Engine!
breeze_vocoder_init :: proc(ctx: ^Vk_Context, pipes: Pipeline_Set, breeze_gguf_path: string, max_batch_frames: u32 = 64) -> (eng: ^Vocoder_Engine, err: Audio_Error) {
	g, gerr := gguf_probe_file(breeze_gguf_path)
	if gerr != .None do return nil, gerr
	defer gguf_info_destroy(&g)

	r, oerr := file_reader_open(breeze_gguf_path, 512 * 1024)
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

	total_dec_bytes: u64 = 0
	for &t in g.tensors {
		if len(t.name) > 7 && t.name[:7] == "codec.d" {
			total_dec_bytes += align_up(t.n_bytes, 256)
		}
	}
	if total_dec_bytes == 0 do return eng, .Missing_Tensor
	// +8 MiB headroom covers lossless Q8_0->F32 expansion of the two 512 KiB RVQ out_proj tensors + alignment
	slab_cap := align_up(total_dec_bytes + 8 * 1024 * 1024, 4096)
	sb, serr := vk_buffer_create(ctx, slab_cap, {.STORAGE_BUFFER, .TRANSFER_DST}, {.DEVICE_LOCAL}, true)
	if serr != .None do return eng, serr
	eng.w.slab = Vk_Slab{buf = sb, used = 0}

	b1: [160]u8
	b2: [160]u8

	// 1. Split RVQ codebooks & projections (lossless Q8_0->F32 on the two out_proj weights)
	if eng.w.cb_addrs[0], err = bc_upload_f32(ctx, &eng.w.slab, &r, &g, "codec.dq.first.0.embed"); err != .None do return eng, err
	for k in 0 ..< VOC_NUM_ACO {
		if eng.w.cb_addrs[1 + k], err = bc_upload_f32(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dq.rest.", k, ".embed")); err != .None do return eng, err
	}
	if eng.w.cb_ptrs_addr, err = bc_slab_upload(ctx, &eng.w.slab, mem.slice_to_bytes(eng.w.cb_addrs[:])); err != .None do return eng, err
	if eng.w.vq_first_proj, err = bc_upload_linear_f32_from_q8_or_f32(ctx, &eng.w.slab, &r, &g, "codec.dq.first.out_proj.weight"); err != .None do return eng, err
	if eng.w.vq_rest_proj, err  = bc_upload_linear_f32_from_q8_or_f32(ctx, &eng.w.slab, &r, &g, "codec.dq.rest.out_proj.weight"); err != .None do return eng, err

	// 2. dpre (k=3, 512 -> 1024)
	if eng.w.pre_conv_w, err = bc_upload_conv1d_repacked(ctx, &eng.w.slab, &r, &g, "codec.dpre.conv.weight", VOC_LATENT_DIM, VOC_TFM_HIDDEN, 3); err != .None do return eng, err
	if eng.w.pre_conv_b, err = bc_upload_f32(ctx, &eng.w.slab, &r, &g, "codec.dpre.conv.bias"); err != .None do return eng, err

	// 3. 8L pre_tfm (codec.dtf.*)
	if eng.w.tfm_in_w, err  = bc_upload_linear(ctx, &eng.w.slab, &r, &g, "codec.dtf.in_proj.weight"); err != .None do return eng, err
	if eng.w.tfm_in_b, err  = bc_upload_f32(ctx, &eng.w.slab, &r, &g, "codec.dtf.in_proj.bias"); err != .None do return eng, err
	if eng.w.tfm_norm, err  = bc_upload_f32(ctx, &eng.w.slab, &r, &g, "codec.dtf.norm.weight"); err != .None do return eng, err
	if eng.w.tfm_out_w, err = bc_upload_linear(ctx, &eng.w.slab, &r, &g, "codec.dtf.out_proj.weight"); err != .None do return eng, err
	if eng.w.tfm_out_b, err = bc_upload_f32(ctx, &eng.w.slab, &r, &g, "codec.dtf.out_proj.bias"); err != .None do return eng, err

	for li in 0 ..< VOC_TFM_LAYERS {
		l := &eng.w.tfm_layers[li]
		if l.attn_norm, err  = bc_upload_f32(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dtf.blk.", li, ".attn_norm.weight")); err != .None do return eng, err
		if l.q_w, err        = bc_upload_linear(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dtf.blk.", li, ".attn_q.weight")); err != .None do return eng, err
		if l.k_w, err        = bc_upload_linear(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dtf.blk.", li, ".attn_k.weight")); err != .None do return eng, err
		if l.v_w, err        = bc_upload_linear(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dtf.blk.", li, ".attn_v.weight")); err != .None do return eng, err
		if l.o_w, err        = bc_upload_linear(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dtf.blk.", li, ".attn_output.weight")); err != .None do return eng, err
		if l.attn_scale, err = bc_upload_f32(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dtf.blk.", li, ".attn_scale")); err != .None do return eng, err
		if l.ffn_norm, err   = bc_upload_f32(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dtf.blk.", li, ".ffn_norm.weight")); err != .None do return eng, err
		if l.gate_w, err     = bc_upload_linear(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dtf.blk.", li, ".ffn_gate.weight")); err != .None do return eng, err
		if l.up_w, err       = bc_upload_linear(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dtf.blk.", li, ".ffn_up.weight")); err != .None do return eng, err
		if l.down_w, err     = bc_upload_linear(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dtf.blk.", li, ".ffn_down.weight")); err != .None do return eng, err
		if l.ffn_scale, err  = bc_upload_f32(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dtf.blk.", li, ".ffn_scale")); err != .None do return eng, err
	}

	// 4. Upsample 2x (codec.dup.*)
	for ui in 0 ..< VOC_UP_BLOCKS {
		u := &eng.w.upsample[ui]
		if u.conv_t_w, err = bc_upload_convt1d_repacked(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dup.", ui, ".up.conv.weight"), VOC_LATENT_DIM, VOC_LATENT_DIM, 2); err != .None do return eng, err
		if u.conv_t_b, err = bc_upload_f32(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dup.", ui, ".up.conv.bias")); err != .None do return eng, err
		if u.dw_w, err     = bc_upload_dw_transposed(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dup.", ui, ".dw.weight"), VOC_LATENT_DIM, 7); err != .None do return eng, err
		if u.dw_b, err     = bc_upload_f32(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dup.", ui, ".dw.bias")); err != .None do return eng, err
		if u.norm_w, err   = bc_upload_f32(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dup.", ui, ".norm.weight")); err != .None do return eng, err
		if u.norm_b, err   = bc_upload_f32(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dup.", ui, ".norm.bias")); err != .None do return eng, err
		if u.pw1_w, err    = bc_upload_linear(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dup.", ui, ".pw1.weight")); err != .None do return eng, err
		if u.pw1_b, err    = bc_upload_f32(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dup.", ui, ".pw1.bias")); err != .None do return eng, err
		if u.pw2_w, err    = bc_upload_linear(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dup.", ui, ".pw2.weight")); err != .None do return eng, err
		if u.pw2_b, err    = bc_upload_f32(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dup.", ui, ".pw2.bias")); err != .None do return eng, err
		if u.gamma, err    = bc_upload_f32(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dup.", ui, ".gamma")); err != .None do return eng, err
	}

	// 5. DAC SeaNet Decoder (codec.dhead.*, codec.dblk.*, codec.dfin.*)
	if eng.w.dec_pre_w, err = bc_upload_conv1d_repacked(ctx, &eng.w.slab, &r, &g, "codec.dhead.conv.weight", VOC_DECODER_DIM, VOC_LATENT_DIM, 7); err != .None do return eng, err
	if eng.w.dec_pre_b, err = bc_upload_f32(ctx, &eng.w.slab, &r, &g, "codec.dhead.conv.bias"); err != .None do return eng, err

	strides := VOC_DAC_STRIDES
	chs := VOC_DAC_CHS
	dils := VOC_RES_DILATIONS
	for bi in 0 ..< VOC_DAC_BLOCKS {
		b := &eng.w.dec_blocks[bi]
		b.in_ch = chs[bi]
		b.out_ch = chs[bi + 1]
		b.stride = strides[bi]
		b.k_size = 2 * strides[bi]
		if b.snake, err    = bc_upload_snake(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dblk.", bi, ".alpha"), bc_fmt1(b2[:], "codec.dblk.", bi, ".beta")); err != .None do return eng, err
		if b.conv_t_w, err = bc_upload_convt1d_repacked(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dblk.", bi, ".up.conv.weight"), b.out_ch, b.in_ch, b.k_size); err != .None do return eng, err
		if b.conv_t_b, err = bc_upload_f32(ctx, &eng.w.slab, &r, &g, bc_fmt1(b1[:], "codec.dblk.", bi, ".up.conv.bias")); err != .None do return eng, err
		for ri in 0 ..< VOC_RES_UNITS {
			ru := &b.res[ri]
			ru.dilation = dils[ri]
			if ru.act1, err = bc_upload_snake(ctx, &eng.w.slab, &r, &g, bc_fmt2(b1[:], "codec.dblk.", bi, ".res.", ri, ".a1"), bc_fmt2(b2[:], "codec.dblk.", bi, ".res.", ri, ".b1")); err != .None do return eng, err
			if ru.c1_w, err = bc_upload_conv1d_repacked(ctx, &eng.w.slab, &r, &g, bc_fmt2(b1[:], "codec.dblk.", bi, ".res.", ri, ".conv1.conv.weight"), b.out_ch, b.out_ch, 7); err != .None do return eng, err
			if ru.c1_b, err = bc_upload_f32(ctx, &eng.w.slab, &r, &g, bc_fmt2(b1[:], "codec.dblk.", bi, ".res.", ri, ".conv1.conv.bias")); err != .None do return eng, err
			if ru.act2, err = bc_upload_snake(ctx, &eng.w.slab, &r, &g, bc_fmt2(b1[:], "codec.dblk.", bi, ".res.", ri, ".a2"), bc_fmt2(b2[:], "codec.dblk.", bi, ".res.", ri, ".b2")); err != .None do return eng, err
			if ru.c2_w, err = bc_upload_linear(ctx, &eng.w.slab, &r, &g, bc_fmt2(b1[:], "codec.dblk.", bi, ".res.", ri, ".conv2.conv.weight")); err != .None do return eng, err
			if ru.c2_b, err = bc_upload_f32(ctx, &eng.w.slab, &r, &g, bc_fmt2(b1[:], "codec.dblk.", bi, ".res.", ri, ".conv2.conv.bias")); err != .None do return eng, err
		}
	}
	if eng.w.dec_snake_post, err = bc_upload_snake(ctx, &eng.w.slab, &r, &g, "codec.dfin.alpha", "codec.dfin.beta"); err != .None do return eng, err
	if eng.w.dec_post_w, err = bc_upload_conv1d_repacked(ctx, &eng.w.slab, &r, &g, "codec.dfin.conv.weight", 1, 96, 7); err != .None do return eng, err
	if eng.w.dec_post_b, err = bc_upload_f32(ctx, &eng.w.slab, &r, &g, "codec.dfin.conv.bias"); err != .None do return eng, err
	eng.w.uploaded_bytes = eng.w.slab.used

	// 6. Persistent causal state buffer (identical layout to vocoder_init)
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
			dec_ru_r[bi][ri] = alloc_sub(&s_off, u64(6 * dils[ri]) * u64(chs[bi + 1]) * 4)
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

	// 7. Activation scratch buffer
	max_act_floats := u64(max_batch_frames) * HOP_LENGTH * 96
	max_up_floats  := u64(max_batch_frames) * 4 * 4096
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
	brs_o   := alloc_sub(&a_off, 54 * 768 * 4)
	btail_o := alloc_sub(&a_off, 8 * 768 * 4)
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

	// 8. Pre-mapped host-visible I/O buffers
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
