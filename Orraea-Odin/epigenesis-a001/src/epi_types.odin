package epigenesis_a001

// ============================================================================
// PANTHEON · EPIGENESIS-A001 · Developmental Regulation vs Catastrophic Forgetting
//
// Hypothesis: "What if catastrophic forgetting is partly a developmental
//   regulation failure, rather than fundamentally a memory failure?
//   What if the knowledge doesn't need to change nearly as often as we think?
//   What if it's the conditions governing its expression that need to learn?"
//
// Live read-only donors (100% untouched):
//   - cap-frozen/src  (080): Cap_Factor, cap_factor_eval
//   - walshveil/src   (067): wv.fwht_column (verified during genome acquisition)
//   - yggdrasil/src   (061): ygg.depth_bin (2-adic feature predicate)
//   - credit/src      (021): crd.crd_clamp, PINS6_Schmitt_32
//   - qst-v3/src           : q3.Tracker (.ONE_HOT), q3.Chain, q3.step
//   - palindromia/src (060): pal.Planes, evolve_planes, even_sublattice_parity
//
// Zero floats, zero gradients, zero `do`, zero `/` or `%` inside src/*.odin.
// Zero task/regime IDs, zero context cues, zero current-label leakage.
// Zero edits to meiosis-a001, morphogen-evo*, or any donor package.
// ============================================================================

import "base:runtime"
import cap "../../cap-frozen/src"
import ygg "../../yggdrasil/src"
import crd "../../credit/src"
import q3  "../../qst-v3/src"

EPI_N         :: 16
EPI_MAX_GENES :: 6
EPI_N_FEATS   :: 12
EPI_SEEDS     :: 16
EPI_TSEEDS    :: 12
EPI_MAGIC     :: u32(0x4550_0001) // "EP\x00\x01"

Epi_Gene_Kind :: enum u8 {
	RANK1       = 0,
	XOR_DYADIC  = 1,
	CIRCULANT   = 2,
	ULTRA_2ADIC = 3,
}

// One knowledge gene (immutable once `frozen == true`!).
Epi_Gene :: struct {
	kind:   Epi_Gene_Kind,
	frozen: bool,
	_pad:   [2]u8,
	fac:    cap.Cap_Factor,
	lut:    [16]i8,
}

Epi_Genome :: struct {
	genes: [EPI_MAX_GENES]Epi_Gene,
	count: u8,
	_pad:  [7]u8,
}

// 16-feature/gene compact epigenetic chromatin state (zero edits to Epi_Genome!).
// Tracks integer recency evidence per (feature f, polarity v in {0,1}, gene g),
// plus global constant evidence, live qst-v3 ONE_HOT tracker, and PINS6 hysteresis!
Epi_Regulator :: struct {
	cond_ev:      [EPI_N_FEATS][2][EPI_MAX_GENES]i32, // decayed Q0 counterfactual score
	cond_cnt:     [EPI_N_FEATS][2]i32,
	glob_ev:      [EPI_MAX_GENES]i32,
	// Active expressed chromatin program
	use_cond:     bool,
	active_feat:  u8,
	active_g0:    u8, // expressed when feat == 0 (or global winner when !use_cond)
	active_g1:    u8, // expressed when feat == 1
	// Hysteresis against noisy single-tick switches
	pending_feat: u8,
	pending_g0:   u8,
	pending_g1:   u8,
	pending_use:  bool,
	pending_run:  u8,
	// Live qst-v3 ONE_HOT competing-evidence lane tracker!
	q3_tr:        q3.Tracker,
	q3_ch:        q3.Chain,
	// Live credit PINS6 dual-sided i4 Schmitt methylation slot (32 B!) for active gene stability!
	pins:         crd.PINS6_Schmitt_32,
	// Novelty detector (triggers ONLY in A5_EPI_GROW when ALL existing genes fail!)
	fail_streak:  u16,
	miss_ewma:    i32, // decayed mismatch rate (0..256; >180 means >70% unexplained!)
	switches:     u32,
	cond_locks:   u32,
	// Optional saved epigenetic program (chromatin memory for A4b/return test!)
	saved_valid:  bool,
	saved_feat:   u8,
	saved_g0:     u8,
	saved_g1:     u8,
	_pad:         [2]u8,
}

Epi_Arm :: enum u8 {
	A0_PLASTIC_SINGLE = 0, // 1 mutable LUT overwritten online (catastrophic forgetting!)
	A1_HARD_SWITCH    = 1, // frozen bank, greedy 1-tick argmax switch (noise-fragile, global only)
	A2_SYNAPSE_MUTATE = 2, // bank where active gene parameters mutate directly online (weight drift!)
	A3_EPI_GLOBAL     = 3, // immutable genome + qst-v3 global chromatin regulator
	A4_EPI_COND       = 4, // immutable genome + learned conditional promoter/enhancer network
	A5_EPI_GROW       = 5, // A4 + methylation-gated birth of new immutable gene on true novelty!
}

Epi_Receipt_64 :: struct #align(64) {
	magic_ver:   u32,
	env_id:      u8,
	arm_id:      u8,
	gene_count:  u8,
	genome_edit: u8,
	trials:      u32,
	all_ok:      u32,
	all_tot:     u32,
	ret_ok:      u32,
	ret_tot:     u32,
	extra_u64:   u64,
	origin_root: u64,
	reserved:    [8]u8,
}
#assert(size_of(Epi_Receipt_64) == 64 && align_of(Epi_Receipt_64) == 64)

epi_ygg_depth :: #force_inline proc "contextless" (a, b: int) -> int {
	context = runtime.default_context()
	return ygg.depth_bin(u64(a), u64(b), 4)
}

epi_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

epi_chain :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

epi_abs_i32 :: #force_inline proc "contextless" (x: i32) -> i32 {
	return -x if x < 0 else x
}

// Cryptographic-style FNV-1a digest over the first `n_genes` genes in the genome
// (used to assert ZERO bitwise mutation to immutable knowledge on every tick!).
epi_genome_digest :: proc "contextless" (g: ^Epi_Genome, n_genes: u8) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	lim := min(int(n_genes), int(g.count))
	for gi in 0..<lim {
		gn := &g.genes[gi]
		h = (h ~ u64(gn.kind)) * 0x1000_0000_1B3
		h = (h ~ u64(gn.fac.u_bits)) * 0x1000_0000_1B3
		h = (h ~ u64(gn.fac.v_bits)) * 0x1000_0000_1B3
		h = (h ~ u64(u16(gn.fac.scale))) * 0x1000_0000_1B3
		for k in 0..<16 {
			h = (h ~ u64(u8(gn.lut[k]))) * 0x1000_0000_1B3
		}
	}
	return h
}

epi_gene_eval :: #force_inline proc "contextless" (gn: ^Epi_Gene, a, b: int) -> i32 {
	switch gn.kind {
	case .RANK1:       return cap.cap_factor_eval(&gn.fac, a, b)
	case .XOR_DYADIC:  return i32(gn.lut[(a ~ b) & 15])
	case .CIRCULANT:   return i32(gn.lut[(a - b) & 15])
	case .ULTRA_2ADIC: return i32(gn.lut[epi_ygg_depth(a, b)])
	}
	return 0
}

// Generic unbiased 12-feature Boolean promoter bank on (a, b) in [0..15]^2.
// Zero environment-specific features hardcoded!
epi_field_feat :: #force_inline proc "contextless" (f: int, a, b: int) -> u8 {
	switch f {
	case 0:  return u8(a & 1)
	case 1:  return u8((a >> 1) & 1)
	case 2:  return u8((a >> 2) & 1)
	case 3:  return u8((a >> 3) & 1) // top half rows (a >= 8)
	case 4:  return u8(b & 1)
	case 5:  return u8((b >> 1) & 1)
	case 6:  return u8((b >> 2) & 1)
	case 7:  return u8((b >> 3) & 1) // right half cols (b >= 8)
	case 8:  return u8((a ~ b) & 1)  // XOR parity
	case 9:  return u8(((a ~ b) >> 1) & 1)
	case 10: return u8(((a + b) & 1))
	case 11: return 1 if epi_ygg_depth(a, b) >= 1 else 0
	}
	return 0
}

epi_reg_init :: proc "contextless" (reg: ^Epi_Regulator) {
	reg^ = {}
	reg.q3_tr = q3.Tracker{mode = .ONE_HOT}
}

// Select currently expressed gene index for query (a, b) given regulator state.
epi_reg_select :: #force_inline proc "contextless" (reg: ^Epi_Regulator, feat_fn: [EPI_N_FEATS]u8) -> u8 {
	if reg.use_cond {
		return reg.active_g1 if feat_fn[reg.active_feat] != 0 else reg.active_g0
	}
	return reg.active_g0
}

// Update epigenetic chromatin evidence STRICTLY from observed (noisy!) `y_obs`
// AFTER prediction was emitted (zero current-label leakage!).
epi_reg_update :: proc "contextless" (
	reg: ^Epi_Regulator,
	n_genes: u8,
	scores: ^[EPI_MAX_GENES]i32, // per-gene goodness score in [0..4] (4 = exact match!)
	feats: [EPI_N_FEATS]u8,
	allow_cond: bool,
	use_q3_global: bool,
	decay_shift: uint, // e.g. 4 (~16-tick half-life) for global; 5 (~32-tick) for cond
) {
	ng := int(n_genes)
	if ng == 0 { return }

	// Pick instantaneous winner gene (shadow-listening: EVERY gene's counterfactual is scored!).
	inst_best := 0
	inst_sc := scores[0]
	for g in 1..<ng {
		if scores[g] > inst_sc {
			inst_sc = scores[g]
			inst_best = g
		}
	}

	// Track persistent mismatch rate of ALL existing genes (for A5_EPI_GROW novelty gating!).
	if inst_sc <= 1 {
		if reg.fail_streak < 60000 { reg.fail_streak += 1 }
	} else {
		reg.fail_streak = 0
	}
	miss_sig: i32 = 16 if inst_sc < 4 else 0
	reg.miss_ewma = reg.miss_ewma - (reg.miss_ewma >> 4) + miss_sig

	// Update global decayed evidence & live qst-v3 ONE_HOT tracker!
	for g in 0..<ng {
		reg.glob_ev[g] = reg.glob_ev[g] - (reg.glob_ev[g] >> decay_shift) + (scores[g] << 3)
	}
	q_rec := q3.step(&reg.q3_tr, &reg.q3_ch, u64(inst_best & 15))
	// Update credit PINS6 nibble for active gene stability telemetry!
	cur_p := crd.crd_pins6_get_i4(&reg.pins, u32(reg.active_g0 & 15))
	step_d: i32 = 1 if scores[reg.active_g0] >= 3 else -1
	crd.crd_pins6_set_i4(&reg.pins, u32(reg.active_g0 & 15), cur_p + step_d)

	if use_q3_global && !allow_cond {
		// Global qst-v3 + decayed evidence (noise-immune switching!).
		best_g := 0
		best_gv := reg.glob_ev[0]
		for g in 1..<ng {
			if reg.glob_ev[g] > best_gv { best_gv = reg.glob_ev[g]; best_g = g }
		}
		if q_rec.answer < u64(ng) && scores[q_rec.answer] >= 2 && reg.glob_ev[q_rec.answer] + 16 >= best_gv {
			best_g = int(q_rec.answer)
		}
		if u8(best_g) != reg.active_g0 {
			if reg.pending_g0 == u8(best_g) {
				reg.pending_run += 1
			} else {
				reg.pending_g0 = u8(best_g)
				reg.pending_run = 1
			}
			// Schmitt hysteresis: require 3 consecutive ticks of agreement (immune to 15% spikes!).
			if reg.pending_run >= 3 {
				reg.active_g0 = u8(best_g)
				reg.use_cond = false
				reg.pending_run = 0
				reg.switches += 1
			}
		} else {
			reg.pending_run = 0
		}
		return
	}

	if !allow_cond { return }

	// Full conditional chromatin update: evaluate every generic feature f in 0..11!
	for f in 0..<EPI_N_FEATS {
		fv := int(feats[f] & 1)
		reg.cond_cnt[f][fv] = reg.cond_cnt[f][fv] - (reg.cond_cnt[f][fv] >> 5) + 32
		for g in 0..<ng {
			reg.cond_ev[f][fv][g] = reg.cond_ev[f][fv][g] - (reg.cond_ev[f][fv][g] >> 5) + (scores[g] << 3)
		}
	}

	// Compute global constant baseline score (sum of best single gene across both polarities).
	best_gg := 0
	best_gv := reg.glob_ev[0]
	for g in 1..<ng {
		if reg.glob_ev[g] > best_gv { best_gv = reg.glob_ev[g]; best_gg = g }
	}

	// Check if ANY single generic feature f cleanly beats global expression!
	// Normalize each feature's score to comparable total window energy using mean per polarity:
	//   cond_margin = (best0 + best1) - (best_const0 + best_const1)
	best_f := 0
	best_g0 := best_gg
	best_g1 := best_gg
	best_margin: i32 = 0
	for f in 0..<EPI_N_FEATS {
		g0 := 0; s0 := reg.cond_ev[f][0][0]
		g1 := 0; s1 := reg.cond_ev[f][1][0]
		for g in 1..<ng {
			if reg.cond_ev[f][0][g] > s0 { s0 = reg.cond_ev[f][0][g]; g0 = g }
			if reg.cond_ev[f][1][g] > s1 { s1 = reg.cond_ev[f][1][g]; g1 = g }
		}
		if g0 == g1 { continue } // non-splitting promoter offers zero benefit over global!
		// Require minimum evidence on BOTH sides (prevents noise latching on sparse polarity!).
		if reg.cond_cnt[f][0] < 96 || reg.cond_cnt[f][1] < 96 { continue }
		// Compare against keeping the single best global gene on BOTH polarities!
		const_s := reg.cond_ev[f][0][best_gg] + reg.cond_ev[f][1][best_gg]
		margin := (s0 + s1) - const_s
		if margin > best_margin {
			best_margin = margin
			best_f = f
			best_g0 = g0
			best_g1 = g1
		}
	}

	// Occam promoter margin: require >= +160 Q3-scaled points (>~20 clean-match ticks!) to activate conditional mode!
	want_cond := (best_margin >= 160)
	want_feat := u8(best_f) if want_cond else 0
	want_g0 := u8(best_g0) if want_cond else u8(best_gg)
	want_g1 := u8(best_g1) if want_cond else u8(best_gg)

	if want_cond != reg.use_cond || want_feat != reg.active_feat || want_g0 != reg.active_g0 || want_g1 != reg.active_g1 {
		if want_cond == reg.pending_use && want_feat == reg.pending_feat && want_g0 == reg.pending_g0 && want_g1 == reg.pending_g1 {
			reg.pending_run += 1
		} else {
			reg.pending_use = want_cond
			reg.pending_feat = want_feat
			reg.pending_g0 = want_g0
			reg.pending_g1 = want_g1
			reg.pending_run = 1
		}
		req: u8 = 4 if want_cond else 3
		if reg.pending_run >= req {
			reg.use_cond = want_cond
			reg.active_feat = want_feat
			reg.active_g0 = want_g0
			reg.active_g1 = want_g1
			reg.pending_run = 0
			reg.switches += 1
			if want_cond { reg.cond_locks += 1 }
		}
	} else {
		reg.pending_run = 0
	}
}
