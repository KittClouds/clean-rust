package bionic_nli

import "core:math"

// Pure f32 CPU reference implementations for every Vulkan compute shader in bionic-nli (BN1-G4).

cpu_fwht_256 :: proc "contextless" (x, signs, out: []f32) {
	buf: [256]f32
	for i in 0 ..< 256 do buf[i] = x[i] * signs[i]
	h := 1
	for h < 256 {
		base := 0
		for base < 256 {
			for lane in 0 ..< h {
				a := buf[base + lane]
				b := buf[base + lane + h]
				buf[base + lane] = a + b
				buf[base + lane + h] = a - b
			}
			base += h * 2
		}
		h <<= 1
	}
	for i in 0 ..< 256 do out[i] = buf[i] * 0.0625
}

cpu_embed_rmsnorm_fwht :: proc "contextless" (
	q8_rows: []i8,
	q8_scales: []u16,
	norm_w: []u16,
	signs: []f32,
	x_out, h_rot: []f32,
	t_tokens, dim: int,
	eps: f32,
) {
	for t in 0 ..< t_tokens {
		base := t * dim
		sc := f16_to_f32(q8_scales[t])
		ss := f32(0)
		for d in 0 ..< dim {
			v := sc * f32(q8_rows[base + d])
			x_out[base + d] = v
			ss += v * v
		}
		ir := 1.0 / math.sqrt(ss / f32(dim) + eps)
		tmp: [256]f32
		for off := 0; off < dim; off += 256 {
			for j in 0 ..< 256 {
				d := off + j
				tmp[j] = x_out[base + d] * ir * f16_to_f32(norm_w[d])
			}
			cpu_fwht_256(tmp[:], signs[off : off + 256], h_rot[base + off : base + off + 256])
		}
	}
}

cpu_skip_rmsnorm_fwht :: proc "contextless" (
	x, add: []f32,
	norm_w: []u16,
	signs: []f32,
	h_rot: []f32,
	t_tokens, dim: int,
	eps: f32,
) {
	for t in 0 ..< t_tokens {
		base := t * dim
		ss := f32(0)
		for d in 0 ..< dim {
			v := x[base + d]
			if len(add) > 0 { v += add[base + d]; x[base + d] = v }
			ss += v * v
		}
		ir := 1.0 / math.sqrt(ss / f32(dim) + eps)
		tmp: [256]f32
		for off := 0; off < dim; off += 256 {
			for j in 0 ..< 256 {
				d := off + j
				tmp[j] = x[base + d] * ir * f16_to_f32(norm_w[d])
			}
			cpu_fwht_256(tmp[:], signs[off : off + 256], h_rot[base + off : base + off + 256])
		}
	}
}

cpu_fused_swiglu_fwht :: proc "contextless" (gate_up, signs, out: []f32, t_tokens, f_dim: int) {
	tmp: [256]f32
	for t in 0 ..< t_tokens {
		base := t * 2 * f_dim
		for off := 0; off < f_dim; off += 256 {
			for j in 0 ..< 256 {
				d := off + j
				g := gate_up[base + d]
				u := gate_up[base + f_dim + d]
				tmp[j] = (g / (1.0 + math.exp(-g))) * u
			}
			cpu_fwht_256(tmp[:], signs[off : off + 256], out[t * f_dim + off : t * f_dim + off + 256])
		}
	}
}

cpu_gemm_c6b_q4 :: proc "contextless" (
	w_codes: []u8,
	w_scales: []u16,
	codebk: []f32,
	x, out: []f32,
	m_rows, n_cols, k_dim: int,
) {
	ng := k_dim / 256
	half_k := k_dim / 2
	for m in 0 ..< m_rows {
		xp := x[m * k_dim : (m + 1) * k_dim]
		for n in 0 ..< n_cols {
			acc := f32(0)
			for g in 0 ..< ng {
				sc := f16_to_f32(w_scales[n * ng + g])
				gsum := f32(0)
				cb := n * half_k + g * 128
				xb := g * 256
				for p in 0 ..< 128 {
					bv := w_codes[cb + p]
					gsum += xp[xb + p * 2] * codebk[bv & 0x0F]
					gsum += xp[xb + p * 2 + 1] * codebk[bv >> 4]
				}
				acc += gsum * sc
			}
			out[m * n_cols + n] = acc
		}
	}
}

cpu_gemm_q8_0 :: proc "contextless" (w_q8: []u8, x, out: []f32, m_rows, n_cols, k_dim: int) {
	nb := k_dim / 32
	rb := nb * 34
	for m in 0 ..< m_rows {
		xp := x[m * k_dim : (m + 1) * k_dim]
		for n in 0 ..< n_cols {
			acc := f32(0)
			rbase := n * rb
			for b in 0 ..< nb {
				boff := rbase + b * 34
				d_bits := u16(w_q8[boff]) | (u16(w_q8[boff + 1]) << 8)
				d := f16_to_f32(d_bits)
				bsum := f32(0)
				for j in 0 ..< 32 {
					bsum += f32(i8(w_q8[boff + 2 + j])) * xp[b * 32 + j]
				}
				acc += d * bsum
			}
			out[m * n_cols + n] = acc
		}
	}
}

cpu_rope_dual :: proc "contextless" (
	qkv: []f32,
	cos_t, sin_t: []u16,
	pos_ids: []u32,
	t_tokens, n_heads, head_dim: int,
) {
	half := head_dim / 2
	D := n_heads * head_dim
	for t in 0 ..< t_tokens {
		pos := int(pos_ids[t])
		for qk in 0 ..< 2 {
			for h in 0 ..< n_heads {
				base := t * 3 * D + qk * D + h * head_dim
				for i in 0 ..< half {
					c := f16_to_f32(cos_t[pos * half + i])
					s := f16_to_f32(sin_t[pos * half + i])
					x0 := qkv[base + i]
					x1 := qkv[base + i + half]
					qkv[base + i] = x0 * c - x1 * s
					qkv[base + i + half] = x0 * s + x1 * c
				}
			}
		}
	}
}

cpu_varlen_sliding_attn :: proc(
	qkv, out: []f32,
	cu_seqlens, seq_of_tok: []u32,
	t_tokens, n_heads, head_dim, sliding_window: int,
) {
	D := n_heads * head_dim
	stride := 3 * D
	scale := 1.0 / math.sqrt(f32(head_dim))
	scores := make([]f32, t_tokens, context.temp_allocator)
	for t in 0 ..< t_tokens {
		sid := int(seq_of_tok[t])
		s0 := int(cu_seqlens[sid])
		s1 := int(cu_seqlens[sid + 1])
		p0 := s0
		p1 := s1
		if sliding_window > 0 {
			p0 = max(s0, t - sliding_window)
			p1 = min(s1, t + sliding_window + 1)
		}
		for h in 0 ..< n_heads {
			mx := math.inf_f32(-1)
			qoff := t * stride + h * head_dim
			for kp in p0 ..< p1 {
				koff := kp * stride + D + h * head_dim
				dot := f32(0)
				for d in 0 ..< head_dim do dot += qkv[qoff + d] * qkv[koff + d]
				sc := dot * scale
				scores[kp] = sc
				if sc > mx do mx = sc
			}
			lsum := f32(0)
			for kp in p0 ..< p1 {
				w := math.exp(scores[kp] - mx)
				scores[kp] = w
				lsum += w
			}
			inv := 1.0 / lsum
			ooff := t * D + h * head_dim
			for d in 0 ..< head_dim {
				acc := f32(0)
				for kp in p0 ..< p1 do acc += scores[kp] * qkv[kp * stride + 2 * D + h * head_dim + d]
				out[ooff + d] = acc * inv
			}
		}
	}
}

cpu_nli_head_softmax :: proc "contextless" (
	x: []f32,
	cu_seqlens: []u32,
	norm_w, cls_w, cls_b: []u16,
	logits_out, probs_out: []f32,
	batch_size, dim: int,
	eps: f32,
	label_map: u32,
) {
	ent_i := int(label_map & 0xFF)
	neu_i := int((label_map >> 8) & 0xFF)
	con_i := int((label_map >> 16) & 0xFF)
	xn: [1024]f32
	for b in 0 ..< batch_size {
		t0 := int(cu_seqlens[b])
		ss := f32(0)
		for d in 0 ..< dim { v := x[t0 * dim + d]; ss += v * v }
		ir := 1.0 / math.sqrt(ss / f32(dim) + eps)
		for d in 0 ..< dim do xn[d] = x[t0 * dim + d] * ir * f16_to_f32(norm_w[d])
		lg: [3]f32
		for c in 0 ..< 3 {
			acc := f16_to_f32(cls_b[c])
			for d in 0 ..< dim do acc += xn[d] * f16_to_f32(cls_w[c * dim + d])
			lg[c] = acc
			logits_out[b * 3 + c] = acc
		}
		m := max(lg[0], max(lg[1], lg[2]))
		e0 := math.exp(lg[0] - m); e1 := math.exp(lg[1] - m); e2 := math.exp(lg[2] - m)
		inv := 1.0 / (e0 + e1 + e2)
		pr := [3]f32{e0 * inv, e1 * inv, e2 * inv}
		probs_out[b * 3 + 0] = pr[ent_i]
		probs_out[b * 3 + 1] = pr[neu_i]
		probs_out[b * 3 + 2] = pr[con_i]
	}
}
