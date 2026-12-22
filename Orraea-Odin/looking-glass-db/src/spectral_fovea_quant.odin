package looking_glass_db

import "core:math"
import "core:mem"
import bq "../../bionic-quant/src"

// ============================================================================
// looking-glass-db-a011 · Fovea + Periphery Certified Spectral Quantizer
// (Per-Block Outward-Bounded LUT, Iron Gear 0-Flip Early Stop & Razor QJL+CRN).
//
// Orthogonal decomposition via Semantic_Cow_Bridge (mu, U[32][768]):
//   x_i = mu + U z_i (Fovea: 32 x i8 + f16 round-up bound)
//            + r_perp_i (Periphery: 3x256 Signed Block Hadamard + 4-bit TQ4
//                        + f16 round-up e_perp_i + 96 B 1-bit QJL sign plane).
// Zero writes to Orraea-Odin/bionic-quant/.
// ============================================================================

SFQ_DIM             :: bq.DIMENSION
SFQ_FOVEA_RANK      :: RESIDUAL_RANK
SFQ_BLOCKS          :: bq.BLOCK_COUNT
SFQ_BLOCK_DIM       :: bq.BLOCK_DIM
SFQ_PACKED_BYTES    :: bq.PACKED_BYTES
SFQ_QJL_BYTES       :: bq.SIGN_PLANE_BYTES
SFQ_LUT_LIMIT       :: 120
SFQ_BRACKET_SLACK   :: 1.0e-5
SFQ_QJL_SCALE       :: 0.04522488664974616 // sqrt(pi / (2 * 768))

// Exact IEEE-754 binary16 decode (non-negative finite or +Inf).
f16_to_f32 :: #force_inline proc "contextless" (h: u16) -> f32 {
	sign := u32(h & 0x8000) << 16
	exp := (h >> 10) & 0x1f
	mant := u32(h & 0x03ff)
	if exp == 0 {
		if mant == 0 do return transmute(f32)sign
		// Subnormal binary16 -> normalize into binary32.
		e := i32(-14)
		for (mant & 0x0400) == 0 {
			mant <<= 1
			e -= 1
		}
		mant &= 0x03ff
		bits := sign | (u32(e + 127) << 23) | (mant << 13)
		return transmute(f32)bits
	}
	if exp == 31 {
		bits := sign | u32(0x7f80_0000) | (mant << 13)
		return transmute(f32)bits
	}
	bits := sign | ((u32(exp) - 15 + 127) << 23) | (mant << 13)
	return transmute(f32)bits
}

// Exact outward IEEE-754 binary16 rounding UP for non-negative residuals:
// guarantees f16_to_f32(f32_to_f16_round_up(x)) >= x ALWAYS (capped at +Inf = 0x7c00).
f32_to_f16_round_up :: proc "contextless" (x: f32) -> u16 {
	if math.is_nan(f64(x)) || math.is_inf(f64(x)) do return 0x7c00
	if x <= 0.0 do return 0
	if x > 65504.0 do return 0x7c00
	xb := transmute(u32)x
	exp := i32((xb >> 23) & 0xff) - 127
	mant := xb & 0x007f_ffff
	h: u16
	if exp < -24 {
		// Strictly positive tiny value -> smallest positive f16 subnormal (2^-24).
		return 0x0001
	} else if exp < -14 {
		// Subnormal range: shift right (with +1 on any non-zero truncated bit).
		shift := u32(-14 - exp)
		full := u32(0x0080_0000) | mant
		base := full >> (shift + 13)
		mask := (u32(1) << (shift + 13)) - 1
		if (full & mask) != 0 do base += 1
		h = u16(base)
	} else {
		base_exp := u32(exp + 15)
		base_mant := mant >> 13
		rem := mant & 0x1fff
		h = u16((base_exp << 10) | base_mant)
		if rem != 0 && h < 0x7c00 do h += 1
	}
	// Defensive monotonicity verification against exact decode.
	for h < 0x7c00 && f16_to_f32(h) < x {
		h += 1
	}
	return h
}

sfq_space_id :: proc "contextless" (tag: u8, salt: u64) -> bq.Space_ID {
	sid: bq.Space_ID
	sid[0] = 'S'; sid[1] = 'F'; sid[2] = 'Q'; sid[3] = tag
	s := salt
	for i in 4..<32 {
		s = s * 0x5851_F42D_4C95_7F2D + 0x1405_7B7E_F767_814F
		sid[i] = u8(s >> 56)
	}
	return sid
}

// Per-block outward-bounded u8 LUT (kills bionic-quant's single global max_q Trap B).
Per_Block_LUT :: struct {
	q_rot:       [SFQ_DIM]f32,
	q_qjl:       [SFQ_DIM]f32,
	q_u:         [SFQ_FOVEA_RANK]f64,
	q_u_norm:    f64,
	q_mu_dot:    f64,
	q_perp_norm: f64,
	step:        [SFQ_BLOCKS]f64,
	eps_lut:     [SFQ_BLOCKS]f64,
	eps_lut_tot: f64,
	lut_u8:      [SFQ_DIM][16]u8,
}

Spectral_Fovea_Index :: struct {
	row_count:    int,
	mean:         [SFQ_DIM]f64,
	basis:        [SFQ_FOVEA_RANK * SFQ_DIM]f64,
	mu_fovea:     [SFQ_FOVEA_RANK]f64,
	mu_rot_perp:  [SFQ_DIM]f64,
	plan_tq4:     bq.Hadamard_Plan,
	plan_qjl:     bq.Hadamard_Plan,

	// Fovea + Periphery lane
	fovea_q8:     []i8,  // N * 32
	fovea_scale:  []f32, // N
	e_fovea_f16:  []u16, // N (rounded strictly UP)
	perp_norm:    []f32, // N
	perp_codes:   []u8,  // N * 384 (packed 4-bit nibbles)
	e_perp_f16:   []u16, // N (rounded strictly UP)
	qjl_bits:     []u8,  // N * 96 (1-bit QJL residual sign plane)

	// Matched Flat Had-TQ4 control lane
	flat_codes:   []u8,  // N * 384
	e_flat_f16:   []u16, // N (rounded strictly UP)

	// Summary stats computed during build
	mean_e_fovea: f64,
	mean_e_perp:  f64,
	mean_e_flat:  f64,
	allocator:    mem.Allocator,
}

sfq_destroy :: proc(idx: ^Spectral_Fovea_Index) {
	if idx == nil do return
	alloc := idx.allocator
	delete(idx.fovea_q8, alloc)
	delete(idx.fovea_scale, alloc)
	delete(idx.e_fovea_f16, alloc)
	delete(idx.perp_norm, alloc)
	delete(idx.perp_codes, alloc)
	delete(idx.e_perp_f16, alloc)
	delete(idx.qjl_bits, alloc)
	delete(idx.flat_codes, alloc)
	delete(idx.e_flat_f16, alloc)
	idx^ = {}
}

sfq_build :: proc(
	mean:       []f64,
	basis:      []f64,
	exact_rows: []f32,
	row_count:  int,
	salt:       u64,
	out:        ^Spectral_Fovea_Index,
	allocator := context.allocator,
) -> bool {
	if out == nil || row_count <= 0 || len(mean) != SFQ_DIM || len(basis) != SFQ_FOVEA_RANK * SFQ_DIM || len(exact_rows) < row_count * SFQ_DIM {
		return false
	}
	out^ = Spectral_Fovea_Index{
		row_count = row_count,
		plan_tq4  = bq.hadamard_plan_init(sfq_space_id('T', salt)),
		plan_qjl  = bq.hadamard_plan_init(sfq_space_id('Q', salt ~ 0x9E37_79B9_7F4A_7C15)),
		allocator = allocator,
	}
	copy(out.mean[:], mean)
	copy(out.basis[:], basis)
	out.fovea_q8 = make([]i8, row_count * SFQ_FOVEA_RANK, allocator)
	out.fovea_scale = make([]f32, row_count, allocator)
	out.e_fovea_f16 = make([]u16, row_count, allocator)
	out.perp_norm = make([]f32, row_count, allocator)
	out.perp_codes = make([]u8, row_count * SFQ_PACKED_BYTES, allocator)
	out.e_perp_f16 = make([]u16, row_count, allocator)
	out.qjl_bits = make([]u8, row_count * SFQ_QJL_BYTES, allocator)
	out.flat_codes = make([]u8, row_count * SFQ_PACKED_BYTES, allocator)
	out.e_flat_f16 = make([]u16, row_count, allocator)
	if out.perp_codes == nil || out.qjl_bits == nil || out.flat_codes == nil {
		sfq_destroy(out)
		return false
	}

	// Precompute exact isometry projection of mu into (mu_fovea, mu_rot_perp) for compressed-domain RDR!
	for j in 0..<SFQ_FOVEA_RANK {
		s := 0.0
		bo := j * SFQ_DIM
		for d in 0..<SFQ_DIM do s += out.basis[bo + d] * out.mean[d]
		out.mu_fovea[j] = s
	}
	mu_perp_f32 := make([]f32, SFQ_DIM, allocator)
	mu_rot_f32 := make([]f32, SFQ_DIM, allocator)
	r_perp_f32 := make([]f32, SFQ_DIM, allocator)
	rot_buf := make([]f32, SFQ_DIM, allocator)
	err_rot := make([]f32, SFQ_DIM, allocator)
	qjl_buf := make([]f32, SFQ_DIM, allocator)
	z_f64 := make([]f64, SFQ_FOVEA_RANK, allocator)
	d_f64 := make([]f64, SFQ_DIM, allocator)
	defer {
		delete(mu_perp_f32, allocator); delete(mu_rot_f32, allocator)
		delete(r_perp_f32, allocator); delete(rot_buf, allocator)
		delete(err_rot, allocator); delete(qjl_buf, allocator)
		delete(z_f64, allocator); delete(d_f64, allocator)
	}
	for d in 0..<SFQ_DIM {
		v := out.mean[d]
		for j in 0..<SFQ_FOVEA_RANK do v -= out.mu_fovea[j] * out.basis[j * SFQ_DIM + d]
		mu_perp_f32[d] = f32(v)
	}
	if mn, okm := bq.transform_unit_vector_with_plan(mu_perp_f32, out.plan_tq4, mu_rot_f32); okm {
		for d in 0..<SFQ_DIM do out.mu_rot_perp[d] = f64(mu_rot_f32[d]) * f64(mn)
	}

	centroids := bq.GAUSSIAN_CENTROIDS
	sum_ef, sum_ep, sum_eflat := 0.0, 0.0, 0.0

	for i in 0..<row_count {
		x := exact_rows[i * SFQ_DIM:(i + 1) * SFQ_DIM]
		for d in 0..<SFQ_DIM do d_f64[d] = f64(x[d]) - out.mean[d]

		// 1. Fovea projection z_i = U d_i + tight per-row i8 quantization + outward f16 bound.
		max_abs := 0.0
		for j in 0..<SFQ_FOVEA_RANK {
			s := 0.0
			bo := j * SFQ_DIM
			for d in 0..<SFQ_DIM do s += out.basis[bo + d] * d_f64[d]
			z_f64[j] = s
			if abs(s) > max_abs do max_abs = abs(s)
		}
		sc := f32(max_abs / 127.0)
		if sc <= 0.0 do sc = 1.0
		out.fovea_scale[i] = sc
		ef_sq := 0.0
		for j in 0..<SFQ_FOVEA_RANK {
			code := i8(clamp(i32(math.round(z_f64[j] / f64(sc))), -127, 127))
			out.fovea_q8[i * SFQ_FOVEA_RANK + j] = code
			diff := z_f64[j] - f64(code) * f64(sc)
			ef_sq += diff * diff
		}
		ef_raw := math.sqrt(ef_sq)
		ef_h := f32_to_f16_round_up(f32(ef_raw * (1.0 + 1.0e-6) + 1.0e-7))
		out.e_fovea_f16[i] = ef_h
		sum_ef += f64(f16_to_f32(ef_h))

		// 2. Orthogonal periphery r_perp_i = d_i - U^T z_i.
		rp_sq := 0.0
		for d in 0..<SFQ_DIM {
			v := d_f64[d]
			for j in 0..<SFQ_FOVEA_RANK do v -= z_f64[j] * out.basis[j * SFQ_DIM + d]
			r_perp_f32[d] = f32(v)
			rp_sq += v * v
		}
		p_norm := math.sqrt(rp_sq)
		if p_norm > 1.0e-12 {
			if orig_n, ok_t := bq.transform_unit_vector_with_plan(r_perp_f32, out.plan_tq4, rot_buf); ok_t {
				out.perp_norm[i] = orig_n
				err_sq := 0.0
				p_base := i * SFQ_PACKED_BYTES
				for pair in 0..<SFQ_PACKED_BYTES {
					d0 := pair * 2
					c0 := bq.centroid_index(rot_buf[d0])
					c1 := bq.centroid_index(rot_buf[d0 + 1])
					out.perp_codes[p_base + pair] = c0 | (c1 << 4)
					e0 := f64(rot_buf[d0]) - f64(centroids[c0])
					e1 := f64(rot_buf[d0 + 1]) - f64(centroids[c1])
					err_rot[d0] = f32(e0)
					err_rot[d0 + 1] = f32(e1)
					err_sq += e0 * e0 + e1 * e1
				}
				ep_raw := f64(orig_n) * math.sqrt(err_sq)
				ep_h := f32_to_f16_round_up(f32(ep_raw * (1.0 + 1.0e-6) + 1.0e-7))
				out.e_perp_f16[i] = ep_h
				sum_ep += f64(f16_to_f32(ep_h))

				// 3. Razor Gear: 96 B 1-bit QJL residual sign plane under independent plan_qjl.
				if _, ok_q := bq.transform_unit_vector_with_plan(err_rot, out.plan_qjl, qjl_buf); ok_q {
					q_base := i * SFQ_QJL_BYTES
					for d in 0..<SFQ_DIM {
						if qjl_buf[d] >= 0.0 {
							out.qjl_bits[q_base + (d >> 3)] |= u8(1) << u32(d & 7)
						}
					}
				}
			}
		}

		// 4. Matched Flat Had-TQ4 control (same plan_tq4 on raw unit vector x_i).
		if _, ok_f := bq.transform_unit_vector_with_plan(x, out.plan_tq4, rot_buf); ok_f {
			ferr_sq := 0.0
			f_base := i * SFQ_PACKED_BYTES
			for pair in 0..<SFQ_PACKED_BYTES {
				d0 := pair * 2
				c0 := bq.centroid_index(rot_buf[d0])
				c1 := bq.centroid_index(rot_buf[d0 + 1])
				out.flat_codes[f_base + pair] = c0 | (c1 << 4)
				e0 := f64(rot_buf[d0]) - f64(centroids[c0])
				e1 := f64(rot_buf[d0 + 1]) - f64(centroids[c1])
				ferr_sq += e0 * e0 + e1 * e1
			}
			eflat_raw := math.sqrt(ferr_sq)
			eflat_h := f32_to_f16_round_up(f32(eflat_raw * (1.0 + 1.0e-6) + 1.0e-7))
			out.e_flat_f16[i] = eflat_h
			sum_eflat += f64(f16_to_f32(eflat_h))
		}
	}
	inv_n := 1.0 / f64(row_count)
	out.mean_e_fovea = sum_ef * inv_n
	out.mean_e_perp = sum_ep * inv_n
	out.mean_e_flat = sum_eflat * inv_n
	return true
}

// Build per-block outward-bounded u8 LUT for any rotated unit vector q_rot + exact worst-case eps_lut.
sfq_build_lut_from_rot :: proc "contextless" (q_rot: []f32, lut: ^Per_Block_LUT) {
	centroids := bq.GAUSSIAN_CENTROIDS
	tot_eps := 0.0
	for b in 0..<SFQ_BLOCKS {
		base := b * SFQ_BLOCK_DIM
		max_q := 0.0
		for off in 0..<SFQ_BLOCK_DIM {
			a := abs(f64(q_rot[base + off]))
			if a > max_q do max_q = a
		}
		step := (max_q * f64(centroids[15])) / f64(SFQ_LUT_LIMIT)
		if step <= 0.0 do step = 1.0
		inv_step := 1.0 / step
		lut.step[b] = step
		eps_b := 0.0
		for off in 0..<SFQ_BLOCK_DIM {
			d := base + off
			qd := f64(q_rot[d])
			worst_d := 0.0
			for k in 0..<16 {
				exact_t := qd * f64(centroids[k])
				qv := i32(clamp(math.round(exact_t * inv_step), f64(-SFQ_LUT_LIMIT), f64(SFQ_LUT_LIMIT)))
				lut.lut_u8[d][k] = u8(qv + SFQ_LUT_LIMIT)
				err := abs(exact_t - f64(qv) * step)
				if err > worst_d do worst_d = err
			}
			eps_b += worst_d
		}
		lut.eps_lut[b] = eps_b
		tot_eps += eps_b
	}
	lut.eps_lut_tot = tot_eps
}

// Prepare Per-Block LUT + QJL Common-Random-Numbers query vector (zero warm heap allocations!).
sfq_prepare_query :: proc(
	idx:      ^Spectral_Fovea_Index,
	query:    []f32,
	lut:      ^Per_Block_LUT,
	flat_lut: ^Per_Block_LUT = nil,
) -> bool {
	if idx == nil || lut == nil || len(query) != SFQ_DIM do return false
	q_f32: [SFQ_DIM]f32
	qnsq := 0.0
	for d in 0..<SFQ_DIM { v := f64(query[d]); qnsq += v * v }
	if qnsq <= 1.0e-24 || math.is_nan(qnsq) || math.is_inf(qnsq) do return false
	qinv := 1.0 / math.sqrt(qnsq)
	for d in 0..<SFQ_DIM do q_f32[d] = f32(f64(query[d]) * qinv)

	mu_dot := 0.0
	for d in 0..<SFQ_DIM do mu_dot += f64(q_f32[d]) * idx.mean[d]
	lut.q_mu_dot = mu_dot

	qu_sq := 0.0
	for j in 0..<SFQ_FOVEA_RANK {
		s := 0.0
		bo := j * SFQ_DIM
		for d in 0..<SFQ_DIM do s += idx.basis[bo + d] * f64(q_f32[d])
		lut.q_u[j] = s
		qu_sq += s * s
	}
	lut.q_u_norm = math.sqrt(qu_sq)

	q_perp: [SFQ_DIM]f32
	for d in 0..<SFQ_DIM {
		v := f64(q_f32[d])
		for j in 0..<SFQ_FOVEA_RANK do v -= lut.q_u[j] * idx.basis[j * SFQ_DIM + d]
		q_perp[d] = f32(v)
	}
	if qp_n, okp := bq.transform_unit_vector_with_plan(q_perp[:], idx.plan_tq4, lut.q_rot[:]); okp {
		lut.q_perp_norm = f64(qp_n)
		sfq_build_lut_from_rot(lut.q_rot[:], lut)
		_, _ = bq.transform_unit_vector_with_plan(lut.q_rot[:], idx.plan_qjl, lut.q_qjl[:])
	} else {
		lut.q_perp_norm = 0.0
		lut.eps_lut_tot = 0.0
		for d in 0..<SFQ_DIM { lut.q_rot[d] = 0.0; lut.q_qjl[d] = 0.0 }
	}

	if flat_lut != nil {
		if _, okf := bq.transform_unit_vector_with_plan(q_f32[:], idx.plan_tq4, flat_lut.q_rot[:]); !okf do return false
		flat_lut.q_perp_norm = 1.0
		sfq_build_lut_from_rot(flat_lut.q_rot[:], flat_lut)
	}
	return true
}

sfq_lut_dot_codes :: #force_inline proc "contextless" (lut: ^Per_Block_LUT, codes: []u8) -> f64 {
	total := 0.0
	for b in 0..<SFQ_BLOCKS {
		s_u := i32(0)
		p_start := b * (SFQ_BLOCK_DIM / 2)
		for off in 0..<(SFQ_BLOCK_DIM / 2) {
			pair := p_start + off
			pk := codes[pair]
			d0 := pair * 2
			s_u += i32(lut.lut_u8[d0][pk & 0x0f]) + i32(lut.lut_u8[d0 + 1][pk >> 4])
		}
		total += f64(s_u - i32(SFQ_BLOCK_DIM * SFQ_LUT_LIMIT)) * lut.step[b]
	}
	return total
}

// Compute certified Fovea+Periphery score + outward error radius + optional Razor QJL correction.
sfq_score_row :: #force_inline proc "contextless" (
	idx: ^Spectral_Fovea_Index,
	lut: ^Per_Block_LUT,
	row: int,
) -> (s_hat: f64, radius: f64, qjl_corr: f64) {
	f_dot := 0.0
	sc := f64(idx.fovea_scale[row])
	fb := row * SFQ_FOVEA_RANK
	for j in 0..<SFQ_FOVEA_RANK do f_dot += lut.q_u[j] * f64(idx.fovea_q8[fb + j]) * sc

	pn := f64(idx.perp_norm[row])
	p_dot := 0.0
	if pn > 0.0 && lut.q_perp_norm > 0.0 {
		pb := row * SFQ_PACKED_BYTES
		p_dot = lut.q_perp_norm * pn * sfq_lut_dot_codes(lut, idx.perp_codes[pb:pb + SFQ_PACKED_BYTES])
	}
	s_hat = lut.q_mu_dot + f_dot + p_dot

	e_f := f64(f16_to_f32(idx.e_fovea_f16[row]))
	e_p := f64(f16_to_f32(idx.e_perp_f16[row]))
	radius = lut.q_u_norm * e_f + lut.q_perp_norm * e_p + lut.q_perp_norm * pn * lut.eps_lut_tot + SFQ_BRACKET_SLACK

	if e_p > 0.0 && lut.q_perp_norm > 0.0 {
		qb := row * SFQ_QJL_BYTES
		acc := 0.0
		for d in 0..<SFQ_DIM {
			bit := (idx.qjl_bits[qb + (d >> 3)] >> u32(d & 7)) & 1
			sgn := 1.0 if bit != 0 else -1.0
			acc += f64(lut.q_qjl[d]) * sgn
		}
		qjl_corr = lut.q_perp_norm * e_p * SFQ_QJL_SCALE * acc
	}
	return s_hat, radius, qjl_corr
}

// Flat Had-TQ4 control score + outward error radius (same per-block LUT for fair comparison!).
sfq_score_flat_row :: #force_inline proc "contextless" (
	idx:      ^Spectral_Fovea_Index,
	flat_lut: ^Per_Block_LUT,
	row:      int,
) -> (s_hat: f64, radius: f64) {
	pb := row * SFQ_PACKED_BYTES
	s_hat = sfq_lut_dot_codes(flat_lut, idx.flat_codes[pb:pb + SFQ_PACKED_BYTES])
	e_fl := f64(f16_to_f32(idx.e_flat_f16[row]))
	radius = e_fl + flat_lut.eps_lut_tot + SFQ_BRACKET_SLACK
	return s_hat, radius
}

SFQ_Iron_Result :: struct {
	top_ids:            [10]int,
	top_scores:         [10]f64,
	exact_f32_reads:    u64,
	bracket_violations: u64,
	top10_mismatches:   u32,
	mean_radius:        f64,
}

SFQ_Razor_Stats :: struct {
	mean_bias_tq4:   f64,
	rmse_tq4:        f64,
	mean_bias_razor: f64,
	rmse_razor:      f64,
	mean_bias_flat:  f64,
	rmse_flat:       f64,
	top10_hit_flat:  u32,
	top10_hit_tq4:   u32,
	top10_hit_razor: u32,
}

// Iron Gear 0-flip deterministic early-stop top-10 search (zero warm heap allocs using caller buffers!).
sfq_iron_search_top10 :: proc(
	idx:        ^Spectral_Fovea_Index,
	lut:        ^Per_Block_LUT,
	query:      []f32,
	exact_rows: []f32,
	use_flat:   bool,
	hi_buf:     []f64,
	lo_buf:     []f64,
	order_buf:  []int,
) -> SFQ_Iron_Result {
	res: SFQ_Iron_Result
	n := idx.row_count
	qnsq := 0.0
	for d in 0..<SFQ_DIM do qnsq += f64(query[d]) * f64(query[d])
	qinv := 1.0 / math.sqrt(max(qnsq, 1.0e-24))

	rad_sum := 0.0
	for i in 0..<n {
		sh, rad := 0.0, 0.0
		if use_flat {
			sh, rad = sfq_score_flat_row(idx, lut, i)
		} else {
			sh, rad, _ = sfq_score_row(idx, lut, i)
		}
		lo_buf[i] = sh - rad
		hi_buf[i] = sh + rad
		order_buf[i] = i
		rad_sum += rad
	}
	res.mean_radius = rad_sum / f64(max(n, 1))

	// Deterministic descending sort by upper bound hi_buf (tie-break smaller row id).
	// Use iterative quicksort or shellsort (O(N log N), zero recursion/stack growth!).
	gap := n / 2
	for gap > 0 {
		for i := gap; i < n; i += 1 {
			tmp := order_buf[i]
			th := hi_buf[tmp]
			j := i
			for j >= gap {
				prev := order_buf[j - gap]
				ph := hi_buf[prev]
				if ph > th || (ph == th && prev < tmp) do break
				order_buf[j] = prev
				j -= gap
			}
			order_buf[j] = tmp
		}
		gap /= 2
	}

	k := min(10, n)
	top_cnt := 0
	for p in 0..<n {
		row := order_buf[p]
		if top_cnt == k && hi_buf[row] < res.top_scores[k - 1] do break
		xr := exact_rows[row * SFQ_DIM:(row + 1) * SFQ_DIM]
		ex := 0.0
		for d in 0..<SFQ_DIM do ex += f64(query[d]) * qinv * f64(xr[d])
		res.exact_f32_reads += 1
		if ex < lo_buf[row] || ex > hi_buf[row] do res.bracket_violations += 1
		pos := top_cnt
		if pos == k && !(ex > res.top_scores[k - 1] || (ex == res.top_scores[k - 1] && row < res.top_ids[k - 1])) do continue
		if pos >= k { pos = k - 1 } else { top_cnt += 1 }
		for pos > 0 && (res.top_scores[pos - 1] < ex || (res.top_scores[pos - 1] == ex && res.top_ids[pos - 1] > row)) {
			if pos < k { res.top_scores[pos] = res.top_scores[pos - 1]; res.top_ids[pos] = res.top_ids[pos - 1] }
			pos -= 1
		}
		res.top_scores[pos] = ex
		res.top_ids[pos] = row
	}
	return res
}
