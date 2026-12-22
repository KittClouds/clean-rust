package bionic_audio

import "core:math"

// Exact f32 CPU reference + Q8_1-activation mirror for Breeze 2 verification (BA3-G3):
//   - GeGLU (tanh-approx matching ggml_gelu)
//   - Extended NeoX RoPE (freq_scale + optional Llama3 freq_factors)
//   - Bidirectional full/sliding GQA attention (head_dim=256)
//   - T5Gemma2 encoder block (pre+post RMSNorm, QK-Norm, GeGLU)
//   - Breeze 2 Backbone block (2048/6144, 16/8, hd=128, QK-Norm, SwiGLU)
//   - Breeze 2 Depth Decoder block (1024/8192, 8/2, hd=128, NO QK-Norm, Llama3 RoPE, SwiGLU)

cpu_geglu :: proc "contextless" (gate, up, out: []f32) {
	k0 := f32(0.7978845608028654)
	k1 := f32(0.044715)
	for i in 0 ..< len(out) {
		g := gate[i]
		inner := clamp(k0 * (g + k1 * g * g * g), f32(-15.0), f32(15.0))
		e2 := math.exp(2.0 * inner)
		th := (e2 - 1.0) / (e2 + 1.0)
		out[i] = (0.5 * g * (1.0 + th)) * up[i]
	}
}

cpu_linear_f32 :: proc "contextless" (w, x, out: []f32, rows, cols, t_frames: int) {
	for t in 0 ..< t_frames {
		xt := x[t * cols : (t + 1) * cols]
		ot := out[t * rows : (t + 1) * rows]
		for r in 0 ..< rows {
			acc := f32(0.0)
			wr := w[r * cols : (r + 1) * cols]
			for c in 0 ..< cols do acc += wr[c] * xt[c]
			ot[r] = acc
		}
	}
}

// Exact port of breeze-native-20260906/source/src/depth_decoder.cpp::llama3_freq_factors()
cpu_llama3_freq_factors :: proc "contextless" (out: []f32) {
	hd := BREEZE_DD_HEAD_DIM
	half := hd / 2
	pi := f32(math.PI)
	low_wl := BREEZE_DD_ROPE_ORIG / BREEZE_DD_ROPE_LOW
	high_wl := BREEZE_DD_ROPE_ORIG / BREEZE_DD_ROPE_HIGH
	for i in 0 ..< half {
		freq := math.pow(BREEZE_DD_ROPE_BASE, -f32(2 * i) / f32(hd))
		wl := 2.0 * pi / freq
		if wl > low_wl {
			out[i] = BREEZE_DD_ROPE_FAC
		} else if wl < high_wl {
			out[i] = 1.0
		} else {
			sm := (BREEZE_DD_ROPE_ORIG / wl - BREEZE_DD_ROPE_LOW) / (BREEZE_DD_ROPE_HIGH - BREEZE_DD_ROPE_LOW)
			out[i] = 1.0 / ((1.0 - sm) / BREEZE_DD_ROPE_FAC + sm)
		}
	}
}

cpu_rope_ext_vec :: proc "contextless" (x: []f32, pos, head_dim: int, freq_base, freq_scale: f32, freq_factors: []f32 = nil) {
	half := head_dim / 2
	for i in 0 ..< half {
		freq := math.pow(freq_base, -f32(2 * i) / f32(head_dim))
		if len(freq_factors) >= half do freq /= freq_factors[i]
		ang := f32(pos) * freq_scale * freq
		c := math.cos(ang)
		s := math.sin(ang)
		x0 := x[i]
		x1 := x[i + half]
		x[i] = x0 * c - x1 * s
		x[i + half] = x0 * s + x1 * c
	}
}

cpu_gqa_bidir_attn :: proc(
	q, k, v, out: []f32,
	t_frames, n_heads, n_kv_heads, head_dim, sliding_window: int,
) {
	q_dim := n_heads * head_dim
	kv_dim := n_kv_heads * head_dim
	rep := n_heads / n_kv_heads
	scale := 1.0 / math.sqrt(f32(head_dim))
	scores := make([]f32, t_frames, context.temp_allocator)
	left := (sliding_window + 1) / 2
	right := sliding_window / 2 + 1

	for t in 0 ..< t_frames {
		p0 := 0
		p1 := t_frames
		if sliding_window > 0 {
			p0 = max(0, t - (left - 1))
			p1 = min(t_frames, t + right)
		}
		for qh in 0 ..< n_heads {
			kvh := qh / rep
			qv := q[t * q_dim + qh * head_dim : t * q_dim + (qh + 1) * head_dim]
			max_s := math.inf_f32(-1)
			for p in p0 ..< p1 {
				kv := k[p * kv_dim + kvh * head_dim : p * kv_dim + (kvh + 1) * head_dim]
				dot := f32(0.0)
				for d in 0 ..< head_dim do dot += qv[d] * kv[d]
				sc := dot * scale
				scores[p] = sc
				if sc > max_s do max_s = sc
			}
			l_sum := f32(0.0)
			for p in p0 ..< p1 {
				w := math.exp(scores[p] - max_s)
				scores[p] = w
				l_sum += w
			}
			inv_l := 1.0 / l_sum
			ov := out[t * q_dim + qh * head_dim : t * q_dim + (qh + 1) * head_dim]
			for d in 0 ..< head_dim {
				acc := f32(0.0)
				for p in p0 ..< p1 do acc += scores[p] * v[p * kv_dim + kvh * head_dim + d]
				ov[d] = acc * inv_l
			}
		}
	}
}

Cpu_TE_Layer_Raw :: struct {
	attn_norm:      []f32,
	post_attn_norm: []f32,
	ffn_norm:       []f32,
	post_ffn_norm:  []f32,
	q_norm:         []f32,
	k_norm:         []f32,
	q_w:            []u8,
	k_w:            []u8,
	v_w:            []u8,
	o_w:            []u8,
	gate_w:         []u8,
	up_w:           []u8,
	down_w:         []u8,
}

@(private = "file")
brz_rd_f32_t :: proc(r: ^File_Reader, g: ^Gguf_Info, nm: string) -> (out: []f32, e: Audio_Error) {
	idx, ok := g.tensor_map[nm]
	if !ok do return nil, .Missing_Tensor
	td := &g.tensors[idx]
	raw := make([]u8, int(td.n_bytes))
	if re := file_read_at_raw(r.handle, r.event, g.data_offset + td.offset, raw_data(raw), td.n_bytes); re != .None {
		delete(raw); return nil, re
	}
	return (cast([^]f32)raw_data(raw))[:td.n_bytes / 4], .None
}

@(private = "file")
brz_rd_u8_t :: proc(r: ^File_Reader, g: ^Gguf_Info, nm: string) -> (out: []u8, e: Audio_Error) {
	idx, ok := g.tensor_map[nm]
	if !ok do return nil, .Missing_Tensor
	td := &g.tensors[idx]
	raw := make([]u8, int(td.n_bytes))
	if re := file_read_at_raw(r.handle, r.event, g.data_offset + td.offset, raw_data(raw), td.n_bytes); re != .None {
		delete(raw); return nil, re
	}
	return raw, .None
}

@(private = "file")
brz_join :: proc(p, s: string) -> string {
	b := make([]u8, len(p) + len(s), context.temp_allocator)
	copy(b[:len(p)], p); copy(b[len(p):], s)
	return string(b)
}

cpu_load_te_layer_raw :: proc(r: ^File_Reader, g: ^Gguf_Info, prefix: string) -> (l: Cpu_TE_Layer_Raw, err: Audio_Error) {
	defer if err != .None do cpu_free_te_layer_raw(&l)
	if l.attn_norm, err      = brz_rd_f32_t(r, g, brz_join(prefix, ".attn_norm.weight")); err != .None do return
	if l.post_attn_norm, err = brz_rd_f32_t(r, g, brz_join(prefix, ".post_attn_norm.weight")); err != .None do return
	if l.ffn_norm, err       = brz_rd_f32_t(r, g, brz_join(prefix, ".ffn_norm.weight")); err != .None do return
	if l.post_ffn_norm, err  = brz_rd_f32_t(r, g, brz_join(prefix, ".post_ffn_norm.weight")); err != .None do return
	if l.q_norm, err         = brz_rd_f32_t(r, g, brz_join(prefix, ".attn_q_norm.weight")); err != .None do return
	if l.k_norm, err         = brz_rd_f32_t(r, g, brz_join(prefix, ".attn_k_norm.weight")); err != .None do return
	if l.q_w, err            = brz_rd_u8_t(r, g, brz_join(prefix, ".attn_q.weight")); err != .None do return
	if l.k_w, err            = brz_rd_u8_t(r, g, brz_join(prefix, ".attn_k.weight")); err != .None do return
	if l.v_w, err            = brz_rd_u8_t(r, g, brz_join(prefix, ".attn_v.weight")); err != .None do return
	if l.o_w, err            = brz_rd_u8_t(r, g, brz_join(prefix, ".attn_output.weight")); err != .None do return
	if l.gate_w, err         = brz_rd_u8_t(r, g, brz_join(prefix, ".ffn_gate.weight")); err != .None do return
	if l.up_w, err           = brz_rd_u8_t(r, g, brz_join(prefix, ".ffn_up.weight")); err != .None do return
	if l.down_w, err         = brz_rd_u8_t(r, g, brz_join(prefix, ".ffn_down.weight")); err != .None do return
	return l, .None
}

cpu_free_te_layer_raw :: proc(l: ^Cpu_TE_Layer_Raw) {
	ff :: proc(s: []f32) { if len(s) > 0 do delete((cast([^]u8)raw_data(s))[:len(s) * 4]) }
	ff(l.attn_norm); ff(l.post_attn_norm); ff(l.ffn_norm); ff(l.post_ffn_norm); ff(l.q_norm); ff(l.k_norm)
	if len(l.q_w) > 0 do delete(l.q_w)
	if len(l.k_w) > 0 do delete(l.k_w)
	if len(l.v_w) > 0 do delete(l.v_w)
	if len(l.o_w) > 0 do delete(l.o_w)
	if len(l.gate_w) > 0 do delete(l.gate_w)
	if len(l.up_w) > 0 do delete(l.up_w)
	if len(l.down_w) > 0 do delete(l.down_w)
	l^ = {}
}

cpu_te_layer_forward_ex :: proc(l: ^Cpu_TE_Layer_Raw, x: []f32, t_frames: int, is_full: bool, use_q8_1_act: bool) {
	lin :: proc(w: []u8, inp, out: []f32, r, c, t: int, q8: bool) {
		if q8 { cpu_linear_q8_0_q8_1_act(w, inp, nil, out, r, c, t) } else { cpu_linear_q8_0(w, inp, nil, out, r, c, t) }
	}
	H := BREEZE_TE_HIDDEN; F := BREEZE_TE_FFN; HD := BREEZE_TE_HEAD_DIM
	QD := BREEZE_TE_HEADS * HD; KVD := BREEZE_TE_KV_HEADS * HD
	theta := is_full ? BREEZE_TE_ROPE_FULL : BREEZE_TE_ROPE_SLID
	fs := is_full ? BREEZE_TE_FS_FULL : f32(1.0)
	win := is_full ? 0 : BREEZE_TE_WINDOW

	xn := make([]f32, t_frames * H, context.temp_allocator)
	q := make([]f32, t_frames * QD, context.temp_allocator)
	k := make([]f32, t_frames * KVD, context.temp_allocator)
	v := make([]f32, t_frames * KVD, context.temp_allocator)
	ao := make([]f32, t_frames * QD, context.temp_allocator)
	op := make([]f32, t_frames * H, context.temp_allocator)
	gate := make([]f32, t_frames * F, context.temp_allocator)
	up := make([]f32, t_frames * F, context.temp_allocator)
	gu := make([]f32, t_frames * F, context.temp_allocator)
	mlp := make([]f32, t_frames * H, context.temp_allocator)

	cpu_rmsnorm(x, l.attn_norm, xn, H, t_frames, BREEZE_TE_RMS_EPS)
	lin(l.q_w, xn, q, QD, H, t_frames, use_q8_1_act)
	lin(l.k_w, xn, k, KVD, H, t_frames, use_q8_1_act)
	lin(l.v_w, xn, v, KVD, H, t_frames, use_q8_1_act)

	cpu_rmsnorm(q, l.q_norm, q, HD, t_frames * BREEZE_TE_HEADS, BREEZE_TE_RMS_EPS)
	cpu_rmsnorm(k, l.k_norm, k, HD, t_frames * BREEZE_TE_KV_HEADS, BREEZE_TE_RMS_EPS)
	for t in 0 ..< t_frames {
		for h in 0 ..< BREEZE_TE_HEADS do cpu_rope_ext_vec(q[t * QD + h * HD : t * QD + (h + 1) * HD], t, HD, theta, fs)
		for h in 0 ..< BREEZE_TE_KV_HEADS do cpu_rope_ext_vec(k[t * KVD + h * HD : t * KVD + (h + 1) * HD], t, HD, theta, fs)
	}
	cpu_gqa_bidir_attn(q, k, v, ao, t_frames, BREEZE_TE_HEADS, BREEZE_TE_KV_HEADS, HD, win)
	lin(l.o_w, ao, op, H, QD, t_frames, use_q8_1_act)
	cpu_rmsnorm(op, l.post_attn_norm, op, H, t_frames, BREEZE_TE_RMS_EPS)
	for i in 0 ..< t_frames * H do x[i] += op[i]

	cpu_rmsnorm(x, l.ffn_norm, xn, H, t_frames, BREEZE_TE_RMS_EPS)
	lin(l.gate_w, xn, gate, F, H, t_frames, use_q8_1_act)
	lin(l.up_w, xn, up, F, H, t_frames, use_q8_1_act)
	cpu_geglu(gate, up, gu)
	lin(l.down_w, gu, mlp, H, F, t_frames, use_q8_1_act)
	cpu_rmsnorm(mlp, l.post_ffn_norm, mlp, H, t_frames, BREEZE_TE_RMS_EPS)
	for i in 0 ..< t_frames * H do x[i] += mlp[i]
}

cpu_breeze_bb_layer_forward_ex :: proc(l: ^Cpu_Qwen_Layer_Raw, x, k_cache, v_cache: []f32, t_frames, pos0: int, use_q8_1_act: bool) {
	lin :: proc(w: []u8, inp, out: []f32, r, c, t: int, q8: bool) {
		if q8 { cpu_linear_q8_0_q8_1_act(w, inp, nil, out, r, c, t) } else { cpu_linear_q8_0(w, inp, nil, out, r, c, t) }
	}
	H := BREEZE_BB_HIDDEN; F := BREEZE_BB_FFN; HD := BREEZE_BB_HEAD_DIM
	QD := BREEZE_BB_HEADS * HD; KVD := BREEZE_BB_KV_HEADS * HD

	xn := make([]f32, t_frames * H, context.temp_allocator)
	q := make([]f32, t_frames * QD, context.temp_allocator)
	k := make([]f32, t_frames * KVD, context.temp_allocator)
	v := make([]f32, t_frames * KVD, context.temp_allocator)
	ao := make([]f32, t_frames * QD, context.temp_allocator)
	op := make([]f32, t_frames * H, context.temp_allocator)
	gate := make([]f32, t_frames * F, context.temp_allocator)
	up := make([]f32, t_frames * F, context.temp_allocator)
	gu := make([]f32, t_frames * F, context.temp_allocator)
	mlp := make([]f32, t_frames * H, context.temp_allocator)

	cpu_rmsnorm(x, l.attn_norm, xn, H, t_frames, BREEZE_BB_RMS_EPS)
	lin(l.q_w, xn, q, QD, H, t_frames, use_q8_1_act)
	lin(l.k_w, xn, k, KVD, H, t_frames, use_q8_1_act)
	lin(l.v_w, xn, v, KVD, H, t_frames, use_q8_1_act)

	cpu_rmsnorm(q, l.q_norm, q, HD, t_frames * BREEZE_BB_HEADS, BREEZE_BB_RMS_EPS)
	cpu_rmsnorm(k, l.k_norm, k, HD, t_frames * BREEZE_BB_KV_HEADS, BREEZE_BB_RMS_EPS)
	for t in 0 ..< t_frames {
		p := pos0 + t
		for h in 0 ..< BREEZE_BB_HEADS do cpu_rope_ext_vec(q[t * QD + h * HD : t * QD + (h + 1) * HD], p, HD, BREEZE_BB_ROPE_BASE, 1.0)
		for h in 0 ..< BREEZE_BB_KV_HEADS {
			ks := k[t * KVD + h * HD : t * KVD + (h + 1) * HD]
			cpu_rope_ext_vec(ks, p, HD, BREEZE_BB_ROPE_BASE, 1.0)
			copy(k_cache[p * KVD + h * HD : p * KVD + (h + 1) * HD], ks)
			copy(v_cache[p * KVD + h * HD : p * KVD + (h + 1) * HD], v[t * KVD + h * HD : t * KVD + (h + 1) * HD])
		}
	}
	cpu_gqa_causal_attn(q, k_cache, v_cache, ao, t_frames, BREEZE_BB_HEADS, BREEZE_BB_KV_HEADS, HD, pos0)
	lin(l.o_w, ao, op, H, QD, t_frames, use_q8_1_act)
	for i in 0 ..< t_frames * H do x[i] += op[i]

	cpu_rmsnorm(x, l.ffn_norm, xn, H, t_frames, BREEZE_BB_RMS_EPS)
	lin(l.gate_w, xn, gate, F, H, t_frames, use_q8_1_act)
	lin(l.up_w, xn, up, F, H, t_frames, use_q8_1_act)
	cpu_swiglu(gate, up, gu)
	lin(l.down_w, gu, mlp, H, F, t_frames, use_q8_1_act)
	for i in 0 ..< t_frames * H do x[i] += mlp[i]
}

cpu_load_dd_layer_raw :: proc(r: ^File_Reader, g: ^Gguf_Info, prefix: string) -> (l: Cpu_Qwen_Layer_Raw, err: Audio_Error) {
	defer if err != .None do cpu_free_layer_raw(&l)
	if l.attn_norm, err = brz_rd_f32_t(r, g, brz_join(prefix, ".attn_norm.weight")); err != .None do return
	if l.ffn_norm, err  = brz_rd_f32_t(r, g, brz_join(prefix, ".ffn_norm.weight")); err != .None do return
	if l.q_w, err       = brz_rd_u8_t(r, g, brz_join(prefix, ".attn_q.weight")); err != .None do return
	if l.k_w, err       = brz_rd_u8_t(r, g, brz_join(prefix, ".attn_k.weight")); err != .None do return
	if l.v_w, err       = brz_rd_u8_t(r, g, brz_join(prefix, ".attn_v.weight")); err != .None do return
	if l.o_w, err       = brz_rd_u8_t(r, g, brz_join(prefix, ".attn_output.weight")); err != .None do return
	if l.gate_w, err    = brz_rd_u8_t(r, g, brz_join(prefix, ".ffn_gate.weight")); err != .None do return
	if l.up_w, err      = brz_rd_u8_t(r, g, brz_join(prefix, ".ffn_up.weight")); err != .None do return
	if l.down_w, err    = brz_rd_u8_t(r, g, brz_join(prefix, ".ffn_down.weight")); err != .None do return
	return l, .None
}

cpu_breeze_dd_layer_forward_ex :: proc(l: ^Cpu_Qwen_Layer_Raw, x, k_cache, v_cache: []f32, ff: []f32, t_frames, pos0: int, use_q8_1_act: bool) {
	lin :: proc(w: []u8, inp, out: []f32, r, c, t: int, q8: bool) {
		if q8 { cpu_linear_q8_0_q8_1_act(w, inp, nil, out, r, c, t) } else { cpu_linear_q8_0(w, inp, nil, out, r, c, t) }
	}
	H := BREEZE_DD_HIDDEN; F := BREEZE_DD_FFN; HD := BREEZE_DD_HEAD_DIM
	QD := BREEZE_DD_HEADS * HD; KVD := BREEZE_DD_KV_HEADS * HD

	xn := make([]f32, t_frames * H, context.temp_allocator)
	q := make([]f32, t_frames * QD, context.temp_allocator)
	k := make([]f32, t_frames * KVD, context.temp_allocator)
	v := make([]f32, t_frames * KVD, context.temp_allocator)
	ao := make([]f32, t_frames * QD, context.temp_allocator)
	op := make([]f32, t_frames * H, context.temp_allocator)
	gate := make([]f32, t_frames * F, context.temp_allocator)
	up := make([]f32, t_frames * F, context.temp_allocator)
	gu := make([]f32, t_frames * F, context.temp_allocator)
	mlp := make([]f32, t_frames * H, context.temp_allocator)

	cpu_rmsnorm(x, l.attn_norm, xn, H, t_frames, BREEZE_DD_RMS_EPS)
	lin(l.q_w, xn, q, QD, H, t_frames, use_q8_1_act)
	lin(l.k_w, xn, k, KVD, H, t_frames, use_q8_1_act)
	lin(l.v_w, xn, v, KVD, H, t_frames, use_q8_1_act)

	for t in 0 ..< t_frames {
		p := pos0 + t
		for h in 0 ..< BREEZE_DD_HEADS do cpu_rope_ext_vec(q[t * QD + h * HD : t * QD + (h + 1) * HD], p, HD, BREEZE_DD_ROPE_BASE, 1.0, ff)
		for h in 0 ..< BREEZE_DD_KV_HEADS {
			ks := k[t * KVD + h * HD : t * KVD + (h + 1) * HD]
			cpu_rope_ext_vec(ks, p, HD, BREEZE_DD_ROPE_BASE, 1.0, ff)
			copy(k_cache[p * KVD + h * HD : p * KVD + (h + 1) * HD], ks)
			copy(v_cache[p * KVD + h * HD : p * KVD + (h + 1) * HD], v[t * KVD + h * HD : t * KVD + (h + 1) * HD])
		}
	}
	cpu_gqa_causal_attn(q, k_cache, v_cache, ao, t_frames, BREEZE_DD_HEADS, BREEZE_DD_KV_HEADS, HD, pos0)
	lin(l.o_w, ao, op, H, QD, t_frames, use_q8_1_act)
	for i in 0 ..< t_frames * H do x[i] += op[i]

	cpu_rmsnorm(x, l.ffn_norm, xn, H, t_frames, BREEZE_DD_RMS_EPS)
	lin(l.gate_w, xn, gate, F, H, t_frames, use_q8_1_act)
	lin(l.up_w, xn, up, F, H, t_frames, use_q8_1_act)
	cpu_swiglu(gate, up, gu)
	lin(l.down_w, gu, mlp, H, F, t_frames, use_q8_1_act)
	for i in 0 ..< t_frames * H do x[i] += mlp[i]
}
