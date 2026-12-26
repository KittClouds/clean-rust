package lacey_a001

// ============================================================================
// PANTHEON-LACEY-a001 · 14 Screening Chambers (P01..P14) + 3 Unseen Chambers
// (P15..P17 for TRANSMUTATION / L4 predictive law verification).
// Zero floats, zero gifted repair region/type/perm to learners!
// ============================================================================

Chamber_World :: struct {
	id:            Chamber_Id,
	n_ticks:       int,
	base_tbl:      u64,
	true_tbl:      [LACEY_MAX_STEPS]u64,   // True latent world table at tick t
	inst_xor:      [LACEY_MAX_STEPS]u64,   // Instrument-side corruption/inversion (P10!)
	change_tick:   int,                    // Hidden from learner; used ONLY by oracle & metrics!
	return_tick:   int,                    // For P06/P16 recurrence latency
	true_scale:    u8,                     // 0=none, 1=local, 2=fiber_row, 3=op_global, 4=gauge_perm, 5=noise, 6=unknown
	true_row_perm: [8]u8,                  // Hidden row permutation (for gauge oracle check only)
	true_mask:     u64,                    // Hidden mask of actually changed addresses (for false_mod!)
	query_addr:    [LACEY_MAX_STEPS]u8,
	noise_flip:    [LACEY_MAX_STEPS]u8,
}

perm_row_tbl :: proc "contextless" (tbl: u64, perm: [8]u8) -> u64 {
	out: u64 = 0
	for r_new in 0 ..< 8 {
		r_old := perm[r_new]
		row_byte := (tbl >> uint(r_old * 8)) & 0xFF
		out |= row_byte << uint(r_new * 8)
	}
	return out
}

row_mask_of :: #force_inline proc "contextless" (row: int) -> u64 {
	return u64(0xFF) << uint(row * 8)
}

col_mask_of :: #force_inline proc "contextless" (col: int) -> u64 {
	return u64(0x0101_0101_0101_0101) << uint(col)
}

build_chamber :: proc "contextless" (cid: Chamber_Id, seed: u64, w: ^Chamber_World) {
	w^ = {}
	w.id = cid
	w.n_ticks = 2048 if cid == .P14_Long_Interference else 384
	r := lrng_seed(seed ~ (u64(cid) * 0x517C_C1B7_2722_0A95))

	// Generate balanced 8x8 base table with DISTINCT rows (so row permutations are identifiable!).
	base: u64 = 0
	for row in 0 ..< 8 {
		pat := u8(0)
		for tries := 0; tries < 64; tries += 1 {
			cand := u8(lrng_mod(&r, 256))
			dup := false
			for prev in 0 ..< row {
				if u8((base >> uint(prev * 8)) & 0xFF) == cand { dup = true; break }
			}
			if !dup && cand != 0 && cand != 0xFF { pat = cand; break }
		}
		if pat == 0 { pat = u8(1 << uint(row)) }
		base |= u64(pat) << uint(row * 8)
	}
	w.base_tbl = base
	for i in 0 ..< 8 { w.true_row_perm[i] = u8(i) }

	t_chg := 128
	t_ret := -1
	w.change_tick = t_chg
	w.return_tick = -1

	// Build true table trajectory
	cur := base
	alt := base
	alt_noise_rate: u32 = 0 // out of 100
	switch cid {
	case .P01_Indep_Addr:
		a1 := lrng_mod(&r, 64)
		a2 := (a1 + 17 + lrng_mod(&r, 30)) & 63
		alt = base ~ (u64(1) << a1) ~ (u64(1) << a2)
		w.true_scale = 1
	case .P02_Shared_Fiber:
		row := int(lrng_mod(&r, 8))
		alt = base ~ row_mask_of(row)
		w.true_scale = 2
	case .P03_Operator_Law:
		// Global linear GF(2) law flip across whole table (XOR alternating checkerboard mask!)
		alt = base ~ 0x55AA_55AA_55AA_55AA
		w.true_scale = 3
	case .P04_Gauge_Perm:
		// Hidden cyclic/shuffled row permutation bijection!
		p := [8]u8{0, 1, 2, 3, 4, 5, 6, 7}
		for i := 7; i > 0; i -= 1 {
			j := int(lrng_mod(&r, u32(i + 1)))
			p[i], p[j] = p[j], p[i]
		}
		if p[0] == 0 { p[0], p[1] = p[1], p[0] }
		w.true_row_perm = p
		alt = perm_row_tbl(base, p)
		w.true_scale = 4
	case .P05_Counterfeit_Noise:
		alt = base
		alt_noise_rate = 15 // 15% bursty counterfeit flips — true law UNCHANGED!
		w.true_scale = 5
	case .P06_ABA_Recurrence:
		row := int(lrng_mod(&r, 8))
		alt = base ~ row_mask_of(row) ~ col_mask_of(int(lrng_mod(&r, 8)))
		t_ret = 256
		w.return_tick = t_ret
		w.true_scale = 2
	case .P07_Rare_Delayed:
		row := int(lrng_mod(&r, 8))
		alt = base ~ row_mask_of(row)
		w.true_scale = 2
	case .P08_Multi_Scale:
		// Simultaneous singleton flip + row fiber flip!
		row := int(lrng_mod(&r, 8))
		other_row := (row + 3) & 7
		bit := other_row * 8 + int(lrng_mod(&r, 8))
		alt = base ~ row_mask_of(row) ~ (u64(1) << uint(bit))
		w.true_scale = 2
	case .P09_Unknown_Grammar:
		// Non-linear parity-dependent flip outside row/col/perm grammar!
		m: u64 = 0
		for a in 0 ..< 64 {
			if ((a ~ (a >> 2) ~ (a >> 5)) & 1) != 0 && (lrng_mod(&r, 3) == 0) {
				m |= u64(1) << uint(a)
			}
		}
		alt = base ~ m
		w.true_scale = 6
	case .P10_Instrument_Only:
		// True latent table NEVER changes; sensor inverts 2 rows!
		alt = base
		w.true_scale = 5
	case .P11_Env_Only:
		// True latent table flips 2 rows; sensor is completely faithful!
		r0 := int(lrng_mod(&r, 8))
		r1 := (r0 + 2) & 7
		alt = base ~ row_mask_of(r0) ~ row_mask_of(r1)
		w.true_scale = 2
	case .P12_Starvation:
		r0 := int(lrng_mod(&r, 8))
		r1 := (r0 + 4) & 7
		alt = base ~ row_mask_of(r0) ~ row_mask_of(r1)
		w.true_scale = 2
	case .P13_Indistinguishable:
		// First 12 contradictions identical pattern: either fiber row 0 OR cyclic perm!
		if (seed & 1) == 0 {
			alt = base ~ row_mask_of(0)
			w.true_scale = 2
		} else {
			p := [8]u8{1, 2, 3, 4, 5, 6, 7, 0}
			w.true_row_perm = p
			alt = perm_row_tbl(base, p)
			w.true_scale = 4
		}
	case .P14_Long_Interference:
		w.true_scale = 2
	case .P15_Unseen_Gauge_Noise:
		// Unseen hybrid: row permutation + 8% counterfeit observation noise!
		p := [8]u8{2, 5, 0, 7, 3, 1, 6, 4}
		w.true_row_perm = p
		alt = perm_row_tbl(base, p)
		alt_noise_rate = 8
		w.true_scale = 4
	case .P16_Unseen_Rare_ABA:
		// Unseen hybrid: rare observations + A->B->A recurrence!
		alt = base ~ row_mask_of(int(lrng_mod(&r, 8))) ~ 0x00FF_0000_0000_0000
		t_ret = 256
		w.return_tick = t_ret
		w.true_scale = 2
	case .P17_Unseen_Op_Local:
		// Unseen hybrid: global law flip + 1 local exception bit!
		alt = base ~ 0x33CC_33CC_33CC_33CC ~ (u64(1) << lrng_mod(&r, 64))
		w.true_scale = 3
	}

	w.true_mask = base ~ alt
	inst_mask := row_mask_of(1) | row_mask_of(5) if cid == .P10_Instrument_Only else u64(0)

	for t in 0 ..< w.n_ticks {
		if cid == .P14_Long_Interference {
			if t > 0 && (t % 160) == 0 {
				sh := t / 160
				if (sh & 3) == 1 {
					cur = base ~ row_mask_of(sh & 7)
				} else if (sh & 3) == 2 {
					cur = base ~ col_mask_of(sh & 7)
				} else if (sh & 3) == 3 {
					p := [8]u8{u8((sh + 1) & 7), u8((sh + 2) & 7), u8((sh + 3) & 7), u8((sh + 4) & 7), u8((sh + 5) & 7), u8((sh + 6) & 7), u8((sh + 7) & 7), u8(sh & 7)}
					cur = perm_row_tbl(base, p)
				} else {
					cur = base // Periodic recurrence back to A!
				}
			}
			w.true_tbl[t] = cur
		} else if t < t_chg {
			w.true_tbl[t] = base
		} else if t_ret > 0 && t >= t_ret {
			w.true_tbl[t] = base
		} else {
			w.true_tbl[t] = alt
		}
		if cid == .P10_Instrument_Only && t >= t_chg {
			w.inst_xor[t] = inst_mask
		}
		// Query stream (rare queries for P07 / P16)
		if (cid == .P07_Rare_Delayed || cid == .P16_Unseen_Rare_ABA) && lrng_mod(&r, 10) < 7 {
			// Bias heavily toward addresses 0..15; changed row may be rare!
			w.query_addr[t] = u8(lrng_mod(&r, 16))
		} else {
			w.query_addr[t] = u8(lrng_mod(&r, 64))
		}
		nf: u8 = 0
		if alt_noise_rate > 0 && t >= t_chg && lrng_mod(&r, 100) < alt_noise_rate {
			nf = 1
		}
		w.noise_flip[t] = nf
	}
}
