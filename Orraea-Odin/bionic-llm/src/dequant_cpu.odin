package bionic_llm

import "core:math"

// Exact CPU f32 reference dequantization & dot-product matching GGML's official layouts.
// Used strictly for Gate parity tests (max |vk - cpu| < 1e-3) on every quant shader.

f16_to_f32 :: #force_inline proc "contextless" (h: u16) -> f32 {
	sign := u32(h >> 15) & 1
	exp  := i32((h >> 10) & 0x1F)
	mant := u32(h & 0x03FF)
	if exp == 0 {
		if mant == 0 do return transmute(f32)(sign << 31)
		// subnormal
		e := i32(-14)
		m := mant
		for (m & 0x0400) == 0 {
			m <<= 1
			e -= 1
		}
		m &= 0x03FF
		bits := (sign << 31) | (u32(e + 127) << 23) | (m << 13)
		return transmute(f32)bits
	} else if exp == 31 {
		bits := (sign << 31) | (u32(0xFF) << 23) | (mant << 13)
		return transmute(f32)bits
	}
	bits := (sign << 31) | (u32(exp - 15 + 127) << 23) | (mant << 13)
	return transmute(f32)bits
}

f32_to_f16 :: proc "contextless" (v: f32) -> u16 {
	bits := transmute(u32)v
	sign := (bits >> 16) & 0x8000
	exp  := i32((bits >> 23) & 0xFF) - 127 + 15
	mant := bits & 0x007F_FFFF
	if exp <= 0 {
		if exp < -10 do return u16(sign)
		mant = (mant | 0x0080_0000) >> u32(1 - exp)
		return u16(sign | ((mant + 0x0000_1000) >> 13))
	} else if exp >= 31 {
		return u16(sign | 0x7C00)
	}
	return u16(sign | (u32(exp) << 10) | ((mant + 0x0000_1000) >> 13))
}

load_u16_le :: #force_inline proc "contextless" (b: []u8, off: int) -> u16 {
	return u16(b[off]) | (u16(b[off + 1]) << 8)
}

store_u16_le :: #force_inline proc "contextless" (b: []u8, off: int, v: u16) {
	b[off]     = u8(v & 0xFF)
	b[off + 1] = u8((v >> 8) & 0xFF)
}

load_f32_le :: #force_inline proc "contextless" (b: []u8, off: int) -> f32 {
	u := u32(b[off]) | (u32(b[off + 1]) << 8) | (u32(b[off + 2]) << 16) | (u32(b[off + 3]) << 24)
	return transmute(f32)u
}

get_scale_min_k4_cpu :: #force_inline proc "contextless" (j: int, q: []u8) -> (sc, m: u8) {
	if j < 4 {
		sc = q[j] & 63
		m  = q[j + 4] & 63
	} else {
		sc = (q[j + 4] & 0x0F) | ((q[j - 4] >> 6) << 4)
		m  = (q[j + 4] >> 4)   | ((q[j] >> 6) << 4)
	}
	return
}

dequant_row_cpu :: proc(qtype: Ggml_Type, raw: []u8, out: []f32) -> bool {
	n := len(out)
	#partial switch qtype {
	case .F32:
		if len(raw) < n * 4 do return false
		for i in 0 ..< n do out[i] = load_f32_le(raw, i * 4)
		return true
	case .F16:
		if len(raw) < n * 2 do return false
		for i in 0 ..< n do out[i] = f16_to_f32(load_u16_le(raw, i * 2))
		return true
	case .Q8_0:
		if n % 32 != 0 do return false
		nb := n / 32
		if len(raw) < nb * 34 do return false
		for b in 0 ..< nb {
			base := b * 34
			d := f16_to_f32(load_u16_le(raw, base))
			for j in 0 ..< 32 {
				out[b * 32 + j] = d * f32(i8(raw[base + 2 + j]))
			}
		}
		return true
	case .Q4_0:
		if n % 32 != 0 do return false
		nb := n / 32
		if len(raw) < nb * 18 do return false
		for b in 0 ..< nb {
			base := b * 18
			d := f16_to_f32(load_u16_le(raw, base))
			for j in 0 ..< 16 {
				byte_v := raw[base + 2 + j]
				out[b * 32 + j]      = d * f32(i32(byte_v & 0x0F) - 8)
				out[b * 32 + 16 + j] = d * f32(i32(byte_v >> 4) - 8)
			}
		}
		return true
	case .Q4_K:
		if n % 256 != 0 do return false
		nb := n / 256
		if len(raw) < nb * 144 do return false
		for b in 0 ..< nb {
			base := b * 144
			d    := f16_to_f32(load_u16_le(raw, base))
			dmin := f16_to_f32(load_u16_le(raw, base + 2))
			scales := raw[base + 4 : base + 16]
			qs := raw[base + 16 : base + 144]
			for is in 0 ..< 4 {
				sc0, m0 := get_scale_min_k4_cpu(is * 2, scales)
				sc1, m1 := get_scale_min_k4_cpu(is * 2 + 1, scales)
				d1 := d * f32(sc0)
				m1f := dmin * f32(m0)
				d2 := d * f32(sc1)
				m2f := dmin * f32(m1)
				for l in 0 ..< 32 {
					bv := qs[is * 32 + l]
					out[b * 256 + is * 64 + l]      = d1 * f32(bv & 0x0F) - m1f
					out[b * 256 + is * 64 + 32 + l] = d2 * f32(bv >> 4) - m2f
				}
			}
		}
		return true
	case .Q6_K:
		if n % 256 != 0 do return false
		nb := n / 256
		if len(raw) < nb * 210 do return false
		for b in 0 ..< nb {
			base := b * 210
			ql := raw[base : base + 128]
			qh := raw[base + 128 : base + 192]
			sc := raw[base + 192 : base + 208]
			d  := f16_to_f32(load_u16_le(raw, base + 208))
			for h in 0 ..< 2 {
				ql_off := h * 64
				qh_off := h * 32
				sc_off := h * 8
				for l in 0 ..< 32 {
					is := l / 16
					q1 := i32((ql[ql_off + l]      & 0x0F) | (((qh[qh_off + l] >> 0) & 3) << 4)) - 32
					q2 := i32((ql[ql_off + 32 + l] & 0x0F) | (((qh[qh_off + l] >> 2) & 3) << 4)) - 32
					q3 := i32((ql[ql_off + l]      >> 4)   | (((qh[qh_off + l] >> 4) & 3) << 4)) - 32
					q4 := i32((ql[ql_off + 32 + l] >> 4)   | (((qh[qh_off + l] >> 6) & 3) << 4)) - 32
					out[b * 256 + h * 128 + l]      = d * f32(i8(sc[sc_off + is + 0])) * f32(q1)
					out[b * 256 + h * 128 + 32 + l] = d * f32(i8(sc[sc_off + is + 2])) * f32(q2)
					out[b * 256 + h * 128 + 64 + l] = d * f32(i8(sc[sc_off + is + 4])) * f32(q3)
					out[b * 256 + h * 128 + 96 + l] = d * f32(i8(sc[sc_off + is + 6])) * f32(q4)
				}
			}
		}
		return true
	}
	return false
}

matvec_ref_cpu :: proc(qtype: Ggml_Type, w_raw: []u8, x: []f32, rows: int, out: []f32) -> bool {
	cols := len(x)
	row_bytes, ok := ggml_tensor_bytes(qtype, u64(cols))
	if !ok do return false
	tmp := make([]f32, cols, context.temp_allocator)
	for r in 0 ..< rows {
		off := int(u64(r) * row_bytes)
		if !dequant_row_cpu(qtype, w_raw[off : off + int(row_bytes)], tmp) do return false
		acc: f64 = 0
		for c in 0 ..< cols do acc += f64(tmp[c]) * f64(x[c])
		out[r] = f32(acc)
	}
	return true
}

rmsnorm_cpu :: proc(x, w, out: []f32, eps: f32) {
	ss: f64 = 0
	for v in x do ss += f64(v) * f64(v)
	inv := f32(1.0 / math.sqrt(ss / f64(len(x)) + f64(eps)))
	for i in 0 ..< len(x) do out[i] = x[i] * inv * w[i]
}
