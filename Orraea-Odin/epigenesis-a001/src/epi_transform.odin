package epigenesis_a001

// ============================================================================
// EPIGENESIS-A001 · Track 2: 256-bit Reversible State Transforms
//   LIVE read-only donors: palindromia/src (060), qst-v3/src.
//   Immutable genome of 4 reversible transformations: {HPP, BBM, ROT90, CRITTERS}.
//   Generic 12-feature promoter bank over pal.Planes (zero hardcoded target feature!).
// ============================================================================

import "core:math/bits"
import pal "../../palindromia/src"
import q3  "../../qst-v3/src"

Epi_Tr_Env :: enum u8 {
	T1_NOISY_CYCLE    = 0, // HPP -> BBM -> ROT90 -> HPP -> BBM -> ROT90 + 12.5% noise
	T2_CONTEXT_BRANCH = 1, // even_sublattice_parity(x)==0 ? HPP(x) : BBM(x), zero cue!
	T3_COMPOUND_SHIFT = 2, // (pop>=128?ROT90:CRITTERS) -> HPP -> return (pop>=128?ROT90:CRITTERS)!
}

Epi_Tr_Row :: struct {
	env:          Epi_Tr_Env,
	arm:          Epi_Arm,
	trials:       u32,
	all_ok:       u64,
	all_tot:      u64,
	ret_ok:       u64,
	ret_tot:      u64,
	switches_sum: u64,
	cond_locks:   u64,
	frozen_edits: u64,
	origin_root:  u64,
}

epi_tr_digest :: proc "contextless" (modes: ^[4]pal.Rule_Mode) -> u64 {
	h: u64 = 0xCBF2_9CE4_8422_2325
	for m in modes { h = (h ~ u64(m)) * 0x1000_0000_1B3 }
	return h
}

// Generic unbiased 12-feature Boolean promoter bank on 256-bit pal.Planes!
epi_tr_feats :: proc "contextless" (x: pal.Planes) -> (f: [EPI_N_FEATS]u8) {
	p0 := bits.count_ones(x[0])
	p1 := bits.count_ones(x[1])
	p2 := bits.count_ones(x[2])
	p3 := bits.count_ones(x[3])
	tot := p0 + p1 + p2 + p3
	f[0]  = pal.even_sublattice_parity(x) // LIVE palindromia feature!
	f[1]  = u8(tot & 1)
	f[2]  = 1 if tot >= 128 else 0
	f[3]  = u8(x[0] & 1)
	f[4]  = u8(x[1] & 1)
	f[5]  = u8(x[2] & 1)
	f[6]  = u8(x[3] & 1)
	f[7]  = 1 if p0 >= 32 else 0
	f[8]  = 1 if p1 >= 32 else 0
	f[9]  = 1 if p2 >= 32 else 0
	f[10] = 1 if p3 >= 32 else 0
	f[11] = u8(bits.count_ones(x[0] ~ x[3]) & 1)
	return
}

epi_run_tr_row :: proc "contextless" (
	env: Epi_Tr_Env,
	arm: Epi_Arm,
	seed_salt: u64,
	prev_root: u64,
) -> (row: Epi_Tr_Row) {
	row.env = env
	row.arm = arm
	row.trials = EPI_TSEEDS

	modes := [4]pal.Rule_Mode{.HPP, .BBM, .ROT90, .CRITTERS}
	init_dig := epi_tr_digest(&modes)

	for si in 0..<EPI_TSEEDS {
		rng := seed_salt + u64(env) * 0x10000 + u64(si) * 0x9E37_79B9
		reg: Epi_Regulator
		epi_reg_init(&reg)
		reg.q3_tr = q3.Tracker{mode = .ONE_HOT}

		n_ep := 6 if env == .T1_NOISY_CYCLE else (4 if env == .T2_CONTEXT_BRANCH else 3)
		ep_len := 96

		for ep in 0..<n_ep {
			for _ in 0..<ep_len {
				x := pal.Planes{epi_sm64(&rng), epi_sm64(&rng), epi_sm64(&rng), epi_sm64(&rng)}
				feats := epi_tr_feats(x)

				true_g := 0
				is_ret := false
				switch env {
				case .T1_NOISY_CYCLE:
					seq := [6]int{0, 1, 2, 0, 1, 2}
					true_g = seq[ep]
					if ep >= 3 && true_g == 0 { is_ret = true }
				case .T2_CONTEXT_BRANCH:
					true_g = 1 if feats[0] != 0 else 0
					if ep >= 2 { is_ret = true }
				case .T3_COMPOUND_SHIFT:
					if ep == 1 {
						true_g = 0
					} else {
						true_g = 2 if feats[2] != 0 else 3
						if ep == 2 { is_ret = true }
					}
				}

				y_clean := pal.evolve_planes(modes[true_g], x, 0, 2)
				y_obs := y_clean
				if env == .T1_NOISY_CYCLE || env == .T3_COMPOUND_SHIFT {
					if (epi_sm64(&rng) & 7) == 0 {
						y_obs[0] ~= 0x00FF_00FF_00FF_00FF // 12.5% corrupted feedback!
					}
				}

				// PREQUENTIAL prediction before seeing y_obs!
				chosen_g := 0
				switch arm {
				case .A1_HARD_SWITCH, .A3_EPI_GLOBAL:
					chosen_g = int(reg.active_g0)
				case .A4_EPI_COND, .A5_EPI_GROW, .A0_PLASTIC_SINGLE, .A2_SYNAPSE_MUTATE:
					chosen_g = int(epi_reg_select(&reg, feats))
				}
				pred := pal.evolve_planes(modes[chosen_g], x, 0, 2)
				ok_hit: u64 = 1 if pred == y_clean else 0
				row.all_ok += ok_hit
				row.all_tot += 1
				if is_ret { row.ret_ok += ok_hit; row.ret_tot += 1 }

				// Counterfactual exact scoring of all 4 immutable genes against noisy y_obs!
				scores: [EPI_MAX_GENES]i32
				for g in 0..<4 {
					pv := pal.evolve_planes(modes[g], x, 0, 2)
					scores[g] = 4 if pv == y_obs else 0
				}

				if arm == .A1_HARD_SWITCH {
					bi := 0
					for g in 1..<4 { if scores[g] > scores[bi] { bi = g } }
					if u8(bi) != reg.active_g0 { reg.active_g0 = u8(bi); reg.switches += 1 }
				} else if arm == .A3_EPI_GLOBAL {
					epi_reg_update(&reg, 4, &scores, feats, false, true, 4)
				} else {
					epi_reg_update(&reg, 4, &scores, feats, true, false, 4)
				}
				if epi_tr_digest(&modes) != init_dig { row.frozen_edits += 1 }
			}
		}
		row.switches_sum += u64(reg.switches)
		row.cond_locks += u64(reg.cond_locks)
	}

	row.origin_root = epi_chain(
		prev_root,
		(u64(env) << 8) | u64(arm),
		(row.all_ok << 32) | row.ret_ok,
		(row.switches_sum << 16) | (row.cond_locks & 0xFFFF),
	)
	return
}
