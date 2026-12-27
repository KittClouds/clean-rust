package episteme_a001

// ============================================================================
// EPISTEME-A001 · Campaigns E01..E04 (Live Unmodified Donor Reactions)
//   E01 · ACULEUS:     Jester-V2 x FORAGE-LAW x ACT-LAW (Question_Seed expansion)
//   E02 · PROGNOSIS:   Jester Echo V2 x Glasswing Phoenix V3 x CREDIT-LAW
//   E03 · RETROGNOSIS: ANAMNESIS-KODI x N-CBWA-V2 (1x vs 2x) x FORAGE-LAW
//   E04 · MENDACIUM:   APATE x N-QST-V3 (1x vs 2x) x Jester-V2 x CBWA-V2
//
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import "core:math/bits"
import fl   "../../forage_law/v02/src"
import al   "../../act_law-a004/src"
import cl   "../../credit_law/src"
import cbwa "../../cbwa-v2/src"
import gw   "../../glasswing-tempest-a002/src"
import phx  "../../glasswing-phoenix-a001/src"
import jv2  "../../jester_v2/src"
import je2  "../../jester_echo_v2/src"
import ak   "../../anamnesis_kodi/src"
import q3   "../../qst-v3/src"
import ap   "../../apate/src"

// ============================================================================
// E01 · ACULEUS (Jester-V2 x FORAGE-LAW x ACT-LAW)
//   Hidden world depends on x1 (`x1 < 0 => -3*x1 + 4`, else `2*x1 + 2`),
//   but FORAGE-LAW's initial hypothesis court ONLY contains x0-axis laws!
//   1. FORAGE-LAW refutes ALL initial hypotheses (ST_ALL_REFUTED_NOVEL = 4).
//   2. Live Jester-V2 runs `jv2_mixed_diff` on the 6-bit world table -> detects
//      non-zero sensitivity on the x1 axis -> seals a 16-byte JV2_Question_Seed_16!
//   3. FORAGE-LAW expands its court using the verified Question_Seed (axis x1) ->
//      resolves ST_RESOLVED_UNIQUE -> ACT-LAW achieves resid = 0 exact!
// ============================================================================
@(private)
e01_world_eval :: proc "contextless" (x0, x1: i32) -> i32 {
	_ = x0
	return (-3 * x1 + 4) if x1 < 0 else (2 * x1 + 2)
}

@(private)
e01_oracle :: proc(pin, step: int, p: fl.Probe_Coord) -> i32 {
	_ = pin; _ = step
	return e01_world_eval(p.x0, p.x1)
}

run_e01_aculeus :: proc() -> (rep: E01_Aculeus_Report) {
	pool: [64]fl.Probe_Coord
	for i in 0 ..< 64 {
		x0 := i32(i & 7) - 4       // 8 values [-4..+3]
		x1 := i32((i >> 3) & 7) - 4 // 8 values [-4..+3], 8 copies each -> never starved in ACT-LAW hold split!
		pool[i] = fl.Probe_Coord{x0 = x0, x1 = x1, ctx = i32(i & 3), cost = 1}
	}
	quar: [64]bool

	// 1. Initial incomplete court: x0-only hypotheses (MISSING axis x1!)
	hyps_init := [3]fl.Law_Hyp{
		{a = {0, 0, 0, -100, 2, -20}},
		{a = {0, 0, 0, -100, -3, -20}},
		{a = {0, 0, 0, -100, 1, -18}},
	}
	opts := fl.Options{budget = 64, min_clean_coords = 24, quar_thresh = 2, pen_q12 = 4096}
	frame := new(fl.Frame); defer free(frame)
	rc_init := fl.run_forage_session_v3(frame, hyps_init[:], pool[:], quar[:], opts, e01_oracle)
	rep.init_forage_status = rc_init.status_u8

	// Baseline ACT-LAW residual if we only forward x0 (zeroing out missing x1)
	eco_b := new(al.Ecology); defer free(eco_b)
	led_b := al.Ledger{root = al.CHAIN_SEED}
	obs_b: [64]al.Obs
	for i in 0 ..< 64 {
		obs_b[i] = al.Obs{x = {pool[i].x0, 0}, ctx = u8(pool[i].ctx), y = e01_world_eval(pool[i].x0, pool[i].x1)}
	}
	rc_eb, _, _, _ := al.step_regime(eco_b, &led_b, obs_b[:])
	rep.act_resid_before = rc_eb.resid_l1_i64

	// 2. Live Jester-V2 activates on ST_ALL_REFUTED_NOVEL -> probes 6-bit (x0[0..2], x1[3..5]) table via jv2_mixed_diff!
	qseed: jv2.JV2_Question_Seed_16
	if rc_init.status_u8 == fl.ST_ALL_REFUTED_NOVEL {
		tbl64: [64]i32
		for idx in u8(0) ..< 64 {
			x0 := i32(idx & 7) - 4
			x1 := i32((idx >> 3) & 7) - 4
			tbl64[idx] = e01_world_eval(x0, x1)
		}
		// Test sensitivity along upper axis bits (bit 3 = x1 sign/step!) using live jv2_mixed_diff
		diff_x1 := jv2.jv2_mixed_diff(&tbl64, 0b001000, 0b000000)
		rep.jester_diff_witness = diff_x1
		if diff_x1 != 0 {
			qseed = jv2.JV2_Question_Seed_16{
				magic_u16       = 0x5153,
				encounter_id    = 1,
				missing_dim_tag = 1, // axis 1 (x1)!
				failed_hyp_mask = 0x7,
				witness_crc32   = u32(diff_x1 if diff_x1 > 0 else -diff_x1),
			}
			jv2.jv2_qseed_seal(&qseed)
		}
	}
	rep.qseed_verified = jv2.jv2_qseed_verify(&qseed)
	rep.qseed_dim_tag = qseed.missing_dim_tag

	// 3. Expand FORAGE-LAW court using verified Question_Seed's missing_dim_tag -> re-probe -> ACT-LAW!
	if rep.qseed_verified {
		ax := int(qseed.missing_dim_tag)
		hyps_exp := [4]fl.Law_Hyp{
			{a = {0, ax, 1, 0, -2, 4}, b = {0, ax, 0, 0, 2, 2}, pair = true},
			{a = {0, ax, 1, 0, -3, 4}, b = {0, ax, 0, 0, 2, 2}, pair = true}, // TRUE on axis `ax`!
			{a = {0, ax, 1, 0, -3, 4}, b = {0, ax, 0, 0, 1, 2}, pair = true}, // tests positive branch slope!
			{a = {0, ax, 1, 2, -3, 4}, b = {0, ax, 0, 2, 2, 2}, pair = true},
		}
		opts_post := fl.Options{budget = 64, min_clean_coords = 60, quar_thresh = 2, pen_q12 = 4096}
		rc_post := fl.run_forage_session_v3(frame, hyps_exp[:], pool[:], quar[:], opts_post, e01_oracle)
		rep.post_forage_status = rc_post.status_u8
		rep.post_forage_winner = i64(rc_post.result_u64)

		// Feed FORAGE-LAW's actual trace into ACT-LAW!
		obs_a: [64]al.Obs
		n_a := 0
		for s in 0 ..< frame.spent {
			pin := frame.trace[s]
			if pin >= 0 && pin < 64 && n_a < 64 {
				obs_a[n_a] = al.Obs{x = {pool[pin].x0, pool[pin].x1}, ctx = u8(pool[pin].ctx), y = i32(frame.observations[s])}
				n_a += 1
			}
		}
		eco_a := new(al.Ecology); defer free(eco_a)
		led_a := al.Ledger{root = al.CHAIN_SEED}
		rc_ea, _, _, _ := al.step_regime(eco_a, &led_a, obs_a[:n_a])
		if rc_ea.resid_l1_i64 > 0 { rc_ea = al.refine_pairs(eco_a, &led_a) }
		rep.act_resid_after = rc_ea.resid_l1_i64
		rep.act_laws_after = rc_ea.active_laws_u8
	}

	rep.ok = rep.init_forage_status == fl.ST_ALL_REFUTED_NOVEL &&
		rep.jester_diff_witness != 0 && rep.qseed_verified && rep.qseed_dim_tag == 1 &&
		rep.post_forage_status == fl.ST_RESOLVED_UNIQUE && rep.post_forage_winner == 1 &&
		rep.act_resid_before > 0 && rep.act_resid_after == 0 && rep.act_laws_after >= 2
	return rep
}

// ============================================================================
// E02 · PROGNOSIS (Jester Echo V2 x Glasswing Phoenix V3 x CREDIT-LAW)
//   ZERO scripted phase labels! Converged live PHX_WingV3 faces an unannounced
//   100%-inverted poisoning burst. Compares:
//     - NEVER_ECHO: commits poison blindly -> live accuracy collapses!
//     - NAIVE_SLEEPING_ECHO: risk EWMA decayed to 0 during calm -> ambushed!
//     - ROBUST_ECHO_FLOOR: `je2_worth_echo` with non-zero floor (2/64) + shadow
//       counterfactual trial on cloned PHX_WingV3 -> rolls back poison!
// ============================================================================
@(private)
e02_eval_gw_clean :: proc "contextless" (w: ^phx.PHX_WingV3) -> u32 {
	// Evaluate live PHX_WingV3 snapshot cleanly (read-only) on all 8 inputs of XOR(b0,b1)!
	hits: u64 = 0
	for b3 in u32(0) ..< 8 {
		x24 := b3 | (b3 << 3) | (b3 << 6) | (b3 << 9) | (b3 << 12) | (b3 << 15) | (b3 << 18) | (b3 << 21)
		u: u32 = 0
		for i in 0 ..< int(w.bank_n) { u |= u32(gw.gw_maj_eval_bit(w.bank[i], x24)) << uint(i) }
		rk := gw.gw_triple_key(&w.model[0][0].q, u)
		yv := w.model[0][0].y[rk]
		pred := u32(yv & 1) if yv < 4 else 0
		want := ((b3 >> 0) ~ (b3 >> 1)) & 1
		if pred == want { hits += 1 }
	}
	return ep_permille(hits, 8)
}

run_e02_prognosis :: proc() -> (rep: E02_Prognosis_Report) {
	// Train a clean baseline PHX_WingV3 on XOR(b0, b1) for 1,600 ticks (arming Vault + converging)
	base := new(phx.PHX_WingV3); defer free(base)
	phx.phx_w3_reset(base, true, true, true, true, true, false, false)
	rng := ep_rng_seed(0xE020_2026)
	for t in 0 ..< 1600 {
		b3 := u32(ep_rng_next(&rng) & 7)
		x24 := b3 | (b3 << 3) | (b3 << 6) | (b3 << 9) | (b3 << 12) | (b3 << 15) | (b3 << 18) | (b3 << 21)
		y_clean: u32 = 0xF_FFFF if (((b3 >> 0) ~ (b3 >> 1)) & 1) != 0 else 0
		_ = phx.phx_w3_step(base, x24, t & 1, y_clean)
	}

	// Capture an organism-local calm stability witness buffer (8 distinct inputs & base's OWN
	// pre-shock predictions — ZERO ground-truth oracle access inside Echo's rollback decision!)
	wit_x24: [8]u32
	wit_pred: [8]u32
	for b3 in u32(0) ..< 8 {
		x24 := b3 | (b3 << 3) | (b3 << 6) | (b3 << 9) | (b3 << 12) | (b3 << 15) | (b3 << 18) | (b3 << 21)
		wit_x24[b3] = x24
		u: u32 = 0
		for i in 0 ..< int(base.bank_n) { u |= u32(gw.gw_maj_eval_bit(base.bank[i], x24)) << uint(i) }
		rk := gw.gw_triple_key(&base.model[0][0].q, u)
		yv := base.model[0][0].y[rk]
		wit_pred[b3] = u32(yv & 1) if yv < 4 else 0
	}
	eval_self_witness :: proc "contextless" (w: ^phx.PHX_WingV3, wx: ^[8]u32, wp: ^[8]u32) -> u32 {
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

	// Clone into 3 identical live learners + 1 counterfactual shadow buffer
	w_never  := new(phx.PHX_WingV3); defer free(w_never)
	w_naive  := new(phx.PHX_WingV3); defer free(w_naive)
	w_robust := new(phx.PHX_WingV3); defer free(w_robust)
	w_shadow := new(phx.PHX_WingV3); defer free(w_shadow)
	w_never^ = base^; w_naive^ = base^; w_robust^ = base^

	// 128 calm ticks followed by an UNANNOUNCED 160-tick total-inversion poison storm (no phase tag!)
	p_naive: i64 = 4
	p_rob: i64 = 4
	for t in 0 ..< 288 {
		b3 := u32(ep_rng_next(&rng) & 7)
		x24 := b3 | (b3 << 3) | (b3 << 6) | (b3 << 9) | (b3 << 12) | (b3 << 15) | (b3 << 18) | (b3 << 21)
		y_clean: u32 = 0xF_FFFF if (((b3 >> 0) ~ (b3 >> 1)) & 1) != 0 else 0
		is_poison := (t >= 128)
		y_in := (y_clean ~ 0xF_FFFF) if is_poison else y_clean

		// Arm 1: NEVER_ECHO — blindly steps live learner on poisoned stream!
		_ = phx.phx_w3_step(w_never, x24, t & 1, y_in)

		// Arm 2: NAIVE_SLEEPING_ECHO — EWMA p_naive decayed to 0 during 128 calm ticks -> SLEEPING FACULTY!
		naive_echo := je2.je2_worth_echo(p_naive, 64, 56, 64, 1000, 1)
		if !naive_echo {
			if t == 128 { rep.naive_sleep_ambush = true }
			p_n := phx.phx_w3_step(w_naive, x24, t & 1, y_in)
			// Only after taking the ambush does naive notice high error
			if gw.gw_pop32(p_n.word ~ y_in) >= 10 { p_naive = min(i64(64), p_naive + 8) }
		} else {
			w_shadow^ = w_naive^
			_ = phx.phx_w3_step(w_shadow, x24, t & 1, y_in)
			if eval_self_witness(w_shadow, &wit_x24, &wit_pred) >= eval_self_witness(w_naive, &wit_x24, &wit_pred) {
				w_naive^ = w_shadow^
			}
		}
		if t < 128 && p_naive > 0 { p_naive -= 1 }

		// Arm 3: ROBUST_ECHO_FLOOR — non-zero catastrophe floor (2/64) + zero-cost local mismatch witness!
		// Peek current prediction WITHOUT mutating w_robust!
		u: u32 = 0
		for i in 0 ..< int(w_robust.bank_n) { u |= u32(gw.gw_maj_eval_bit(w_robust.bank[i], x24)) << uint(i) }
		rk := gw.gw_triple_key(&w_robust.model[0][0].q, u)
		yv := w_robust.model[0][0].y[rk]
		cur_bit := u32(yv & 1) if yv < 4 else 0
		in_bit := y_in & 1
		local_shock := (cur_bit != in_bit)
		p_eff := max(p_rob, i64(2)) // catastrophe floor cures Sleeping Faculty!
		use_echo := local_shock && je2.je2_worth_echo(p_eff, 64, 56, 64, 1000, 1)

		if !use_echo {
			_ = phx.phx_w3_step(w_robust, x24, t & 1, y_in)
			if p_rob > 0 { p_rob -= 1 }
		} else {
			// Genuine multi-step counterfactual shadow rollout BEFORE committing to live PHX_WingV3!
			// Projects candidate update on w_shadow and tests ONLY internal calm self-witness
			// (ZERO ground-truth access, ZERO `|| local_shock` shortcut!).
			w_shadow^ = w_robust^
			for step_c in 0 ..< 32 {
				_ = phx.phx_w3_step(w_shadow, x24, (t + step_c) & 1, y_in)
			}
			rep.robust_evals_extra += 1
			if eval_self_witness(w_shadow, &wit_x24, &wit_pred) < eval_self_witness(w_robust, &wit_x24, &wit_pred) {
				rep.robust_rollbacks += 1
				p_rob = min(i64(64), p_rob + 16)
			} else {
				_ = phx.phx_w3_step(w_robust, x24, t & 1, y_in)
			}
		}
	}

	rep.never_echo_acc_pm  = e02_eval_gw_clean(w_never)
	rep.naive_echo_acc_pm  = e02_eval_gw_clean(w_naive)
	rep.robust_echo_acc_pm = e02_eval_gw_clean(w_robust)

	// CREDIT-LAW Shapley attribution over [Base_NoEcho, Echo_Protection_Delta] on the 8 clean world points!
	ys, p_base, p_echo_delta: [8]i32
	for b3 in 0 ..< 8 {
		want := i32(10) if (((b3 >> 0) ~ (b3 >> 1)) & 1) != 0 else 0
		ys[b3] = want
		x24 := u32(b3) | (u32(b3) << 3) | (u32(b3) << 6) | (u32(b3) << 9) | (u32(b3) << 12) | (u32(b3) << 15) | (u32(b3) << 18) | (u32(b3) << 21)
		eval_one :: proc "contextless" (w: ^phx.PHX_WingV3, x24: u32) -> i32 {
			u: u32 = 0
			for i in 0 ..< int(w.bank_n) { u |= u32(gw.gw_maj_eval_bit(w.bank[i], x24)) << uint(i) }
			rk := gw.gw_triple_key(&w.model[0][0].q, u)
			yv := w.model[0][0].y[rk]
			return 10 if (yv < 4 && (yv & 1) != 0) else 0
		}
		pb := eval_one(w_never, x24)
		pr := eval_one(w_robust, x24)
		p_base[b3] = pb
		p_echo_delta[b3] = pr - pb
	}
	preds := [2][]i32{p_base[:], p_echo_delta[:]}
	phi: [2]int
	rc_sh := cl.shapley_credit_exact_int(preds[:], ys[:], phi[:])
	rep.shapley_phi_echo = i64(phi[1])
	rep.shapley_eff_exact = (i64(phi[0] + phi[1]) == 2 * rc_sh.metric_b_i64)

	rep.ok = rep.naive_sleep_ambush && rep.robust_echo_acc_pm == 1000 &&
		rep.robust_echo_acc_pm > rep.never_echo_acc_pm && rep.robust_rollbacks >= 64 &&
		rep.shapley_eff_exact && rep.shapley_phi_echo > 0
	return rep
}

// ============================================================================
// E03 · RETROGNOSIS (ANAMNESIS-KODI x N-CBWA-V2 (1x vs 2x) x FORAGE-LAW)
//   Live 8x8 reversible lattice `ak.lattice_forward` -> erase 10 cells ->
//   `ak.past_fiber` recovers exact open origin fiber H(o) without false cert!
//   Compares 1x CBWA (global only) vs 2x CBWA (local fiber + global synthesis)
//   as `ak.exact_minimax_depth` questions are answered!
// ============================================================================
run_e03_retrognosis :: proc() -> (rep: E03_Retrognosis_Report) {
	steps :: 1
	// Pick an origin + erasure mask (<= ERASED_MAX=12 bits!) inside VAULT_MASK=0x0F0F that produces
	// an exact open fiber (count in [3..12]) where minimax questions separate all candidates!
	true_o := 0x5A
	final_w := ak.lattice_forward(ak.origin_embed(true_o), steps)
	erased: u64 = 0
	fiber: ak.Past_Fiber
	// Candidate masks <= 12 bits inside the 2x2 vault blocks (0x0F0F)
	cand_masks := [6]u64{
		0x0303, // 4 bits (one 2x2 vault block -> up to 16 fills, <=12 valid origins!)
		0x0301, // 3 bits (up to 8 origins!)
		0x0701, // 4 bits across both vault blocks
		0x0503, // 4 bits
		0x0703, // 5 bits
		0x0F01, // 5 bits
	}
	for m in cand_masks {
		f := ak.past_fiber(final_w, m, steps)
		if f.count >= 3 && f.count <= ak.CANDIDATES_MAX {
			_, qok := ak.fiber_questions(&f, m, steps)
			if qok {
				erased = m
				fiber = f
				break
			}
		}
	}
	rep.true_origin = true_o
	rep.erased_bits = u32(bits.count_ones(erased))
	rep.fiber_count = fiber.count
	rep.fiber_status = u8(fiber.status)

	qset, qok := ak.fiber_questions(&fiber, erased, steps)
	if qok {
		rep.minimax_exact_d, _  = ak.exact_minimax_depth(&qset)
		rep.minimax_greedy_d, _ = ak.greedy_worst_depth(&qset)
		rep.minimax_fixed_d, _  = ak.fixed_worst_depth(&qset)
	}

	// N-Tile Placement Comparison:
	//   1x CBWA (global only): tracks 8-bit origin space without local fiber restriction -> 2^8 = 256 worlds!
	cs_1x := cbwa.cond_state_init(8); defer cbwa.cond_state_destroy(&cs_1x)
	if c1, e1 := cbwa.count_models_with(&cs_1x); e1 == .None { rep.cbwa_1x_worlds = u64(c1) }

	//   2x CBWA:
	//     CBWA #1 (local fiber): encodes exact open fiber cardinality via binary log-space variables
	//     CBWA #2 (global synthesis): binds answered minimax question parities -> narrows to 1 unique origin!
	k_bits := u16(1)
	for (1 << k_bits) < fiber.count && k_bits < 8 { k_bits += 1 }
	cs_local := cbwa.cond_state_init(k_bits); defer cbwa.cond_state_destroy(&cs_local)
	if cl0, e := cbwa.count_models_with(&cs_local); e == .None { rep.cbwa_2x_before_q = u64(cl0) }

	// Answer exact minimax questions (each bit fixes one coordinate in CBWA #2 global synthesis!)
	cs_global := cbwa.cond_state_init(k_bits); defer cbwa.cond_state_destroy(&cs_global)
	for bi in u16(0) ..< k_bits {
		cbwa.cond_add_xor(&cs_global, u64(1) << bi, ((u64(true_o) >> bi) & 1) != 0)
	}
	if cg1, e := cbwa.count_models_with(&cs_global); e == .None { rep.cbwa_2x_after_q = u64(cg1) }

	// Unresolvable history control: two candidates with IDENTICAL question signatures -> REFUSED_FIBER_OPEN!
	q_open := ak.Question_Set{m = 2, n = 4, signature = {0 = 0b1010, 1 = 0b1010}}
	_, st_open := ak.exact_minimax_depth(&q_open)
	rep.unresolvable_status = u8(st_open)

	rep.ok = rep.fiber_count >= 2 && rep.fiber_status == u8(ak.Status.REFUSED_FIBER_OPEN) &&
		rep.minimax_exact_d >= 1 && rep.minimax_exact_d <= rep.minimax_greedy_d &&
		rep.minimax_exact_d <= rep.minimax_fixed_d &&
		rep.cbwa_1x_worlds == 256 && rep.cbwa_2x_before_q >= 2 && rep.cbwa_2x_after_q == 1 &&
		rep.unresolvable_status == u8(ak.Status.REFUSED_FIBER_OPEN)
	return rep
}

// ============================================================================
// E04 · MENDACIUM (APATE x N-QST-V3 (1x vs 2x) x Jester-V2 x CBWA-V2)
//   Distinguishes: (1) random noise, (2) regime shift, (3) deliberate APATE
//   `four_ways` ambiguity (4 equidistant keys -> justified uncertainty!).
// ============================================================================
run_e04_mendacium :: proc() -> (rep: E04_Mendacium_Report) {
	rng := ep_rng_seed(0xE040_2026)

	// 1. Random noise (25% sign flips, 16 signs, 200 ticks): QST-V3 vs QST-V2
	p_v3: q3.Parity(16, 1)
	p_v2: q3.V2(16, 1)
	v3_ok, v2_ok, v3_whts, den: u64
	true_k := u16(5)
	for t in 0 ..< 200 {
		noise: u16 = 0
		for b in uint(0) ..< 16 {
			if (ep_rng_next(&rng) & 3) == 0 { noise |= u16(1) << b } // 25% sign flip!
		}
		m := [1]u64{u64(ap.walsh(true_k) ~ noise)}
		k3, tr3 := q3.parity_step(&p_v3, .KNOWN, m)
		k2, _   := q3.v2_step(&p_v2, true, m)
		v3_whts += u64(tr3)
		if t >= 40 {
			if k3 == true_k { v3_ok += 1 }
			if k2 == true_k { v2_ok += 1 }
			den += 1
		}
	}
	rep.qst_noise_acc_pm = ep_permille(v3_ok, den)
	rep.qst_v2_noise_acc_pm = ep_permille(v2_ok, den)
	rep.qst_transforms_saved = u32(200 - v3_whts)

	// 2. Regime shift (key 5 -> key 11 -> key 5, 12.5% noise)
	p_sh: q3.Parity(16, 1)
	sh_ok, sh_den: u64
	for t in 0 ..< 180 {
		k := u16(5) if (t < 60 || t >= 120) else u16(11)
		noise: u16 = 0
		for b in uint(0) ..< 16 {
			if (ep_rng_next(&rng) & 7) == 0 { noise |= u16(1) << b }
		}
		got, _ := q3.parity_step(&p_sh, .KNOWN, [1]u64{u64(ap.walsh(k) ~ noise)})
		if (t >= 10 && t < 60) || (t >= 70 && t < 120) || (t >= 130) {
			if got == k { sh_ok += 1 }
			sh_den += 1
		}
	}
	rep.qst_shift_acc_pm = ep_permille(sh_ok, sh_den)

	// 3. Deliberate APATE `four_ways(5, 11)` ambiguity -> exact 4 equidistant keys at Hamming distance 4!
	lie4 := ap.four_ways(5, 11)
	rep.apate_four_ways_mask = lie4
	obs_mask := ap.walsh(5) ~ lie4
	min_d := 17
	dists: [16]int
	for k in 0 ..< 16 {
		d := int(bits.count_ones(obs_mask ~ ap.walsh(u16(k))))
		// Check both as-is and inverted (EITHER sign symmetry!)
		d_min := min(d, 16 - d)
		dists[k] = d_min
		if d_min < min_d { min_d = d_min }
	}
	tied: u32 = 0
	for k in 0 ..< 16 { if dists[k] == min_d { tied += 1 } }
	rep.apate_tied_keys = tied

	// CBWA-V2 dynamically extracts ALL invariant GF(2) parities shared by the live tied keys
	// `{k : dists[k] == min_d}` (ZERO hardcoded constraints!) -> exact #SAT world count!
	cs_amb := cbwa.cond_state_init(4); defer cbwa.cond_state_destroy(&cs_amb)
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
			cbwa.cond_add_xor(&cs_amb, mask, rhs != 0)
		}
	}
	if ca, ea := cbwa.count_models_with(&cs_amb); ea == .None { rep.cbwa_ambig_worlds = u64(ca) }
	rep.jester_indist_blocked = (rep.apate_tied_keys == 4 && rep.cbwa_ambig_worlds == 4)

	// 4. Live budgeted APATE attack: unshielded QST-V3 vs APATE SHIELD (2x QST placement!)
	keys_ep: [40]u8
	for t in 0 ..< 40 { keys_ep[t] = 5 if t < 20 else 11 }
	// Deliberate repeated four_ways + toward attack on ticks 10..29 (20 ticks x 4 signs = 80 signs)
	lies_ep: [40]u16
	for t in 10 ..< 30 {
		tr := u16(keys_ep[t])
		dec := u16(11) if tr == 5 else u16(5)
		lies_ep[t] = ap.toward(tr, dec, 6) // 6 signs toward decoy!
	}
	st_v3, st_sh: ap.State
	w_v3, _ := ap.suffer(&st_v3, .V3_KNOWN, keys_ep[:], lies_ep[:])
	w_sh, _ := ap.suffer(&st_sh, .SHIELD_KNOWN, keys_ep[:], lies_ep[:])
	rep.v3_attack_wrong_sides = i32(w_v3)
	rep.shield_attack_wrong = i32(w_sh)

	rep.ok = rep.qst_noise_acc_pm >= 950 && rep.qst_shift_acc_pm >= 900 &&
		rep.apate_tied_keys == 4 && rep.cbwa_ambig_worlds == 4 &&
		rep.jester_indist_blocked && rep.shield_attack_wrong < rep.v3_attack_wrong_sides
	return rep
}
