package bionic_audio

import "core:math"

// Exact f32 CPU reference implementations for Qwen3-TTS Talker and Code Predictor
// parity gates (BA2-G3). Reads raw Q8_0 / F32 tensors directly from GGUF bytes.

cpu_dequant_q8_0_row :: proc "contextless" (w_bytes: []u8, row, cols: int, dst: []f32) {
	nb := cols / 32
	rb := nb * 34
	base := row * rb
	for b in 0 ..< nb {
		boff := base + b * 34
		d := f16_to_f32(load_u16_le(w_bytes, boff))
		for j in 0 ..< 32 {
			dst[b * 32 + j] = d * f32(i8(w_bytes[boff + 2 + j]))
		}
	}
}

cpu_linear_q8_0 :: proc(w_bytes: []u8, x: []f32, bias: []f32, out: []f32, rows, cols, t_frames: int) {
	nb := cols / 32
	rb := nb * 34
	for t in 0 ..< t_frames {
		xt := x[t * cols : (t + 1) * cols]
		ot := out[t * rows : (t + 1) * rows]
		for r in 0 ..< rows {
			acc := f32(0.0)
			rbase := r * rb
			for b in 0 ..< nb {
				boff := rbase + b * 34
				d := f16_to_f32(load_u16_le(w_bytes, boff))
				bsum := f32(0.0)
				for j in 0 ..< 32 {
					bsum += f32(i8(w_bytes[boff + 2 + j])) * xt[b * 32 + j]
				}
				acc += d * bsum
			}
			if bias != nil do acc += bias[r]
			ot[r] = acc
		}
	}
}

// Exact CPU mirror of quantize_q8_1.comp + linear_q8_0.comp (isolates shader error from Q8_1 act quantization).
cpu_linear_q8_0_q8_1_act :: proc(w_bytes: []u8, x: []f32, bias: []f32, out: []f32, rows, cols, t_frames: int) {
	nb := cols / 32
	rb := nb * 34
	qx := make([]i8, cols, context.temp_allocator)
	dx := make([]f32, nb, context.temp_allocator)
	for t in 0 ..< t_frames {
		xt := x[t * cols : (t + 1) * cols]
		for b in 0 ..< nb {
			amax := f32(0.0)
			for j in 0 ..< 32 {
				a := abs(xt[b * 32 + j])
				if a > amax do amax = a
			}
			d_f32 := amax / 127.0
			inv_d := d_f32 != 0.0 ? (1.0 / d_f32) : 0.0
			for j in 0 ..< 32 {
				v := xt[b * 32 + j] * inv_d
				// IEEE round-half-to-even matching GLSL roundEven()
				fl := math.floor(v)
				fr := v - fl
				q: int
				if fr > 0.5 { q = int(fl) + 1 }
				else if fr < 0.5 { q = int(fl) }
				else { fli := int(fl); q = (fli & 1) == 0 ? fli : fli + 1 }
				qx[b * 32 + j] = i8(clamp(q, -127, 127))
			}
			dx[b] = f16_to_f32(f32_to_f16(d_f32))
		}
		ot := out[t * rows : (t + 1) * rows]
		for r in 0 ..< rows {
			acc := f32(0.0)
			rbase := r * rb
			for b in 0 ..< nb {
				boff := rbase + b * 34
				dw := f16_to_f32(load_u16_le(w_bytes, boff))
				isum: i32 = 0
				for j in 0 ..< 32 {
					isum += i32(i8(w_bytes[boff + 2 + j])) * i32(qx[b * 32 + j])
				}
				acc += dw * dx[b] * f32(isum)
			}
			if bias != nil do acc += bias[r]
			ot[r] = acc
		}
	}
}

cpu_qwen3_layer_forward_ex :: proc(
	layer: ^Cpu_Qwen_Layer_Raw,
	x: []f32,
	k_cache: []f32,
	v_cache: []f32,
	t_frames, pos0: int,
	use_q8_1_act: bool,
) {
	lin :: proc(w: []u8, inp: []f32, b: []f32, out: []f32, r, c, t: int, q8: bool) {
		if q8 { cpu_linear_q8_0_q8_1_act(w, inp, b, out, r, c, t) } else { cpu_linear_q8_0(w, inp, b, out, r, c, t) }
	}
	q_dim := QWEN_HEADS * QWEN_HEAD_DIM
	kv_dim := QWEN_KV_HEADS * QWEN_HEAD_DIM
	xn := make([]f32, t_frames * QWEN_HIDDEN, context.temp_allocator)
	q := make([]f32, t_frames * q_dim, context.temp_allocator)
	k := make([]f32, t_frames * kv_dim, context.temp_allocator)
	v := make([]f32, t_frames * kv_dim, context.temp_allocator)
	ao := make([]f32, t_frames * q_dim, context.temp_allocator)
	op := make([]f32, t_frames * QWEN_HIDDEN, context.temp_allocator)
	gate := make([]f32, t_frames * QWEN_FFN, context.temp_allocator)
	up := make([]f32, t_frames * QWEN_FFN, context.temp_allocator)
	gu := make([]f32, t_frames * QWEN_FFN, context.temp_allocator)
	mlp := make([]f32, t_frames * QWEN_HIDDEN, context.temp_allocator)

	cpu_rmsnorm(x, layer.attn_norm, xn, QWEN_HIDDEN, t_frames, QWEN_RMS_EPS)
	lin(layer.q_w, xn, nil, q, q_dim, QWEN_HIDDEN, t_frames, use_q8_1_act)
	lin(layer.k_w, xn, nil, k, kv_dim, QWEN_HIDDEN, t_frames, use_q8_1_act)
	lin(layer.v_w, xn, nil, v, kv_dim, QWEN_HIDDEN, t_frames, use_q8_1_act)

	cpu_rmsnorm(q, layer.q_norm, q, QWEN_HEAD_DIM, t_frames * QWEN_HEADS, QWEN_RMS_EPS)
	cpu_rmsnorm(k, layer.k_norm, k, QWEN_HEAD_DIM, t_frames * QWEN_KV_HEADS, QWEN_RMS_EPS)

	for t in 0 ..< t_frames {
		p := pos0 + t
		for h in 0 ..< QWEN_HEADS {
			cpu_neox_rope_vec(q[t * q_dim + h * QWEN_HEAD_DIM : t * q_dim + (h + 1) * QWEN_HEAD_DIM], p, QWEN_HEAD_DIM, QWEN_ROPE_THETA)
		}
		for h in 0 ..< QWEN_KV_HEADS {
			ks := k[t * kv_dim + h * QWEN_HEAD_DIM : t * kv_dim + (h + 1) * QWEN_HEAD_DIM]
			cpu_neox_rope_vec(ks, p, QWEN_HEAD_DIM, QWEN_ROPE_THETA)
			copy(k_cache[p * kv_dim + h * QWEN_HEAD_DIM : p * kv_dim + (h + 1) * QWEN_HEAD_DIM], ks)
			copy(v_cache[p * kv_dim + h * QWEN_HEAD_DIM : p * kv_dim + (h + 1) * QWEN_HEAD_DIM],
				v[t * kv_dim + h * QWEN_HEAD_DIM : t * kv_dim + (h + 1) * QWEN_HEAD_DIM])
		}
	}

	cpu_gqa_causal_attn(q, k_cache, v_cache, ao, t_frames, QWEN_HEADS, QWEN_KV_HEADS, QWEN_HEAD_DIM, pos0)
	lin(layer.o_w, ao, nil, op, QWEN_HIDDEN, q_dim, t_frames, use_q8_1_act)
	for i in 0 ..< t_frames * QWEN_HIDDEN do x[i] += op[i]

	cpu_rmsnorm(x, layer.ffn_norm, xn, QWEN_HIDDEN, t_frames, QWEN_RMS_EPS)
	lin(layer.gate_w, xn, nil, gate, QWEN_FFN, QWEN_HIDDEN, t_frames, use_q8_1_act)
	lin(layer.up_w, xn, nil, up, QWEN_FFN, QWEN_HIDDEN, t_frames, use_q8_1_act)
	cpu_swiglu(gate, up, gu)
	lin(layer.down_w, gu, nil, mlp, QWEN_HIDDEN, QWEN_FFN, t_frames, use_q8_1_act)
	for i in 0 ..< t_frames * QWEN_HIDDEN do x[i] += mlp[i]
}

cpu_rmsnorm :: proc "contextless" (x, w, out: []f32, n, num_vecs: int, eps: f32) {
	for v in 0 ..< num_vecs {
		off := v * n
		ss := f32(0.0)
		for i in 0 ..< n {
			val := x[off + i]
			ss += val * val
		}
		inv := 1.0 / math.sqrt(ss / f32(n) + eps)
		for i in 0 ..< n {
			out[off + i] = x[off + i] * inv * w[i]
		}
	}
}

cpu_silu_inplace :: proc "contextless" (x: []f32) {
	for i in 0 ..< len(x) {
		v := x[i]
		x[i] = v / (1.0 + math.exp(-v))
	}
}

cpu_swiglu :: proc "contextless" (gate, up, out: []f32) {
	for i in 0 ..< len(out) {
		g := gate[i]
		out[i] = (g / (1.0 + math.exp(-g))) * up[i]
	}
}

cpu_neox_rope_vec :: proc "contextless" (x: []f32, pos, head_dim: int, freq_base: f32) {
	half_hd := head_dim / 2
	for i in 0 ..< half_hd {
		freq := math.pow(freq_base, -f32(2 * i) / f32(head_dim))
		ang := f32(pos) * freq
		c := math.cos(ang)
		s := math.sin(ang)
		x0 := x[i]
		x1 := x[i + half_hd]
		x[i] = x0 * c - x1 * s
		x[i + half_hd] = x0 * s + x1 * c
	}
}

cpu_gqa_causal_attn :: proc(
	q: []f32,
	k_cache: []f32,
	v_cache: []f32,
	out: []f32,
	t_frames, n_heads, n_kv_heads, head_dim, pos0: int,
) {
	q_dim := n_heads * head_dim
	kv_dim := n_kv_heads * head_dim
	rep := n_heads / n_kv_heads
	scale := 1.0 / math.sqrt(f32(head_dim))
	scores := make([]f32, pos0 + t_frames, context.temp_allocator)

	for t in 0 ..< t_frames {
		pq := pos0 + t
		for qh in 0 ..< n_heads {
			kvh := qh / rep
			qv := q[t * q_dim + qh * head_dim : t * q_dim + (qh + 1) * head_dim]
			max_s := math.inf_f32(-1)
			for p in 0 ..< pq + 1 {
				kv := k_cache[p * kv_dim + kvh * head_dim : p * kv_dim + (kvh + 1) * head_dim]
				dot := f32(0.0)
				for d in 0 ..< head_dim do dot += qv[d] * kv[d]
				sc := dot * scale
				scores[p] = sc
				if sc > max_s do max_s = sc
			}
			l_sum := f32(0.0)
			for p in 0 ..< pq + 1 {
				w := math.exp(scores[p] - max_s)
				scores[p] = w
				l_sum += w
			}
			inv_l := 1.0 / l_sum
			ov := out[t * q_dim + qh * head_dim : t * q_dim + (qh + 1) * head_dim]
			for d in 0 ..< head_dim {
				acc := f32(0.0)
				for p in 0 ..< pq + 1 {
					acc += scores[p] * v_cache[p * kv_dim + kvh * head_dim + d]
				}
				ov[d] = acc * inv_l
			}
		}
	}
}

Cpu_Qwen_Layer_Raw :: struct {
	attn_norm: []f32,
	q_norm:    []f32,
	k_norm:    []f32,
	ffn_norm:  []f32,
	q_w:       []u8, // Q8_0 [2048, 1024]
	k_w:       []u8, // Q8_0 [1024, 1024]
	v_w:       []u8, // Q8_0 [1024, 1024]
	o_w:       []u8, // Q8_0 [1024, 2048]
	gate_w:    []u8, // Q8_0 [3072, 1024]
	up_w:      []u8, // Q8_0 [3072, 1024]
	down_w:    []u8, // Q8_0 [1024, 3072]
}

cpu_text_proj_mlp :: proc(
	x_2048: []f32,
	fc1_w: []u8,
	fc1_b: []f32,
	fc2_w: []u8,
	fc2_b: []f32,
	out_1024: []f32,
	t_frames: int,
) {
	mid := make([]f32, t_frames * QWEN_TEXT_HIDDEN, context.temp_allocator)
	cpu_linear_q8_0(fc1_w, x_2048, fc1_b, mid, QWEN_TEXT_HIDDEN, QWEN_TEXT_HIDDEN, t_frames)
	cpu_silu_inplace(mid)
	cpu_linear_q8_0(fc2_w, mid, fc2_b, out_1024, QWEN_HIDDEN, QWEN_TEXT_HIDDEN, t_frames)
}

cpu_qwen3_layer_forward :: proc(
	layer: ^Cpu_Qwen_Layer_Raw,
	x: []f32,
	k_cache: []f32,
	v_cache: []f32,
	t_frames, pos0: int,
) {
	q_dim := QWEN_HEADS * QWEN_HEAD_DIM
	kv_dim := QWEN_KV_HEADS * QWEN_HEAD_DIM
	xn := make([]f32, t_frames * QWEN_HIDDEN, context.temp_allocator)
	q := make([]f32, t_frames * q_dim, context.temp_allocator)
	k := make([]f32, t_frames * kv_dim, context.temp_allocator)
	v := make([]f32, t_frames * kv_dim, context.temp_allocator)
	ao := make([]f32, t_frames * q_dim, context.temp_allocator)
	op := make([]f32, t_frames * QWEN_HIDDEN, context.temp_allocator)
	gate := make([]f32, t_frames * QWEN_FFN, context.temp_allocator)
	up := make([]f32, t_frames * QWEN_FFN, context.temp_allocator)
	gu := make([]f32, t_frames * QWEN_FFN, context.temp_allocator)
	mlp := make([]f32, t_frames * QWEN_HIDDEN, context.temp_allocator)

	cpu_rmsnorm(x, layer.attn_norm, xn, QWEN_HIDDEN, t_frames, QWEN_RMS_EPS)
	cpu_linear_q8_0(layer.q_w, xn, nil, q, q_dim, QWEN_HIDDEN, t_frames)
	cpu_linear_q8_0(layer.k_w, xn, nil, k, kv_dim, QWEN_HIDDEN, t_frames)
	cpu_linear_q8_0(layer.v_w, xn, nil, v, kv_dim, QWEN_HIDDEN, t_frames)

	cpu_rmsnorm(q, layer.q_norm, q, QWEN_HEAD_DIM, t_frames * QWEN_HEADS, QWEN_RMS_EPS)
	cpu_rmsnorm(k, layer.k_norm, k, QWEN_HEAD_DIM, t_frames * QWEN_KV_HEADS, QWEN_RMS_EPS)

	for t in 0 ..< t_frames {
		p := pos0 + t
		for h in 0 ..< QWEN_HEADS {
			cpu_neox_rope_vec(q[t * q_dim + h * QWEN_HEAD_DIM : t * q_dim + (h + 1) * QWEN_HEAD_DIM], p, QWEN_HEAD_DIM, QWEN_ROPE_THETA)
		}
		for h in 0 ..< QWEN_KV_HEADS {
			ks := k[t * kv_dim + h * QWEN_HEAD_DIM : t * kv_dim + (h + 1) * QWEN_HEAD_DIM]
			cpu_neox_rope_vec(ks, p, QWEN_HEAD_DIM, QWEN_ROPE_THETA)
			copy(k_cache[p * kv_dim + h * QWEN_HEAD_DIM : p * kv_dim + (h + 1) * QWEN_HEAD_DIM], ks)
			copy(v_cache[p * kv_dim + h * QWEN_HEAD_DIM : p * kv_dim + (h + 1) * QWEN_HEAD_DIM],
				v[t * kv_dim + h * QWEN_HEAD_DIM : t * kv_dim + (h + 1) * QWEN_HEAD_DIM])
		}
	}

	cpu_gqa_causal_attn(q, k_cache, v_cache, ao, t_frames, QWEN_HEADS, QWEN_KV_HEADS, QWEN_HEAD_DIM, pos0)
	cpu_linear_q8_0(layer.o_w, ao, nil, op, QWEN_HIDDEN, q_dim, t_frames)
	for i in 0 ..< t_frames * QWEN_HIDDEN do x[i] += op[i]

	cpu_rmsnorm(x, layer.ffn_norm, xn, QWEN_HIDDEN, t_frames, QWEN_RMS_EPS)
	cpu_linear_q8_0(layer.gate_w, xn, nil, gate, QWEN_FFN, QWEN_HIDDEN, t_frames)
	cpu_linear_q8_0(layer.up_w, xn, nil, up, QWEN_FFN, QWEN_HIDDEN, t_frames)
	cpu_swiglu(gate, up, gu)
	cpu_linear_q8_0(layer.down_w, gu, nil, mlp, QWEN_HIDDEN, QWEN_FFN, t_frames)
	for i in 0 ..< t_frames * QWEN_HIDDEN do x[i] += mlp[i]
}

cpu_load_layer_raw :: proc(r: ^File_Reader, g: ^Gguf_Info, prefix: string) -> (l: Cpu_Qwen_Layer_Raw, err: Audio_Error) {
	rd_f32_t :: proc(r: ^File_Reader, g: ^Gguf_Info, nm: string) -> (out: []f32, e: Audio_Error) {
		idx, ok := g.tensor_map[nm]
		if !ok do return nil, .Missing_Tensor
		td := &g.tensors[idx]
		raw := make([]u8, int(td.n_bytes))
		if re := file_read_at_raw(r.handle, r.event, g.data_offset + td.offset, raw_data(raw), td.n_bytes); re != .None {
			delete(raw)
			return nil, re
		}
		return (cast([^]f32)raw_data(raw))[:td.n_bytes / 4], .None
	}
	rd_u8_t :: proc(r: ^File_Reader, g: ^Gguf_Info, nm: string) -> (out: []u8, e: Audio_Error) {
		idx, ok := g.tensor_map[nm]
		if !ok do return nil, .Missing_Tensor
		td := &g.tensors[idx]
		raw := make([]u8, int(td.n_bytes))
		if re := file_read_at_raw(r.handle, r.event, g.data_offset + td.offset, raw_data(raw), td.n_bytes); re != .None {
			delete(raw)
			return nil, re
		}
		return raw, .None
	}
	defer if err != .None do cpu_free_layer_raw(&l)
	nm_join :: proc(p, s: string) -> string {
		b := make([]u8, len(p) + len(s), context.temp_allocator)
		copy(b[:len(p)], p)
		copy(b[len(p):], s)
		return string(b)
	}
	if l.attn_norm, err = rd_f32_t(r, g, nm_join(prefix, ".attn_norm.weight")); err != .None do return
	if l.q_norm, err    = rd_f32_t(r, g, nm_join(prefix, ".attn_q_norm.weight")); err != .None do return
	if l.k_norm, err    = rd_f32_t(r, g, nm_join(prefix, ".attn_k_norm.weight")); err != .None do return
	if l.ffn_norm, err  = rd_f32_t(r, g, nm_join(prefix, ".ffn_norm.weight")); err != .None do return
	if l.q_w, err       = rd_u8_t(r, g, nm_join(prefix, ".attn_q.weight")); err != .None do return
	if l.k_w, err       = rd_u8_t(r, g, nm_join(prefix, ".attn_k.weight")); err != .None do return
	if l.v_w, err       = rd_u8_t(r, g, nm_join(prefix, ".attn_v.weight")); err != .None do return
	if l.o_w, err       = rd_u8_t(r, g, nm_join(prefix, ".attn_output.weight")); err != .None do return
	if l.gate_w, err    = rd_u8_t(r, g, nm_join(prefix, ".ffn_gate.weight")); err != .None do return
	if l.up_w, err      = rd_u8_t(r, g, nm_join(prefix, ".ffn_up.weight")); err != .None do return
	if l.down_w, err    = rd_u8_t(r, g, nm_join(prefix, ".ffn_down.weight")); err != .None do return
	return l, .None
}

cpu_free_layer_raw :: proc(l: ^Cpu_Qwen_Layer_Raw) {
	free_f32 :: proc(s: []f32) {
		if len(s) > 0 do delete((cast([^]u8)raw_data(s))[:len(s) * 4])
	}
	free_f32(l.attn_norm)
	free_f32(l.q_norm)
	free_f32(l.k_norm)
	free_f32(l.ffn_norm)
	if len(l.q_w) > 0 do delete(l.q_w)
	if len(l.k_w) > 0 do delete(l.k_w)
	if len(l.v_w) > 0 do delete(l.v_w)
	if len(l.o_w) > 0 do delete(l.o_w)
	if len(l.gate_w) > 0 do delete(l.gate_w)
	if len(l.up_w) > 0 do delete(l.up_w)
	if len(l.down_w) > 0 do delete(l.down_w)
	l^ = {}
}
