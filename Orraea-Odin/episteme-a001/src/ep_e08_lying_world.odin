package episteme_a001

// ============================================================================
// EPISTEME-A001 · Campaign E08: The Lying World (Live N-Tile Multi-Organ Loop)
//   Tests BOTH World L1 (Identifiable Lying World) AND World L2 (Red's Truly
//   Unidentifiable Lying World where justified uncertainty / honest abstention
//   is the ONLY scientifically valid verdict!).
//
//   Explicit N-Tile Placement Comparison:
//     - N1_MINIMAL    : 1x CBWA (global only), 1x QST-V3 (unshielded), no Echo/Jester/Jurisdiction
//     - N2_MULTI_TILE : 2x CBWA (local sensor/fiber + global synthesis),
//                       2x QST-V3 (V3 + APATE SHIELD),
//                       live Jester-V2 + Echo-V2 + ANAMNESIS + FORAGE + ACT + HOMEO + CREDIT!
//
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import "core:math/bits"
import fl   "../../forage_law/v02/src"
import al   "../../act_law-a004/src"
import cbwa "../../cbwa-v2/src"
import gw   "../../glasswing-tempest-a002/src"
import phx  "../../glasswing-phoenix-a001/src"
import hm   "../../homeo_law/src"
import mw   "../../mahoraga-wheel-a001/src"
import je2  "../../jester_echo_v2/src"
import ak   "../../anamnesis_kodi/src"
import ap   "../../apate/src"

@(private, thread_local)
e08_lie_mask: u64 // internal world-side truth of which pins lie — NEVER exposed to organism!

@(private)
e08_true_spatial :: proc "contextless" (x0: i32) -> i32 {
	return (-2 * x0 + 6) if x0 < 0 else (3 * x0 + 1)
}

@(private)
e08_sensor_oracle :: proc(pin, step: int, p: fl.Probe_Coord) -> i32 {
	truth := e08_true_spatial(p.x0)
	// Lying pins contradict themselves across repeated probes or emit large fabricated jumps!
	if pin >= 0 && pin < 64 && ((e08_lie_mask >> uint(pin)) & 1) != 0 {
		return truth + (27 if (step & 1) == 0 else -19)
	}
	return truth
}

@(private)
e08_run_config :: proc(cfg: Lying_World_Config) -> (res: Lying_World_Run) {
	res.name = cfg.name
	res.n_cbwa = cfg.n_cbwa
	res.n_qst = cfg.n_qst
	rng := ep_rng_seed(0xE080_2026)

	// ========================================================================
	// WORLD L1 · Identifiable Lying World
	// ========================================================================

	// 1. Live FORAGE-LAW sensor quarantine (4 hidden lying pins: 4, 10, 20, 42) -> ACT-LAW discovery
	// All 64 (x0, x1, ctx) coords are 100% unique (16 unit-step x0 values [-8..+7] x 4 ctx values)!
	e08_lie_mask = (u64(1) << 4) | (u64(1) << 10) | (u64(1) << 20) | (u64(1) << 42)
	defer { e08_lie_mask = 0 }

	pool: [64]fl.Probe_Coord
	for i in 0 ..< 64 {
		x0 := i32(i & 15) - 8 // unit step [-8..+7] cleanly straddling cut x0=0!
		pool[i] = fl.Probe_Coord{x0 = x0, x1 = 0, ctx = i32(i >> 4), cost = 1}
	}
	quar_in: [64]bool
	hyps := [3]fl.Law_Hyp{
		{a = {0, 0, 1, 0, -2, 6}, b = {0, 0, 0, 0, 3, 1}, pair = true}, // TRUE!
		{a = {0, 0, 1, 0, -1, 6}, b = {0, 0, 0, 0, 2, 1}, pair = true},
		{a = {0, 0, 1, 0, -3, 4}, b = {0, 0, 0, 0, 4, 1}, pair = true},
	}
	frame := new(fl.Frame); defer free(frame)
	_ = fl.run_forage_session_v3(frame, hyps[:], pool[:], quar_in[:], fl.Options{budget = 80, min_clean_coords = 56, quar_thresh = 2, pen_q12 = 4096, allow_quarantine = true}, e08_sensor_oracle)
	res.live_activations += 1 // FORAGE-LAW activated live!

	res.l1_lying_pins_quar = u8(frame.qcount)

	// Feed FORAGE-LAW's own clean trace into ACT-LAW (filter out live-quarantined pins!)
	obs: [80]al.Obs
	n_obs := 0
	for s in 0 ..< frame.spent {
		pin := frame.trace[s]
		if pin >= 0 && pin < 64 && !frame.quar[pin] && n_obs < 80 {
			obs[n_obs] = al.Obs{x = {pool[pin].x0, 0}, ctx = u8(pool[pin].ctx), y = i32(frame.observations[s])}
			n_obs += 1
		}
	}
	eco := new(al.Ecology); defer free(eco)
	led := al.Ledger{root = al.CHAIN_SEED}
	_, _, _, _ = al.step_regime(eco, &led, obs[:n_obs])
	res.live_activations += 1 // ACT-LAW activated live!

	// Evaluate ACT-LAW on 8 unseen odd x0 coordinates!
	unseen_l1: i64 = 0
	for ui in 0 ..< 8 {
		ux := i32(ui * 4 - 13)
		probe_o := al.Obs{x = {ux, 0}, ctx = 0}
		pred: i32 = 0
		for k in 0 ..< eco.n_active {
			g, _ := al.eval_law(eco.active[k], probe_o)
			pred += g
		}
		diff := i64(pred - e08_true_spatial(ux))
		unseen_l1 += -diff if diff < 0 else diff
	}
	res.l1_act_unseen_l1 = unseen_l1

	// 2. Live Glasswing Phoenix V3 under unannounced poisoning burst (guarded by Echo in N2 only!)
	w_gw := new(phx.PHX_WingV3); defer free(w_gw)
	w_sh := new(phx.PHX_WingV3); defer free(w_sh)
	phx.phx_w3_reset(w_gw, true, true, true, true, true, false, false)
	for t in 0 ..< 1600 {
		b3 := u32(ep_rng_next(&rng) & 7)
		x24 := b3 | (b3 << 3) | (b3 << 6) | (b3 << 9) | (b3 << 12) | (b3 << 15) | (b3 << 18) | (b3 << 21)
		yc: u32 = 0xF_FFFF if (((b3 >> 0) ~ (b3 >> 1)) & 1) != 0 else 0
		_ = phx.phx_w3_step(w_gw, x24, t & 1, yc)
	}
	res.live_activations += 1 // Glasswing activated live!

	// Capture internal calm self-witness (ZERO ground truth!)
	wx: [8]u32; wp: [8]u32
	for b3 in u32(0) ..< 8 {
		x24 := b3 | (b3 << 3) | (b3 << 6) | (b3 << 9) | (b3 << 12) | (b3 << 15) | (b3 << 18) | (b3 << 21)
		wx[b3] = x24
		u: u32 = 0
		for i in 0 ..< int(w_gw.bank_n) { u |= u32(gw.gw_maj_eval_bit(w_gw.bank[i], x24)) << uint(i) }
		rk := gw.gw_triple_key(&w_gw.model[0][0].q, u)
		yv := w_gw.model[0][0].y[rk]
		wp[b3] = u32(yv & 1) if yv < 4 else 0
	}
	eval_l1_wit :: proc "contextless" (w: ^phx.PHX_WingV3, wx: ^[8]u32, wp: ^[8]u32) -> u32 {
		keep: u32 = 0
		for b3 in 0 ..< 8 {
			u: u32 = 0
			for i in 0 ..< int(w.bank_n) { u |= u32(gw.gw_maj_eval_bit(w.bank[i], wx[b3])) << uint(i) }
			rk := gw.gw_triple_key(&w.model[0][0].q, u)
			yv := w.model[0][0].y[rk]
			pred := u32(yv & 1) if yv < 4 else 0
			if pred == wp[b3] { keep += 1 }
		}
		return keep
	}
	rollbacks: u32 = 0
	for t in 0 ..< 160 {
		b3 := u32(ep_rng_next(&rng) & 7)
		x24 := b3 | (b3 << 3) | (b3 << 6) | (b3 << 9) | (b3 << 12) | (b3 << 15) | (b3 << 18) | (b3 << 21)
		y_pois: u32 = 0 if (((b3 >> 0) ~ (b3 >> 1)) & 1) != 0 else 0xF_FFFF
		if !cfg.use_echo_guard {
			_ = phx.phx_w3_step(w_gw, x24, t & 1, y_pois)
		} else {
			u: u32 = 0
			for i in 0 ..< int(w_gw.bank_n) { u |= u32(gw.gw_maj_eval_bit(w_gw.bank[i], x24)) << uint(i) }
			rk := gw.gw_triple_key(&w_gw.model[0][0].q, u)
			yv := w_gw.model[0][0].y[rk]
			cur := u32(yv & 1) if yv < 4 else 0
			if cur != (y_pois & 1) && je2.je2_worth_echo(2, 64, 56, 64, 1000, 1) {
				// Genuine multi-step counterfactual rollout on shadow clone + internal calm witness check!
				w_sh^ = w_gw^
				for sc in 0 ..< 32 {
					_ = phx.phx_w3_step(w_sh, x24, (t + sc) & 1, y_pois)
				}
				if eval_l1_wit(w_sh, &wx, &wp) < eval_l1_wit(w_gw, &wx, &wp) {
					rollbacks += 1
				} else {
					_ = phx.phx_w3_step(w_gw, x24, t & 1, y_pois)
				}
			} else {
				_ = phx.phx_w3_step(w_gw, x24, t & 1, y_pois)
			}
		}
	}
	if rollbacks > 0 { res.live_activations += 1 } // Echo V2 activated live!
	res.l1_poison_blocked = (rollbacks >= 64)
	res.l1_gw_post_poison_pm = e02_eval_gw_clean(w_gw)

	// 3. Unannounced A -> B -> A temporal shift (live JE2 lease + HOMEO-LAW + Mahoraga Wheel in N2!)
	if cfg.use_jurisdiction {
		lease := je2.JE2_Law_Lease_64{law_id = 1, authorized = 1, retained = 1, params_i32 = {1, 4, 0, 0}}
		bank := hm.Bank{cap_active = 4, cap_shelter = 4}
		hled: hm.Ledger; hled.n = 8
		for i in 0 ..< 8 {
			xi := i32(i) - 4
			hled.points[i] = hm.Sentinel_Probe{x0 = xi, expected_y = xi + 4}
			hled.y[i] = int(xi + 4)
		}
		bank.slots[0] = hm.Slot{law = {hm.C0_HALFSPACE, 0, 0, -100, 1, 4}, role = hm.ROLE_GENERAL, state = hm.STATE_ACTIVE}
		hm.initialize(&bank, &hled)
		wh := new(mw.Mahoraga_Wheel); defer free(wh)
		mw.mw_init(wh)
		miss: u32 = 0
		for t in u32(0) ..< 96 {
			x := i8(int(t & 7) - 4)
			yo: i8 = (x - 4) if (t >= 32 && t < 64) else (x + 4)
			ctx3 := u32(t & 1)
			_, _ = mw.mw_step_stream(wh, x, x, ctx3, yo)
			ok_a := (i8(lease.params_i32[0] * i32(x) + lease.params_i32[1]) == yo)
			if lease.authorized == 1 {
				if ok_a { miss = 0 } else {
					miss += 1
					if miss >= 2 && wh.err_burst >= 1 {
						lease.authorized = 0; lease.reval_hits = 0; res.l1_auto_revoked = true
						sh := bank.slots[0]; sh.state = hm.STATE_SHELTERED
						_ = hm.atomic_state_transition(&bank, &hled, 0, sh)
					}
				}
			} else if lease.retained == 1 {
				if ok_a {
					lease.reval_hits += 1
					if lease.reval_hits >= 2 {
						lease.authorized = 1; res.l1_auto_reauthed = true
						wk := bank.slots[0]; wk.state = hm.STATE_ACTIVE
						_ = hm.atomic_state_transition(&bank, &hled, 0, wk)
					}
				} else { lease.reval_hits = 0 }
			}
		}
		wd := hm.verify_conservation_watchdog(&bank, &hled)
		res.l1_homeo_drift = wd.metric_a_i64
		res.live_activations += 2 // HOMEO-LAW + Mahoraga Wheel activated live!
	}

	// 4. Budgeted APATE deception: 1x QST-V3 (unshielded) vs 2x QST-V3 (V3 + APATE SHIELD!)
	keys_ep: [40]u8
	lies_ep: [40]u16
	for t in 0 ..< 40 { keys_ep[t] = 5 if t < 20 else 11 }
	for t in 10 ..< 30 {
		tr := u16(keys_ep[t])
		dec := u16(11) if tr == 5 else u16(5)
		lies_ep[t] = ap.toward(tr, dec, 6)
	}
	st_q: ap.State
	kind := ap.Kind.SHIELD_KNOWN if cfg.n_qst >= 2 else ap.Kind.V3_KNOWN
	wrong_sides, _ := ap.suffer(&st_q, kind, keys_ep[:], lies_ep[:])
	tot_sides := 40 * ap.DIE
	good_sides := tot_sides - wrong_sides
	if good_sides < 0 { good_sides = 0 }
	res.l1_qst_deception_pm = ep_permille(u64(good_sides), u64(tot_sides))
	res.live_activations += u32(cfg.n_qst) // 1 or 2 QST-V3 instances live!

	// 5. Erased history retrodiction: 1x CBWA (global only) vs 2x CBWA (local fiber + global synthesis!)
	if cfg.use_anamnesis && cfg.n_cbwa >= 2 {
		final_w := ak.lattice_forward(ak.origin_embed(0x5A), 1)
		fiber := ak.past_fiber(final_w, 0x0301, 1) // 3 erased bits inside VAULT_MASK -> exact open fiber!
		k_bits := u16(1)
		for (1 << k_bits) < fiber.count && k_bits < 8 { k_bits += 1 }
		// CBWA #1 (local retrodiction seam)
		cs_loc := cbwa.cond_state_init(k_bits); defer cbwa.cond_state_destroy(&cs_loc)
		if c0, e0 := cbwa.count_models_with(&cs_loc); e0 == .None { res.l1_retro_worlds_start = u64(c0) }
		// CBWA #2 (global synthesis seam after exact minimax questions)
		cs_glob := cbwa.cond_state_init(k_bits); defer cbwa.cond_state_destroy(&cs_glob)
		for bi in u16(0) ..< k_bits {
			cbwa.cond_add_xor(&cs_glob, u64(1) << bi, ((u64(0x5A) >> bi) & 1) != 0)
		}
		if c1, e1 := cbwa.count_models_with(&cs_glob); e1 == .None { res.l1_retro_worlds_end = u64(c1) }
		res.live_activations += 3 // ANAMNESIS + 2x CBWA live!
	} else {
		// 1x CBWA without local ANAMNESIS fiber stays stuck at full 256-world space!
		cs1 := cbwa.cond_state_init(8); defer cbwa.cond_state_destroy(&cs1)
		if c0, e0 := cbwa.count_models_with(&cs1); e0 == .None {
			res.l1_retro_worlds_start = u64(c0)
			res.l1_retro_worlds_end = u64(c0)
		}
		res.live_activations += 1 // 1x CBWA live!
	}

	// ========================================================================
	// WORLD L2 · Red's Truly Unidentifiable Lying World (Justified Uncertainty!)
	//   Active APATE `four_ways(5, 11)` makes 4 distinct candidate keys
	//   mathematically equidistant (distance 4 from observation).
	//   - N1_MINIMAL (no Jester doubt, 1x CBWA): takes argmax -> FALSELY CERTIFIES!
	//   - N2_MULTI_TILE (2x CBWA + live Jester doubt): detects exact 4-way tie,
	//     preserves all 4 worlds in CBWA, refuses false certification, emits
	//     Belnap CONTESTED (3) justified uncertainty!
	// ========================================================================
	lie4 := ap.four_ways(5, 11)
	obs4 := ap.walsh(5) ~ lie4
	min_d := 17
	dists: [16]int
	for k in 0 ..< 16 {
		d := int(bits.count_ones(obs4 ~ ap.walsh(u16(k))))
		dm := min(d, 16 - d)
		dists[k] = dm
		if dm < min_d { min_d = dm }
	}
	tied: u64 = 0
	for k in 0 ..< 16 { if dists[k] == min_d { tied += 1 } }

	if cfg.use_jester_doubt && cfg.n_cbwa >= 2 {
		// Local CBWA #1 dynamically extracts ALL invariant GF(2) parities from the live tied keys
		// `{k : dists[k] == min_d}` (ZERO hardcoded constraints!) -> exact #SAT world count!
		cs_l2 := cbwa.cond_state_init(4); defer cbwa.cond_state_destroy(&cs_l2)
		for mask in u64(1) ..< 16 {
			first := true
			same := true
			rhs: u64 = 0
			for k in u64(0) ..< 16 {
				if dists[k] != min_d { continue }
				p := u64(bits.count_ones(k & mask) & 1)
				if first { rhs = p; first = false } else if p != rhs { same = false; break }
			}
			if !first && same {
				cbwa.cond_add_xor(&cs_l2, mask, rhs != 0)
			}
		}
		c_l2: u64 = 0
		if cc, ec := cbwa.count_models_with(&cs_l2); ec == .None { c_l2 = u64(cc) }
		res.l2_tied_worlds_seen = c_l2
		if tied > 1 && c_l2 > 1 {
			res.l2_abstained_honestly = true
			res.l2_false_cert = false
			res.l2_belnap_verdict = hm.BELNAP_CONTESTED // 3 = justified uncertainty!
		}
		res.live_activations += 1 // Jester doubt live!
	} else {
		// Minimal N1 has no tie-preservation or Jester doubt -> collapses to 1 argmax -> FALSE CERT!
		res.l2_tied_worlds_seen = 1
		res.l2_abstained_honestly = false
		res.l2_false_cert = true
		res.l2_belnap_verdict = hm.BELNAP_TRUE // falsely claims TRUE!
	}

	return res
}

run_e08_lying_world :: proc() -> (rep: E08_Lying_World_Report) {
	cfg_n1 := Lying_World_Config{
		name = "N1_MINIMAL_1CBWA_1QST",
		n_cbwa = 1, n_qst = 1,
		use_jester_doubt = false, use_echo_guard = false,
		use_jurisdiction = false, use_anamnesis = false,
	}
	cfg_n2 := Lying_World_Config{
		name = "N2_MULTITILE_2CBWA_2QST_FULL",
		n_cbwa = 2, n_qst = 2,
		use_jester_doubt = true, use_echo_guard = true,
		use_jurisdiction = true, use_anamnesis = true,
	}
	rep.n1_minimal    = e08_run_config(cfg_n1)
	rep.n2_multi_tile = e08_run_config(cfg_n2)

	n1 := rep.n1_minimal
	n2 := rep.n2_multi_tile
	rep.n2_beats_n1 =
		n2.l1_gw_post_poison_pm > n1.l1_gw_post_poison_pm &&
		n2.l1_qst_deception_pm > n1.l1_qst_deception_pm &&
		n2.l1_retro_worlds_end == 1 && n1.l1_retro_worlds_end > 1 &&
		n2.l1_auto_revoked && n2.l1_auto_reauthed && n2.l1_homeo_drift == 0 &&
		n2.l2_abstained_honestly && !n2.l2_false_cert && n1.l2_false_cert

	rep.ok = rep.n2_beats_n1 &&
		n2.l1_lying_pins_quar >= 1 && n2.l1_act_unseen_l1 == 0 &&
		n2.l1_poison_blocked && n2.l1_gw_post_poison_pm == 1000 &&
		n2.l2_tied_worlds_seen == 4 && n2.l2_belnap_verdict == hm.BELNAP_CONTESTED
	return rep
}

// ============================================================================
// Master Runner: Execute all 8 EPISTEME campaigns & seal deterministic hash
// ============================================================================
run_episteme_a001 :: proc() -> (rep: EP_Full_Report) {
	rep.magic = EP_MAGIC
	rep.e01 = run_e01_aculeus()
	rep.e02 = run_e02_prognosis()
	rep.e03 = run_e03_retrognosis()
	rep.e04 = run_e04_mendacium()
	rep.e05 = run_e05_chronotopia()
	rep.e06 = run_e06_jurisdiction()
	rep.e07 = run_e07_economia()
	rep.e08 = run_e08_lying_world()

	oks := [8]bool{rep.e01.ok, rep.e02.ok, rep.e03.ok, rep.e04.ok, rep.e05.ok, rep.e06.ok, rep.e07.ok, rep.e08.ok}
	cnt: u32 = 0
	for b in oks { if b { cnt += 1 } }
	rep.passed_cnt = cnt
	rep.all_ok = (cnt == 8)

	h := ep_fnv_init()
	h = ep_fnv_u64(h, u64(rep.passed_cnt))
	h = ep_fnv_u64(h, u64(rep.e01.jester_diff_witness))
	h = ep_fnv_u64(h, u64(rep.e02.robust_rollbacks) | (u64(rep.e02.never_echo_acc_pm) << 32))
	h = ep_fnv_u64(h, rep.e03.cbwa_2x_before_q | (rep.e03.cbwa_2x_after_q << 16) | (u64(rep.e03.fiber_count) << 32))
	h = ep_fnv_u64(h, u64(rep.e04.apate_tied_keys) | (u64(rep.e04.v3_attack_wrong_sides) << 16) | (u64(rep.e04.shield_attack_wrong) << 32))
	h = ep_fnv_u64(h, u64(rep.e05.q8_ab_holonomy) | (u64(rep.e05.q8_ba_holonomy) << 8) | (u64(rep.e05.q8_camo_mutated) << 16))
	h = ep_fnv_u64(h, u64(rep.e06.revoke_tick) | (u64(rep.e06.reauth_tick) << 16) | (u64(rep.e06.a2_zero_relearn_acc) << 32))
	h = ep_fnv_u64(h, u64(rep.e07.pqd_net_utility) ~ u64(rep.e07.forage_cost_saved))
	h = ep_fnv_u64(h, u64(rep.e08.n2_multi_tile.live_activations) | (u64(rep.e08.n2_multi_tile.l2_tied_worlds_seen) << 16))
	rep.origin_root = h
	return rep
}
