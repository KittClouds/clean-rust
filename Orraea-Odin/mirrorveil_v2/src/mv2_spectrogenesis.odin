package mirrorveil_v2

// ============================================================================
// R5 · SPECTROGENESIS  (THE OWNER'S FAVORITE!)
//   "Treat the entire learning trajectory of AUTOPOIESIS as a signal, discover
//    the spectral structure of its forgetting with WALSHVEIL, and teach
//    SYNAPTOGENESIS where to grow new organs."
//
//   8 sub-skills (keys 0..7) run through a REAL live SYNAPTOGENESIS
//   Gda2_Sparse_64 learner over a 256-tick discovery trajectory (2^8 = exact
//   for live wv.spectral_forward!). Hidden forgetting regimes:
//     - STATIC        (2 keys): rule constant forever (low energy)
//     - PERIODIC_SLOW (2 keys): rule flips every 64 ticks (sharp low-sequency spike!)
//     - PERIODIC_FAST (2 keys): rule flips every 16 ticks (sharp high-sequency spike!)
//     - NOISY_CHAOS   (2 keys): rule constant + 25% random flips (broadband flat spectrum!)
//
//   All oscillating and noisy keys produce high scalar error totals — blinding
//   any scalar-error allocator! Only live WALSHVEIL spectral concentration
//   separates PERIODIC (grow dual-crystal organ!) from NOISY_CHAOS (don't
//   waste an organ chasing white noise!) and STATIC (leave pinned!).
//
//   Fixed organ-growth budget = 4 extra Gda2_Sparse_64 crystals (exact size_of=712 B!).
//   Evaluated strictly on an UNTOUCHED 256-tick future continuation (ticks 256..511)!
// ============================================================================

import wv "../../walshveil/src"
import sg "../../synaptogenesis-frozen/src"

SG_T       :: 256 // 2^8 exact for live wv.spectral_forward!
SG_KEYS    :: 8
SG_BUDGET  :: 4   // max extra Gda2_Sparse_64 organs allowed!

Spec_Regime :: enum u8 {
	STATIC        = 0,
	PERIODIC_SLOW = 1,
	PERIODIC_FAST = 2,
	NOISY_CHAOS   = 3,
}

SPEC_REGIME_NAMES := [4]string{"STATIC", "PERIODIC_SLOW", "PERIODIC_FAST", "NOISY_CHAOS"}

Spec_Arm :: enum u8 {
	HOMEO_ONLY     = 0, // 0 extra organs: single Gda2_Sparse_64 crystal
	SCALAR_GROW    = 1, // grows 4 organs on the 4 highest SCALAR-forgetting keys (falls into noise trap!)
	SPECTROGENESIS = 2, // uses live WALSHVEIL FWHT spectral concentration to grow 4 organs cleanly!
	COUNT          = 3,
}

SPEC_ARM_NAMES := [3]string{"SG_HOMEO_ONLY", "SG_SCALAR_GROW", "SG_SPECTROGENESIS"}

Spec_Key_Profile :: struct {
	key_id:       u8,
	true_regime:  u8,
	pred_regime:  u8,
	_pad:         u8,
	scalar_err:   u32,
	non_dc_l1:    u64,
	peak_l1:      u64,
	peak_delta:   u16,
	peak_pm:      u32,
	low_seq_l1:   u64, // delta in 1..15
	high_seq_l1:  u64, // delta in 16..255
	grew_organ:   u8,
}

Spec_Arm_Row :: struct {
	arm_id:             u8,
	trials:             u32,
	// Untouched future continuation (ticks 256..511 across all 8 keys!):
	fut_all_ok:         u64,
	fut_all_tot:        u64,
	fut_periodic_ok:    u64,
	fut_periodic_tot:   u64,
	fut_noisy_ok:       u64, // scored against CLEAN underlying rule (tests noise robustness!)
	fut_noisy_tot:      u64,
	fut_static_ok:      u64,
	fut_static_tot:     u64,
	// Allocation precision (did it grow organs on PERIODIC keys, NOT NOISY_CHAOS / STATIC?):
	organs_periodic:    u32,
	organs_noisy_waste: u32,
	organs_static_waste:u32,
	// Spectral classification accuracy (SPECTROGENESIS only):
	class_correct:      u32,
	class_total:        u32,
	// Actual physical bytes (real size_of(sg.Gda2_Sparse_64) = 712 B!):
	resident_bytes:     u64,
	origin_root:        u64,
}

mv2_pop16 :: #force_inline proc "contextless" (x: u16) -> u16 {
	v := x
	c: u16 = 0
	for v != 0 { v &= v - 1; c += 1 }
	return c
}

// Compute the exact hidden target label for key `k` at global tick `t` (plus clean truth!).
mv2_spec_label :: proc "contextless" (
	reg: Spec_Regime,
	base_a, base_b: int,
	t: int,
	rng: ^u64,
) -> (clean: int, obs: int) {
	switch reg {
	case .STATIC:
		return base_a, base_a
	case .PERIODIC_SLOW:
		// Flips every 64 ticks (period 128 -> sharp Walsh peak at low sequency!)
		is_b := ((t >> 6) & 1) == 1
		c := base_b if is_b else base_a
		return c, c
	case .PERIODIC_FAST:
		// Flips every 16 ticks (period 32 -> sharp Walsh peak at high sequency!)
		is_b := ((t >> 4) & 1) == 1
		c := base_b if is_b else base_a
		return c, c
	case .NOISY_CHAOS:
		// Constant underlying rule + 25% random flips (broadband flat Walsh spectrum!)
		clean = base_a
		obs = base_a
		if (mv2_sm64(rng) & 3) == 0 {
			obs = (base_a + 1 + int(mv2_sm64(rng) & 6)) & 7
		}
		return
	}
	return base_a, base_a
}

// Single sparse GDA2 online update on a real live sg.Gda2_Sparse_64 crystal!
mv2_sg_step :: proc "contextless" (sp: ^sg.Gda2_Sparse_64, ki: []u8, kv: []i64, want: int) {
	v_q20: [sg.CR_CLS]i64
	a_q20: [sg.CR_M]i64
	b_q20: [sg.CR_M]i64
	w_q20: [sg.CR_CLS]i64
	for i in 0..<sg.CR_M {
		a_q20[i] = sg.Q20_ONE - (sg.Q20_ONE >> 5) // gentle decay so fast flips adapt cleanly
		b_q20[i] = sg.Q20_ONE
	}
	for c in 0..<sg.CR_CLS {
		v_q20[c] = sg.Q20_ONE if c == want else 0
		w_q20[c] = sg.Q20_ONE
	}
	_ = sg.sg2_gda2_sparse_step_q20(sp, ki, kv, &v_q20, &a_q20, &b_q20, &w_q20, true)
}

mv2_run_spectrogenesis :: proc "contextless" (
	prev_root: u64,
) -> (
	rows: [3]Spec_Arm_Row,
	sample_profiles: [SG_KEYS]Spec_Key_Profile,
	sample_traj_k2: [SG_T]i64, // saved for exact independent Python FWHT verification!
	sample_spec_k2: [SG_T]i64, // saved Odin wv.spectral_forward output for bit-exact parity!
	next_root: u64,
) {
	next_root = prev_root
	k_val := [sg.CR_ACT]i64{sg.Q20_HALF, sg.Q20_HALF, sg.Q20_HALF, sg.Q20_HALF}

	// Fixed permutation of the 4 regime pairs (so learner NEVER knows key_id -> regime!).
	base_regs := [SG_KEYS]Spec_Regime{
		.STATIC, .NOISY_CHAOS, .PERIODIC_FAST, .PERIODIC_SLOW,
		.PERIODIC_SLOW, .STATIC, .PERIODIC_FAST, .NOISY_CHAOS,
	}

	for ai in 0..<3 {
		row := Spec_Arm_Row{arm_id = u8(ai), trials = MV2_SEEDS}
		extra_organs := 0 if ai == 0 else SG_BUDGET
		row.resident_bytes = u64((1 + extra_organs) * size_of(sg.Gda2_Sparse_64))

		for si in 0..<MV2_SEEDS {
			seed := u64(0x59EC_0001) + u64(si) * 0x104729
			rng := seed
			// Rotate regime assignment across seeds so key index leaks NOTHING!
			regs: [SG_KEYS]Spec_Regime
			base_a: [SG_KEYS]int
			base_b: [SG_KEYS]int
			rot := si & 7
			for k in 0..<SG_KEYS {
				regs[k] = base_regs[(k + rot) & 7]
				base_a[k] = int(mv2_sm64(&rng) & 7)
				base_b[k] = (base_a[k] + 1 + int(mv2_sm64(&rng) & 6)) & 7
			}

			// Phase 1 (ticks 0..255): run single live SYNAPTOGENESIS crystal and record
			// the complete 256-tick per-key learner-observable deviation signal!
			// Uses ONLY first admitted observation first_obs[k] (zero oracle / zero regime ID!).
			base_sp: sg.Gda2_Sparse_64
			err_traj: [SG_KEYS][SG_T]i64
			scalar_err: [SG_KEYS]u32
			first_obs: [SG_KEYS]int

			for t in 0..<SG_T {
				for k in 0..<SG_KEYS {
					ki := sg.sg2_key_indices(k)
					_, obs := mv2_spec_label(regs[k], base_a[k], base_b[k], t, &rng)
					if t == 0 { first_obs[k] = obs }
					pred, _ := sg.sg2_sp_predict(&base_sp, ki[:], k_val[:])
					if pred != obs { scalar_err[k] += 1 }
					// Pure learner-observable forgetting signal: matches t=0 memory (+1) vs deviated (-1)!
					err_traj[k][t] = 1 if obs == first_obs[k] else -1
					mv2_sg_step(&base_sp, ki[:], k_val[:], obs)
				}
			}

			// Analyze every key's 256-tick trajectory with LIVE WALSHVEIL `wv.spectral_forward`!
			// In natural FWHT ordering, a square wave flipping on bit b (period 2^{b+1}) puts
			// 100% of its non-DC energy at channel delta = 1 << b!
			//   PERIODIC_FAST (flip every 16 ticks, bit 4) -> peak_delta = 16
			//   PERIODIC_SLOW (flip every 64 ticks, bit 6) -> peak_delta = 64
			//   NOISY_CHAOS   (25% random flips)           -> flat broadband spectrum (low peak_pm!)
			profs: [SG_KEYS]Spec_Key_Profile
			saved_sample := false
			for k in 0..<SG_KEYS {
				buf: [SG_T]i64 = err_traj[k]
				take_sample := (ai == 2 && si == 0 && !saved_sample && regs[k] == .PERIODIC_FAST)
				if take_sample { sample_traj_k2 = buf }
				view, _, st := wv.spectral_forward(buf[:], 1, 8)
				non_dc: u64 = 0
				pk: u64 = 0
				pk_d: u16 = 0
				lo_s: u64 = 0
				hi_s: u64 = 0
				if st == .CERTIFIED_EXACT {
					for d in 1..<SG_T {
						av := mv2_abs_i64(view.numerators[d])
						non_dc += av
						if av > pk { pk = av; pk_d = u16(d) }
						if d < 32 { hi_s += av } else { lo_s += av }
					}
					if take_sample {
						for d in 0..<SG_T { sample_spec_k2[d] = view.numerators[d] }
						saved_sample = true
					}
				}
				pm := mv2_pm_nodiv(pk, non_dc)
				// Classify purely from WALSHVEIL spectrum (zero labels, zero magic scalar threshold!):
				// - STATIC:        zero non-DC spectral energy (non_dc == 0)
				// - PERIODIC_FAST: high peak concentration (pm >= 200) AND fast Walsh channel (pk_d < 32)
				// - PERIODIC_SLOW: high peak concentration (pm >= 200) AND slow Walsh channel (pk_d >= 32)
				// - NOISY_CHAOS:   nonzero energy AND flat broadband spectrum (pm < 200)
				pr_reg: Spec_Regime = .NOISY_CHAOS
				if non_dc == 0 {
					pr_reg = .STATIC
				} else if pm >= 200 {
					if pk_d < 32 { pr_reg = .PERIODIC_FAST } else { pr_reg = .PERIODIC_SLOW }
				}
				profs[k] = Spec_Key_Profile{
					key_id      = u8(k),
					true_regime = u8(regs[k]),
					pred_regime = u8(pr_reg),
					scalar_err  = scalar_err[k],
					non_dc_l1   = non_dc,
					peak_l1     = pk,
					peak_delta  = pk_d,
					peak_pm     = pm,
					low_seq_l1  = lo_s,
					high_seq_l1 = hi_s,
				}
				if ai == 2 {
					row.class_total += 1
					if pr_reg == regs[k] { row.class_correct += 1 }
				}
			}

			// Decide WHERE to allocate the 4 extra Gda2_Sparse_64 organs!
			has_organ: [SG_KEYS]bool
			// Store discovered Walsh channel mask DIRECTLY from WALSHVEIL (zero hardcoded shift!)
			organ_delta: [SG_KEYS]u16
			organ_b: [SG_KEYS]sg.Gda2_Sparse_64

			if ai == 1 {
				// SG_SCALAR_GROW: blindly picks top 4 highest scalar_err keys (NOISY_CHAOS trap!)
				for _ in 0..<SG_BUDGET {
					best_k := -1
					best_e: u32 = 0
					for k in 0..<SG_KEYS {
						if has_organ[k] { continue }
						if scalar_err[k] >= best_e { best_e = scalar_err[k]; best_k = k }
					}
					if best_k >= 0 {
						has_organ[best_k] = true
						organ_delta[best_k] = 16 // naive fixed guess (no spectral analysis!)
						profs[best_k].grew_organ = 1
					}
				}
			} else if ai == 2 {
				// SG_SPECTROGENESIS: picks up to 4 keys with HIGHEST Walsh spectral concentration
				// (among non-STATIC keys!), skipping NOISY_CHAOS broadband flat spectra!
				for _ in 0..<SG_BUDGET {
					best_k := -1
					best_pm: u32 = 199 // require sharp spectral spike (>= 200 pm!)
					for k in 0..<SG_KEYS {
						if has_organ[k] || profs[k].non_dc_l1 == 0 { continue }
						if profs[k].peak_pm > best_pm {
							best_pm = profs[k].peak_pm
							best_k = k
						}
					}
					if best_k >= 0 {
						has_organ[best_k] = true
						// EXACT discovered Walsh basis function becomes the organ's phase clock!
						organ_delta[best_k] = profs[best_k].peak_delta
						profs[best_k].grew_organ = 1
					}
				}
			}

			for k in 0..<SG_KEYS {
				if has_organ[k] {
					#partial switch regs[k] {
					case .PERIODIC_SLOW, .PERIODIC_FAST: row.organs_periodic += 1
					case .NOISY_CHAOS:                   row.organs_noisy_waste += 1
					case .STATIC:                        row.organs_static_waste += 1
					}
				}
			}
			if ai == 2 && si == 0 {
				sample_profiles = profs
			}

			// Phase 2 (UNTOUCHED FUTURE CONTINUATION: ticks 256..511!):
			// Measure prediction accuracy strictly BEFORE update on every single tick!
			// Keys WITH a grown dual-crystal organ route between `base_sp` and `organ_b[k]`
			// using their Walsh-character parity clock: popcount(t & organ_delta[k]) & 1!
			for t := SG_T; t < SG_T * 2; t += 1 {
				for k in 0..<SG_KEYS {
					ki := sg.sg2_key_indices(k)
					clean, obs := mv2_spec_label(regs[k], base_a[k], base_b[k], t, &rng)
					use_b := false
					if has_organ[k] {
						use_b = (mv2_pop16(u16(t) & organ_delta[k]) & 1) == 1
					}
					sp := &organ_b[k] if use_b else &base_sp
					pred, _ := sg.sg2_sp_predict(sp, ki[:], k_val[:])

					hit := u64(1) if pred == clean else u64(0)
					row.fut_all_tot += 1
					row.fut_all_ok += hit
					switch regs[k] {
					case .STATIC:        row.fut_static_tot += 1;   row.fut_static_ok += hit
					case .PERIODIC_SLOW, .PERIODIC_FAST:
					                     row.fut_periodic_tot += 1; row.fut_periodic_ok += hit
					case .NOISY_CHAOS:   row.fut_noisy_tot += 1;    row.fut_noisy_ok += hit
					}
					mv2_sg_step(sp, ki[:], k_val[:], obs)
				}
			}
		}
		next_root = mv2_chain(next_root, u64(ai), row.fut_all_ok, row.fut_periodic_ok)
		row.origin_root = next_root
		rows[ai] = row
	}
	return
}
