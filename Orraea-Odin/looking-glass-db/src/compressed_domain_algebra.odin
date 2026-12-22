package looking_glass_db

import "core:math"
import bq "../../bionic-quant/src"

// ============================================================================
// looking-glass-db-a011 · Compressed-Domain RDR Algebra &
// Pairwise Residual Cancellation.
//
// Exploits exact isometry T(v) = (U^T v, H * P_perp v) so RDR's 4-state
// Continuation / Gram-Schmidt Recovery runs directly in rotated (Fovea i8 +
// Periphery 4-bit Hadamard) space with ZERO raw f32 row reads!
// ============================================================================

Compressed_RDR_Workspace :: struct {
	state_f:     [SFQ_FOVEA_RANK]f64,
	state_r:     [SFQ_DIM]f64,
	next_f:      [SFQ_FOVEA_RANK]f64,
	next_r:      [SFQ_DIM]f64,
	piv_f:       [SFQ_FOVEA_RANK]f64,
	piv_r:       [SFQ_DIM]f64,
	br_f:        [SFQ_FOVEA_RANK]f64,
	br_r:        [SFQ_DIM]f64,
	cand_f:      [RDR_MAX_CANDIDATES * SFQ_FOVEA_RANK]f64,
	cand_r:      [RDR_MAX_CANDIDATES * SFQ_DIM]f64,
	state_lut:   Per_Block_LUT,
	rdr:         RDR_Workspace,
	raw_f32_reads: u64,
}

// Reconstruct exact compressed isometric coordinates T(x_hat_row) strictly from
// (mu_fovea, mu_rot_perp, fovea_q8, fovea_scale, perp_norm, perp_codes). ZERO f32 row reads!
@(private="file")
cda_decode_row_iso :: proc "contextless" (
	idx:   ^Spectral_Fovea_Index,
	row:   int,
	out_f: []f64,
	out_r: []f64,
) {
	sc := f64(idx.fovea_scale[row])
	fb := row * SFQ_FOVEA_RANK
	for j in 0..<SFQ_FOVEA_RANK {
		out_f[j] = idx.mu_fovea[j] + f64(idx.fovea_q8[fb + j]) * sc
	}
	pn := f64(idx.perp_norm[row])
	pb := row * SFQ_PACKED_BYTES
	centroids := bq.GAUSSIAN_CENTROIDS
	for pair in 0..<SFQ_PACKED_BYTES {
		pk := idx.perp_codes[pb + pair]
		d0 := pair * 2
		out_r[d0] = idx.mu_rot_perp[d0] + pn * f64(centroids[pk & 0x0f])
		out_r[d0 + 1] = idx.mu_rot_perp[d0 + 1] + pn * f64(centroids[pk >> 4])
	}
}

@(private="file")
cda_iso_normalize :: proc "contextless" (f: []f64, r: []f64) -> bool {
	nsq := 0.0
	for j in 0..<SFQ_FOVEA_RANK do nsq += f[j] * f[j]
	for d in 0..<SFQ_DIM do nsq += r[d] * r[d]
	if nsq <= 1.0e-24 || math.is_nan(nsq) || math.is_inf(nsq) do return false
	inv := 1.0 / math.sqrt(nsq)
	for j in 0..<SFQ_FOVEA_RANK do f[j] *= inv
	for d in 0..<SFQ_DIM do r[d] *= inv
	return true
}

@(private="file")
cda_iso_dot :: #force_inline proc "contextless" (af, ar, bf, br: []f64) -> f64 {
	s := 0.0
	for j in 0..<SFQ_FOVEA_RANK do s += af[j] * bf[j]
	for d in 0..<SFQ_DIM do s += ar[d] * br[d]
	return s
}

// Run 4-state RDR Continuation + Gram-Schmidt Recovery directly in compressed
// (Fovea + Periphery Hadamard) coordinates. Records exact raw_f32_reads == 0.
compressed_rdr_four_state :: proc(
	idx:         ^Spectral_Fovea_Index,
	query:       []f32,
	cand_rows:   []u32,
	bridge_rows: []i32, // >= 0: decode bridge from compressed row; < 0: use candidate
	coherent:    []bool,
	theta_vac:   f64,
	ws:          ^Compressed_RDR_Workspace,
) -> (count: int, p_vac: f64, status: RDR_Status) {
	count = len(cand_rows)
	if idx == nil || ws == nil || count <= 0 || count > RDR_MAX_CANDIDATES ||
		len(query) != SFQ_DIM || len(coherent) < count {
		return 0, 0.0, .Invalid_Input
	}
	ws.raw_f32_reads = 0

	// Transform query ONCE into compressed isometry space T(q).
	if !sfq_prepare_query(idx, query, &ws.state_lut, nil) do return 0, 0.0, .Degenerate_Vector
	copy(ws.state_f[:], ws.state_lut.q_u[:])
	for d in 0..<SFQ_DIM do ws.state_r[d] = f64(ws.state_lut.q_rot[d]) * ws.state_lut.q_perp_norm
	if !cda_iso_normalize(ws.state_f[:], ws.state_r[:]) do return 0, 0.0, .Degenerate_Vector

	// Decode candidate rows strictly from compressed codes (0 raw f32 row reads!).
	for c in 0..<count {
		row := int(cand_rows[c])
		if row < 0 || row >= idx.row_count do return 0, 0.0, .Invalid_Input
		ws.rdr.union_ids[c] = u64(row)
		cda_decode_row_iso(
			idx, row,
			ws.cand_f[c * SFQ_FOVEA_RANK:(c + 1) * SFQ_FOVEA_RANK],
			ws.cand_r[c * SFQ_DIM:(c + 1) * SFQ_DIM],
		)
	}

	// Score step 0 using Per-Block LUT over rotated periphery + Fovea dot + <state, mu>.
	state_f32: [SFQ_DIM]f32
	score_state_via_lut :: proc "contextless" (idx: ^Spectral_Fovea_Index, sf, sr: []f64, cand_rows: []u32, lut: ^Per_Block_LUT, state_f32: ^[SFQ_DIM]f32, out_row: []f64) {
		mu_dot := cda_iso_dot(sf, sr, idx.mu_fovea[:], idx.mu_rot_perp[:])
		rn_sq := 0.0
		for d in 0..<SFQ_DIM do rn_sq += sr[d] * sr[d]
		rn := math.sqrt(rn_sq)
		if rn > 1.0e-12 {
			inv := 1.0 / rn
			for d in 0..<SFQ_DIM do state_f32[d] = f32(sr[d] * inv)
			sfq_build_lut_from_rot(state_f32[:], lut)
			lut.q_perp_norm = rn
		} else {
			lut.q_perp_norm = 0.0
		}
		lut.q_mu_dot = mu_dot
		copy(lut.q_u[:], sf)
		for c in 0..<len(cand_rows) {
			row := int(cand_rows[c])
			f_dot := 0.0
			sc := f64(idx.fovea_scale[row])
			fb := row * SFQ_FOVEA_RANK
			for j in 0..<SFQ_FOVEA_RANK do f_dot += sf[j] * f64(idx.fovea_q8[fb + j]) * sc
			pn := f64(idx.perp_norm[row])
			p_dot := 0.0
			if pn > 0.0 && lut.q_perp_norm > 0.0 {
				pb := row * SFQ_PACKED_BYTES
				p_dot = lut.q_perp_norm * pn * sfq_lut_dot_codes(lut, idx.perp_codes[pb:pb + SFQ_PACKED_BYTES])
			}
			out_row[c] = mu_dot + f_dot + p_dot
		}
	}

	score_state_via_lut(idx, ws.state_f[:], ws.state_r[:], cand_rows, &ws.state_lut, &state_f32, ws.rdr.state_logits[:count])
	ws.rdr.used_pivot_count = 0
	ws.rdr.state_depths[0] = 0
	ws.rdr.state_count = 1

	for step in 1..<RDR_DEPTH {
		prior_row := ws.rdr.state_logits[(step - 1) * count:step * count]
		// Compressed-domain MMR pivot selection (zero raw f32 reads!).
		best_idx, best_sc := -1, -math.inf_f64(1)
		for c in 0..<count {
			used := false
			for pid in ws.rdr.used_pivots[:ws.rdr.used_pivot_count] {
				if u64(cand_rows[c]) == pid { used = true; break }
			}
			if used do continue
			max_sim := 0.0
			cf := ws.cand_f[c * SFQ_FOVEA_RANK:(c + 1) * SFQ_FOVEA_RANK]
			cr := ws.cand_r[c * SFQ_DIM:(c + 1) * SFQ_DIM]
			for pid in ws.rdr.used_pivots[:ws.rdr.used_pivot_count] {
				pj := -1
				for k in 0..<count do if u64(cand_rows[k]) == pid { pj = k; break }
				if pj < 0 do continue
				pf := ws.cand_f[pj * SFQ_FOVEA_RANK:(pj + 1) * SFQ_FOVEA_RANK]
				pr := ws.cand_r[pj * SFQ_DIM:(pj + 1) * SFQ_DIM]
				sim := cda_iso_dot(cf, cr, pf, pr)
				if sim > max_sim do max_sim = sim
			}
			sc := (1.0 - RDR_MMR_WEIGHT) * prior_row[c] - RDR_MMR_WEIGHT * max_sim
			if sc > best_sc || (sc == best_sc && (best_idx < 0 || cand_rows[c] < cand_rows[best_idx])) {
				best_idx, best_sc = c, sc
			}
		}
		if best_idx < 0 do return count, 0.0, .Capacity_Exceeded
		ws.rdr.used_pivots[ws.rdr.used_pivot_count] = u64(cand_rows[best_idx])
		ws.rdr.used_pivot_count += 1

		pf := ws.cand_f[best_idx * SFQ_FOVEA_RANK:(best_idx + 1) * SFQ_FOVEA_RANK]
		pr := ws.cand_r[best_idx * SFQ_DIM:(best_idx + 1) * SFQ_DIM]
		proj := max(0.0, cda_iso_dot(ws.state_f[:], ws.state_r[:], pf, pr))
		use_br := coherent[best_idx]
		if use_br {
			if bridge_rows != nil && len(bridge_rows) >= count && bridge_rows[best_idx] >= 0 {
				cda_decode_row_iso(idx, int(bridge_rows[best_idx]), ws.br_f[:], ws.br_r[:])
			} else {
				copy(ws.br_f[:], pf)
				copy(ws.br_r[:], pr)
			}
		}
		for j in 0..<SFQ_FOVEA_RANK {
			v := ws.state_f[j] - RDR_BETA_REM * proj * pf[j]
			if use_br do v += RDR_BETA_HOP * ws.br_f[j]
			ws.next_f[j] = v
		}
		for d in 0..<SFQ_DIM {
			v := ws.state_r[d] - RDR_BETA_REM * proj * pr[d]
			if use_br do v += RDR_BETA_HOP * ws.br_r[d]
			ws.next_r[d] = v
		}
		if !cda_iso_normalize(ws.next_f[:], ws.next_r[:]) {
			if use_br {
				copy(ws.next_f[:], ws.br_f[:])
				copy(ws.next_r[:], ws.br_r[:])
			} else {
				copy(ws.next_f[:], ws.state_f[:])
				copy(ws.next_r[:], ws.state_r[:])
			}
		}
		copy(ws.state_f[:], ws.next_f[:])
		copy(ws.state_r[:], ws.next_r[:])

		row_start := step * count
		score_state_via_lut(idx, ws.state_f[:], ws.state_r[:], cand_rows, &ws.state_lut, &state_f32, ws.rdr.state_logits[row_start:row_start + count])
		ws.rdr.state_depths[step] = u8(step)
		ws.rdr.state_count = step + 1
	}

	status = rdr_vacuum_depth_balanced_readout(
		ws.rdr.state_logits[:RDR_DEPTH * count],
		ws.rdr.state_depths[:RDR_DEPTH],
		RDR_DEPTH, count, theta_vac, RDR_TEMPERATURE,
		ws.rdr.readout[:count], &p_vac, ws.rdr.depth_accumulators[:],
	)
	if status != .Ok do return count, p_vac, status
	copy(ws.rdr.union_scores[:count], ws.rdr.readout[:count])
	return count, p_vac, .Ok
}

Pairwise_Cancel_Result :: struct {
	diff_hat:        f64,
	pair_lut_bound:  f64,
	indiv_lut_bound: f64,
	pair_total_rad:  f64,
	indiv_total_rad: f64,
	agree_coords:    u32,
	strictly_tighter: bool,
	sign_certified:  bool,
	certified_sign:  i8, // +1 if i > j, -1 if i < j, 0 if unresolved
}

// Pairwise residual cancellation bound on q . (x_i - x_j) exploiting exact
// agreeing peripheral nibble codes (codes[i][d] == codes[j][d]).
pairwise_cancel_margin :: proc "contextless" (
	idx:    ^Spectral_Fovea_Index,
	lut:    ^Per_Block_LUT,
	row_i:  int,
	row_j:  int,
) -> Pairwise_Cancel_Result {
	res: Pairwise_Cancel_Result
	si, ri, _ := sfq_score_row(idx, lut, row_i)
	sj, rj, _ := sfq_score_row(idx, lut, row_j)
	res.diff_hat = si - sj
	res.indiv_total_rad = ri + rj

	pni := f64(idx.perp_norm[row_i])
	pnj := f64(idx.perp_norm[row_j])
	res.indiv_lut_bound = lut.q_perp_norm * (pni + pnj) * lut.eps_lut_tot

	centroids := bq.GAUSSIAN_CENTROIDS
	bi := row_i * SFQ_PACKED_BYTES
	bj := row_j * SFQ_PACKED_BYTES
	agree := u32(0)
	pair_lut := 0.0
	diff_pn := abs(pni - pnj)
	for pair in 0..<SFQ_PACKED_BYTES {
		pi := idx.perp_codes[bi + pair]
		pj := idx.perp_codes[bj + pair]
		b := (pair * 2) / SFQ_BLOCK_DIM
		step := lut.step[b]

		// Low nibble (d0)
		d0 := pair * 2
		ci0, cj0 := pi & 0x0f, pj & 0x0f
		qd0 := f64(lut.q_rot[d0])
		ei0 := abs(qd0 * f64(centroids[ci0]) - f64(i32(lut.lut_u8[d0][ci0]) - SFQ_LUT_LIMIT) * step)
		if ci0 == cj0 {
			agree += 1
			pair_lut += diff_pn * ei0
		} else {
			ej0 := abs(qd0 * f64(centroids[cj0]) - f64(i32(lut.lut_u8[d0][cj0]) - SFQ_LUT_LIMIT) * step)
			pair_lut += pni * ei0 + pnj * ej0
		}

		// High nibble (d1)
		d1 := d0 + 1
		ci1, cj1 := pi >> 4, pj >> 4
		qd1 := f64(lut.q_rot[d1])
		ei1 := abs(qd1 * f64(centroids[ci1]) - f64(i32(lut.lut_u8[d1][ci1]) - SFQ_LUT_LIMIT) * step)
		if ci1 == cj1 {
			agree += 1
			pair_lut += diff_pn * ei1
		} else {
			ej1 := abs(qd1 * f64(centroids[cj1]) - f64(i32(lut.lut_u8[d1][cj1]) - SFQ_LUT_LIMIT) * step)
			pair_lut += pni * ei1 + pnj * ej1
		}
	}
	res.agree_coords = agree
	res.pair_lut_bound = lut.q_perp_norm * pair_lut
	res.strictly_tighter = agree > 0 && res.pair_lut_bound < res.indiv_lut_bound

	efi := f64(f16_to_f32(idx.e_fovea_f16[row_i]))
	efj := f64(f16_to_f32(idx.e_fovea_f16[row_j]))
	epi := f64(f16_to_f32(idx.e_perp_f16[row_i]))
	epj := f64(f16_to_f32(idx.e_perp_f16[row_j]))
	res.pair_total_rad = lut.q_u_norm * (efi + efj) + lut.q_perp_norm * (epi + epj) + res.pair_lut_bound + 2.0 * SFQ_BRACKET_SLACK
	if res.diff_hat - res.pair_total_rad > 0.0 {
		res.sign_certified = true
		res.certified_sign = 1
	} else if res.diff_hat + res.pair_total_rad < 0.0 {
		res.sign_certified = true
		res.certified_sign = -1
	}
	return res
}
