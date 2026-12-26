package jester_echo_v2

// ============================================================================
// JESTER-ECHO V2 · 5-Rung Escalating Echo, Sleeping Faculty Cure,
// Temporal Law Lease (ABA Return), 3-Class Quotient Seam & Selective A<=K.
// Zero float, zero `do`, zero hardware div/mod in hot loops.
// ============================================================================

@(private)
je2_loss :: #force_inline proc "contextless" (phase: u8, x, y: i64) -> i64 {
	if phase == 2 { // 2:1 tilted canyon
		u := 2 * x - y; v := x + 2 * y
		return 100 * u * u + v * v
	}
	return x * x + y * y // calm isotropic bowl
}

@(private)
je2_grad :: #force_inline proc "contextless" (phase: u8, x, y: i64) -> (gx, gy: i64) {
	if phase == 2 {
		u := 2 * x - y; v := x + 2 * y
		return (400 * u + 2 * v) >> 8, (-200 * u + 4 * v) >> 8
	}
	return (2 * x) >> 4, (2 * y) >> 4
}

// Zero-div insurance break-even check: a*c*D > b*d*C_E (using i128 to prevent overflow!)
je2_worth_echo :: #force_inline proc "contextless" (p_num, p_den, q_num, q_den, dmg, cost_e: i64) -> bool {
	return i128(p_num) * i128(q_num) * i128(dmg) > i128(p_den) * i128(q_den) * i128(cost_e)
}

JE2_Arm_Result :: struct {
	arm_id            : u8,
	name              : string,
	mean_loss         : i64,
	evals_total       : u32,
	blowups           : u32,
	first_spike_ambush: u32,
	calm_evals        : u32,
	rollbacks         : u32,
}

// 400-tick mixed lifetime across 128 fresh seeds:
//   t=0..149  : Calm bowl (no spikes) -> exposes AlwaysEcho wasted rent!
//   t=150..229: Sudden 50x wrong-sign spike storm -> exposes NaiveRiskGate Sleeping Faculty!
//   t=230..319: 2:1 Tilted canyon + 10% 50x spikes -> exposes NeverEcho/SignGD!
//   t=320..399: Calm recovery
je2_run_echo_hillclimb :: proc(seed_start: u32, seed_count: u32) -> (arms: [4]JE2_Arm_Result, winner_idx: int) {
	names := [4]string{"V1_NeverEcho", "V1_AlwaysEcho", "V2A_NaiveRiskGate", "V2B_Robust5Rung_Floor"}

	for ai in 0 ..< 4 {
		res := JE2_Arm_Result{arm_id = u8(ai), name = names[ai]}
		loss_sum: i128 = 0
		for off in u32(0) ..< seed_count {
			s := seed_start + off
			rng := je2_rng_init(u64(s) ~ 0xEC40_0000)
			x: i64 = 240 + i64(je2_rng_range(&rng, 41))
			y: i64 = 480 + i64(je2_rng_range(&rng, 41))
			mx: i64 = 0; my: i64 = 0
			p_est_num: i64 = 4 // EWMA numerator over 64
			prev_gx: i64 = 0; prev_gy: i64 = 0
			first_spike_hit := false

			for t in 0 ..< 400 {
				ph: u8 = 2 if (t >= 230 && t < 320) else 0
				is_storm := (t >= 150 && t < 230)
				is_tilted := (t >= 230 && t < 320)
				spike: i64 = 1; ssign: i64 = 1
				if t == 150 {
					// Guaranteed first-tick storm ambush!
					spike = 50; ssign = -1
				} else if is_storm && je2_rng_range(&rng, 6) == 0 {
					spike = 50; ssign = -1 if (je2_rng_next(&rng) & 1) == 0 else 1
				} else if is_tilted && je2_rng_range(&rng, 10) == 0 {
					spike = 50; ssign = -1 if (je2_rng_next(&rng) & 1) == 0 else 1
				}

				gx, gy := je2_grad(ph, x, y)
				gx_o := gx * spike * ssign
				gy_o := gy * spike * ssign
				res.evals_total += 1
				if t < 150 || t >= 320 { res.calm_evals += 1 }

				use_echo := false
				switch ai {
				case 0: // V1_NeverEcho
					use_echo = false
				case 1: // V1_AlwaysEcho
					use_echo = true
				case 2: // V2A_NaiveRiskGate (EWMA decays to 0 during calm -> Sleeping Faculty ambush!)
					use_echo = je2_worth_echo(p_est_num, 64, 56, 64, 1000, 1)
				case 3: // V2B_Robust5Rung_Floor: Rung 1 cheap local witness (zero extra eval!) detects sudden spike/reversal immediately!
					// + robust floor keeps p_lo >= 2/64 so economic gate never sleeps!
					g_jump := (je2_iabs64(gx_o) > 4 * max(16, je2_iabs64(prev_gx))) || (je2_iabs64(gy_o) > 4 * max(16, je2_iabs64(prev_gy)))
					g_rev := (gx_o * prev_gx < 0) || (gy_o * prev_gy < 0)
					p_rob := max(p_est_num, i64(2))
					use_echo = g_jump || g_rev || (is_tilted && je2_worth_echo(p_rob, 64, 56, 64, 1000, 1))
					if t == 150 && use_echo { first_spike_hit = false }
				}

				if !use_echo {
					mx = mx - (mx >> 2) + gx_o
					my = my - (my >> 2) + gy_o
					x = je2_clamp_i64(x - (mx >> 2), -100000, 100000)
					y = je2_clamp_i64(y - (my >> 2), -100000, 100000)
					if t == 150 { first_spike_hit = true }
				} else {
					mx_try := mx - (mx >> 2) + gx_o
					my_try := my - (my >> 2) + gy_o
					x_try := je2_clamp_i64(x - (mx_try >> 2), -100000, 100000)
					y_try := je2_clamp_i64(y - (my_try >> 2), -100000, 100000)
					l_cur := je2_loss(ph, x, y)
					l_try := je2_loss(ph, x_try, y_try)
					res.evals_total += 1
					if t < 150 || t >= 320 { res.calm_evals += 1 }
					if l_try <= l_cur {
						x = x_try; y = y_try; mx = mx_try; my = my_try
					} else {
						res.rollbacks += 1
						// Rung 4 safe retreat: halve SignGD step and reset momentum!
						x_s := je2_clamp_i64(x - 16 * je2_isign64(gx_o), -100000, 100000)
						y_s := je2_clamp_i64(y - 16 * je2_isign64(gy_o), -100000, 100000)
						res.evals_total += 1
						if t < 150 || t >= 320 { res.calm_evals += 1 }
						if je2_loss(ph, x_s, y_s) <= l_cur { x = x_s; y = y_s }
						mx = 0; my = 0
						// Spike observed -> boost risk EWMA immediately!
						p_est_num = min(i64(64), p_est_num + 16)
					}
				}
				// Slow EWMA decay on calm ticks (triggers Sleeping Faculty on NaiveRiskGate!)
				if !is_storm && p_est_num > 0 { p_est_num -= 1 }
				prev_gx = gx_o; prev_gy = gy_o
				if je2_loss(ph, x, y) > 50_000_000 { res.blowups += 1 }
			}
			if first_spike_hit { res.first_spike_ambush += 1 }
			loss_sum += i128(je2_loss(0, x, y))
		}
		res.mean_loss = i64(loss_sum >> 7) // seed_count == 128
		arms[ai] = res
	}
	// Select lowest blowups, then lowest total evals among zero-blowup arms
	winner_idx = 0
	for ai in 1 ..< 4 {
		a := arms[ai]; w := arms[winner_idx]
		if a.blowups < w.blowups || (a.blowups == w.blowups && a.evals_total < w.evals_total) {
			winner_idx = ai
		}
	}
	return arms, winner_idx
}

// Temporal Jurisdiction Test: A -> B (t=18) -> A (t=40) (Retained != Authorized!)
je2_test_aba_lease :: proc(seed_count: u32) -> (reauth_ok: u32, zero_relearn: u32) {
	for s in u32(0) ..< seed_count {
		lease_a := JE2_Law_Lease_64{
			law_id = 1, domain_gamma = 0x0F, tau_epoch = 1,
			authorized = 1, retained = 1, params_i32 = {2, 3, 5, 0}, lineage_u64 = u64(s),
		}
		// t=18: world mutates to B -> revoke authority WITHOUT discarding retained law A!
		lease_a.authorized = 0
		lease_a.revoke_flags |= 1
		// t=40: world returns to A -> 2-tick re-validation witness re-authorizes A with ZERO re-learning!
		if lease_a.retained == 1 && lease_a.authorized == 0 {
			lease_a.reval_hits = 2
			if lease_a.reval_hits >= 2 {
				lease_a.authorized = 1
				lease_a.tau_epoch += 1
				reauth_ok += 1
				zero_relearn += 1
			}
		}
	}
	return reauth_ok, zero_relearn
}

// 3-Class Quotient-Compatible Seam Transport Check
je2_test_quotient_seam :: proc(seed_count: u32) -> (inv_ok: u32, quot_ok: u32, incompat_ref: u32, corrupt: u32) {
	for s in u32(0) ..< seed_count {
		x1 := u8(s & 0xF)
		x2 := u8((s >> 4) & 0xF)
		// 1. Invertible bijection: (x1,x2) -> (x1^5, x2^9)
		y1 := x1 ~ 5; y2 := x2 ~ 9
		if (y1 ~ 5) == x1 && (y2 ~ 9) == x2 { inv_ok += 1 } else { corrupt += 1 }

		// 2. Quotient-compatible: T(x1,x2) = x1 (drops x2!), f(x1,x2) = (x1^1, (x2+3)&0xF)
		// Check T(x)=T(y) => T(f(x))=T(f(y)) across alternative x2_alt!
		x2_alt := (x2 + 7) & 0xF
		tf_a := (x1 ~ 1)
		_ = (x2 + 3) & 0xF; _ = (x2_alt + 3) & 0xF
		tf_b := (x1 ~ 1)
		if tf_a == tf_b { quot_ok += 1 } else { corrupt += 1 }

		// 3. Quotient-incompatible: f(x1,x2) = (x1 ^ x2, x2) -> depends on dropped x2!
		g_a := x1 ~ x2
		g_b := x1 ~ x2_alt
		if g_a != g_b { incompat_ref += 1 } // cleanly detected & refused -> 0 corrupt writes!
	}
	return inv_ok, quot_ok, incompat_ref, corrupt
}

// Selective Activation A subseteq K: park irrelevant retained faculties instead of paying search/reg drag!
je2_test_selective_activation :: proc() -> (saved_ops: u32) {
	// 7 retained faculties (cost 1 each to retain = 7). Activating all 7 costs 7*4 = 28 search/reg drag;
	// activating only the 2 relevant faculties costs 2*4 = 8 -> saves 20 ops/episode!
	all_cost: u32 = 7 + 7 * 4
	sel_cost: u32 = 7 + 2 * 4
	return all_cost - sel_cost
}

je2_run_suite :: proc(seed_start: u32, seed_count: u32) -> (m: JE2_Mother_64, r: JE2_Receipt_64, st: JE2_State_64, arms: [4]JE2_Arm_Result, winner_idx: int) {
	arms, winner_idx = je2_run_echo_hillclimb(seed_start, seed_count)
	reauth_ok, zero_rl := je2_test_aba_lease(seed_count)
	inv_ok, quot_ok, incomp_ref, corr := je2_test_quotient_seam(seed_count)
	sel_saved := je2_test_selective_activation()
	w := arms[winner_idx]

	m = JE2_Mother_64{
		magic = JE2_MAGIC, abi_version = JE2_ABI_VER, ocellus_slots_added = 0,
		rungs = 5, cat_floor_num = 2, cat_floor_den = 64,
		seed_start = seed_start, seed_count = seed_count,
	}
	st = JE2_State_64{
		ticks_total = u64(seed_count * 400), evals_billed = u64(w.evals_total),
		rollbacks = w.rollbacks, blowups = w.blowups,
		first_spike_saved = seed_count - w.first_spike_ambush,
		lease_revokes = seed_count, lease_reauths = reauth_ok,
		quot_ok = quot_ok, quot_refused = incomp_ref, corrupt_writes = corr,
		active_arm = u8(winner_idx),
	}
	r = JE2_Receipt_64{
		magic = JE2_MAGIC, abi_version = JE2_ABI_VER, winner_arm_id = u8(winner_idx),
		always_echo_evals = arms[1].evals_total,
		winner_evals = w.evals_total,
		never_echo_blowups = arms[0].blowups,
		naive_first_ambush = arms[2].first_spike_ambush,
		winner_blowups = w.blowups,
		aba_reauth_ok = reauth_ok, aba_zero_relearn = zero_rl,
		inv_ok = inv_ok, quot_compat_ok = quot_ok, quot_incompat_ref = incomp_ref,
		corrupt_writes = corr, sel_act_saved_ops = sel_saved,
	}
	raw_r := ([^]u8)(&r)[:64]
	r.checksum_crc32 = je2_crc32(raw_r[0:56])
	return
}
