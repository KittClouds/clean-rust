package mirrorveil_v2

// ============================================================================
// PANTHEON · MIRRORVEIL-A002 (The Five Abyssal Reactions)
// LIVE read-only coupling of untouched frozen donors:
//   - walshveil/src            : wv.holo_frame, wv.holo_unpack, wv.spectral_forward, wv.fwht_column
//   - cap-frozen/src           : Cap_Model, Cap_World, cap_observe_online, cap_try_crystallize_step
//   - prismatic/src            : pr.Observer, pr.observer_init, pr.observe, pr.par
//   - palindromia/src          : pal.Planes, pal.Rule_Mode, pal.evolve_planes, pal.reverse_planes
//   - janus/src                : jn.J_Organ, jn.J_Mitm_Table, jn.j_fwd, jn.j_rev, jn.j_digest64
//   - synaptogenesis-frozen/src: sg.Gda2_Sparse_64, sg.sg2_gda2_sparse_step_q20, sg.sg2_sp_predict
//   - credit/src               : crd.crd_clamp
//
// Zero floats, zero gradients, zero `do`, zero `/` or `%` inside src/*.odin.
// Zero edits to any frozen or donor package.
// ============================================================================

import wv  "../../walshveil/src"
import cap "../../cap-frozen/src"
import pr  "../../prismatic/src"

MV2_SEEDS :: 16

Mv2_Receipt_64 :: struct #align(64) {
	magic_ver:   u32,
	reaction_id: u8,
	arm_id:      u8,
	world_id:    u8,
	flags:       u8,
	trials:      u32,
	ok_cnt:      u32,
	refuse_cnt:  u32,
	births_sum:  u32,
	mae_x1000:   u64,
	bytes_x10:   u64,
	origin_root: u64,
	metric_a:    u64,
	metric_b:    u64,
}
#assert(size_of(Mv2_Receipt_64) == 64 && align_of(Mv2_Receipt_64) == 64)

mv2_sm64 :: #force_inline proc "contextless" (state: ^u64) -> u64 {
	state^ += 0x9E37_79B9_7F4A_7C15
	z := state^
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

mv2_chain :: #force_inline proc "contextless" (prev, a, b, c: u64) -> u64 {
	h := prev ~ 0xCBF2_9CE4_8422_2325
	h = (h ~ a) * 0x1000_0000_1B3
	h = (h ~ b) * 0x1000_0000_1B3
	h = (h ~ c) * 0x1000_0000_1B3
	h = (h ~ (h >> 33)) * 0xFF51_AFD7_ED55_8CCD
	h = (h ~ (h >> 33)) * 0xC4CE_B9FE_1A85_EC53
	return h ~ (h >> 33)
}

mv2_abs_i64 :: #force_inline proc "contextless" (x: i64) -> u64 {
	return u64(-x) if x < 0 else u64(x)
}

// Shuffle 0..63 without hardware `/` or `%` (upper-32 mul-shift).
mv2_shuffle64 :: proc "contextless" (perm: ^[64]int, rng: ^u64) {
	for i in 0..<64 { perm[i] = i }
	for i := 63; i > 0; i -= 1 {
		j := int(((mv2_sm64(rng) >> 32) * u64(i + 1)) >> 32)
		perm[i], perm[j] = perm[j], perm[i]
	}
}

// Exact invertible integer 4-element block transforms (zero floats, zero div/mod!).
// Every transform preserves exact integer invertibility on 4-tuples of Cap_World rows
// so representations can be transformed IN and OUT cleanly without loss!
Mv2_Basis :: enum u8 {
	IDENTITY  = 0, // x -> x
	WALSH4    = 1, // x -> H4 * x  (exact inverse: H4 * y, scaled by 4! Exact dyadic!)
	DIFF4     = 2, // d[0]=x[0], d[j]=x[j]-x[j-1]  (exact inverse: prefix sum!)
	SWAP_PAIR = 3, // (x0,x1,x2,x3) -> (x2,x3,x0,x1) (exact involution!)
	SIGN_ALT  = 4, // (x0,x1,x2,x3) -> (x0,-x1,x2,-x3) (exact involution!)
	COUNT     = 5,
}

MV2_BASIS_NAMES := [5]string{"IDENTITY", "WALSH4", "DIFF4", "SWAP_PAIR", "SIGN_ALT"}

// Forward transform of a 4-tuple using live walshveil where applicable.
mv2_block_fwd :: proc "contextless" (b: Mv2_Basis, x: [4]i32) -> (y: [4]i32) {
	switch b {
	case .IDENTITY, .COUNT:
		return x
	case .WALSH4:
		buf := [4]i64{i64(x[0]), i64(x[1]), i64(x[2]), i64(x[3])}
		wv.fwht_column(buf[:])
		for j in 0..<4 { y[j] = i32(buf[j]) }
		return
	case .DIFF4:
		y[0] = x[0]
		y[1] = x[1] - x[0]
		y[2] = x[2] - x[1]
		y[3] = x[3] - x[2]
		return
	case .SWAP_PAIR:
		return {x[2], x[3], x[0], x[1]}
	case .SIGN_ALT:
		return {x[0], -x[1], x[2], -x[3]}
	}
	return x
}

// Exact inverse transform of a 4-tuple (note: WALSH4 divides by 4 via exact right shift >> 2 when divisible!).
// Returns ok=false if WALSH4 output isn't exact integer multiple of 4 (honest rounding witness!).
mv2_block_inv :: proc "contextless" (b: Mv2_Basis, y: [4]i32) -> (x: [4]i32, exact: bool) {
	switch b {
	case .IDENTITY, .COUNT:
		return y, true
	case .WALSH4:
		buf := [4]i64{i64(y[0]), i64(y[1]), i64(y[2]), i64(y[3])}
		wv.fwht_column(buf[:])
		exact = true
		for j in 0..<4 {
			if (buf[j] & 3) != 0 { exact = false }
			x[j] = i32(buf[j] >> 2)
		}
		return
	case .DIFF4:
		x[0] = y[0]
		x[1] = x[0] + y[1]
		x[2] = x[1] + y[2]
		x[3] = x[2] + y[3]
		return x, true
	case .SWAP_PAIR:
		return {y[2], y[3], y[0], y[1]}, true
	case .SIGN_ALT:
		return {y[0], -y[1], y[2], -y[3]}, true
	}
	return y, true
}

// Apply inverse basis to predicted 4-tuple (rounding half-away-from-zero for WALSH4 >> 2 only when predicting).
mv2_block_inv_round :: proc "contextless" (b: Mv2_Basis, y: [4]i32) -> (x: [4]i32) {
	if b != .WALSH4 {
		v, _ := mv2_block_inv(b, y)
		return v
	}
	buf := [4]i64{i64(y[0]), i64(y[1]), i64(y[2]), i64(y[3])}
	wv.fwht_column(buf[:])
	for j in 0..<4 {
		t := buf[j]
		if t >= 0 {
			x[j] = i32((t + 2) >> 2)
		} else {
			x[j] = -i32(((-t) + 2) >> 2)
		}
	}
	return
}

// Fit a fresh CAP-FROZEN model to observed 4-entry groups under candidate transform `b`.
// Returns packed_payload bytes, split-Omega_B L1 drop, active factor count, and the model itself.
mv2_fit_cap_under_basis :: proc "contextless" (
	raw_groups: [][4]i32,
	group_ids: []int,
	b: Mv2_Basis,
	allow_crystallize: bool,
) -> (m: cap.Cap_Model, bcost: cap.Cap_Bytes, val_l1_err: u64, train_omega_ok: bool) {
	n := len(raw_groups)
	for i in 0..<n {
		gid := group_ids[i]
		r := gid >> 2
		cbase := (gid & 3) << 2
		tr := mv2_block_fwd(b, raw_groups[i])
		for j in 0..<4 {
			cap.cap_observe_online(&m, r, cbase + j, tr[j], false)
		}
	}
	if allow_crystallize {
		for _ in 0..<4 {
			if !cap.cap_try_crystallize_step(&m, true, false) { break }
		}
	}
	bcost = cap.cap_byte_cost(&m)
	train_omega_ok = (bcost.n_omega >= 96)
	// Evaluate internal residual L1 strictly on observed Omega_B (for model selection without test leakage!).
	for i in 0..<n {
		gid := group_ids[i]
		r := gid >> 2
		cbase := (gid & 3) << 2
		tr := mv2_block_fwd(b, raw_groups[i])
		for j in 0..<4 {
			c := cbase + j
			if cap.cap_split_half(r, c) != 1 { continue }
			val_l1_err += mv2_abs_i64(i64(tr[j] - cap.cap_pred(&m, r, c)))
		}
	}
	return
}

// Measure **raw-space** prediction error on strictly unprobed groups (never seen by learner!).
// Notice: for WALSH4 we invert the predicted 4-tuple back to raw space via exact integer inverse!
mv2_eval_unseen_raw :: proc "contextless" (
	w: ^cap.Cap_World,
	m: ^cap.Cap_Model,
	b: Mv2_Basis,
	seen_mask: u64,
) -> (all_ok: u64, all_tot: u64, ne_ok: u64, ne_tot: u64, all_ae: u64, ne_ae: u64) {
	for gid in 0..<64 {
		if (seen_mask & (u64(1) << uint(gid))) != 0 { continue }
		r := gid >> 2
		cbase := (gid & 3) << 2
		p_b: [4]i32
		for j in 0..<4 { p_b[j] = cap.cap_pred(m, r, cbase + j) }
		p_raw := mv2_block_inv_round(b, p_b)
		for j in 0..<4 {
			c := cbase + j
			truth := i32(w.c_p1[r][c])
			ae := mv2_abs_i64(i64(p_raw[j] - truth))
			all_tot += 1
			all_ae += ae
			if p_raw[j] == truth { all_ok += 1 }
			if !w.is_exc1[r][c] {
				ne_tot += 1
				ne_ae += ae
				if p_raw[j] == truth { ne_ok += 1 }
			}
		}
	}
	return
}

// Score a candidate basis strictly using observed data via 4-fold block leave-one-out / split-Omega
// generalization in COMMON (raw) space!
// Zero peeking at unseen matrix entries! Wait: how can we tell WALSH4 apart from IDENTITY on the
// *same* observed groups without test leakage?
//   Hold out `25%` of the *observed* groups as an internal validation fold (`val_mask`), fit CAP-FROZEN
//   on the remaining `75%`? Wait: 75% of 32 groups = 24 groups = 96 entries, RIGHT AT CAP's >= 96 floor!
//   Even better: use a deterministic 8-group-out check? Or 128 entries: 24 groups = 96 entries fit
//   CAP-FROZEN EXACTLY, leaving 8 entire observed groups (32 entries!) as **strictly held-out
//   internal cross-validation groups** in COMMON RAW SPACE!!
//   ZERO oracle, ZERO test leakage, works even when representations have DIFFERENT raw byte scales!
mv2_basis_cv_raw_score :: proc "contextless" (
	raw_groups: [][4]i32,
	group_ids: []int,
	b: Mv2_Basis,
) -> (cv_ae: u64, cv_exact: u64, cv_tot: u64, active_f: u32, packed_b: u32) {
	n := len(raw_groups)
	if n < 28 {
		// Too few groups to split into >=96-entry train + val fold honestly!
		return 0, 0, 0, 0, 0
	}
	// Deterministic 4-fold? Wait: 32 -> 24 train (96 entries!) + 8 val (32 entries!).
	// Run 2 complementary folds (fold0: drop i%4==0; fold1: drop i%4==2) so every group is validated fairly!
	// Zero `/` or `%` via `i & 3`!
	tr_g: [48][4]i32
	tr_id: [48]int
	for fold in 0..<2 {
		drop_rem := 0 if fold == 0 else 2
		tc := 0
		for i in 0..<n {
			if (i & 3) == drop_rem { continue }
			if tc < len(tr_g) {
				tr_g[tc] = raw_groups[i]
				tr_id[tc] = group_ids[i]
				tc += 1
			}
		}
		m, bb, _, _ := mv2_fit_cap_under_basis(tr_g[:tc], tr_id[:tc], b, true)
		active_f += bb.n_active_f
		packed_b += bb.packed_payload
		for i in 0..<n {
			if (i & 3) != drop_rem { continue }
			gid := group_ids[i]
			r := gid >> 2
			cbase := (gid & 3) << 2
			p_b: [4]i32
			for j in 0..<4 { p_b[j] = cap.cap_pred(&m, r, cbase + j) }
			p_raw := mv2_block_inv_round(b, p_b)
			for j in 0..<4 {
				cv_tot += 1
				ae := mv2_abs_i64(i64(p_raw[j] - raw_groups[i][j]))
				cv_ae += ae
				if p_raw[j] == raw_groups[i][j] { cv_exact += 1 }
			}
		}
	}
	active_f >>= 1
	packed_b >>= 1
	return
}

// Helper: verify exact live PRISMATIC admission check without warnings.
mv2_prism_check_clean :: proc "contextless" (obs: ^pr.Observer, mask: u64, par: u8) -> bool {
	adm, _ := pr.observe(obs, pr.Obs{mask = mask, parity = par, domain = 16})
	return adm != .CONTRADICTION
}
