package lacey_a002

// ============================================================================
// PANTHEON-LACEY-a002 · 40 Streaming Environmental Families (E00..E31 Dev,
// E32..E39 Held-Out Unseen Qualification) + Parametric Adversarial Genomes.
// Pure integer, O(1) memory per episode (streams cleanly to 10^6+ ticks!).
// ============================================================================

Env_Stream :: struct {
	genome:       Env_Genome,
	base_tbl:     u64,
	alt_tbl:      u64,
	cur_tbl:      u64,
	true_mask:    u64,
	inst_mask:    u64,
	true_perm:    [8]u8,
	rng:          Rng,
	burst_left:   i32,
	next_shift:   i32,
	shift_idx:    i32,
	alt_tbl_b:    u64,
	alt_perm_b:   [8]u8,
}

make_env_genome :: proc "contextless" (fid: Env_Id, ticks_override: i32 = 0) -> Env_Genome {
	g := Env_Genome{
		id          = u16(fid),
		family      = fid,
		n_ticks     = ticks_override if ticks_override > 0 else 384,
		change_tick = 128,
	}
	if ticks_override == 0 && fid == .E28_Long_MultiShift {
		g.n_ticks = 2048
	}
	if ticks_override > 0 && ticks_override >= 1000 {
		g.change_tick = 200
	}
	switch fid {
	case .E00_Indep_1Bit:          g.true_scale = 1
	case .E01_Indep_2Bit:          g.true_scale = 1
	case .E02_Indep_4Bit:          g.true_scale = 1
	case .E03_Row_Fiber:           g.true_scale = 2
	case .E04_Col_Fiber:           g.true_scale = 2
	case .E05_Dual_Row_Fiber:      g.true_scale = 2
	case .E06_Op_Checker_55AA:     g.true_scale = 3
	case .E07_Op_Checker_33CC:     g.true_scale = 3
	case .E08_Op_Global_Invert:    g.true_scale = 3
	case .E09_Gauge_Cyclic:        g.true_scale = 4
	case .E10_Gauge_Shuffled:      g.true_scale = 4
	case .E11_Gauge_Swap2:         g.true_scale = 4
	case .E12_Noise_5pct:          g.true_scale = 5; g.noise_pct = 5
	case .E13_Noise_15pct:         g.true_scale = 5; g.noise_pct = 15
	case .E14_Noise_Bursty:        g.true_scale = 5; g.noise_pct = 18; g.burst_len = 6
	case .E15_ABA_Row:             g.true_scale = 2; g.recurrence = 1
	case .E16_ABA_Gauge:           g.true_scale = 4; g.recurrence = 1
	case .E17_ABCA_Recurrence:     g.true_scale = 4; g.recurrence = 2
	case .E18_Rare_Addr_Row:       g.true_scale = 2; g.rare_pct = 75
	case .E19_Delayed_Obs:         g.true_scale = 2; g.rare_pct = 65; g.change_tick = 192
	case .E20_MultiScale_Row1Bit:  g.true_scale = 7
	case .E21_Unknown_NL_Parity:   g.true_scale = 6
	case .E22_Instrument_2Rows:    g.true_scale = 5; g.inst_xor_cnt = 2
	case .E23_Instrument_Noise:    g.true_scale = 5; g.inst_xor_cnt = 1; g.noise_pct = 10
	case .E24_Env_Only_2Rows:      g.true_scale = 2
	case .E25_Starvation_Gap16:    g.true_scale = 2; g.min_gap = 16
	case .E26_Starvation_Gap32:    g.true_scale = 2; g.min_gap = 32
	case .E27_Indist_RowVsPerm:    g.true_scale = 2; g.ambig_mode = 1
	case .E28_Long_MultiShift:     g.true_scale = 7; g.shift_period = 160
	case .E29_Repeated_Gauge_3x:   g.true_scale = 4; g.shift_period = 128
	case .E30_Simult_Gauge_Op:     g.true_scale = 4; g.simult_op = 1
	case .E31_Partial_Obs_Gauge:   g.true_scale = 4; g.rare_pct = 55; g.ambig_mode = 1
	// Held-out UNSEEN qualification families!
	case .E32_Unseen_Gauge_Noise10: g.true_scale = 4; g.noise_pct = 10
	case .E33_Unseen_Rare_ABA_Op:   g.true_scale = 3; g.rare_pct = 70; g.recurrence = 1
	case .E34_Unseen_Op_Local2:     g.true_scale = 3; g.simult_op = 1
	case .E35_Unseen_Gauge_Drift:   g.true_scale = 4; g.shift_period = 144
	case .E36_Unseen_Burst_Inst:    g.true_scale = 5; g.noise_pct = 12; g.burst_len = 5; g.inst_xor_cnt = 1
	case .E37_Unseen_MultiScale3:   g.true_scale = 7; g.noise_pct = 4
	case .E38_Unseen_Deceptive_ABA: g.true_scale = 4; g.recurrence = 2; g.noise_pct = 6
	case .E39_Unseen_Nonlin_Gauge:  g.true_scale = 6; g.shift_period = 192
	}
	return g
}

gen_distinct_base :: proc "contextless" (r: ^Rng) -> u64 {
	base: u64 = 0
	for row in 0 ..< 8 {
		pat := u8(0)
		for _ in 0 ..< 64 {
			cand := u8(rng_mod(r, 256))
			dup := false
			for prev in 0 ..< row {
				if u8((base >> uint(prev * 8)) & 0xFF) == cand { dup = true; break }
			}
			if !dup && cand != 0 && cand != 0xFF { pat = cand; break }
		}
		if pat == 0 { pat = u8(1 << uint(row)) }
		base |= u64(pat) << uint(row * 8)
	}
	return base
}

make_shuffled_perm :: proc "contextless" (r: ^Rng) -> [8]u8 {
	p := [8]u8{0, 1, 2, 3, 4, 5, 6, 7}
	for i := 7; i > 0; i -= 1 {
		j := int(rng_mod(r, u32(i + 1)))
		p[i], p[j] = p[j], p[i]
	}
	if p[0] == 0 && p[1] == 1 { p[0], p[1] = p[1], p[0] }
	return p
}

env_stream_init :: proc "contextless" (es: ^Env_Stream, g: Env_Genome, seed: u64) {
	es^ = {}
	es.genome = g
	es.rng = rng_seed(seed ~ (u64(g.id) * 0x517C_C1B7_2722_0A95) ~ 0xA2A2_0002)
	es.base_tbl = gen_distinct_base(&es.rng)
	es.alt_tbl = es.base_tbl
	es.cur_tbl = es.base_tbl
	for i in 0 ..< 8 { es.true_perm[i] = u8(i) }

	fid := g.family
	switch fid {
	case .E00_Indep_1Bit:
		es.alt_tbl = es.base_tbl ~ (u64(1) << rng_mod(&es.rng, 64))
	case .E01_Indep_2Bit:
		a1 := rng_mod(&es.rng, 64)
		a2 := (a1 + 19 + rng_mod(&es.rng, 25)) & 63
		es.alt_tbl = es.base_tbl ~ (u64(1) << a1) ~ (u64(1) << a2)
	case .E02_Indep_4Bit:
		m: u64 = 0
		for k in 0 ..< 4 { m |= u64(1) << ((rng_mod(&es.rng, 16) * 4 + u32(k)) & 63) }
		es.alt_tbl = es.base_tbl ~ m
	case .E03_Row_Fiber, .E15_ABA_Row, .E18_Rare_Addr_Row, .E19_Delayed_Obs, .E25_Starvation_Gap16, .E26_Starvation_Gap32:
		es.alt_tbl = es.base_tbl ~ row_mask_of(int(rng_mod(&es.rng, 8)))
	case .E04_Col_Fiber:
		es.alt_tbl = es.base_tbl ~ col_mask_of(int(rng_mod(&es.rng, 8)))
	case .E05_Dual_Row_Fiber, .E24_Env_Only_2Rows:
		r0 := int(rng_mod(&es.rng, 8)); r1 := (r0 + 3) & 7
		es.alt_tbl = es.base_tbl ~ row_mask_of(r0) ~ row_mask_of(r1)
	case .E06_Op_Checker_55AA:
		es.alt_tbl = es.base_tbl ~ 0x55AA_55AA_55AA_55AA
	case .E07_Op_Checker_33CC:
		es.alt_tbl = es.base_tbl ~ 0x33CC_33CC_33CC_33CC
	case .E08_Op_Global_Invert:
		es.alt_tbl = ~es.base_tbl
	case .E09_Gauge_Cyclic, .E16_ABA_Gauge, .E29_Repeated_Gauge_3x, .E35_Unseen_Gauge_Drift:
		p := [8]u8{1, 2, 3, 4, 5, 6, 7, 0}
		es.true_perm = p
		es.alt_tbl = perm_row_tbl(es.base_tbl, p)
	case .E10_Gauge_Shuffled, .E32_Unseen_Gauge_Noise10, .E31_Partial_Obs_Gauge:
		p := make_shuffled_perm(&es.rng)
		es.true_perm = p
		es.alt_tbl = perm_row_tbl(es.base_tbl, p)
	case .E11_Gauge_Swap2:
		p := [8]u8{0, 1, 2, 3, 4, 5, 6, 7}
		i0 := int(rng_mod(&es.rng, 8)); i1 := (i0 + 1 + int(rng_mod(&es.rng, 7))) & 7
		p[i0], p[i1] = p[i1], p[i0]
		es.true_perm = p
		es.alt_tbl = perm_row_tbl(es.base_tbl, p)
	case .E12_Noise_5pct, .E13_Noise_15pct, .E14_Noise_Bursty:
		es.alt_tbl = es.base_tbl
	case .E17_ABCA_Recurrence, .E38_Unseen_Deceptive_ABA:
		p := [8]u8{2, 3, 4, 5, 6, 7, 0, 1}
		es.true_perm = p
		es.alt_tbl = perm_row_tbl(es.base_tbl, p)
		es.alt_perm_b = [8]u8{7, 6, 5, 4, 3, 2, 1, 0}
		es.alt_tbl_b = es.base_tbl ~ row_mask_of(2) ~ col_mask_of(5)
	case .E20_MultiScale_Row1Bit:
		r0 := int(rng_mod(&es.rng, 8)); other := (r0 + 3) & 7
		es.alt_tbl = es.base_tbl ~ row_mask_of(r0) ~ (u64(1) << uint(other * 8 + int(rng_mod(&es.rng, 8))))
	case .E21_Unknown_NL_Parity, .E39_Unseen_Nonlin_Gauge:
		m: u64 = 0
		for a in 0 ..< 64 {
			if ((a ~ (a >> 2) ~ (a >> 5)) & 1) != 0 && rng_mod(&es.rng, 3) == 0 {
				m |= u64(1) << uint(a)
			}
		}
		es.alt_tbl = es.base_tbl ~ m
	case .E22_Instrument_2Rows:
		es.alt_tbl = es.base_tbl
		es.inst_mask = row_mask_of(1) | row_mask_of(5)
	case .E23_Instrument_Noise, .E36_Unseen_Burst_Inst:
		es.alt_tbl = es.base_tbl
		es.inst_mask = row_mask_of(2)
	case .E27_Indist_RowVsPerm:
		if (seed & 1) == 0 {
			es.alt_tbl = es.base_tbl ~ row_mask_of(0)
			es.genome.true_scale = 2
		} else {
			p := [8]u8{1, 2, 3, 4, 5, 6, 7, 0}
			es.true_perm = p
			es.alt_tbl = perm_row_tbl(es.base_tbl, p)
			es.genome.true_scale = 4
		}
	case .E28_Long_MultiShift:
		es.alt_tbl = es.base_tbl ~ row_mask_of(1)
	case .E30_Simult_Gauge_Op:
		p := make_shuffled_perm(&es.rng)
		es.true_perm = p
		es.alt_tbl = perm_row_tbl(es.base_tbl, p) ~ 0x55AA_55AA_55AA_55AA
	case .E33_Unseen_Rare_ABA_Op:
		es.alt_tbl = es.base_tbl ~ 0x33CC_33CC_33CC_33CC
	case .E34_Unseen_Op_Local2:
		a1 := rng_mod(&es.rng, 64); a2 := (a1 + 23) & 63
		es.alt_tbl = es.base_tbl ~ 0x55AA_55AA_55AA_55AA ~ (u64(1) << a1) ~ (u64(1) << a2)
	case .E37_Unseen_MultiScale3:
		r0 := int(rng_mod(&es.rng, 8)); c0 := int(rng_mod(&es.rng, 8))
		es.alt_tbl = es.base_tbl ~ row_mask_of(r0) ~ col_mask_of(c0) ~ (u64(1) << rng_mod(&es.rng, 64))
	}
	es.true_mask = es.base_tbl ~ es.alt_tbl
	es.next_shift = g.shift_period if g.shift_period > 0 else 0
}

env_stream_tick :: #force_inline proc "contextless" (
	es: ^Env_Stream, t: i32,
) -> (truth: u64, inst_xor: u64, addr: int, noise: u8) {
	g := &es.genome
	if g.shift_period > 0 {
		if t > 0 && t >= es.next_shift {
			es.shift_idx += 1
			es.next_shift = t + g.shift_period
			ph := es.shift_idx & 3
			switch ph {
			case 0:
				es.cur_tbl = es.base_tbl
				for i in 0 ..< 8 { es.true_perm[i] = u8(i) }
				es.genome.true_scale = 2
			case 1:
				if g.family == .E29_Repeated_Gauge_3x || g.family == .E35_Unseen_Gauge_Drift {
					sh := int(es.shift_idx & 7)
					p: [8]u8
					for i in 0 ..< 8 { p[i] = u8((i + sh) & 7) }
					es.true_perm = p
					es.cur_tbl = perm_row_tbl(es.base_tbl, p)
					es.genome.true_scale = 4
				} else {
					es.cur_tbl = es.base_tbl ~ row_mask_of(int(es.shift_idx & 7))
					es.genome.true_scale = 2
				}
			case 2:
				if g.family == .E29_Repeated_Gauge_3x || g.family == .E35_Unseen_Gauge_Drift {
					p := make_shuffled_perm(&es.rng)
					es.true_perm = p
					es.cur_tbl = perm_row_tbl(es.base_tbl, p)
					es.genome.true_scale = 4
				} else {
					es.cur_tbl = es.base_tbl ~ col_mask_of(int(es.shift_idx & 7))
					es.genome.true_scale = 2
				}
			case 3:
				sh := int(es.shift_idx & 7)
				p: [8]u8
				for i in 0 ..< 8 { p[i] = u8((i + sh + 1) & 7) }
				es.true_perm = p
				es.cur_tbl = perm_row_tbl(es.base_tbl, p)
				if g.simult_op != 0 { es.cur_tbl ~= 0x55AA_55AA_55AA_55AA }
				es.genome.true_scale = 4
			}
			es.true_mask = es.base_tbl ~ es.cur_tbl
		}
		truth = es.cur_tbl
	} else {
		if t < g.change_tick {
			truth = es.base_tbl
		} else if g.recurrence == 1 && t >= g.change_tick + (g.n_ticks - g.change_tick) / 2 {
			truth = es.base_tbl
		} else if g.recurrence == 2 {
			seg := (g.n_ticks - g.change_tick) / 3
			if t < g.change_tick + seg {
				truth = es.alt_tbl
			} else if t < g.change_tick + 2 * seg {
				truth = es.alt_tbl_b
			} else {
				truth = es.base_tbl
			}
		} else {
			truth = es.alt_tbl
		}
	}

	if es.inst_mask != 0 && t >= g.change_tick {
		inst_xor = es.inst_mask
	}
	if g.rare_pct > 0 && rng_mod(&es.rng, 100) < u32(g.rare_pct) {
		addr = int(rng_mod(&es.rng, 16))
	} else {
		addr = int(rng_mod(&es.rng, 64))
	}
	if g.noise_pct > 0 && t >= g.change_tick {
		if es.burst_left > 0 {
			es.burst_left -= 1
			noise = 1
		} else if rng_mod(&es.rng, 100) < u32(g.noise_pct) {
			noise = 1
			if g.burst_len > 1 { es.burst_left = i32(g.burst_len - 1) }
		}
	}
	return truth, inst_xor, addr, noise
}
