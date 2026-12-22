package bionic_audio

import "core:math"

// Exact f32 CPU reference implementations for every bionic-audio Vulkan compute primitive.

rvq_sum_embed_cpu_ref :: proc(
	codes: []i32,
	tables: [][]f32,
	t_frames, dim, n_sem, n_aco: int,
	sem_out, aco_out: []f32,
) {
	n_tot := n_sem + n_aco
	for t in 0 ..< t_frames {
		for d in 0 ..< dim {
			sa: f32 = 0
			for k in 0 ..< n_sem {
				idx := int(codes[t * n_tot + k])
				sa += tables[k][idx * dim + d]
			}
			aa: f32 = 0
			for k in 0 ..< n_aco {
				idx := int(codes[t * n_tot + n_sem + k])
				aa += tables[n_sem + k][idx * dim + d]
			}
			sem_out[t * dim + d] = sa
			aco_out[t * dim + d] = aa
		}
	}
}

causal_conv1d_cpu_ref :: proc(
	x: []f32,
	ring: []f32, // [L, in_ch], updated in-place if update_ring
	w: []f32,    // [out_ch, k_size, in_ch] (dense) or [out_ch, k_size] (depthwise)
	b: []f32,    // [out_ch] or nil
	out: []f32,  // [t_frames, out_ch]
	t_frames, in_ch, out_ch, k_size, dilation: int,
	depthwise: bool,
	update_ring: bool,
) {
	left_ctx := (k_size - 1) * dilation
	for t in 0 ..< t_frames {
		if depthwise {
			for c in 0 ..< out_ch {
				acc: f32 = len(b) > 0 ? b[c] : 0
				for k in 0 ..< k_size {
					vpos := t + k * dilation
					xv := vpos < left_ctx ? ring[vpos * in_ch + c] : x[(vpos - left_ctx) * in_ch + c]
					acc += xv * w[c * k_size + k]
				}
				out[t * out_ch + c] = acc
			}
		} else {
			for oc in 0 ..< out_ch {
				acc: f32 = len(b) > 0 ? b[oc] : 0
				w_oc := oc * k_size * in_ch
				for k in 0 ..< k_size {
					vpos := t + k * dilation
					w_k := w_oc + k * in_ch
					if vpos < left_ctx {
						xr := ring[vpos * in_ch:]
						for ic in 0 ..< in_ch do acc += xr[ic] * w[w_k + ic]
					} else {
						xr := x[(vpos - left_ctx) * in_ch:]
						for ic in 0 ..< in_ch do acc += xr[ic] * w[w_k + ic]
					}
				}
				out[t * out_ch + oc] = acc
			}
		}
	}

	if update_ring && left_ctx > 0 {
		next := make([]f32, left_ctx * in_ch, context.temp_allocator)
		for row in 0 ..< left_ctx {
			vpos := t_frames + row
			if vpos < left_ctx {
				copy(next[row * in_ch : (row + 1) * in_ch], ring[vpos * in_ch : (vpos + 1) * in_ch])
			} else {
				src_r := vpos - left_ctx
				copy(next[row * in_ch : (row + 1) * in_ch], x[src_r * in_ch : (src_r + 1) * in_ch])
			}
		}
		copy(ring, next)
	}
}

causal_conv_transpose1d_cpu_ref :: proc(
	x: []f32,
	carry: []f32, // [trim, out_ch], updated in-place if update_carry && trim > 0
	w: []f32,     // [out_ch, k_size, in_ch]
	b: []f32,     // [out_ch] or nil
	out: []f32,   // [t_frames * stride, out_ch]
	t_frames, in_ch, out_ch, k_size, stride: int,
	update_carry: bool,
) {
	emit := t_frames * stride
	trim := k_size - stride
	tail: []f32
	if trim > 0 {
		tail = make([]f32, trim * out_ch, context.temp_allocator)
	}
	for r in 0 ..< emit + trim {
		for oc in 0 ..< out_ch {
			acc: f32 = 0
			w_oc := oc * k_size * in_ch
			for k := r % stride; k < k_size; k += stride {
				if r < k do continue
				t_in := (r - k) / stride
				if t_in >= t_frames do continue
				xr := x[t_in * in_ch:]
				w_k := w_oc + k * in_ch
				for ic in 0 ..< in_ch do acc += xr[ic] * w[w_k + ic]
			}
			if trim > 0 && r < trim && len(carry) > 0 {
				acc += carry[r * out_ch + oc]
			}
			if r < emit {
				if len(b) > 0 do acc += b[oc]
				out[r * out_ch + oc] = acc
			} else if trim > 0 {
				tail[(r - emit) * out_ch + oc] = acc
			}
		}
	}
	if update_carry && trim > 0 && len(carry) > 0 {
		copy(carry, tail)
	}
}

snake_beta_cpu_ref :: proc(x, alpha, beta, out: []f32, t_frames, channels: int) {
	a := make([]f32, channels, context.temp_allocator)
	ib := make([]f32, channels, context.temp_allocator)
	for c in 0 ..< channels {
		a[c] = math.exp(alpha[c])
		ib[c] = 1.0 / (math.exp(beta[c]) + 1e-9)
	}
	for t in 0 ..< t_frames {
		for c in 0 ..< channels {
			i := t * channels + c
			s := math.sin(a[c] * x[i])
			out[i] = x[i] + s * s * ib[c]
		}
	}
}

pcm16_clamp_cpu_ref :: proc(x: []f32, out_f32: []f32, out_pcm: []i16) {
	for i in 0 ..< len(x) {
		v := clamp(x[i], -1.0, 1.0)
		if len(out_f32) > 0 do out_f32[i] = v
		out_pcm[i] = i16(clamp(math.round(v * 32767.0), -32768.0, 32767.0))
	}
}

layernorm_cpu_ref :: proc(x, w, b, out: []f32, n, num_vecs: int, eps: f32) {
	for v in 0 ..< num_vecs {
		xr := x[v * n : (v + 1) * n]
		or := out[v * n : (v + 1) * n]
		mean: f64 = 0
		for i in 0 ..< n do mean += f64(xr[i])
		mean /= f64(n)
		var: f64 = 0
		for i in 0 ..< n {
			d := f64(xr[i]) - mean
			var += d * d
		}
		inv_std := f32(1.0 / math.sqrt(var / f64(n) + f64(eps)))
		mf := f32(mean)
		for i in 0 ..< n do or[i] = (xr[i] - mf) * inv_std * w[i] + b[i]
	}
}

gelu_cpu_ref :: proc(x, out: []f32) {
	for i in 0 ..< len(x) {
		v := x[i]
		k := f32(0.7978845608028654) * (v + 0.044715 * v * v * v)
		out[i] = 0.5 * v * (1.0 + math.tanh(k))
	}
}

rmsnorm_cpu_ref :: proc(x, w, out: []f32, n, num_vecs: int, eps: f32) {
	for v in 0 ..< num_vecs {
		xr := x[v * n : (v + 1) * n]
		or := out[v * n : (v + 1) * n]
		ss: f64 = 0
		for i in 0 ..< n do ss += f64(xr[i]) * f64(xr[i])
		inv := f32(1.0 / math.sqrt(ss / f64(n) + f64(eps)))
		for i in 0 ..< n do or[i] = xr[i] * inv * w[i]
	}
}

quantize_q8_1_cpu_ref :: proc(x: []f32, out: []u8) {
	nb := len(x) / 32
	for b in 0 ..< nb {
		amax: f32 = 0
		for j in 0 ..< 32 do amax = max(amax, abs(x[b * 32 + j]))
		d := amax / 127.0
		id := d != 0 ? (1.0 / d) : 0
		d_h := f32_to_f16(d)
		sq: i32 = 0
		base := b * 36
		for j in 0 ..< 32 {
			q := clamp(i32(math.round(x[b * 32 + j] * id)), -127, 127)
			out[base + 4 + j] = u8(i8(q))
			sq += q
		}
		store_u16_le(out, base, d_h)
		store_u16_le(out, base + 2, f32_to_f16(d * f32(sq)))
	}
}

linear_q8_0_cpu_ref :: proc(w_raw, x_q8_1: []u8, bias, scale: []f32, out: []f32, cols, rows, t_frames: int) {
	nb := cols / 32
	for t in 0 ..< t_frames {
		xb := x_q8_1[t * nb * 36:]
		for r in 0 ..< rows {
			wb := w_raw[r * nb * 34:]
			acc: f32 = 0
			for b in 0 ..< nb {
				dw := f16_to_f32(load_u16_le(wb, b * 34))
				dx := f16_to_f32(load_u16_le(xb, b * 36))
				isum: i32 = 0
				for j in 0 ..< 32 {
					isum += i32(i8(wb[b * 34 + 2 + j])) * i32(i8(xb[b * 36 + 4 + j]))
				}
				acc += dw * dx * f32(isum)
			}
			if len(bias) > 0 do acc += bias[r]
			if len(scale) > 0 do acc *= scale[r]
			out[t * rows + r] = acc
		}
	}
}

rope_kv_ring_cpu_ref :: proc(
	q, k, v: []f32,
	k_ring, v_ring: []f32,
	t_frames, n_heads, n_kv_heads, head_dim, pos0, ring: int,
	freq_base: f32,
) {
	hd := head_dim
	half_hd := hd / 2
	q_dim := n_heads * hd
	kv_dim := n_kv_heads * hd
	for t in 0 ..< t_frames {
		pos := pos0 + t
		for h in 0 ..< n_heads {
			base := t * q_dim + h * hd
			for i in 0 ..< half_hd {
				freq := math.pow(f64(freq_base), -f64(2 * i) / f64(hd))
				ang := f64(pos) * freq
				c := f32(math.cos(ang))
				s := f32(math.sin(ang))
				x0 := q[base + i]
				x1 := q[base + i + half_hd]
				q[base + i]           = x0 * c - x1 * s
				q[base + i + half_hd] = x0 * s + x1 * c
			}
		}
		slot := pos % ring
		for kvh in 0 ..< n_kv_heads {
			src := t * kv_dim + kvh * hd
			dst := slot * kv_dim + kvh * hd
			for i in 0 ..< half_hd {
				freq := math.pow(f64(freq_base), -f64(2 * i) / f64(hd))
				ang := f64(pos) * freq
				c := f32(math.cos(ang))
				s := f32(math.sin(ang))
				x0 := k[src + i]
				x1 := k[src + i + half_hd]
				k_ring[dst + i]           = x0 * c - x1 * s
				k_ring[dst + i + half_hd] = x0 * s + x1 * c
			}
			copy(v_ring[dst : dst + hd], v[src : src + hd])
		}
	}
}

sliding_attn_cpu_ref :: proc(
	q, k_ring, v_ring, out: []f32,
	t_frames, n_heads, n_kv_heads, head_dim, pos0, window, ring: int,
	scale: f32,
) {
	q_dim := n_heads * head_dim
	kv_dim := n_kv_heads * head_dim
	gqa := n_heads / n_kv_heads
	scores := make([]f64, window + 1, context.temp_allocator)
	for t in 0 ..< t_frames {
		pos_q := pos0 + t
		p_start := pos_q + 1 > window ? (pos_q + 1 - window) : 0
		n_keys := pos_q - p_start + 1
		for qh in 0 ..< n_heads {
			kvh := qh / gqa
			m_val: f64 = -1.0e30
			for j in 0 ..< n_keys {
				slot := (p_start + j) % ring
				dot: f64 = 0
				for d in 0 ..< head_dim {
					dot += f64(q[t * q_dim + qh * head_dim + d]) * f64(k_ring[slot * kv_dim + kvh * head_dim + d])
				}
				sc := dot * f64(scale)
				scores[j] = sc
				if sc > m_val do m_val = sc
			}
			l_val: f64 = 0
			for j in 0 ..< n_keys {
				w := math.exp_f64(scores[j] - m_val)
				scores[j] = w
				l_val += w
			}
			for d in 0 ..< head_dim {
				acc: f64 = 0
				for j in 0 ..< n_keys {
					slot := (p_start + j) % ring
					acc += scores[j] * f64(v_ring[slot * kv_dim + kvh * head_dim + d])
				}
				out[t * q_dim + qh * head_dim + d] = f32(acc / l_val)
			}
		}
	}
}

compute_snr_db :: proc(ref, test: []f32) -> f64 {
	n := min(len(ref), len(test))
	if n == 0 do return 0
	sig: f64 = 0
	noise: f64 = 0
	for i in 0 ..< n {
		r := f64(ref[i])
		d := r - f64(test[i])
		sig += r * r
		noise += d * d
	}
	if noise == 0 do return 120.0
	if sig == 0 do return -120.0
	return 10.0 * math.log10_f64(sig / noise)
}

compute_rms_f32 :: proc(samples: []f32) -> f64 {
	if len(samples) == 0 do return 0
	ss: f64 = 0
	for s in samples do ss += f64(s) * f64(s)
	return math.sqrt(ss / f64(len(samples)))
}
