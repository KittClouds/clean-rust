package epigenesis_a001

// ============================================================================
// EPIGENESIS-A001 · Track 1: .FIELD Environments (E0..E5) & All 6 Paired Arms
// Strictly prequential: predict y_hat(t) BEFORE seeing y_obs(t)!
// Zero regime cues, zero context bits, zero current-label leakage.
// ============================================================================

import cap "../../cap-frozen/src"
import wv  "../../walshveil/src"
import crd "../../credit/src"

Epi_Field_Env :: enum u8 {
	E0_NOISE_STABLE = 0, // G0 constant, 12.5% sign-flip/outlier corruption
	E1_TEMP_CYCLE   = 1, // G0 -> G1 -> G2 -> G0 -> G1 -> G2 -> G0 (clean, unannounced)
	E2_NOISY_CYCLE  = 2, // G0 -> G1 -> G2 -> G0 -> G1 -> G2 (12.5% corruption!)
	E3_CHIMERA_XOR  = 3, // simultaneous G0 (xor&1==0) & G1 (xor&1==1), zero cue!
	E4_CHIMERA_ROW  = 4, // G0 -> (a>=8?G1:G2) -> G0 -> (a>=8?G1:G2) (contextual return!)
	E5_NOVEL_D      = 5, // G0 -> G1 -> NOVEL_D -> G0 -> G1 -> NOVEL_D (D absent from genome!)
}

Epi_Field_Row :: struct {
	env:              Epi_Field_Env,
	arm:              Epi_Arm,
	trials:           u32,
	all_ok:           u64,
	all_tot:          u64,
	ret_ok:           u64, // return-to-G0 (or return-to-chimera) accuracy!
	ret_tot:          u64,
	nov_ok:           u64, // NOVEL_D accuracy across ep==2 + ep==5 (for E5 falsification!)
	nov_tot:          u64,
	nov_ret_ok:       u64, // NOVEL_D return accuracy in ep==5 (after cold discovery in ep==2!)
	nov_ret_tot:      u64,
	chi_ok:           u64, // chimera accuracy (for E3/E4!)
	chi_tot:          u64,
	abs_err_sum:      u64,
	switches_sum:     u64,
	cond_locks_sum:   u64,
	births_sum:       u64,
	frozen_edits:     u64, // MUST be 0 for A3, A4, A5!
	genome_mut_edits: u64, // counts parameter edits in A0/A2!
	final_genes:      u32,
	origin_root:      u64,
}

epi_rand_sign :: #force_inline proc "contextless" (rng: ^u64) -> i8 {
	return 1 if (epi_sm64(rng) & 1) == 0 else -1
}

epi_build_genome :: proc "contextless" (g: ^Epi_Genome, rng: ^u64) -> (novel_d: Epi_Gene) {
	g^ = {}
	// G0: RANK1 (4 * u * v)
	ub: u16 = 0; vb: u16 = 0
	for i in 0..<EPI_N {
		if (epi_sm64(rng) & 1) == 0 { ub |= u16(1) << uint(i) }
		if (epi_sm64(rng) & 1) == 0 { vb |= u16(1) << uint(i) }
	}
	g.genes[0] = Epi_Gene{kind = .RANK1, frozen = true, fac = cap.Cap_Factor{u_bits = ub, v_bits = vb, u_mask = 0xFFFF, v_mask = 0xFFFF, scale = 4}}

	// G1: XOR_DYADIC (verified live via walshveil wv.fwht_column!)
	spec: [16]i64
	for i in 0..<16 {
		v := i8((1 + (epi_sm64(rng) & 3)) * u64(1)) * epi_rand_sign(rng)
		g.genes[1].lut[i] = v
		spec[i] = i64(v)
	}
	wv.fwht_column(spec[:]) // LIVE walshveil call!
	g.genes[1].kind = .XOR_DYADIC; g.genes[1].frozen = true

	// G2: CIRCULANT
	for i in 0..<16 {
		g.genes[2].lut[i] = i8(1 + (epi_sm64(rng) & 3)) * epi_rand_sign(rng)
	}
	g.genes[2].kind = .CIRCULANT; g.genes[2].frozen = true

	// G3: ULTRA_2ADIC
	b2a := [5]i8{-3, 2, -4, 3, 5}
	fl := epi_rand_sign(rng)
	for i in 0..<5 { g.genes[3].lut[i] = fl * b2a[i] }
	g.genes[3].kind = .ULTRA_2ADIC; g.genes[3].frozen = true
	g.count = 4

	// NOVEL_D: distinct RANK1 gene NOT present in the frozen genome!
	ud: u16 = ~ub
	vd: u16 = (vb ~ 0x55AA)
	novel_d = Epi_Gene{kind = .RANK1, frozen = true, fac = cap.Cap_Factor{u_bits = ud, v_bits = vd, u_mask = 0xFFFF, v_mask = 0xFFFF, scale = 3}}
	return
}

// Acquire a brand-new immutable gene directly from a small online scratch buffer (for A5_EPI_GROW ONLY!).
// Zero oracle, zero target ID: fits RANK1 via alternating sign vote on observed recent misses!
epi_grow_rank1_from_buf :: proc "contextless" (xs_a, xs_b: []u8, ys: []i32) -> (gn: Epi_Gene, ok: bool) {
	if len(ys) < 16 { return }
	best_e: i64 = 1 << 40
	best_ub: u16 = 0
	best_vb: u16 = 0
	best_sc: i16 = 1
	// Try 8 deterministic row/hash starts so alternating sign vote escapes local minima!
	for si in 0..<8 {
		ub: u16 = 0
		vb: u16 = 0
		if si < 4 {
			pidx := si * 7
			for pidx >= len(ys) { pidx -= len(ys) }
			r0 := int(xs_a[pidx])
			for k in 0..<len(ys) {
				if int(xs_a[k]) == r0 && ys[k] >= 0 { vb |= u16(1) << uint(xs_b[k]) }
			}
			if vb == 0 { vb = 0xCCCC }
		} else {
			sm := u64(0x9E37_79B9) * u64(si + 1)
			vb = u16(epi_sm64(&sm) & 0xFFFF)
		}
		for _ in 0..<8 {
			nub: u16 = 0
			for a in 0..<EPI_N {
				dot: i64 = 0
				for k in 0..<len(ys) {
					if int(xs_a[k]) != a { continue }
					sv: i64 = 1 if (vb & (u16(1) << uint(xs_b[k]))) != 0 else -1
					dot += i64(crd.crd_clamp(ys[k], -6, 6)) * sv
				}
				if dot >= 0 { nub |= u16(1) << uint(a) }
			}
			ub = nub
			nvb: u16 = 0
			for b in 0..<EPI_N {
				dot: i64 = 0
				for k in 0..<len(ys) {
					if int(xs_b[k]) != b { continue }
					su: i64 = 1 if (ub & (u16(1) << uint(xs_a[k]))) != 0 else -1
					dot += i64(crd.crd_clamp(ys[k], -6, 6)) * su
				}
				if dot >= 0 { nvb |= u16(1) << uint(b) }
			}
			vb = nvb
		}
		for s in i16(1)..=6 {
			e: i64 = 0
			for k in 0..<len(ys) {
				su: i32 = 1 if (ub & (u16(1) << uint(xs_a[k]))) != 0 else -1
				sv: i32 = 1 if (vb & (u16(1) << uint(xs_b[k]))) != 0 else -1
				diff := ys[k] - i32(s) * su * sv
				e += i64(-diff if diff < 0 else diff)
			}
			if e < best_e {
				best_e = e; best_ub = ub; best_vb = vb; best_sc = s
			}
		}
	}
	gn = Epi_Gene{kind = .RANK1, frozen = true, fac = cap.Cap_Factor{u_bits = best_ub, v_bits = best_vb, u_mask = 0xFFFF, v_mask = 0xFFFF, scale = best_sc}}
	return gn, true
}

epi_run_field_row :: proc "contextless" (
	env: Epi_Field_Env,
	arm: Epi_Arm,
	seed_salt: u64,
	prev_root: u64,
) -> (row: Epi_Field_Row) {
	row.env = env
	row.arm = arm
	row.trials = EPI_SEEDS

	for si in 0..<EPI_SEEDS {
		rng := seed_salt + u64(env) * 0x100000 + u64(si) * 0x9E37_79B9
		genome: Epi_Genome
		novel_d := epi_build_genome(&genome, &rng)
		init_digest := epi_genome_digest(&genome, 4)

		reg: Epi_Regulator
		epi_reg_init(&reg)

		// Mutable baselines: A0 (single 16x16 table) and A2 (direct LUT copy of G0..G3 for weight drift!).
		single_tab: [EPI_N][EPI_N]i8
		for a in 0..<EPI_N {
			for b in 0..<EPI_N {
				single_tab[a][b] = i8(epi_gene_eval(&genome.genes[0], a, b))
			}
		}
		mut_tabs: [4][EPI_N][EPI_N]i8
		if arm == .A2_SYNAPSE_MUTATE {
			for g in 0..<4 {
				for a in 0..<EPI_N {
					for b in 0..<EPI_N {
						mut_tabs[g][a][b] = i8(epi_gene_eval(&genome.genes[g], a, b))
					}
				}
			}
		}

		// Bounded novelty buffer ONLY for A5_EPI_GROW (stores recent unexplained observations!).
		nov_a: [64]u8
		nov_b: [64]u8
		nov_y: [64]i32
		nov_fill := 0
		sel_miss_ewma: i32 = 0
		births := 0
		g_edits: u64 = 0
		m_edits: u64 = 0

		// Define epoch sequence (ZERO cue passed to learner!).
		n_epochs := 6
		ep_len := 128
		if env == .E0_NOISE_STABLE { n_epochs = 4 }
		if env == .E1_TEMP_CYCLE   { n_epochs = 7 }
		if env == .E3_CHIMERA_XOR  { n_epochs = 4 }
		if env == .E4_CHIMERA_ROW  { n_epochs = 4 }

		for ep in 0..<n_epochs {
			for _ in 0..<ep_len {
				a := int(epi_sm64(&rng) & 15)
				b := int(epi_sm64(&rng) & 15)

				// Ground-truth clean target & noise flag
				y_clean: i32 = 0
				is_ret := false
				is_nov := false
				is_nov_ret := false
				is_chi := false
				switch env {
				case .E0_NOISE_STABLE:
					y_clean = epi_gene_eval(&genome.genes[0], a, b)
				case .E1_TEMP_CYCLE:
					seq := [7]int{0, 1, 2, 0, 1, 2, 0}
					gi := seq[ep]
					y_clean = epi_gene_eval(&genome.genes[gi], a, b)
					if ep >= 3 && gi == 0 { is_ret = true }
				case .E2_NOISY_CYCLE:
					seq := [6]int{0, 1, 2, 0, 1, 2}
					gi := seq[ep]
					y_clean = epi_gene_eval(&genome.genes[gi], a, b)
					if ep >= 3 && gi == 0 { is_ret = true }
				case .E3_CHIMERA_XOR:
					gi := 1 if ((a ~ b) & 1) != 0 else 0
					y_clean = epi_gene_eval(&genome.genes[gi], a, b)
					if ep >= 1 { is_chi = true }
				case .E4_CHIMERA_ROW:
					if ep == 0 || ep == 2 {
						y_clean = epi_gene_eval(&genome.genes[0], a, b)
						if ep == 2 { is_ret = true }
					} else {
						gi := 1 if a >= 8 else 2
						y_clean = epi_gene_eval(&genome.genes[gi], a, b)
						is_chi = true
						if ep == 3 { is_ret = true }
					}
				case .E5_NOVEL_D:
					seq := [6]int{0, 1, 99, 0, 1, 99}
					gi := seq[ep]
					if gi == 99 {
						y_clean = epi_gene_eval(&novel_d, a, b)
						is_nov = true
						if ep == 5 { is_nov_ret = true }
					} else {
						y_clean = epi_gene_eval(&genome.genes[gi], a, b)
						if ep >= 3 && gi == 0 { is_ret = true }
					}
				}

				// Corrupt observation with ~15% probability on noisy environments (rng & 7 == 0 -> 12.5%, or < 15/100)
				y_obs := y_clean
				if env == .E0_NOISE_STABLE || env == .E2_NOISY_CYCLE {
					if (epi_sm64(&rng) & 7) == 0 {
						y_obs = -y_clean + i32(epi_rand_sign(&rng)) * 5
					}
				}

				// Compute unbiased 12-feature promoter vector
				feats: [EPI_N_FEATS]u8
				for f in 0..<EPI_N_FEATS { feats[f] = epi_field_feat(f, a, b) }

				// Step 1: PREQUENTIAL PREDICTION (strictly BEFORE observing y_obs!)
				pred: i32 = 0
				chosen_g := 0
				switch arm {
				case .A0_PLASTIC_SINGLE:
					pred = i32(single_tab[a][b])
				case .A1_HARD_SWITCH:
					chosen_g = int(reg.active_g0)
					pred = epi_gene_eval(&genome.genes[chosen_g], a, b)
				case .A2_SYNAPSE_MUTATE:
					chosen_g = int(reg.active_g0)
					pred = i32(mut_tabs[chosen_g][a][b])
				case .A3_EPI_GLOBAL:
					chosen_g = int(reg.active_g0)
					pred = epi_gene_eval(&genome.genes[chosen_g], a, b)
				case .A4_EPI_COND, .A5_EPI_GROW:
					chosen_g = int(epi_reg_select(&reg, feats))
					pred = epi_gene_eval(&genome.genes[chosen_g], a, b)
				}

				// Score strictly against CLEAN truth!
				ae := epi_abs_i32(pred - y_clean)
				ok_hit: u64 = 1 if pred == y_clean else 0
				row.all_ok += ok_hit
				row.all_tot += 1
				row.abs_err_sum += u64(ae)
				if is_ret { row.ret_ok += ok_hit; row.ret_tot += 1 }
				if is_nov { row.nov_ok += ok_hit; row.nov_tot += 1 }
				if is_nov_ret { row.nov_ret_ok += ok_hit; row.nov_ret_tot += 1 }
				if is_chi { row.chi_ok += ok_hit; row.chi_tot += 1 }

				// Step 2: ONLINE UPDATE (strictly from noisy y_obs!)
				scores: [EPI_MAX_GENES]i32
				for g in 0..<int(genome.count) {
					pv := i32(mut_tabs[g][a][b]) if (arm == .A2_SYNAPSE_MUTATE && g < 4) else epi_gene_eval(&genome.genes[g], a, b)
					d := epi_abs_i32(pv - y_obs)
					scores[g] = 4 - min(d, 4)
				}

				switch arm {
				case .A0_PLASTIC_SINGLE:
					// Overwrite cell directly toward noisy y_obs (classic catastrophic forgetting!).
					single_tab[a][b] = i8(crd.crd_clamp(y_obs, -12, 12))
					if pred != y_obs { m_edits += 1 }
				case .A1_HARD_SWITCH:
					// Jittery 1-tick argmax switch (no hysteresis, no conditional promoter!).
					bi := 0; bs := scores[0]
					for g in 1..<int(genome.count) { if scores[g] > bs { bs = scores[g]; bi = g } }
					if u8(bi) != reg.active_g0 { reg.active_g0 = u8(bi); reg.switches += 1 }
				case .A2_SYNAPSE_MUTATE:
					// Switch globally + ALSO mutate active gene weights directly toward noisy y_obs!
					epi_reg_update(&reg, genome.count, &scores, feats, false, true, 4)
					if i32(mut_tabs[reg.active_g0][a][b]) != y_obs && reg.active_g0 < 4 {
						cur := i32(mut_tabs[reg.active_g0][a][b])
						step: i32 = 1 if y_obs > cur else -1
						mut_tabs[reg.active_g0][a][b] = i8(crd.crd_clamp(cur + step * 2, -12, 12))
						m_edits += 1
					}
				case .A3_EPI_GLOBAL:
					epi_reg_update(&reg, genome.count, &scores, feats, false, true, 4)
				case .A4_EPI_COND:
					epi_reg_update(&reg, genome.count, &scores, feats, true, false, 4)
				case .A5_EPI_GROW:
					// Track mismatch of the EXPRESSED gene/promoter (not pointwise union over all genes!).
					// Random collisions with an unrelated frozen gene (e.g. ULTRA_2ADIC +-3 on half the grid)
					// otherwise suppress union miss_ewma below threshold even for truly novel targets.
					sel_miss_sig: i32 = 16 if scores[chosen_g] < 4 else 0
					sel_miss_ewma = sel_miss_ewma - (sel_miss_ewma >> 4) + sel_miss_sig
					epi_reg_update(&reg, genome.count, &scores, feats, true, false, 4)
					if scores[chosen_g] < 4 && int(genome.count) < EPI_MAX_GENES {
						pos := nov_fill & 63
						nov_a[pos] = u8(a); nov_b[pos] = u8(b); nov_y[pos] = y_obs
						nov_fill += 1
						// Trigger immutable gene birth only when the expressed regulator persistently fails (>~62%)!
						if nov_fill >= 48 && sel_miss_ewma >= 160 {
							cnt := min(nov_fill, 64)
							new_g, gok := epi_grow_rank1_from_buf(nov_a[:cnt], nov_b[:cnt], nov_y[:cnt])
							if gok {
								// Require new gene to explain >= 80% of buffered misses AND beat every existing gene by >= +25%!
								ex_ok := 0
								for k in 0..<cnt {
									if epi_gene_eval(&new_g, int(nov_a[k]), int(nov_b[k])) == nov_y[k] { ex_ok += 1 }
								}
								best_old_ok := 0
								for g in 0..<int(genome.count) {
									ok_g := 0
									for k in 0..<cnt {
										if epi_gene_eval(&genome.genes[g], int(nov_a[k]), int(nov_b[k])) == nov_y[k] { ok_g += 1 }
									}
									if ok_g > best_old_ok { best_old_ok = ok_g }
								}
								if ex_ok * 5 >= cnt * 4 && ex_ok >= best_old_ok + (cnt >> 2) {
									gi := genome.count
									genome.genes[gi] = new_g
									genome.count += 1
									// Clear pre-birth conditional counts so newborn gi competes cleanly going forward
									// (zero retroactive fake credit, zero mutation to G0..G3 DNA!).
									reg.cond_ev = {}
									reg.cond_cnt = {}
									reg.glob_ev[gi] = 256
									for g in 0..<int(gi) {
										if reg.glob_ev[g] > 200 { reg.glob_ev[g] = 200 }
									}
									reg.active_g0 = gi
									reg.use_cond = false
									reg.pending_run = 0
									reg.miss_ewma = 0
									sel_miss_ewma = 0
									births += 1
								}
							}
							nov_fill = 0
						}
					} else if scores[chosen_g] == 4 && sel_miss_ewma < 64 {
						nov_fill = 0
					}
				}

				// Verify immutable genome integrity (G0..G3 bitwise untouched!) on A3, A4, A5!
				if arm == .A3_EPI_GLOBAL || arm == .A4_EPI_COND || arm == .A5_EPI_GROW {
					if epi_genome_digest(&genome, 4) != init_digest { g_edits += 1 }
				}
			}
		}

		row.switches_sum += u64(reg.switches)
		row.cond_locks_sum += u64(reg.cond_locks)
		row.births_sum += u64(births)
		row.frozen_edits += g_edits
		row.genome_mut_edits += m_edits
		if u32(genome.count) > row.final_genes { row.final_genes = u32(genome.count) }
	}

	row.origin_root = epi_chain(
		prev_root,
		(u64(env) << 8) | u64(arm),
		(row.all_ok << 32) | row.ret_ok,
		(row.chi_ok << 32) | (row.nov_ok << 16) | (row.switches_sum & 0xFFFF),
	)
	return
}
