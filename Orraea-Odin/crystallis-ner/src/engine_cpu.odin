package crystallis_ner

import "base:intrinsics"
import "core:math"
import "core:mem"
import "core:simd"
import x86 "core:simd/x86"

CPU_LUT_LIMIT :: 120
CPU_GROUP_BIAS :: Q4_GROUP * CPU_LUT_LIMIT // 128 * 120 = 15360 (fits u16 safely: max sum 30720 <= 65535)

// Transposed 32-output-row slab for AVX2 vpshufb + u16 accumulation (bionic-quant pattern)
Q4_Cpu_Mat :: struct {
	out_dim:   int,
	in_dim:    int,
	ng:        int,
	n_slabs:   int, // out_dim / 32
	// [n_slabs][ng][64][32]u8 transposed nibble bytes
	slab_codes: []u8,
	// [n_slabs][ng][32]f32 transposed scales
	slab_scales: []f32,
	sign_bits:  []u32,
}

Cpu_Engine :: struct {
	crystal:     ^Crystal,
	q4_mats:     [NUM_LAYERS][6]Q4_Cpu_Mat,
	has_q4_mats: bool,
	is_q4:       bool,
	is_q8:       bool,
	is_v8:       bool,
	ram_bytes:   u64,

	// Reusable pre-allocated f32 activation workspace (zero per-call allocs)
	x:           []f32, // [MAX_SEQ_LEN * HIDDEN_SIZE]
	x_rot:       []f32, // [MAX_SEQ_LEN * INTERMEDIATE_SIZE]
	lut_q4:      []u8,  // [12 * 64 * 2 * 32]u8 (~48 KB)
	q4_steps:    [12]f32,
	q_buf:       []f32, // [MAX_SEQ_LEN * HIDDEN_SIZE]
	k_buf:       []f32,
	v_buf:       []f32,
	ctx_buf:     []f32,
	rq_buf:      []f32, // [REL_POS_LEN * HIDDEN_SIZE]
	rk_buf:      []f32,
	c2p_tbl:     []f32, // [MAX_SEQ_LEN * NUM_HEADS * REL_POS_LEN]
	p2c_tbl:     []f32,
	c2p_pos:     []i32, // [MAX_SEQ_LEN * MAX_SEQ_LEN]
	p2c_pos:     []i32,
	probs:       []f32, // [NUM_HEADS * MAX_SEQ_LEN * MAX_SEQ_LEN]
	inter:       []f32, // [MAX_SEQ_LEN * INTERMEDIATE_SIZE]
	proj_out:    []f32, // [MAX_SEQ_LEN * HIDDEN_SIZE]

	// Boundary head workspace
	bh_word_h:   []f32,
	bh_query_h:  []f32,
	bh_left_in:  []f32,
	bh_right_in: []f32,
	bh_lp:       []f32,
	bh_rp:       []f32,
	bh_cat:      []f32,
	bh_b:        []f32,
	bh_norm:     []f32,
	bh_qkv:      []f32,
	bh_ctx:      []f32,
	bh_att_sc:   []f32,
	bh_ref512:   []f32,
	bh_ref256:   []f32,
	bh_sb:       []f32,
	bh_eb:       []f32,
	bh_sq:       []f32,
	bh_eq:       []f32,
	bh_it:       []f32,
	bh_iq:       []f32,
	bh_ssc:      []f32,
	bh_esc:      []f32,
	bh_in_pref:  []f32,
	bh_in_mean:  []f32,
	bh_amax_s:   []f32,
	bh_amax_e:   []f32,
	bh_pbs:      []f32,
	bh_pbe:      []f32,
	bh_scs:      []f32,
	bh_sce:      []f32,
	bh_valc:     []f32,
	bh_val_pref: []f32,
	bh_cand_raw: []f32,
	bh_cand_rep: []f32,
	bh_qrep:     []f32,
	bh_film:     []f32,
	bh_pair_log: []f32,
	bh_null_log: []f32,
	bh_cand_s:   [POOL_SIZE]i32,
	bh_cand_e:   [POOL_SIZE]i32,
	bh_cand_v:   [POOL_SIZE]u8,
	bh_cand_pri: [POOL_SIZE]f32,
}

@(private)
load_u8x32 :: #force_inline proc "contextless" (ptr: ^u8) -> #simd[32]u8 #no_bounds_check {
	return intrinsics.unaligned_load((^#simd[32]u8)(ptr))
}

@(private)
f16_bits_to_f32 :: #force_inline proc "contextless" (h: u16) -> f32 {
	sign := u32(h & 0x8000) << 16
	exp  := u32(h & 0x7c00) >> 10
	frac := u32(h & 0x03ff)
	if exp == 0 {
		if frac == 0 do return transmute(f32)sign
		for (frac & 0x0400) == 0 {
			frac <<= 1
			exp -= 1
		}
		exp += 1
		frac &= 0x03ff
		bits := sign | ((exp + 127 - 15) << 23) | (frac << 13)
		return transmute(f32)bits
	} else if exp == 31 {
		bits := sign | 0x7f800000 | (frac << 13)
		return transmute(f32)bits
	}
	bits := sign | ((exp + 127 - 15) << 23) | (frac << 13)
	return transmute(f32)bits
}

cpu_engine_init :: proc(e: ^Cpu_Engine, c: ^Crystal, max_q := 16, allocator := context.allocator) -> bool {
	e^ = {}
	e.crystal = c
	e.is_q4 = (c.mode == .Q4_F16Vocab || c.mode == .Q4_Q8Vocab)
	e.is_q8 = (c.mode == .Q8_Q8Vocab)
	e.is_v8 = (c.mode == .Q4_Q8Vocab || c.mode == .Q8_Q8Vocab)

	ram: u64 = 0
	// Transpose Q4 weights into 32-row AVX2 Slab_32 layout (~10.8 MiB)
	if e.is_q4 {
		e.has_q4_mats = true
		for l := 0; l < NUM_LAYERS; l += 1 {
			for mi := 0; mi < 6; mi += 1 {
				m := &c.layer_weights_q4[l].mats[mi]
				od := m.out_dim
				id := m.in_dim
				ng := id / Q4_GROUP
				n_slabs := od / 32
				half_in := id / 2
				codes := make([]u8, n_slabs * ng * 64 * 32, allocator)
				scales := make([]f32, n_slabs * ng * 32, allocator)
				ram += u64(len(codes) + len(scales) * 4)

				for s := 0; s < n_slabs; s += 1 {
					for lane := 0; lane < 32; lane += 1 {
						row := s * 32 + lane
						for g := 0; g < ng; g += 1 {
							scales[(s * ng + g) * 32 + lane] = m.scales[row * ng + g]
							for pair := 0; pair < 64; pair += 1 {
								codes[((s * ng + g) * 64 + pair) * 32 + lane] = m.packed[row * half_in + g * 64 + pair]
							}
						}
					}
				}
				e.q4_mats[l][mi] = Q4_Cpu_Mat{
					out_dim = od, in_dim = id, ng = ng, n_slabs = n_slabs,
					slab_codes = codes, slab_scales = scales, sign_bits = m.sign_bits,
				}
			}
		}
	}

	alloc_f32 :: proc(n: int, rc: ^u64, alloc := context.allocator) -> []f32 {
		rc^ += u64(n * 4)
		return make([]f32, n, alloc)
	}
	alloc_i32 :: proc(n: int, rc: ^u64, alloc := context.allocator) -> []i32 {
		rc^ += u64(n * 4)
		return make([]i32, n, alloc)
	}

	W_MAX := MAX_SEQ_LEN + 1
	e.x = alloc_f32(MAX_SEQ_LEN * HIDDEN_SIZE, &ram, allocator)
	e.x_rot = alloc_f32(MAX_SEQ_LEN * INTERMEDIATE_SIZE, &ram, allocator)
	e.lut_q4 = make([]u8, (INTERMEDIATE_SIZE / Q4_GROUP) * 64 * 2 * 32, allocator)
	ram += u64(len(e.lut_q4))
	e.q_buf = alloc_f32(MAX_SEQ_LEN * HIDDEN_SIZE, &ram, allocator)
	e.k_buf = alloc_f32(MAX_SEQ_LEN * HIDDEN_SIZE, &ram, allocator)
	e.v_buf = alloc_f32(MAX_SEQ_LEN * HIDDEN_SIZE, &ram, allocator)
	e.ctx_buf = alloc_f32(MAX_SEQ_LEN * HIDDEN_SIZE, &ram, allocator)
	e.rq_buf = alloc_f32(REL_POS_LEN * HIDDEN_SIZE, &ram, allocator)
	e.rk_buf = alloc_f32(REL_POS_LEN * HIDDEN_SIZE, &ram, allocator)
	e.c2p_tbl = alloc_f32(MAX_SEQ_LEN * NUM_HEADS * REL_POS_LEN, &ram, allocator)
	e.p2c_tbl = alloc_f32(MAX_SEQ_LEN * NUM_HEADS * REL_POS_LEN, &ram, allocator)
	e.c2p_pos = alloc_i32(MAX_SEQ_LEN * MAX_SEQ_LEN, &ram, allocator)
	e.p2c_pos = alloc_i32(MAX_SEQ_LEN * MAX_SEQ_LEN, &ram, allocator)
	e.probs = alloc_f32(NUM_HEADS * MAX_SEQ_LEN * MAX_SEQ_LEN, &ram, allocator)
	e.inter = alloc_f32(MAX_SEQ_LEN * INTERMEDIATE_SIZE, &ram, allocator)
	e.proj_out = alloc_f32(MAX_SEQ_LEN * HIDDEN_SIZE, &ram, allocator)

	e.bh_word_h = alloc_f32(MAX_SEQ_LEN * HIDDEN_SIZE, &ram, allocator)
	e.bh_query_h = alloc_f32(max_q * HIDDEN_SIZE, &ram, allocator)
	e.bh_left_in = alloc_f32(W_MAX * HIDDEN_SIZE, &ram, allocator)
	e.bh_right_in = alloc_f32(W_MAX * HIDDEN_SIZE, &ram, allocator)
	e.bh_lp = alloc_f32(W_MAX * 128, &ram, allocator)
	e.bh_rp = alloc_f32(W_MAX * 128, &ram, allocator)
	e.bh_cat = alloc_f32(W_MAX * 256, &ram, allocator)
	e.bh_b = alloc_f32(W_MAX * 128, &ram, allocator)
	e.bh_norm = alloc_f32(W_MAX * 128, &ram, allocator)
	e.bh_qkv = alloc_f32(W_MAX * 384, &ram, allocator)
	e.bh_ctx = alloc_f32(W_MAX * 128, &ram, allocator)
	e.bh_att_sc = alloc_f32(W_MAX, &ram, allocator)
	e.bh_ref512 = alloc_f32(W_MAX * 512, &ram, allocator)
	e.bh_ref256 = alloc_f32(W_MAX * 256, &ram, allocator)
	e.bh_sb = alloc_f32(W_MAX * 128, &ram, allocator)
	e.bh_eb = alloc_f32(W_MAX * 128, &ram, allocator)
	e.bh_sq = alloc_f32(max_q * 128, &ram, allocator)
	e.bh_eq = alloc_f32(max_q * 128, &ram, allocator)
	e.bh_it = alloc_f32(MAX_SEQ_LEN * 128, &ram, allocator)
	e.bh_iq = alloc_f32(max_q * 128, &ram, allocator)
	e.bh_ssc = alloc_f32(max_q * W_MAX, &ram, allocator)
	e.bh_esc = alloc_f32(max_q * W_MAX, &ram, allocator)
	e.bh_in_pref = alloc_f32(max_q * W_MAX, &ram, allocator)
	e.bh_in_mean = alloc_f32(max_q, &ram, allocator)
	e.bh_amax_s = alloc_f32(W_MAX, &ram, allocator)
	e.bh_amax_e = alloc_f32(W_MAX, &ram, allocator)
	e.bh_pbs = alloc_f32(W_MAX * 128, &ram, allocator)
	e.bh_pbe = alloc_f32(W_MAX * 128, &ram, allocator)
	e.bh_scs = alloc_f32(W_MAX * 128, &ram, allocator)
	e.bh_sce = alloc_f32(W_MAX * 128, &ram, allocator)
	e.bh_valc = alloc_f32(MAX_SEQ_LEN * 64, &ram, allocator)
	e.bh_val_pref = alloc_f32(W_MAX * 64, &ram, allocator)
	e.bh_cand_raw = alloc_f32(POOL_SIZE * 128, &ram, allocator)
	e.bh_cand_rep = alloc_f32(POOL_SIZE * 128, &ram, allocator)
	e.bh_qrep = alloc_f32(max_q * 128, &ram, allocator)
	e.bh_film = alloc_f32(max_q * 256, &ram, allocator)
	e.bh_pair_log = alloc_f32(max_q * POOL_SIZE, &ram, allocator)
	e.bh_null_log = alloc_f32(max_q, &ram, allocator)

	e.ram_bytes = ram
	return true
}

cpu_engine_destroy :: proc(e: ^Cpu_Engine, allocator := context.allocator) {
	if e.has_q4_mats {
		for l := 0; l < NUM_LAYERS; l += 1 {
			for mi := 0; mi < 6; mi += 1 {
				delete(e.q4_mats[l][mi].slab_codes, allocator)
				delete(e.q4_mats[l][mi].slab_scales, allocator)
			}
		}
	}
	delete(e.x, allocator); delete(e.x_rot, allocator); delete(e.lut_q4, allocator)
	delete(e.q_buf, allocator); delete(e.k_buf, allocator); delete(e.v_buf, allocator); delete(e.ctx_buf, allocator)
	delete(e.rq_buf, allocator); delete(e.rk_buf, allocator)
	delete(e.c2p_tbl, allocator); delete(e.p2c_tbl, allocator)
	delete(e.c2p_pos, allocator); delete(e.p2c_pos, allocator)
	delete(e.probs, allocator); delete(e.inter, allocator); delete(e.proj_out, allocator)
	delete(e.bh_word_h, allocator); delete(e.bh_query_h, allocator)
	delete(e.bh_left_in, allocator); delete(e.bh_right_in, allocator)
	delete(e.bh_lp, allocator); delete(e.bh_rp, allocator); delete(e.bh_cat, allocator)
	delete(e.bh_b, allocator); delete(e.bh_norm, allocator); delete(e.bh_qkv, allocator)
	delete(e.bh_ctx, allocator); delete(e.bh_att_sc, allocator)
	delete(e.bh_ref512, allocator); delete(e.bh_ref256, allocator)
	delete(e.bh_sb, allocator); delete(e.bh_eb, allocator); delete(e.bh_sq, allocator); delete(e.bh_eq, allocator)
	delete(e.bh_it, allocator); delete(e.bh_iq, allocator)
	delete(e.bh_ssc, allocator); delete(e.bh_esc, allocator); delete(e.bh_in_pref, allocator); delete(e.bh_in_mean, allocator)
	delete(e.bh_amax_s, allocator); delete(e.bh_amax_e, allocator)
	delete(e.bh_pbs, allocator); delete(e.bh_pbe, allocator); delete(e.bh_scs, allocator); delete(e.bh_sce, allocator)
	delete(e.bh_valc, allocator); delete(e.bh_val_pref, allocator)
	delete(e.bh_cand_raw, allocator); delete(e.bh_cand_rep, allocator)
	delete(e.bh_qrep, allocator); delete(e.bh_film, allocator)
	delete(e.bh_pair_log, allocator); delete(e.bh_null_log, allocator)
	e^ = {}
}

// Fast Walsh-Hadamard 128 + D sign flip (matches pack_grbin01.py fwht_128_matrix * D).
@(private)
fwht_128_sign_cpu :: #force_inline proc "contextless" (x_in: []f32, sign_bits: []u32, x_out: []f32, k_dim: int) #no_bounds_check {
	ng := k_dim / 128
	inv_sqrt_128 :: f32(0.08838834764831845)
	for g := 0; g < ng; g += 1 {
		base := g * 128
		for w := 0; w < 4; w += 1 {
			sw := sign_bits[g * 4 + w]
			off := base + w * 32
			for t := 0; t < 32; t += 1 {
				sgn := ((sw >> u32(t)) & 1) != 0 ? f32(-1.0) : f32(1.0)
				x_out[off + t] = x_in[off + t] * sgn
			}
		}
		// 7 butterfly stages
		h := 1
		for h < 128 {
			for i := 0; i < 128; i += h * 2 {
				for j := i; j < i + h; j += 1 {
					u := x_out[base + j]
					v := x_out[base + j + h]
					x_out[base + j]     = u + v
					x_out[base + j + h] = u - v
				}
			}
			h <<= 1
		}
		for i := 0; i < 128; i += 1 {
			x_out[base + i] *= inv_sqrt_128
		}
	}
}

// Build bionic-quant biased-u8 LUT per 128-dim block for AVX2 vpshufb + u16 accumulation!
@(private)
cpu_prepare_q4_lut :: #force_inline proc "contextless" (
	x_rot: []f32,
	codebook: ^[16]f32,
	ng: int,
	lut_out: []u8,
	steps_out: []f32,
) #no_bounds_check {
	max_cb := codebook[15]
	for g := 0; g < ng; g += 1 {
		base := g * 128
		max_x := f32(0)
		for d := 0; d < 128; d += 1 {
			ax := abs(x_rot[base + d])
			if ax > max_x do max_x = ax
		}
		max_contrib := max_x * max_cb
		step := max_contrib / f32(CPU_LUT_LIMIT)
		if step <= 0 do step = 1.0
		steps_out[g] = step
		inv_step := 1.0 / step

		lut_g := g * (64 * 2 * 32)
		for pair := 0; pair < 64; pair += 1 {
			for which := 0; which < 2; which += 1 {
				xs := x_rot[base + pair * 2 + which] * inv_step
				dst := lut_g + (pair * 2 + which) * 32
				for code := 0; code < 16; code += 1 {
					v := i32(clamp(math.round(xs * codebook[code]), f32(-CPU_LUT_LIMIT), f32(CPU_LUT_LIMIT)))
					b := u8(v + CPU_LUT_LIMIT)
					lut_out[dst + code] = b
					lut_out[dst + code + 16] = b
				}
			}
		}
	}
}

// AVX2 vpshufb + u16 accumulation over 1 transposed 32-row slab across 1 group (128 dims -> fits u16 with ZERO overflow!)
@(private, enable_target_feature="avx2")
cpu_score_q4_slab_group_avx2 :: #force_inline proc(
	codes: ^u8,      // 64 * 32 bytes for this (slab, group)
	lut_g: ^u8,      // 64 * 2 * 32 bytes
	out32: ^[32]i32,
) {
	zero := x86.__m256i(0)
	mask_0f := (#simd[32]u8)(0x0f)
	acc_lo := x86.__m256i(0)
	acc_hi := x86.__m256i(0)
	cp := ([^]u8)(codes)
	lp := ([^]u8)(lut_g)

	#no_bounds_check for p := 0; p < 64; p += 1 {
		lut_lo := load_u8x32(&lp[(p * 2 + 0) * 32])
		lut_hi := load_u8x32(&lp[(p * 2 + 1) * 32])
		packed := load_u8x32(&cp[p * 32])

		n_lo := packed & mask_0f
		n_hi := transmute(#simd[32]u8)x86._mm256_srli_epi16(transmute(x86.__m256i)packed, 4) & mask_0f
		v_lo := transmute(x86.__m256i)simd.runtime_swizzle(lut_lo, n_lo)
		v_hi := transmute(x86.__m256i)simd.runtime_swizzle(lut_hi, n_hi)

		acc_lo = x86._mm256_add_epi16(acc_lo, x86._mm256_unpacklo_epi8(v_lo, zero))
		acc_hi = x86._mm256_add_epi16(acc_hi, x86._mm256_unpackhi_epi8(v_lo, zero))
		acc_lo = x86._mm256_add_epi16(acc_lo, x86._mm256_unpacklo_epi8(v_hi, zero))
		acc_hi = x86._mm256_add_epi16(acc_hi, x86._mm256_unpackhi_epi8(v_hi, zero))
	}

	bias := transmute(x86.__m256i)(#simd[8]i32)(CPU_GROUP_BIAS)
	a32_0 := x86._mm256_unpacklo_epi16(acc_lo, zero)
	a32_1 := x86._mm256_unpackhi_epi16(acc_lo, zero)
	a32_2 := x86._mm256_unpacklo_epi16(acc_hi, zero)
	a32_3 := x86._mm256_unpackhi_epi16(acc_hi, zero)

	v0 := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(a32_0, a32_1, 0x20), bias)
	v1 := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(a32_2, a32_3, 0x20), bias)
	v2 := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(a32_0, a32_1, 0x31), bias)
	v3 := x86._mm256_sub_epi32(x86._mm256_permute2x128_si256(a32_2, a32_3, 0x31), bias)

	mem.copy(&out32[0],  &v0, 32)
	mem.copy(&out32[8],  &v1, 32)
	mem.copy(&out32[16], &v2, 32)
	mem.copy(&out32[24], &v3, 32)
}

@(private)
@(enable_target_feature="avx2")
cpu_enc_linear :: proc(e: ^Cpu_Engine, l: int, mi: int, X: []f32, Y: []f32, M, N, K: int, apply_gelu := false) #no_bounds_check {
	bs := [6][]f32{
		e.crystal.layer_biases[l].q_b, e.crystal.layer_biases[l].k_b, e.crystal.layer_biases[l].v_b,
		e.crystal.layer_biases[l].o_b, e.crystal.layer_biases[l].up_b, e.crystal.layer_biases[l].down_b,
	}
	bias := bs[mi]

	if e.is_q4 {
		mat := &e.q4_mats[l][mi]
		dots: [32]i32
		for m := 0; m < M; m += 1 {
			x_row := X[m * K:(m + 1) * K]
			fwht_128_sign_cpu(x_row, mat.sign_bits, e.x_rot[:K], K)
			cpu_prepare_q4_lut(e.x_rot[:K], &e.crystal.codebook, mat.ng, e.lut_q4, e.q4_steps[:])

			y_row := Y[m * N:(m + 1) * N]
			for s := 0; s < mat.n_slabs; s += 1 {
				out_base := s * 32
				for lane := 0; lane < 32; lane += 1 {
					y_row[out_base + lane] = bias[out_base + lane]
				}
				for g := 0; g < mat.ng; g += 1 {
					c_off := (s * mat.ng + g) * 64 * 32
					l_off := g * (64 * 2 * 32)
					cpu_score_q4_slab_group_avx2(&mat.slab_codes[c_off], &e.lut_q4[l_off], &dots)
					sc_off := (s * mat.ng + g) * 32
					step := e.q4_steps[g]
					for lane := 0; lane < 32; lane += 1 {
						y_row[out_base + lane] += f32(dots[lane]) * step * mat.slab_scales[sc_off + lane]
					}
				}
			}
			if apply_gelu {
				for n := 0; n < N; n += 1 {
					v := y_row[n]
					y_row[n] = 0.5 * v * (1.0 + f32(math.erf(f64(v) * 0.7071067811865475)))
				}
			}
		}
		return
	}

	if e.is_q8 {
		qm := &e.crystal.layer_weights_q8[l].mats[mi]
		ng := K / Q4_GROUP
		for m := 0; m < M; m += 1 {
			x_row := X[m * K:(m + 1) * K]
			y_row := Y[m * N:(m + 1) * N]
			for n := 0; n < N; n += 1 {
				w_row := qm.weights[n * K:(n + 1) * K]
				sum := bias[n]
				for g := 0; g < ng; g += 1 {
					base := g * 128
					acc := #simd[8]f32{0, 0, 0, 0, 0, 0, 0, 0}
					for d := 0; d < 128; d += 8 {
						xv := (^#simd[8]f32)(&x_row[base + d])^
						wb := (^#simd[8]i8)(&w_row[base + d])^
						wf := simd.from_array([8]f32{
							f32(simd.extract(wb, 0)), f32(simd.extract(wb, 1)),
							f32(simd.extract(wb, 2)), f32(simd.extract(wb, 3)),
							f32(simd.extract(wb, 4)), f32(simd.extract(wb, 5)),
							f32(simd.extract(wb, 6)), f32(simd.extract(wb, 7)),
						})
						acc = simd.fused_mul_add(xv, wf, acc)
					}
					sum += simd.reduce_add_ordered(acc) * qm.scales[n * ng + g]
				}
				if apply_gelu {
					sum = 0.5 * sum * (1.0 + f32(math.erf(f64(sum) * 0.7071067811865475)))
				}
				y_row[n] = sum
			}
		}
		return
	}

	// FP16 fallback on CPU
	fw := [6][]u16{
		e.crystal.layer_weights_f16[l].q_w, e.crystal.layer_weights_f16[l].k_w, e.crystal.layer_weights_f16[l].v_w,
		e.crystal.layer_weights_f16[l].o_w, e.crystal.layer_weights_f16[l].up_w, e.crystal.layer_weights_f16[l].down_w,
	}
	wmat := fw[mi]
	for m := 0; m < M; m += 1 {
		x_row := X[m * K:(m + 1) * K]
		y_row := Y[m * N:(m + 1) * N]
		for n := 0; n < N; n += 1 {
			w_row := wmat[n * K:(n + 1) * K]
			sum := bias[n]
			for k := 0; k < K; k += 1 {
				sum += x_row[k] * f16_bits_to_f32(w_row[k])
			}
			if apply_gelu {
				sum = 0.5 * sum * (1.0 + f32(math.erf(f64(sum) * 0.7071067811865475)))
			}
			y_row[n] = sum
		}
	}
}

@(private)
cpu_linear_f32 :: #force_inline proc "contextless" (X, W, bias, Y: []f32, M, N, K: int) #no_bounds_check {
	for m := 0; m < M; m += 1 {
		xr := X[m * K:(m + 1) * K]
		yr := Y[m * N:(m + 1) * N]
		for n := 0; n < N; n += 1 {
			wr := W[n * K:(n + 1) * K]
			acc := (#simd[4]f32)(0)
			k := 0
			for k + 4 <= K {
				vx := intrinsics.unaligned_load((^#simd[4]f32)(&xr[k]))
				vw := intrinsics.unaligned_load((^#simd[4]f32)(&wr[k]))
				acc += vx * vw
				k += 4
			}
			sum := simd.reduce_add_ordered(acc)
			for k < K {
				sum += xr[k] * wr[k]
				k += 1
			}
			yr[n] = sum + (len(bias) > 0 ? bias[n] : 0.0)
		}
	}
}

@(private)
cpu_ln_f32 :: #force_inline proc "contextless" (X, res, nw, nb, Y: []f32, rows, D: int, eps: f32) #no_bounds_check {
	has_res := len(res) >= rows * D
	for r := 0; r < rows; r += 1 {
		base := r * D
		sum := f32(0)
		for d := 0; d < D; d += 1 {
			v := X[base + d] + (has_res ? res[base + d] : 0.0)
			Y[base + d] = v
			sum += v
		}
		mean := sum / f32(D)
		vsum := f32(0)
		for d := 0; d < D; d += 1 {
			dv := Y[base + d] - mean
			vsum += dv * dv
		}
		inv_std := 1.0 / math.sqrt(vsum / f32(D) + eps)
		for d := 0; d < D; d += 1 {
			Y[base + d] = (Y[base + d] - mean) * inv_std * nw[d] + nb[d]
		}
	}
}

@(private)
cpu_log_bucket :: #force_inline proc "contextless" (rel: i32) -> i32 {
	sign := i32(rel > 0 ? 1 : (rel < 0 ? -1 : 0))
	mid :: i32(128)
	abs_pos := (rel < mid && rel > -mid) ? (mid - 1) : (rel < 0 ? -rel : rel)
	if abs_pos <= mid do return rel
	ratio := math.ln(f64(abs_pos) / 128.0) / math.ln(511.0 / 128.0)
	lp := i32(math.ceil(ratio * 127.0)) + mid
	return lp * sign
}

cpu_extract :: proc(
	e: ^Cpu_Engine,
	text: string,
	labels: []string,
	s: ^Ner_Scratch,
	threshold: f32 = 0.5,
	use_abstention := true,
) -> ([]Mention, bool) {
	c := e.crystal
	_, _, nw, W := pack_window(&c.tok, text, labels, s)
	if nw == 0 {
		clear(&s.results)
		return s.results[:], true
	}
	S := len(s.input_ids)
	Q := len(s.query_idx)

	// 1. Embeddings + LN
	#no_bounds_check for t := 0; t < S; t += 1 {
		tid := int(s.input_ids[t])
		if tid < 0 || tid >= VOCAB_ROWS do tid = 3
		base := t * HIDDEN_SIZE
		if e.is_v8 {
			sc := c.vocab_q8_scales[tid]
			row := c.vocab_q8[tid * HIDDEN_SIZE:(tid + 1) * HIDDEN_SIZE]
			for d := 0; d < HIDDEN_SIZE; d += 1 do e.x[base + d] = f32(row[d]) * sc
		} else {
			row := c.vocab_f16[tid * HIDDEN_SIZE:(tid + 1) * HIDDEN_SIZE]
			for d := 0; d < HIDDEN_SIZE; d += 1 do e.x[base + d] = f16_bits_to_f32(row[d])
		}
	}
	cpu_ln_f32(e.x, nil, c.emb_ln_w, c.emb_ln_b, e.x, S, HIDDEN_SIZE, 1e-7)
	#no_bounds_check for t := 0; t < S; t += 1 {
		if s.attn_mask[t] == 0 {
			for d := 0; d < HIDDEN_SIZE; d += 1 do e.x[t * HIDDEN_SIZE + d] = 0.0
		}
	}

	// Build relative pos
	#no_bounds_check for q := 0; q < S; q += 1 {
		for k := 0; k < S; k += 1 {
			c2p := clamp(cpu_log_bucket(i32(q - k)) + 256, 0, 511)
			p2c := clamp(-cpu_log_bucket(i32(k - q)) + 256, 0, 511)
			e.c2p_pos[q * S + k] = c2p
			e.p2c_pos[q * S + k] = p2c
		}
	}

	inv_sqrt_192 :: f32(0.07216878364870322)
	// 2. 12 DeBERTa layers
	for l := 0; l < NUM_LAYERS; l += 1 {
		cpu_enc_linear(e, l, 0, e.x, e.q_buf, S, HIDDEN_SIZE, HIDDEN_SIZE)
		cpu_enc_linear(e, l, 1, e.x, e.k_buf, S, HIDDEN_SIZE, HIDDEN_SIZE)
		cpu_enc_linear(e, l, 2, e.x, e.v_buf, S, HIDDEN_SIZE, HIDDEN_SIZE)
		cpu_enc_linear(e, l, 0, c.rel_emb_normed, e.rq_buf, REL_POS_LEN, HIDDEN_SIZE, HIDDEN_SIZE)
		cpu_enc_linear(e, l, 1, c.rel_emb_normed, e.rk_buf, REL_POS_LEN, HIDDEN_SIZE, HIDDEN_SIZE)

		// Precompute c2p_tbl & p2c_tbl: [S, 6, 512]
		#no_bounds_check for h := 0; h < NUM_HEADS; h += 1 {
			for tok := 0; tok < S; tok += 1 {
				q_p := e.q_buf[tok * 384 + h * 64:tok * 384 + (h + 1) * 64]
				k_p := e.k_buf[tok * 384 + h * 64:tok * 384 + (h + 1) * 64]
				off := (tok * 6 + h) * 512
				for p := 0; p < 512; p += 1 {
					rk_p := e.rk_buf[p * 384 + h * 64:p * 384 + (h + 1) * 64]
					rq_p := e.rq_buf[p * 384 + h * 64:p * 384 + (h + 1) * 64]
					sc_c := f32(0); sc_p := f32(0)
					for d := 0; d < 64; d += 1 {
						sc_c += q_p[d] * rk_p[d]
						sc_p += k_p[d] * rq_p[d]
					}
					e.c2p_tbl[off + p] = sc_c
					e.p2c_tbl[off + p] = sc_p
				}
			}

			for q := 0; q < S; q += 1 {
				p_row := e.probs[(h * S + q) * S:(h * S + q + 1) * S]
				if s.attn_mask[q] == 0 {
					for k := 0; k < S; k += 1 do p_row[k] = 0
					continue
				}
				q_p := e.q_buf[q * 384 + h * 64:q * 384 + (h + 1) * 64]
				c2p_row := e.c2p_tbl[(q * 6 + h) * 512:]
				rmax := f32(-1e30)
				for k := 0; k < S; k += 1 {
					val: f32
					if s.attn_mask[k] == 0 {
						val = -65504.0
					} else {
						k_p := e.k_buf[k * 384 + h * 64:k * 384 + (h + 1) * 64]
						c2c := f32(0)
						for d := 0; d < 64; d += 1 do c2c += q_p[d] * k_p[d]
						c2p := c2p_row[e.c2p_pos[q * S + k]]
						p2c := e.p2c_tbl[(k * 6 + h) * 512 + int(e.p2c_pos[q * S + k])]
						val = (c2c + c2p + p2c) * inv_sqrt_192
					}
					p_row[k] = val
					if val > rmax do rmax = val
				}
				rsum := f32(0)
				for k := 0; k < S; k += 1 {
					ev := math.exp(p_row[k] - rmax)
					p_row[k] = ev
					rsum += ev
				}
				inv := 1.0 / (rsum + 1e-12)
				for k := 0; k < S; k += 1 do p_row[k] *= inv

				ctx_dst := e.ctx_buf[q * 384 + h * 64:]
				for d := 0; d < 64; d += 1 do ctx_dst[d] = 0
				for k := 0; k < S; k += 1 {
					pk := p_row[k]
					v_p := e.v_buf[k * 384 + h * 64:]
					for d := 0; d < 64; d += 1 do ctx_dst[d] += pk * v_p[d]
				}
			}
		}

		cpu_enc_linear(e, l, 3, e.ctx_buf, e.proj_out, S, HIDDEN_SIZE, HIDDEN_SIZE)
		ln := &c.layer_norms[l]
		cpu_ln_f32(e.proj_out, e.x, ln.attn_ln_w, ln.attn_ln_b, e.x, S, HIDDEN_SIZE, 1e-7)
		cpu_enc_linear(e, l, 4, e.x, e.inter, S, INTERMEDIATE_SIZE, HIDDEN_SIZE, true)
		cpu_enc_linear(e, l, 5, e.inter, e.proj_out, S, HIDDEN_SIZE, INTERMEDIATE_SIZE)
		cpu_ln_f32(e.proj_out, e.x, ln.ffn_ln_w, ln.ffn_ln_b, e.x, S, HIDDEN_SIZE, 1e-7)
	}

	// 3. Exact FP32 Boundary Head
	hd := &c.head
	Lb := W + 1
	#no_bounds_check {
		for w := 0; w < W; w += 1 {
			dst := e.bh_word_h[w * 384:(w + 1) * 384]
			if s.word_mask[w] != 0 {
				wi := clamp(int(s.word_idx[w]), 0, S - 1)
				copy(dst, e.x[wi * 384:(wi + 1) * 384])
			} else {
				for d := 0; d < 384; d += 1 do dst[d] = 0
			}
		}
		for q := 0; q < Q; q += 1 {
			dst := e.bh_query_h[q * 384:(q + 1) * 384]
			if s.query_mask[q] != 0 {
				qi := clamp(int(s.query_idx[q]), 0, S - 1)
				copy(dst, e.x[qi * 384:(qi + 1) * 384])
			} else {
				for d := 0; d < 384; d += 1 do dst[d] = 0
			}
		}
		copy(e.bh_left_in[:384], hd.bos_state)
		copy(e.bh_left_in[384:Lb * 384], e.bh_word_h[:W * 384])
		copy(e.bh_right_in[:W * 384], e.bh_word_h[:W * 384])
		copy(e.bh_right_in[W * 384:Lb * 384], hd.eos_state)
		cnw := min(nw, W)
		copy(e.bh_right_in[cnw * 384:(cnw + 1) * 384], hd.eos_state)
	}

	cpu_linear_f32(e.bh_left_in, hd.left_w, hd.left_b, e.bh_lp, Lb, 128, 384)
	cpu_linear_f32(e.bh_right_in, hd.right_w, hd.right_b, e.bh_rp, Lb, 128, 384)
	for pos := 0; pos < Lb; pos += 1 {
		copy(e.bh_cat[pos * 256:pos * 256 + 128], e.bh_lp[pos * 128:(pos + 1) * 128])
		copy(e.bh_cat[pos * 256 + 128:(pos + 1) * 256], e.bh_rp[pos * 128:(pos + 1) * 128])
	}
	cpu_linear_f32(e.bh_cat, hd.out_w, hd.out_b, e.bh_b, Lb, 128, 256)
	cpu_ln_f32(e.bh_b, nil, hd.ln_w, hd.ln_b, e.bh_b, Lb, 128, 1e-5)

	scale_qk :: f32(0.4204482138156891)
	for blk := 0; blk < 2; blk += 1 {
		cpu_ln_f32(e.bh_b, nil, hd.attn_nw[blk], hd.attn_nb[blk], e.bh_norm, Lb, 128, 1e-5)
		cpu_linear_f32(e.bh_norm, hd.attn_qkv_w[blk], hd.attn_qkv_b[blk], e.bh_qkv, Lb, 384, 128)
		#no_bounds_check for i := 0; i < Lb; i += 1 {
			if i > nw {
				for d := 0; d < 128; d += 1 do e.bh_ctx[i * 128 + d] = 0
				continue
			}
			for h := 0; h < 4; h += 1 {
				q_p := e.bh_qkv[i * 384 + h * 32:i * 384 + (h + 1) * 32]
				rmax := f32(-1e30)
				for j := 0; j < Lb; j += 1 {
					dist := abs(i - j)
					allow := (j <= nw && dist <= 128) || (i == j)
					sc: f32
					if !allow {
						sc = -3.4028234663852886e+38
					} else {
						k_p := e.bh_qkv[j * 384 + 128 + h * 32:j * 384 + 128 + (h + 1) * 32]
						dot := f32(0)
						for d := 0; d < 32; d += 1 do dot += (q_p[d] * scale_qk) * (k_p[d] * scale_qk)
						sc = dot
					}
					e.bh_att_sc[j] = sc
					if sc > rmax do rmax = sc
				}
				rsum := f32(0)
				for j := 0; j < Lb; j += 1 {
					ev := (e.bh_att_sc[j] < -1e30) ? f32(0) : math.exp(e.bh_att_sc[j] - rmax)
					e.bh_att_sc[j] = ev
					rsum += ev
				}
				inv := (rsum > 0) ? (1.0 / rsum) : 0.0
				dst := e.bh_ctx[i * 128 + h * 32:]
				for d := 0; d < 32; d += 1 do dst[d] = 0
				for j := 0; j < Lb; j += 1 {
					w := e.bh_att_sc[j] * inv
					if w == 0 do continue
					v_p := e.bh_qkv[j * 384 + 256 + h * 32:]
					for d := 0; d < 32; d += 1 do dst[d] += w * v_p[d]
				}
			}
		}
		cpu_linear_f32(e.bh_ctx, hd.attn_out_w[blk], hd.attn_out_b[blk], e.bh_lp, Lb, 128, 128)
		for pos := 0; pos < Lb; pos += 1 {
			m := (pos <= nw) ? f32(1) : f32(0)
			for d := 0; d < 128; d += 1 {
				e.bh_b[pos * 128 + d] = (e.bh_b[pos * 128 + d] + e.bh_lp[pos * 128 + d]) * m
			}
		}
	}

	cpu_ln_f32(e.bh_b, nil, hd.ref_nw, hd.ref_nb, e.bh_norm, Lb, 128, 1e-5)
	cpu_linear_f32(e.bh_norm, hd.ref_in_w, hd.ref_in_b, e.bh_ref512, Lb, 512, 128)
	for pos := 0; pos < Lb; pos += 1 {
		for c_i := 0; c_i < 256; c_i += 1 {
			a := e.bh_ref512[pos * 512 + c_i]
			b := e.bh_ref512[pos * 512 + 256 + c_i]
			e.bh_ref256[pos * 256 + c_i] = a * (b / (1.0 + math.exp(-b)))
		}
	}
	cpu_linear_f32(e.bh_ref256, hd.ref_out_w, hd.ref_out_b, e.bh_lp, Lb, 128, 256)
	for pos := 0; pos < Lb; pos += 1 {
		m := (pos <= nw) ? f32(1) : f32(0)
		for d := 0; d < 128; d += 1 {
			e.bh_b[pos * 128 + d] = (e.bh_b[pos * 128 + d] + e.bh_lp[pos * 128 + d]) * m
		}
	}

	cpu_linear_f32(e.bh_b, hd.qh_sb_w, hd.qh_sb_b, e.bh_sb, Lb, 128, 128)
	cpu_linear_f32(e.bh_query_h, hd.qh_sq_w, hd.qh_sq_b, e.bh_sq, Q, 128, 384)
	cpu_linear_f32(e.bh_b, hd.qh_eb_w, hd.qh_eb_b, e.bh_eb, Lb, 128, 128)
	cpu_linear_f32(e.bh_query_h, hd.qh_eq_w, hd.qh_eq_b, e.bh_eq, Q, 128, 384)
	cpu_linear_f32(e.bh_word_h, hd.qh_it_w, hd.qh_it_b, e.bh_it, W, 128, 384)
	cpu_linear_f32(e.bh_query_h, hd.qh_iq_w, hd.qh_iq_b, e.bh_iq, Q, 128, 384)

	inv_128 :: f32(0.0883883461356163)
	for l := 0; l < Lb; l += 1 {
		e.bh_amax_s[l] = -10000.0
		e.bh_amax_e[l] = -10000.0
	}
	#no_bounds_check for q := 0; q < Q; q += 1 {
		qm := s.query_mask[q] != 0
		sq_p := e.bh_sq[q * 128:]
		eq_p := e.bh_eq[q * 128:]
		iq_p := e.bh_iq[q * 128:]
		for l := 0; l < Lb; l += 1 {
			bv := qm && (l <= nw)
			if bv {
				ds := f32(0); de := f32(0)
				sb_p := e.bh_sb[l * 128:]; eb_p := e.bh_eb[l * 128:]
				for d := 0; d < 128; d += 1 {
					ds += sb_p[d] * sq_p[d]
					de += eb_p[d] * eq_p[d]
				}
				sv := ds * inv_128; ev := de * inv_128
				e.bh_ssc[q * Lb + l] = sv
				e.bh_esc[q * Lb + l] = ev
				if sv > e.bh_amax_s[l] do e.bh_amax_s[l] = sv
				if ev > e.bh_amax_e[l] do e.bh_amax_e[l] = ev
			} else {
				e.bh_ssc[q * Lb + l] = -10000.0
				e.bh_esc[q * Lb + l] = -10000.0
			}
		}
		in_sum := f32(0)
		for l := 0; l < W; l += 1 {
			if qm && s.word_mask[l] != 0 {
				di := f32(0)
				it_p := e.bh_it[l * 128:]
				for d := 0; d < 128; d += 1 do di += it_p[d] * iq_p[d]
				di *= inv_128
				e.bh_lp[l] = di
				in_sum += di
			} else {
				e.bh_lp[l] = 0
			}
		}
		cnt := (qm && nw > 0) ? nw : 1
		mv := in_sum / f32(cnt)
		e.bh_in_mean[q] = mv
		acc := f32(0)
		e.bh_in_pref[q * Lb] = 0
		for l := 0; l < W; l += 1 {
			if qm && s.word_mask[l] != 0 do acc += (e.bh_lp[l] - mv)
			e.bh_in_pref[q * Lb + l + 1] = acc
		}
	}

	// Pool builder (top-32 starts/ends, 1024 grid, q8 boost, top-192)
	cpu_linear_f32(e.bh_b, hd.pb_s_w, hd.pb_s_b, e.bh_pbs, Lb, 128, 128)
	cpu_linear_f32(e.bh_b, hd.pb_e_w, hd.pb_e_b, e.bh_pbe, Lb, 128, 128)
	Kb := min(Lb, 32)
	top_s: [32]int; top_e: [32]int
	used_s: [514]bool; used_e: [514]bool
	for k := 0; k < Kb; k += 1 {
		bi_s := -1; bi_e := -1; bv_s := f32(-1e30); bv_e := f32(-1e30)
		for l := 0; l < Lb; l += 1 {
			vs := (l <= nw) ? e.bh_amax_s[l] : f32(-10000.0)
			if !used_s[l] && vs > bv_s { bv_s = vs; bi_s = l }
			ve := (l <= nw) ? e.bh_amax_e[l] : f32(-10000.0)
			if !used_e[l] && ve > bv_e { bv_e = ve; bi_e = l }
		}
		used_s[bi_s] = true; used_e[bi_e] = true
		top_s[k] = bi_s; top_e[k] = bi_e
	}

	grid_pdot: [1024]f32
	eff_prio: [1024]f32
	grid_val: [1024]bool
	inv_s128 :: f32(1.0 / 11.313708305358887)
	#no_bounds_check for i := 0; i < Kb; i += 1 {
		ss := top_s[i]
		ps_p := e.bh_pbs[ss * 128:]
		for j := 0; j < Kb; j += 1 {
			ee := top_e[j]
			idx := i * 32 + j
			if ss <= nw && ee <= nw && ee > ss {
				pe_p := e.bh_pbe[ee * 128:]
				dot := f32(0)
				for d := 0; d < 128; d += 1 do dot += ps_p[d] * pe_p[d]
				pd := dot * inv_s128
				grid_pdot[idx] = pd
				eff_prio[idx] = pd + e.bh_amax_s[ss] + e.bh_amax_e[ee]
				grid_val[idx] = true
			} else {
				eff_prio[idx] = -1e30
			}
		}
	}
	for q := 0; q < Q; q += 1 {
		if s.query_mask[q] == 0 do continue
		uq: [1024]bool
		for rank := 0; rank < 8; rank += 1 {
			bi := -1; bsc := f32(-1e30)
			for idx := 0; idx < Kb * Kb; idx += 1 {
				if !grid_val[idx] || uq[idx] do continue
				sc := e.bh_ssc[q * Lb + top_s[idx >> 5]] + e.bh_esc[q * Lb + top_e[idx & 31]] + grid_pdot[idx]
				if sc > bsc { bsc = sc; bi = idx }
			}
			if bi < 0 do break
			uq[bi] = true
			pr := 5000.0 + f32(8 - rank)
			if pr > eff_prio[bi] do eff_prio[bi] = pr
		}
	}
	taken: [1024]bool
	for c_i := 0; c_i < POOL_SIZE; c_i += 1 {
		bi := -1; bp := f32(-1e30)
		for idx := 0; idx < Kb * Kb; idx += 1 {
			if grid_val[idx] && !taken[idx] && eff_prio[idx] > bp {
				bp = eff_prio[idx]; bi = idx
			}
		}
		if bi >= 0 {
			taken[bi] = true
			e.bh_cand_s[c_i] = i32(top_s[bi >> 5])
			e.bh_cand_e[c_i] = i32(top_e[bi & 31])
			e.bh_cand_v[c_i] = 1
			e.bh_cand_pri[c_i] = grid_pdot[bi]
		} else {
			e.bh_cand_s[c_i] = 0; e.bh_cand_e[c_i] = 0; e.bh_cand_v[c_i] = 0; e.bh_cand_pri[c_i] = 0
		}
	}

	// Shared Pool Scorer
	cpu_linear_f32(e.bh_b, hd.ps_s_w, hd.ps_s_b, e.bh_scs, Lb, 128, 128)
	cpu_linear_f32(e.bh_b, hd.ps_e_w, hd.ps_e_b, e.bh_sce, Lb, 128, 128)
	cpu_linear_f32(e.bh_word_h, hd.ps_cv_w, hd.ps_cv_b, e.bh_valc, W, 64, 384)
	for d := 0; d < 64; d += 1 {
		acc := f32(0)
		e.bh_val_pref[d] = 0
		for l := 0; l < W; l += 1 {
			if s.word_mask[l] != 0 do acc += e.bh_valc[l * 64 + d]
			e.bh_val_pref[(l + 1) * 64 + d] = acc
		}
	}

	mc: [64]f32
	for c_i := 0; c_i < POOL_SIZE; c_i += 1 {
		ss := clamp(int(e.bh_cand_s[c_i]), 0, W)
		ee := clamp(int(e.bh_cand_e[c_i]), 0, W)
		span := max(1, ee - ss)
		sf := f32(span)
		lf0 := math.ln(1.0 + sf)
		lf1 := sf / f32(max(1, nw))
		lf2 := 1.0 / math.sqrt(sf)
		for d := 0; d < 64; d += 1 {
			mc[d] = (e.bh_val_pref[ee * 64 + d] - e.bh_val_pref[ss * 64 + d]) / sf
		}
		cpu_ln_f32(mc[:], nil, hd.ps_cln_w, hd.ps_cln_b, mc[:], 1, 64, 1e-5)

		for d := 0; d < 128; d += 1 {
			f_c := hd.ps_cp_b[d]
			for i := 0; i < 64; i += 1 do f_c += hd.ps_cp_w[d * 64 + i] * mc[i]
			f_l := hd.ps_len_w[d * 3 + 0] * lf0 + hd.ps_len_w[d * 3 + 1] * lf1 + hd.ps_len_w[d * 3 + 2] * lf2 + hd.ps_len_b[d]
			f_p := hd.ps_pri_w[d] * e.bh_cand_pri[c_i] + hd.ps_pri_b[d]
			e.bh_cand_raw[c_i * 128 + d] = e.bh_scs[ss * 128 + d] + e.bh_sce[ee * 128 + d] + f_l + f_p + f_c
		}
	}
	cpu_ln_f32(e.bh_cand_raw, nil, hd.ps_cn_w, hd.ps_cn_b, e.bh_cand_rep, POOL_SIZE, 128, 1e-5)
	cpu_linear_f32(e.bh_query_h, hd.ps_q_w, hd.ps_q_b, e.bh_qrep, Q, 128, 384)
	cpu_linear_f32(e.bh_qrep, hd.ps_film_w, hd.ps_film_b, e.bh_film, Q, 256, 128)
	cpu_linear_f32(e.bh_query_h, hd.null_w, hd.null_b, e.bh_null_log, Q, 1, 384)

	mod: [128]f32
	h64: [64]f32
	for q := 0; q < Q; q += 1 {
		qm := s.query_mask[q] != 0
		qr := e.bh_qrep[q * 128:]
		gm := e.bh_film[q * 256:q * 256 + 128]
		bt := e.bh_film[q * 256 + 128:(q + 1) * 256]
		for c_i := 0; c_i < POOL_SIZE; c_i += 1 {
			if !qm || e.bh_cand_v[c_i] == 0 {
				e.bh_pair_log[q * POOL_SIZE + c_i] = -10000.0
				continue
			}
			cr := e.bh_cand_rep[c_i * 128:]
			dot_cq := f32(0)
			for d := 0; d < 128; d += 1 {
				dot_cq += cr[d] * qr[d]
				mod[d] = cr[d] * (1.0 + gm[d]) + bt[d]
			}
			dot_cq *= inv_s128
			cpu_linear_f32(mod[:], hd.ps_fo0_w, hd.ps_fo0_b, h64[:], 1, 64, 128)
			mlp := hd.ps_fo3_b[0]
			for d := 0; d < 64; d += 1 {
				z := h64[d]
				gelu := 0.5 * z * (1.0 + f32(math.erf(f64(z) * 0.7071067811865475)))
				mlp += gelu * hd.ps_fo3_w[d]
			}
			ss := clamp(int(e.bh_cand_s[c_i]), 0, W)
			ee := clamp(int(e.bh_cand_e[c_i]), 0, W)
			in_s := e.bh_in_pref[q * Lb + ee] - e.bh_in_pref[q * Lb + ss] + e.bh_in_mean[q] * f32(ee - ss)
			i_t := in_s / math.sqrt(f32(max(1, ee - ss)))
			e.bh_pair_log[q * POOL_SIZE + c_i] = dot_cq + mlp + e.bh_ssc[q * Lb + ss] + e.bh_esc[q * Lb + ee] + i_t
		}
	}

	decode_flat_mentions(
		text, labels, s.words[:],
		e.bh_pair_log[:Q * POOL_SIZE], e.bh_null_log[:Q],
		e.bh_cand_s[:], e.bh_cand_e[:], e.bh_cand_v[:],
		threshold, use_abstention, s,
	)
	return s.results[:], true
}
