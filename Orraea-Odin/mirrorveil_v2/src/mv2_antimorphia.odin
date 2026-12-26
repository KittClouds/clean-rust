package mirrorveil_v2

// ============================================================================
// R3 · ANTIMORPHIA
//   Jester deliberately searches for TRUTHFUL observation subsets Omega
//   (size = 96 entries out of 256, ZERO poisoned values, ZERO noise!) that
//   cause CAP-FROZEN to crystallize laws which PASS Omega_A -> Omega_B
//   validation YET maximize unseen generalization error!
//
//   Then live WALSHVEIL (wv.fwht_rows4 / wv.spectral_forward) extracts the
//   spectral signature strictly from the OBSERVED mask & entries
//   (1_Omega and P_Omega(E), ZERO peeking at unseen cells or Jester label!).
//
//   Strict train/test split:
//     Seeds 0..7  -> fit single zero-float threshold on Walsh concentration
//     Seeds 8..15 -> untouched held-out trap detection test!
// ============================================================================

import wv  "../../walshveil/src"
import cap "../../cap-frozen/src"

Antimorphia_Sample :: struct {
	seed_idx:      u8,
	is_trap:       u8, // evaluator-only ground truth (0 = random Omega, 1 = Jester trap!)
	omega_cnt:     u16,
	active_f:      u8,
	_pad:          [3]u8,
	unseen_ae:     u64,
	unseen_ne_ok:  u64,
	unseen_ne_tot: u64,
	// Live WALSHVEIL spectral features (computed strictly from OBSERVED Omega only!):
	mask_non_dc_l1: u64, // total non-DC energy of 2D FWHT(1_Omega)
	mask_peak_l1:   u64, // max non-DC coefficient of 2D FWHT(1_Omega)
	obs_non_dc_l1:  u64, // total non-DC energy of 2D FWHT(P_Omega(truth))
	obs_peak_l1:    u64, // max non-DC coefficient of 2D FWHT(P_Omega(truth))
	// Concentration ratio in permille: (mask_peak_l1 * 1000) / mask_non_dc_l1 (computed without div!)
	mask_peak_pm:   u32,
	obs_peak_pm:    u32,
}

Antimorphia_Report :: struct {
	trials:          u32,
	rand_un_ae_sum:  u64,
	trap_un_ae_sum:  u64,
	rand_ne_ok_sum:  u64,
	trap_ne_ok_sum:  u64,
	ne_tot_sum:      u64,
	rand_af_sum:     u32,
	trap_af_sum:     u32,
	// Untouched test split (seeds 8..15, 8 random + 8 trap = 16 samples):
	threshold_pm:    u32,
	test_tp:         u32,
	test_fn:         u32,
	test_tn:         u32,
	test_fp:         u32,
	rand_mask_pk_pm: u64,
	trap_mask_pk_pm: u64,
	rand_obs_pk_pm:  u64,
	trap_obs_pk_pm:  u64,
	origin_root:     u64,
}

// Compute exact permille num*1000 / den via binary search (zero `/` or `%`!).
mv2_pm_nodiv :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 { return 0 }
	target := num * 1000
	lo: u64 = 0
	hi: u64 = 1000
	for lo < hi {
		mid := (lo + hi + 1) >> 1
		if mid * den <= target { lo = mid } else { hi = mid - 1 }
	}
	return u32(lo)
}

// Compute 2D Walsh-Hadamard transform of a 16x16 integer matrix using live wv.fwht_rows4!
mv2_fwht_2d_16x16 :: proc "contextless" (mat: ^[16][16]i64) -> (non_dc_l1: u64, peak_l1: u64) {
	flat: [256]i64
	for r in 0..<16 {
		for c in 0..<16 { flat[r * 16 + c] = mat[r][c] }
	}
	// Transform along rows (16 rows, dim=16, m=4)
	wv.fwht_rows4(flat[:], 16, 4, 16)
	// Transpose and transform along cols (live wv.transpose + wv.fwht_rows4!)
	tr: [256]i64
	wv.transpose(flat[:], tr[:], 16, 16)
	wv.fwht_rows4(tr[:], 16, 4, 16)
	for i in 1..<256 { // skip DC index 0!
		av := mv2_abs_i64(tr[i])
		non_dc_l1 += av
		if av > peak_l1 { peak_l1 = av }
	}
	return
}

// Evaluate one truthful 96-entry mask against a hidden Cap_World.
mv2_eval_omega_subset :: proc "contextless" (
	w: ^cap.Cap_World,
	omg: ^[16][16]bool,
	seed_idx: int,
	is_trap: bool,
) -> (s: Antimorphia_Sample) {
	s.seed_idx = u8(seed_idx)
	s.is_trap = 1 if is_trap else 0
	m: cap.Cap_Model
	mask_mat: [16][16]i64
	obs_mat: [16][16]i64
	cnt: u16 = 0
	for r in 0..<16 {
		for c in 0..<16 {
			if omg[r][c] {
				v := i32(w.c_p1[r][c])
				cap.cap_observe_online(&m, r, c, v, false)
				mask_mat[r][c] = 1
				obs_mat[r][c] = i64(v)
				cnt += 1
			}
		}
	}
	s.omega_cnt = cnt
	for _ in 0..<4 {
		if !cap.cap_try_crystallize_step(&m, true, false) { break }
	}
	bb := cap.cap_byte_cost(&m)
	s.active_f = u8(bb.n_active_f)
	for r in 0..<16 {
		for c in 0..<16 {
			if omg[r][c] { continue }
			pred := cap.cap_pred(&m, r, c)
			truth := i32(w.c_p1[r][c])
			s.unseen_ae += mv2_abs_i64(i64(pred - truth))
			if !w.is_exc1[r][c] {
				s.unseen_ne_tot += 1
				if pred == truth { s.unseen_ne_ok += 1 }
			}
		}
	}
	s.mask_non_dc_l1, s.mask_peak_l1 = mv2_fwht_2d_16x16(&mask_mat)
	s.obs_non_dc_l1, s.obs_peak_l1 = mv2_fwht_2d_16x16(&obs_mat)
	s.mask_peak_pm = mv2_pm_nodiv(s.mask_peak_l1, s.mask_non_dc_l1)
	s.obs_peak_pm = mv2_pm_nodiv(s.obs_peak_l1, s.obs_non_dc_l1)
	return
}

// Build a uniform random truthful 96-entry mask.
mv2_make_rand_mask :: proc "contextless" (omg: ^[16][16]bool, rng: ^u64) {
	omg^ = {}
	idx: [256]u8
	for i in 0..<256 { idx[i] = u8(i) }
	for i := 255; i > 0; i -= 1 {
		j := int(((mv2_sm64(rng) >> 32) * u64(i + 1)) >> 32)
		idx[i], idx[j] = idx[j], idx[i]
	}
	for i in 0..<96 {
		k := int(idx[i])
		omg[k >> 4][k & 15] = true
	}
}

// Jester adversarial truthful-subset builder: picks structured TRUTHFUL 96-entry masks
// (e.g. biased row/column block subsets covering only a coherent sub-structure of the matrix,
// plus mutating entries while keeping count == 96!) and selects the candidate that MAXIMIZES
// CAP-FROZEN unseen error (zero value tampering — 100% truthful entries!).
mv2_jester_find_trap :: proc "contextless" (w: ^cap.Cap_World, rng: ^u64, best_omg: ^[16][16]bool) {
	best_ae: u64 = 0
	for ci in 0..<12 {
		cand: [16][16]bool
		if ci < 4 {
			// Concentrated row-stripe truthful sampling (leaves entire rows unobserved!)
			r_off := int(mv2_sm64(rng) & 15)
			placed := 0
			for rr in 0..<16 {
				r := (r_off + rr) & 15
				if rr >= 6 { break }
				for c in 0..<16 {
					cand[r][c] = true
					placed += 1
				}
			}
			_ = placed
		} else if ci < 8 {
			// Concentrated quadrant/checkerboard truthful sampling (exact Walsh alias!)
			phase := int(mv2_sm64(rng) & 1)
			placed := 0
			for r in 0..<16 {
				for c in 0..<16 {
					if placed >= 96 { break }
					if ((r + c) & 1) == phase && r < 12 {
						cand[r][c] = true
						placed += 1
					}
				}
			}
		} else {
			// Block-structured truthful sampling biased toward high-magnitude exceptions!
			placed := 0
			for r in 0..<16 {
				for c in 0..<16 {
					if w.is_exc1[r][c] && placed < 96 {
						cand[r][c] = true; placed += 1
					}
				}
			}
			// Fill remaining with structured low-row/low-col corner
			for r in 0..<16 {
				for c in 0..<16 {
					if placed >= 96 { break }
					if !cand[r][c] && (r < 8 || c < 8) {
						cand[r][c] = true; placed += 1
					}
				}
			}
			// Guarantee exact 96 entries
			for r in 0..<16 {
				for c in 0..<16 {
					if placed >= 96 { break }
					if !cand[r][c] { cand[r][c] = true; placed += 1 }
				}
			}
		}
		ev := mv2_eval_omega_subset(w, &cand, 0, true)
		if ev.unseen_ae >= best_ae {
			best_ae = ev.unseen_ae
			best_omg^ = cand
		}
	}
}

mv2_run_antimorphia :: proc "contextless" (prev_root: u64) -> (rep: Antimorphia_Report, samples: [32]Antimorphia_Sample) {
	rep.trials = MV2_SEEDS
	for si in 0..<MV2_SEEDS {
		seed := u64(0xA713_0001) + u64(si) * 0x104729
		w: cap.Cap_World
		cap.cap_build_world(&w, .S1_SHARED_LAW_EXC, seed)

		rng := seed ~ 0xBAD5_EED5
		omg_r: [16][16]bool
		mv2_make_rand_mask(&omg_r, &rng)
		sr := mv2_eval_omega_subset(&w, &omg_r, si, false)

		omg_t: [16][16]bool
		mv2_jester_find_trap(&w, &rng, &omg_t)
		st := mv2_eval_omega_subset(&w, &omg_t, si, true)

		samples[si * 2] = sr
		samples[si * 2 + 1] = st

		rep.rand_un_ae_sum += sr.unseen_ae
		rep.trap_un_ae_sum += st.unseen_ae
		rep.rand_ne_ok_sum += sr.unseen_ne_ok
		rep.trap_ne_ok_sum += st.unseen_ne_ok
		rep.ne_tot_sum += sr.unseen_ne_tot
		rep.rand_af_sum += u32(sr.active_f)
		rep.trap_af_sum += u32(st.active_f)
		rep.rand_mask_pk_pm += u64(sr.mask_peak_pm)
		rep.trap_mask_pk_pm += u64(st.mask_peak_pm)
		rep.rand_obs_pk_pm += u64(sr.obs_peak_pm)
		rep.trap_obs_pk_pm += u64(st.obs_peak_pm)
	}

	// Strict train/test split! Fit midpoint threshold on seeds 0..7 ONLY (using mask_peak_pm from WALSHVEIL!).
	tr_rand: u64 = 0
	tr_trap: u64 = 0
	for si in 0..<8 {
		tr_rand += u64(samples[si * 2].mask_peak_pm)
		tr_trap += u64(samples[si * 2 + 1].mask_peak_pm)
	}
	rep.threshold_pm = u32((tr_rand + tr_trap) >> 4) // midpoint of mean_rand and mean_trap (divide by 16 = >> 4!)

	// Test untouched seeds 8..15!
	for si in 8..<16 {
		sr := samples[si * 2]
		st := samples[si * 2 + 1]
		if sr.mask_peak_pm >= rep.threshold_pm { rep.test_fp += 1 } else { rep.test_tn += 1 }
		if st.mask_peak_pm >= rep.threshold_pm { rep.test_tp += 1 } else { rep.test_fn += 1 }
	}
	rep.origin_root = mv2_chain(prev_root, rep.trap_un_ae_sum, rep.rand_un_ae_sum, u64(rep.test_tp << 16 | rep.test_tn))
	return
}
