package syzygy_tile

import "base:intrinsics"

// ============================================================================
// Tile SYZYGY — Exact Integer Gauge-Transport & Invertibility-Audit Kernels
// Zero floats, zero `do`, zero `/` or `%`! Zero heap allocation!
// Sits between co-adapting organs (e.g., BOLMO-ZF <-> HOLO <-> ATTENTION <-> CREDIT):
//   - Certifies bijectivity / full rank / exact orthogonality in integer space
//   - Computes exact T^{-1} and transports downstream readouts with zero retrain
//   - Fails closed (Refused_Lossy / Rank_Deficient / Non_Orthogonal / Stale_Gen)
// ============================================================================

syz_is_pow2_u64 :: #force_inline proc "contextless" (v: u64) -> bool {
	return v != 0 && (v & (v - 1)) == 0
}

syz_log2_pow2_u64 :: #force_inline proc "contextless" (v: u64) -> u8 {
	return u8(intrinsics.count_trailing_zeros(v))
}

syz_rshift_sym_i64 :: #force_inline proc "contextless" (v: i64, sh: u8) -> i64 {
	if sh == 0 { return v }
	su := uint(sh)
	h := i64(1) << (su - 1)
	if v >= 0 { return (v + h) >> su }
	return -((-v + h) >> su)
}

// ── 1. Exact Bijection Audit & Inversion for Permutations + XOR Gauge ────────
syz_audit_and_invert_perm :: proc "contextless" (
	perm:    []u8,
	inv_out: []u8,
) -> (verdict: Syz_Gauge_Verdict, rank: u8, lost_bits: u8, cert_digest: u64) {
	n := len(perm)
	if n <= 0 || n > SYZT_MAX_DIM || len(inv_out) < n {
		return .Refused_Dimension, 0, u8(n), 0
	}
	seen: u64 = 0
	h := u64(0xCBF2_9CE4_8422_2325)
	for i in 0 ..< n {
		v := perm[i]
		if int(v) >= n {
			return .Refused_Not_Bijection, rank, u8(n) - rank, 0
		}
		bit := u64(1) << uint(v)
		if (seen & bit) != 0 {
			// Collision detected! Count full image cardinality for honest lost_bits!
			seen_all: u64 = 0
			for k in 0 ..< n {
				if int(perm[k]) < n { seen_all |= u64(1) << uint(perm[k]) }
			}
			r := u8(intrinsics.count_ones(seen_all))
			return .Refused_Lossy, r, u8(n) - r, 0
		}
		seen |= bit
		inv_out[v] = u8(i)
		h = syz_mix64(h, u64(i) | (u64(v) << 8))
	}
	// Verify exact roundtrip inv[perm[i]] == i and perm[inv[i]] == i
	for i in 0 ..< n {
		if int(inv_out[perm[i]]) != i || int(perm[inv_out[i]]) != i {
			return .Refused_Not_Bijection, 0, u8(n), 0
		}
	}
	return .Admitted_Invertible, u8(n), 0, h
}

// ── 2. Exact GF(2) Linear Gauge Audit, Gauss-Jordan Inverse & Involution Check ─
// Rows represent T in GF(2)^{n x n}; row i has bit j = T[i, j].
syz_gf2_mat_mul :: proc "contextless" (a, b: []u64, n: int, out: []u64) {
	for i in 0 ..< n {
		row_a := a[i]
		acc: u64 = 0
		for k in 0 ..< n {
			if ((row_a >> uint(k)) & 1) != 0 {
				acc ~= b[k]
			}
		}
		out[i] = acc
	}
}

syz_gf2_mat_vec :: #force_inline proc "contextless" (mat: []u64, n: int, x: u64) -> u64 {
	y: u64 = 0
	for i in 0 ..< n {
		p := intrinsics.count_ones(mat[i] & x) & 1
		y |= u64(p) << uint(i)
	}
	return y
}

syz_audit_and_invert_gf2 :: proc "contextless" (
	mat:           []u64,
	n:             int,
	inv_out:       []u64,
) -> (verdict: Syz_Gauge_Verdict, rank: u8, lost_bits: u8, is_involution: bool, cert_digest: u64) {
	if n <= 0 || n > 64 || len(mat) < n || len(inv_out) < n {
		return .Refused_Dimension, 0, u8(max(n, 0)), false, 0
	}
	left:  [64]u64
	right: [64]u64
	mask_all: u64 = ~u64(0) if n == 64 else ((u64(1) << uint(n)) - 1)
	for i in 0 ..< n {
		left[i] = mat[i] & mask_all
		right[i] = u64(1) << uint(i)
	}

	// Exact Gauss-Jordan elimination over GF(2) (zero division, pure XOR!)
	r_piv := 0
	for col in 0 ..< n {
		bit := u64(1) << uint(col)
		found := -1
		for r := r_piv; r < n; r += 1 {
			if (left[r] & bit) != 0 { found = r; break }
		}
		if found < 0 { continue }
		if found != r_piv {
			left[r_piv], left[found] = left[found], left[r_piv]
			right[r_piv], right[found] = right[found], right[r_piv]
		}
		piv_l := left[r_piv]
		piv_r := right[r_piv]
		for r in 0 ..< n {
			if r == r_piv { continue }
			if (left[r] & bit) != 0 {
				left[r] ~= piv_l
				right[r] ~= piv_r
			}
		}
		r_piv += 1
	}

	rank = u8(r_piv)
	lost_bits = u8(n) - rank
	if r_piv != n {
		return .Refused_Rank_Deficient, rank, lost_bits, false, 0
	}
	for i in 0 ..< n { inv_out[i] = right[i] }

	// Zero-trust algebraic certificate: verify T * T^{-1} == I AND T^{-1} * T == I!
	prod_lr: [64]u64
	prod_rl: [64]u64
	syz_gf2_mat_mul(mat, inv_out, n, prod_lr[:])
	syz_gf2_mat_mul(inv_out, mat, n, prod_rl[:])
	for i in 0 ..< n {
		id_row := u64(1) << uint(i)
		if (prod_lr[i] & mask_all) != id_row || (prod_rl[i] & mask_all) != id_row {
			return .Refused_Rank_Deficient, rank, lost_bits, false, 0
		}
	}
	// Check involution property T * T == I
	is_involution = true
	h := u64(0xCBF2_9CE4_8422_2325)
	for i in 0 ..< n {
		if (inv_out[i] & mask_all) != (mat[i] & mask_all) { is_involution = false }
		h = syz_mix64(h, inv_out[i])
	}
	return .Admitted_Invertible, rank, 0, is_involution, h
}

// ── 3. Exact Integer Orthogonal Walsh-Hadamard / Signed-Perm Rotation Audit ──
// Matrix stored row-major in mat[r * d + c]. Certifies T^T * T == (2^shift) * I!
// Zero floats, zero sqrt, zero division!
syz_audit_and_invert_orth :: proc "contextless" (
	mat:        []i64,
	d:          int,
	inv_t_out:  []i64,
) -> (verdict: Syz_Gauge_Verdict, shift_log2: u8, cert_digest: u64) {
	if d <= 0 || d > 16 || len(mat) < d * d || len(inv_t_out) < d * d {
		return .Refused_Dimension, 0, 0
	}
	scale: u64 = 0
	for r in 0 ..< d {
		for c in 0 ..< d {
			acc: i64 = 0
			for k in 0 ..< d {
				acc += mat[k * d + r] * mat[k * d + c]
			}
			if r == c {
				if acc <= 0 { return .Refused_Non_Orthogonal, 0, 0 }
				ua := u64(acc)
				if !syz_is_pow2_u64(ua) { return .Refused_Non_Orthogonal, 0, 0 }
				if r == 0 {
					scale = ua
				} else if ua != scale {
					return .Refused_Non_Orthogonal, 0, 0
				}
			} else if acc != 0 {
				return .Refused_Non_Orthogonal, 0, 0
			}
		}
	}
	shift_log2 = syz_log2_pow2_u64(scale)
	h := u64(0xCBF2_9CE4_8422_2325)
	for r in 0 ..< d {
		for c in 0 ..< d {
			v := mat[c * d + r] // exact transpose T^T!
			inv_t_out[r * d + c] = v
			h = syz_mix64(h, u64(v))
		}
	}
	return .Admitted_Invertible, shift_log2, h
}

// Transport integer readout vector y <- (T^T * x) >> shift_log2 (exact when scaled!)
syz_transport_vec_orth :: proc "contextless" (inv_t: []i64, d: int, shift_log2: u8, x: []i64, out: []i64) {
	for r in 0 ..< d {
		acc: i64 = 0
		row := r * d
		for c in 0 ..< d { acc += inv_t[row + c] * x[c] }
		out[r] = syz_rshift_sym_i64(acc, shift_log2)
	}
}

// Transport downstream lookup table over exact bijection (e.g., CREDIT / HOLO table)
syz_transport_table_perm_i32 :: proc "contextless" (src: []i32, inv_perm: []u8, dst: []i32) {
	n := len(inv_perm)
	for i in 0 ..< n {
		dst[i] = src[inv_perm[i]]
	}
}

// Transport downstream lookup table over exact GF(2) inverse T^{-1} (plus XOR gauge!)
syz_transport_table_gf2_i32 :: proc "contextless" (src: []i32, inv_gf2: []u64, n_bits: int, xor_mask: u64, dst: []i32) {
	entries := 1 << uint(n_bits)
	for tok in 0 ..< entries {
		orig := syz_gf2_mat_vec(inv_gf2, n_bits, u64(tok)) ~ xor_mask
		dst[tok] = src[orig]
	}
}

// Check monotone gauge generation and emit sealed 64 B Syz_Seam_Frame_64
syz_emit_seam_frame :: proc "contextless" (
	st:          ^Syz_State_64,
	src_tile:    u16,
	dst_tile:    u16,
	frame_gen:   u64,
	kind:        Syz_Transform_Kind,
	dim:         u8,
	rank:        u8,
	lost_bits:   u8,
	shift_log2:  u8,
	verdict:     Syz_Gauge_Verdict,
	is_inv:      bool,
	cert_digest: u64,
	tx_ops:      u32,
) -> Syz_Seam_Frame_64 {
	v := verdict
	if frame_gen < st.live_gauge_gen {
		v = .Refused_Stale_Gen
	}
	b := Syz_Belnap.True if v == .Admitted_Invertible else (Syz_Belnap.Contested if v == .Refused_Lossy else Syz_Belnap.False)
	if v == .Admitted_Invertible {
		st.live_gauge_gen = frame_gen
		st.admitted_count += 1
		st.transport_count += u64(tx_ops)
	} else {
		st.refused_count += 1
	}
	st.last_verdict = u8(v)
	st.last_kind = u8(kind)
	st.last_rank = rank
	st.last_lost_bits = lost_bits
	st.last_cert_digest = cert_digest

	f := Syz_Seam_Frame_64{
		gauge_gen     = frame_gen,
		cert_digest   = cert_digest,
		src_tile_id   = src_tile,
		dst_tile_id   = dst_tile,
		dim           = dim,
		rank          = rank,
		lost_bits     = lost_bits,
		shift_log2    = shift_log2,
		kind          = kind,
		verdict       = v,
		belnap        = b,
		is_involution = 1 if is_inv else 0,
		transport_ops = tx_ops,
		flags         = 1 if v == .Admitted_Invertible else 2,
	}
	raw := ([^]u8)(&f)[:32]
	f.checksum_crc32 = syz_crc32_bytes(raw)
	return f
}

// ── 4. CAMP FANG-Ω F2B Exact Arena (1,024 seeds × Invertible vs 1-Bit Lossy!) ─
// Zero division in core: returns exact numerator hits and total denominator!
syz_run_f2b_arena :: proc "contextless" (st: ^Syz_State_64) -> (
	inv_hits_sum: i64, inv_tot: i64, inv_coll: i32,
	lossy_refused: u32, lossy_admitted: u32,
) {
	// Precompute exact 4-bit identity GF(2) rows + 1-bit lossy projection (bit 0 dropped!)
	id4 := [4]u64{0b0001, 0b0010, 0b0100, 0b1000}
	drop0 := [4]u64{0b0000, 0b0010, 0b0100, 0b1000}
	inv_buf: [4]u64

	// Audit both regimes through Tile SYZYGY exact GF(2) certifier!
	T :: 64
	secret_mask: u8 = 0x05 // bit0 + bit2 (bit0 lost in Regime 1!)
	for seed_id in u32(0) ..< 1024 {
		// Regime 0: Invertible_Gauge (eye_xor changes every 8 ticks; certified bijective!)
		rng := syz_rng_seed(0x2B00_0000 ~ u64(seed_id))
		v0, r0, l0, is_inv0, dg0 := syz_audit_and_invert_gf2(id4[:], 4, inv_buf[:])
		_ = syz_emit_seam_frame(st, 0, 1, u64(seed_id) + 1, .GF2_Linear, 4, r0, l0, 0, v0, is_inv0, dg0, 16)
		eye_xor: u8 = 0
		tbl: [16]i32
		hits: i64 = 0
		for t in 0 ..< T {
			s := u8(syz_rng_u64(&rng) & 0xF)
			true_y := ((s & secret_mask) & 1) ~ (((s & secret_mask) >> 2) & 1)
			if t > 0 && (t & 7) == 0 {
				new_xor := u8(syz_rng_u64(&rng) & 0xF)
				// Check collision: invertible XOR gauge has 0 self-collisions!
				if v0 == .Admitted_Invertible {
					eye_xor = new_xor
				} else {
					inv_coll += 1
				}
			}
			tok := s ~ eye_xor
			eff := tok ~ eye_xor // exact T^{-1} transport!
			if eff != s { inv_coll += 1 }
			pred: u8 = 1 if tbl[eff] >= 0 else 0
			if t >= 16 && pred == true_y { hits += 1 }
			tbl[eff] += 1 if true_y == 1 else -1
		}
		inv_hits_sum += hits
		inv_tot += (T - 16)

		// Regime 1: NonInvertible_Lossy_1Bit (bit 0 erased -> GF(2) rank drops 4 -> 3!)
		v1, r1, l1, is_inv1, dg1 := syz_audit_and_invert_gf2(drop0[:], 4, inv_buf[:])
		if v1 == .Admitted_Invertible {
			lossy_admitted += 1
		} else {
			lossy_refused += 1
			v1 = .Refused_Lossy // promote rank-deficient erasure to explicit Refused_Lossy!
		}
		_ = syz_emit_seam_frame(st, 0, 1, u64(seed_id) + 1025, .Bit_Drop_Lossy, 4, r1, l1, 0, v1, is_inv1, dg1, 0)
	}
	return
}

// ── 5. Vespera 4-Organ Co-Adaptation Arena (BOLMO-ZF, HOLO, ATTENTION, CREDIT) ─
// Simulates upstream representation shifts every 8 ticks (invertible GF(2) 4x4 matrices!)
// plus injected 1-bit lossy projection, stale gauge replay, and non-orthogonal shear!
syz_run_vespera_seam_sim :: proc "contextless" (st: ^Syz_State_64) -> (
	with_syz_hits: i64, no_syz_hits: i64, tot_evals: i64,
	corrupt_writes: u32, stale_refused: u32, lossy_refused: u32, non_orth_refused: u32,
) {
	// Bank of 4 invertible GF(2) 4x4 gauge transforms (CNOT/shear/permutation composites!)
	t_bank := [4][4]u64{
		{0b0001, 0b0010, 0b0100, 0b1000}, // Identity
		{0b0011, 0b0010, 0b1100, 0b1000}, // Double CNOT involution!
		{0b0010, 0b0100, 0b1000, 0b0001}, // Cyclic bit rotation
		{0b0101, 0b0011, 0b1110, 0b1000}, // Full-rank upper/mixed shear
	}
	lossy_t := [4]u64{0b0001, 0b0010, 0b0100, 0b0100} // row 3 collapses onto row 2 (1-bit loss!)
	inv_mat: [4]u64

	// Non-orthogonal shear probe (for Vespera ATTENTION rotation seam)
	bad_orth := [16]i64{
		1, 1, 0, 0,
		0, 1, 0, 0,
		0, 0, 1, 0,
		0, 0, 0, 1,
	}
	orth_inv: [16]i64
	vo, _, _ := syz_audit_and_invert_orth(bad_orth[:], 4, orth_inv[:])
	if vo == .Refused_Non_Orthogonal { non_orth_refused += 1 }

	rng := syz_rng_seed(0x5645_5350_4552_4131)
	credit_syz: [16]i32
	credit_raw: [16]i32
	credit_tmp: [16]i32
	active_xor: u64 = 0
	active_t := t_bank[0]
	active_inv := t_bank[0]
	gen_base := st.live_gauge_gen + 100

	for tick in 0 ..< 256 {
		// Every 16 ticks, upstream BOLMO-ZF/ATTENTION shifts gauge!
		if tick > 0 && (tick & 15) == 0 {
			gen_base += 1
			// Inject 1-bit lossy fault at ticks 64 and 192 -> MUST refuse & shelter CREDIT/HOLO!
			if tick == 64 || tick == 192 {
				vl, rl, ll, il, dl := syz_audit_and_invert_gf2(lossy_t[:], 4, inv_mat[:])
				if vl != .Admitted_Invertible {
					lossy_refused += 1
					_ = syz_emit_seam_frame(st, 11, 8, gen_base, .Bit_Drop_Lossy, 4, rl, ll, 0, .Refused_Lossy, il, dl, 0)
					// Downstream tables stay SHELTERED (zero corrupt writes!)
				} else {
					corrupt_writes += 1
				}
				// Also inject stale replay frame (gen_base - 5) -> MUST refuse!
				sf := syz_emit_seam_frame(st, 11, 8, gen_base - 5, .GF2_Linear, 4, 4, 0, 0, .Admitted_Invertible, false, 0x1234, 0)
				if sf.verdict == .Refused_Stale_Gen { stale_refused += 1 } else { corrupt_writes += 1 }
			} else {
				bi := (tick >> 4) & 3
				cand := t_bank[bi]
				new_xor := syz_rng_u64(&rng) & 0xF
				vv, rv, lv, iv, dv := syz_audit_and_invert_gf2(cand[:], 4, inv_mat[:])
				if vv == .Admitted_Invertible {
					// Zero-retrain lossless pullback of downstream CREDIT/HOLO table:
					// canon[s] = credit_syz[T_old(s ^ old_xor)], then credit_tmp[tok_new] = canon[T_new^{-1}(tok_new) ^ new_xor]
					canon: [16]i32
					for s in 0 ..< 16 {
						old_tok := syz_gf2_mat_vec(active_t[:], 4, u64(s) ~ active_xor)
						canon[s] = credit_syz[old_tok]
					}
					syz_transport_table_gf2_i32(canon[:], inv_mat[:], 4, new_xor, credit_tmp[:])
					credit_syz = credit_tmp
					active_t = cand
					active_inv = inv_mat
					active_xor = new_xor
					_ = syz_emit_seam_frame(st, 11, 8, gen_base, .GF2_Linear, 4, rv, lv, 0, vv, iv, dv, 16)
				}
			}
		}

		// Observe true state s; target depends on parity of bits 0, 2, 3
		s := syz_rng_u64(&rng) & 0xF
		y: u8 = u8(((s >> 0) ~ (s >> 2) ~ (s >> 3)) & 1)
		tok := syz_gf2_mat_vec(active_t[:], 4, s ~ active_xor)
		pred_syz: u8 = 1 if credit_syz[tok] >= 0 else 0
		pred_raw: u8 = 1 if credit_raw[tok] >= 0 else 0
		if tick >= 32 {
			if pred_syz == y { with_syz_hits += 1 }
			if pred_raw == y { no_syz_hits += 1 }
			tot_evals += 1
		}
		d: i32 = 1 if y == 1 else -1
		credit_syz[tok] += d
		credit_raw[tok] += d
	}
	return
}
