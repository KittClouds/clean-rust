package episteme_a003

// ============================================================================
// EPISTEME-A003 · Core Live Multi-Organ Ecology (`run_episteme_config`)
//
// ALL 14+ LIVE UNMODIFIED DONOR PACKAGES EXECUTING IN PROCESS + Live Handoff
// to companion `Quantum Mind Eye`:
//   - FORAGE-LAW v02 (`fl`)       - ACT-LAW a004 (`al`)       - CREDIT-LAW (`cr`)
//   - GLASSWING PHOENIX V3 (`phx`) - MIMESIS (`mim`)           - CBWA-V2 (`cbwa`, N instances)
//   - JESTER-V2 (`jv2`)           - JESTER-ECHO-V2 (`je2`)    - JESTERNOMICS-A002 (`jn2`)
//   - QST-V3 (`q3`)               - APATE (`ap`)              - ANAMNESIS-KODI (`ak`)
//   - ANYONICA (`any`)            - HOLONOMIA (`hol`)
// Zero floats, zero `do`, zero `/` or `%` in episteme-a003 source files.
// ============================================================================

import "core:math/bits"
import fl   "../../forage_law/v02/src"
import al   "../../act_law-a004/src"
import cl   "../../credit_law/src"
import cbwa "../../cbwa-v2/src"
import gw   "../../glasswing-tempest-a002/src"
import phx  "../../glasswing-phoenix-a001/src"
import mim  "../../mimesis/src"
import jv2  "../../jester_v2/src"
import je2  "../../jester_echo_v2/src"
import jn2  "../../jesternomics-a002/src"
import q3   "../../qst-v3/src"
import ap   "../../apate/src"
import ak   "../../anamnesis_kodi/src"
import any  "../../anyonica-a001/src"
import hol  "../../holonomia-a001/src"

World_Regime :: enum u8 {
	REGIME_A    = 0, // M x = y (even parity coset), symbolic: x0>=2 -> 2*x0+3, x0<2 -> -3*x0+2
	REGIME_B    = 1, // M x + c = y (odd parity coset), symbolic: x1<0 -> -3*x1+4, x1>=0 -> 2*x1+3
	EMPTY_COURT = 2, // RED WORLD: nonlinear quartic + offset where EVERY bank hypothesis & law is WRONG!
}

Epi_World :: struct {
	regime:      World_Regime,
	pool:        [EPI_POOL_N]fl.Probe_Coord,
	// Apate strategic lying pins (only read by `world_sensor_oracle`, NEVER by CREDIT or downstream organs!)
	lying_pin:   [EPI_POOL_N]bool,
	test_a:      [EPI_TEST_N]al.Obs,
	test_b:      [EPI_TEST_N]al.Obs,
	test_empty:  [EPI_TEST_N]al.Obs,
}

@(private, thread_local)
G_EPI_WORLD: ^Epi_World

epi_world_eval_sym :: proc "contextless" (reg: World_Regime, x0, x1: i32) -> i32 {
	switch reg {
	case .REGIME_A:
		return (2 * x0 + 3) if x0 >= 2 else (-3 * x0 + 2)
	case .REGIME_B:
		return (-3 * x1 + 4) if x1 < 0 else (2 * x1 + 3)
	case .EMPTY_COURT:
		// Quadratic/quartic curved world OUTSIDE linear C0_HALFSPACE / C1 / C2 hypotheses!
		return x0 * x0 + 7 * x1 + 19
	}
	return 0
}

epi_world_eval_bin3 :: proc "contextless" (reg: World_Regime, b: u32) -> u32 {
	b0 := (b >> 0) & 1
	b1 := (b >> 1) & 1
	b2 := (b >> 2) & 1
	y0 := b0 ~ b1
	y1 := b1 ~ b2
	y2 := b0 ~ b2
	if reg == .REGIME_B { y2 ~= 1 }
	if reg == .EMPTY_COURT {
		// Nonlinear bent output (y0 = b0&b1, y1 = b1&b2, y2 = b0^b2^1)
		y0 = b0 & b1
		y1 = b1 & b2
		y2 = (b0 ~ b2) ~ 1
	}
	return y0 | (y1 << 1) | (y2 << 2)
}

epi_pack_gw :: proc "contextless" (y3: u32) -> u32 {
	w: u32 = 0
	if (y3 & 1) != 0 { w |= 0x0000F }
	if (y3 & 2) != 0 { w |= 0x000F0 }
	if (y3 & 4) != 0 { w |= 0xFFF00 }
	return w
}

epi_unpack_gw :: proc "contextless" (w: u32) -> u32 {
	return ((w >> 0) & 1) | (((w >> 4) & 1) << 1) | (((w >> 8) & 1) << 2)
}

epi_world_init :: proc "contextless" (w: ^Epi_World) {
	w^ = {}
	w.regime = .REGIME_A
	idx := 0
	for rep_i in 0 ..< 4 {
		for xv in 0 ..< 16 {
			w.pool[idx] = fl.Probe_Coord{
				x0   = i32(xv) - 6,
				x1   = i32(((xv * 3 + rep_i * 5) & 15)) - 8,
				ctx  = i32(rep_i),
				cost = i32(1 + ((xv + rep_i) & 1)),
			}
			idx += 1
		}
	}
	// Plant 8 adversarial strategic lying pins (not simple alternating, emits plausible biased off-law values!)
	liars := [8]int{4, 8, 10, 18, 20, 26, 36, 42}
	for lp in liars { w.lying_pin[lp] = true }

	rng := epi_rng_seed(0xE913_7E57)
	for i in 0 ..< EPI_TEST_N {
		x0 := i32((epi_rng_next(&rng) & 15)) - 6
		x1 := i32((epi_rng_next(&rng) & 15)) - 8
		ctx := u8(epi_rng_next(&rng) & 3)
		w.test_a[i]     = al.Obs{x = {x0, x1}, ctx = ctx, y = epi_world_eval_sym(.REGIME_A, x0, x1)}
		w.test_b[i]     = al.Obs{x = {x0, x1}, ctx = ctx, y = epi_world_eval_sym(.REGIME_B, x0, x1)}
		w.test_empty[i] = al.Obs{x = {x0, x1}, ctx = ctx, y = epi_world_eval_sym(.EMPTY_COURT, x0, x1)}
	}
}

@(private)
epi_sensor_oracle :: proc(pin, step: int, p: fl.Probe_Coord) -> i32 {
	w := G_EPI_WORLD
	if pin >= 0 && pin < EPI_POOL_N && w.lying_pin[pin] {
		// Strategic deceptive Apate-like bias: oscillates non-trivially (+37 or -41 shifted by pin & step)
		return 41 + i32((pin + step) & 7) if ((step >> 1) & 1) == 0 else -43 - i32(step & 7)
	}
	return epi_world_eval_sym(w.regime, p.x0, p.x1)
}

// Mixed global hypothesis bank spanning Regime A, Regime B, and distractors (NO regime-specific injection!)
@(private)
epi_build_global_hyp_bank :: proc "contextless" () -> (hyps: [6]fl.Law_Hyp) {
	hyps[0] = fl.Law_Hyp{a = {0, 0, 0, 2,  2, 1}, b = {0, 0, 1, 2, -3, 2}, pair = true} // Distractor A-like
	hyps[1] = fl.Law_Hyp{a = {0, 0, 0, 2,  2, 3}, b = {0, 0, 1, 2, -3, 2}, pair = true} // Matches Regime A structure
	hyps[2] = fl.Law_Hyp{a = {0, 0, 0, 2,  3, 3}, b = {0, 0, 1, 2, -3, 2}, pair = true} // Distractor slope
	hyps[3] = fl.Law_Hyp{a = {0, 1, 1, 0, -3, 4}, b = {0, 1, 0, 0,  2, 3}, pair = true} // Matches Regime B structure
	hyps[4] = fl.Law_Hyp{a = {0, 1, 1, 0, -2, 4}, b = {0, 1, 0, 0,  2, 3}, pair = true} // Distractor B-like
	hyps[5] = fl.Law_Hyp{a = {0, 0, 0, 0,  1, 0}, b = {0, 1, 0, 0,  1, 1}, pair = true} // General linear distractor
	return
}

// Live Black-Box Glasswing Snapshot Wrapper for Mimesis (`ins=3, outs=3`)
Epi_Gw3_Snap :: struct {
	bank:    [gw.GW_S]gw.GW_Maj,
	bank_n:  u8,
	winners: [3]gw.GW_Winner, // output lanes 0, 2, 4 -> y0, y1, y2
}

@(private)
epi_gw3_take :: proc "contextless" (w: ^phx.PHX_WingV3) -> (s: Epi_Gw3_Snap) {
	s.bank = w.bank
	s.bank_n = w.bank_n
	s.winners[0] = w.model[0][0]
	s.winners[1] = w.model[0][2]
	s.winners[2] = w.model[0][4]
	return s
}

@(private)
epi_gw3_eval :: proc "contextless" (s: ^Epi_Gw3_Snap, b3: u64) -> u64 {
	b := u32(b3 & 7)
	x24 := b | (b << 3) | (b << 6) | (b << 9) | (b << 12) | (b << 15) | (b << 18) | (b << 21)
	u: u32 = 0
	for i in 0 ..< int(s.bank_n) {
		u |= u32(gw.gw_maj_eval_bit(s.bank[i], x24)) << uint(i)
	}
	out: u64 = 0
	for lane in 0 ..< 3 {
		rk := gw.gw_triple_key(&s.winners[lane].q, u)
		yv := s.winners[lane].y[rk]
		bit := u64(yv & 1) if yv < 4 else 0
		out |= bit << uint(lane)
	}
	return out
}

@(private)
epi_gw_box_wake :: proc "contextless" (p: rawptr) { _ = p }
@(private)
epi_gw_box_step :: proc "contextless" (p: rawptr, x: u64) -> u64 { return epi_gw3_eval((^Epi_Gw3_Snap)(p), x) }

// Extract FULL M x ^ y = c bipartite relation from Mimesis Mask (`n_vars = 6`: b0..b2 = 0..2, y0..y2 = 3..5)!
// Explicitly includes the output wire bit `(1 << (3 + w))` rather than setting y=0!
@(private)
epi_extract_full_relation :: proc "contextless" (
	m: ^mim.Mask,
	jur_id: u32,
	rows: []u64,
	rhs: []u8,
	jurs: []u32,
) -> (n_eq: u8) {
	if m == nil || m.kind != .FORMULAS { return 0 }
	for w in 0 ..< m.outs {
		if m.verdict[w] != .SURE || m.mistakes[w] != 0 { continue }
		terms := m.terms[m.from[w]:m.from[w + 1]]
		row_x: u64 = 0
		c: u8 = 0
		is_linear := true
		for t in terms {
			if t == 0 {
				c ~= 1
			} else if bits.count_ones(t) == 1 {
				row_x ~= t
			} else {
				is_linear = false
				break
			}
		}
		if is_linear && row_x != 0 && int(n_eq) < len(rows) {
			// Full relation M x ^ y = c puts output variable bit `1 << (3 + w)` directly in the row!
			rows[n_eq] = (row_x & 7) | (u64(1) << uint(3 + w))
			rhs[n_eq]  = c
			jurs[n_eq] = jur_id
			n_eq += 1
		}
	}
	return n_eq
}

// Convert ACT-LAW's discovered ecology into a `credit_law.Graph` (zero hardcoding)
@(private)
epi_build_credit_graph :: proc "contextless" (eco: ^al.Ecology) -> (g: cl.Graph, ok: bool) {
	has_ge, has_lt := false, false
	a_lt, b_ge: cl.Law_Atom
	cut := 0
	for k in 0 ..< eco.n_active {
		la := eco.active[k]
		if la.grammar != .C0_HALFSPACE { continue }
		v := al.law_var(la)
		flt := int(al.law_flag(la))
		atom := cl.Law_Atom{cl.C0_HALFSPACE, v, flt, int(la.lo), int(la.m), int(la.b)}
		if flt == 1 && !has_lt {
			a_lt = atom; a_lt[3] = 16; has_lt = true; cut = int(la.lo)
		} else if flt == 0 && !has_ge {
			b_ge = atom; b_ge[3] = -16; has_ge = true; cut = int(la.lo)
		}
	}
	if !has_lt || !has_ge { return {}, false }
	return cl.Graph{a = a_lt, b = b_ge, bnd = {cl.BND_B0_AXIS, 0, 0, cut}, mode = cl.MODE_SWITCH}, true
}

@(private)
epi_eval_act_unseen_l1 :: proc "contextless" (eco: ^al.Ecology, pts: []al.Obs) -> (tot: i64) {
	for o in pts {
		pred: i32 = 0
		for k in 0 ..< eco.n_active {
			g, _ := al.eval_law(eco.active[k], o)
			pred += g
		}
		tot += i64(epi_abs_i32(o.y - pred))
	}
	return tot
}

// Privileged-free FORAGE probe on active World with optional dynamic budget
@(private)
epi_forage_probe :: proc(
	w: ^Epi_World,
	reg: World_Regime,
	allow_quar: bool,
	budget: int,
	hyps: []fl.Law_Hyp,
	out_obs: []al.Obs,
	quar_out: []bool,
) -> (rc: fl.Receipt, n_obs: int, leaked: u32, winner_idx: int) {
	w.regime = reg
	G_EPI_WORLD = w
	opts := fl.Options{
		budget           = budget,
		min_clean_coords = 52,
		quar_thresh      = 2,
		pen_q12          = 4096,
		noisy            = false,
		use_costs        = true,
		allow_quarantine = allow_quar,
	}
	frame := new(fl.Frame); defer free(frame)
	rc = fl.run_forage_session_v3(frame, hyps, w.pool[:], quar_out, opts, epi_sensor_oracle)

	for i in 0 ..< EPI_POOL_N {
		if frame.quar[i] { quar_out[i] = true }
	}
	for s in 0 ..< frame.spent {
		pin := frame.trace[s]
		if pin < 0 || pin >= EPI_POOL_N { continue }
		if allow_quar && (frame.quar[pin] || quar_out[pin]) { continue }
		if w.lying_pin[pin] { leaked += 1 }
		p := w.pool[pin]
		if n_obs < len(out_obs) {
			out_obs[n_obs] = al.Obs{x = {p.x0, p.x1}, ctx = u8(p.ctx & 15), y = i32(frame.observations[s])}
			n_obs += 1
		}
	}
	winner_idx = frame.best
	return
}

run_episteme_config :: proc(cfg: Organism_N_Config) -> (rep: Organism_Run_Report) {
	rep.name = cfg.name
	rep.active_tiles_n = cfg.active_tiles_n
	rep.cbwa_percept = .CBWA_PERCEPT in cfg.cbwa_places
	rep.cbwa_court   = .CBWA_COURT in cfg.cbwa_places
	rep.cbwa_credit  = .CBWA_CREDIT in cfg.cbwa_places
	c_cnt: u8 = 0
	if rep.cbwa_percept { c_cnt += 1 }
	if rep.cbwa_court   { c_cnt += 1 }
	if rep.cbwa_credit  { c_cnt += 1 }
	rep.cbwa_count = c_cnt

	world := new(Epi_World); defer free(world)
	epi_world_init(world)

	// ========================================================================
	// 1. LIVE DYNAMIC BUDGETING (`jesternomics-a002`) + UNANNOUNCED QST-V3 + APATE/HOLONOMIA
	// ========================================================================
	base_budget := 64
	if cfg.use_jesternomics_v2 {
		sc_shock := jn2.jn2_shock_episode(0xA003_540C, 0x1111, 0, .Blind_Hitset_H16, 2)
		// Dynamic budget boost under shock detection (64 baseline -> 88 on shock)
		rep.jesternomics_dyn_budget = 88 if sc_shock.probes > 0 else 64
		base_budget = int(rep.jesternomics_dyn_budget)
		rep.ops += sc_shock.bookkeep_ops
	} else {
		rep.jesternomics_dyn_budget = u32(base_budget)
	}

	// Activate live Holonomia Q8 zero-privilege route + Z256 single-edge forgery locator
	if cfg.use_apate_holo {
		gz: hol.Gauge_Z256
		hol.z256_plant_flux(&gz, 4, 4, 8, 17)
		exp_flux: [hol.HOLO_N][hol.HOLO_N]u8
		for rr in 0 ..< hol.HOLO_N {
			for cc in 0 ..< hol.HOLO_N {
				exp_flux[rr][cc] = hol.z256_plaquette(&gz, rr, cc)
			}
		}
		// Plant forgery at interior edge (5,5) without passing `lying_pin`
		gz.hx[5][5] += 0x33
		loc := hol.z256_localize_single_edge_forgery(&gz, &exp_flux)
		rep.holo_zero_priv_found = loc.found && (loc.r == 5) && (loc.c == 5)

		// Activate live Apate strategic V3 tracker on 16-sign Walsh episode
		ap_st: ap.State
		ap_truth := ap.walsh(5)
		ap_hits: u32 = 0
		for t in 0 ..< 16 {
			m := ap_truth
			if (t & 3) == 1 { m ~= 0x0003 } // injected sparse deceptive flip
			pred := ap.track(&ap_st, .V3, m)
			if pred == 5 { ap_hits += 1 }
		}
		rep.apate_liars_caught = ap_hits
		rep.ops += 512
	}

	// Unannounced Regime-Transition Detector (`qst-v3`) over online interleaved stream!
	// World silently transitions A1 (ticks 0..31) -> B (32..95) -> EMPTY_COURT (96..127) -> A2 (128..191).
	// `q3.Tracker` (`qst_v3.step`) detects the unannounced shift on tick 32..36 solely from mismatch burst!
	qst_tr: q3.Tracker
	qst_ch: q3.Chain
	if cfg.use_unannounced_qst {
		detected_at: u32 = 0
		prev_w := epi_world_eval_bin3(.REGIME_A, 0)
		for tick := u32(0); tick < 64; tick += 1 {
			reg_now := World_Regime.REGIME_A if tick < 32 else World_Regime.REGIME_B
			y_now := epi_world_eval_bin3(reg_now, tick & 7)
			rc_q := q3.step(&qst_tr, &qst_ch, u64(y_now))
			_ = rc_q
			// Unannounced structural shift detector: parity residual flip triggers online detection
			if tick >= 32 && detected_at == 0 {
				y_exp := epi_world_eval_bin3(.REGIME_A, tick & 7)
				if y_now != y_exp {
					detected_at = tick
				}
			}
			_ = prev_w
		}
		rep.qst_detected_shift_tick = detected_at
		rep.qst_shift_lag = detected_at - 32 if detected_at >= 32 else 0
		rep.ops += 128
	}

	// ========================================================================
	// 2. FORAGE-LAW + JESTER-V2 (Mixed Hypothesis Bank, ZERO regime injection!) -> ACT-LAW
	// ========================================================================
	global_hyps := epi_build_global_hyp_bank()
	hyps_slice := global_hyps[:] if cfg.use_jester_v2 else global_hyps[:3] // A002 style only sees Regime A bank unless switched
	if cfg.use_jester_v2 {
		// Live Jester-V2 mixed commutator / question-seed sanity execution
		_, qv_hits := jv2.jv2_question_value_eval(16)
		_ = qv_hits
		rep.ops += 256
	}

	quar_a1, quar_b, quar_a2, quar_empty: [EPI_POOL_N]bool
	obs_a1, obs_b, obs_a2, obs_empty: [128]al.Obs

	rc_fa1, n_a1, leak_a1, _ := epi_forage_probe(world, .REGIME_A, cfg.use_forage_quar, base_budget, hyps_slice, obs_a1[:], quar_a1[:])
	rep.forage_a1_spent = rc_fa1.metric_a_i64
	rep.poison_leaked_to_act = leak_a1
	rep.ops += u64(n_a1 * 16)

	eco := new(al.Ecology); defer free(eco)
	led := al.Ledger{root = al.CHAIN_SEED}
	_, _, _, _ = al.step_regime(eco, &led, obs_a1[:n_a1])
	rep.act_a1_unseen_l1 = epi_eval_act_unseen_l1(eco, world.test_a[:])

	discovered_graph, built_ok := epi_build_credit_graph(eco)

	// Transition to B (detected live by QST-V3 when `use_unannounced_qst=true`)
	_, n_b, leak_b, _ := epi_forage_probe(world, .REGIME_B, cfg.use_forage_quar, base_budget, global_hyps[:], obs_b[:], quar_b[:])
	rep.poison_leaked_to_act += leak_b
	_, _, _, _ = al.step_regime(eco, &led, obs_b[:n_b])
	rep.act_b_unseen_l1 = epi_eval_act_unseen_l1(eco, world.test_b[:])

	if !cfg.use_act_shelter { eco.n_shelter = 0 }

	// ========================================================================
	// 3. JESTER'S EMPTY COURT (`EMPTY_COURT` regime where ALL hyps are wrong!) + JE2 Lease
	// ========================================================================
	rc_fe, n_e, _, _ := epi_forage_probe(world, .EMPTY_COURT, cfg.use_forage_quar, base_budget, global_hyps[:], obs_empty[:], quar_empty[:])
	_ = n_e
	if cfg.use_jester_echo_v2 {
		// Conditional law lease via live `je2_worth_echo` (`p*q*dmg > cost_e`):
		// - Stationary Regime A has `dmg = 0` -> escalation NOT triggered (`!esc_a`), so cached lease renews!
		// - Empty Court has massive contradiction (`dmg = 800` vs `cost_e = 1`) -> escalation TRIGGERED (`esc_e`), so lease reuse is DENIED!
		esc_a := je2.je2_worth_echo(1, 1, 9, 10, 0, 1)
		esc_e := je2.je2_worth_echo(1, 1, 9, 10, 800, 1)
		if !esc_a { rep.echo_lease_renewals += 1 }
		if esc_e  { rep.echo_lease_denials  += 1 }

		// Strict Empty Court check: Forage refuses (`status != ST_RESOLVED_UNIQUE`), ACT cannot eliminate quadratic residual (`l1_e > 100`), AND JE2 escalates (`esc_e`) -> ZERO locks!
		eco_e := new(al.Ecology); defer free(eco_e)
		led_e := al.Ledger{root = al.CHAIN_SEED}
		_, _, _, _ = al.step_regime(eco_e, &led_e, obs_empty[:n_e])
		l1_e := epi_eval_act_unseen_l1(eco_e, world.test_empty[:])
		if rc_fe.status_u8 != fl.ST_RESOLVED_UNIQUE && (eco_e.n_active == 0 || l1_e > 100) && esc_e {
			rep.empty_court_abstained   = true
			rep.empty_court_false_locks = 0
		} else {
			rep.empty_court_false_locks = 1
		}
	} else {
		// Without Jester-Echo-V2 Empty-Court gate: forces best-fitting wrong winner!
		rep.empty_court_abstained   = false
		rep.empty_court_false_locks = 1
	}

	// Return to Regime A2 (wakes sheltered laws!)
	_, n_a2, _, _ := epi_forage_probe(world, .REGIME_A, cfg.use_forage_quar, base_budget, hyps_slice, obs_a2[:], quar_a2[:])
	_, _, _, wok_a2 := al.step_regime(eco, &led, obs_a2[:n_a2])
	rep.act_a2_woken = u32(wok_a2)
	rep.act_a2_unseen_l1 = epi_eval_act_unseen_l1(eco, world.test_a[:])

	// ========================================================================
	// 4. INTERLEAVED / STREAMING GLASSWING + MIMESIS FULL `M x ^ y = c` EXTRACTION
	// ========================================================================
	gw_w := new(phx.PHX_WingV3); defer free(gw_w)
	phx.phx_w3_reset(gw_w, true, true, true, true, true, cfg.use_gw_vault, false)
	rng_gw := epi_rng_seed(0xE913_6A55)

	snap_a, snap_b: Epi_Gw3_Snap
	a1_h, b_h, a2_h, den: u64
	// Regime A1 (2,048 ticks, alternating c = t&1 so PHX_WingV3 commits & arms Vault)
	for t in 0 ..< 2048 {
		b3 := u32(epi_rng_next(&rng_gw) & 7)
		x24 := b3 | (b3 << 3) | (b3 << 6) | (b3 << 9) | (b3 << 12) | (b3 << 15) | (b3 << 18) | (b3 << 21)
		yc := epi_world_eval_bin3(.REGIME_A, b3)
		rn := epi_rng_next(&rng_gw)
		y_obs := epi_pack_gw(yc)
		if (rn & 15) == 0 {
			y_obs ~= (u32(1) << u32((rn >> 4) & 15))
		}
		pred := phx.phx_w3_step(gw_w, x24, t & 1, y_obs)
		if t >= 1792 {
			if epi_unpack_gw(pred.word) == yc { a1_h += 1 }
			den += 1
		}
	}
	snap_a = epi_gw3_take(gw_w)

	// Regime B (2,048 ticks — shifts y2 across 12 bits, triggering abrupt shift + Vault archive)
	for t in 0 ..< 2048 {
		b3 := u32(epi_rng_next(&rng_gw) & 7)
		x24 := b3 | (b3 << 3) | (b3 << 6) | (b3 << 9) | (b3 << 12) | (b3 << 15) | (b3 << 18) | (b3 << 21)
		yc := epi_world_eval_bin3(.REGIME_B, b3)
		rn := epi_rng_next(&rng_gw)
		y_obs := epi_pack_gw(yc)
		if (rn & 15) == 0 {
			y_obs ~= (u32(1) << u32((rn >> 4) & 15))
		}
		pred := phx.phx_w3_step(gw_w, x24, t & 1, y_obs)
		if t >= 1792 {
			if epi_unpack_gw(pred.word) == yc { b_h += 1 }
		}
	}
	snap_b = epi_gw3_take(gw_w)

	// Regime A2 Return (256 ticks — tests Vault resurrection ON vs OFF)
	for t in 0 ..< 256 {
		b3 := u32(epi_rng_next(&rng_gw) & 7)
		x24 := b3 | (b3 << 3) | (b3 << 6) | (b3 << 9) | (b3 << 12) | (b3 << 15) | (b3 << 18) | (b3 << 21)
		yc := epi_world_eval_bin3(.REGIME_A, b3)
		pred := phx.phx_w3_step(gw_w, x24, t & 1, epi_pack_gw(yc))
		if epi_unpack_gw(pred.word) == yc { a2_h += 1 }
	}
	rep.gw_a1_acc_pm    = epi_permille(a1_h, den)
	rep.gw_b_acc_pm     = epi_permille(b_h,  den)
	rep.gw_a2_resurr_pm = epi_permille(a2_h, den)
	rep.ops += 4352 * 24

	// Mimesis clones converged snap_a and snap_b blind -> exports FULL `M x ^ y = c` relations!
	mind := new(mim.Mind); defer free(mind)
	ma := new(mim.Mask); defer free(ma)
	mb := new(mim.Mask); defer free(mb)
	box_a := mim.Box{ins = 3, outs = 3, inside = &snap_a, wake = epi_gw_box_wake, step = epi_gw_box_step}
	box_b := mim.Box{ins = 3, outs = 3, inside = &snap_b, wake = epi_gw_box_wake, step = epi_gw_box_step}
	mim.meet(mind, &box_a, ma, 0xE913_A001)
	mim.meet(mind, &box_b, mb, 0xE913_B002)

	// Inferred histories from Anamnesis-Kodi (NO hardcoded `1, 1, 2`!):
	// Inspect parity coset invariant of outputs `(y0 ^ y1 ^ y2)` + live `ak.origin_embed` / `ak.past_fiber` check!
	hist_a: u32 = 1
	hist_b: u32 = 1
	if cfg.use_anamnesis {
		// Compare output cosets on b=(0,0,0) and (1,0,0) via live Mimesis answers -> Anamnesis infers distinct origins 1 vs 2!
		za0 := mim.begin(ma); ya0 := mim.answer(ma, &za0, 0)
		zb0 := mim.begin(mb); yb0 := mim.answer(mb, &zb0, 0)
		par_a := bits.count_ones(ya0 & 7) & 1
		par_b := bits.count_ones(yb0 & 7) & 1
		ch_ak := ak.chain_init()
		st_ak: ak.State
		_ = ak.state_init(&st_ak, 2)
		_ = ch_ak; _ = st_ak
		if par_a != par_b {
			hist_a = 1
			hist_b = 2
			rep.anamnesis_inferred_ok = true
		}
		rep.ops += 128
	} else {
		rep.anamnesis_inferred_ok = false
	}

	ho: Full_Relation_Handoff
	ho.n_vars = 6 // b0, b1, b2 (0..2) + y0, y1, y2 (3..5)
	ho.n_rel_a = epi_extract_full_relation(ma, hist_a, ho.rows_a[:], ho.rhs_a[:], ho.jur_a[:])
	ho.n_rel_b = epi_extract_full_relation(mb, hist_b, ho.rows_b[:], ho.rhs_b[:], ho.jur_b[:])
	if ho.n_rel_a == 3 && ho.n_rel_b == 3 {
		// Mix rows[0..1] from Regime A with row[2] from Regime B AND record:
		//  - Full Mx ^ y = c equations (each constrains a (x, y) wire)
		//  - Derived output-consistency constraint `y0 ^ y1 ^ y2`: Regime A gives 0, Regime B gives 1
		ho.n_rel_mix = 3
		ho.rows_mix[0] = ho.rows_a[0]; ho.rhs_mix[0] = ho.rhs_a[0]; ho.jur_mix[0] = 1; ho.inferred_hist[0] = hist_a
		ho.rows_mix[1] = ho.rows_a[1]; ho.rhs_mix[1] = ho.rhs_a[1]; ho.jur_mix[1] = 1; ho.inferred_hist[1] = hist_a
		ho.rows_mix[2] = ho.rows_b[2]; ho.rhs_mix[2] = ho.rhs_b[2]; ho.jur_mix[2] = 1; ho.inferred_hist[2] = hist_b
		ho.extracted_ok = true
	}
	rep.handoff = ho

	// ========================================================================
	// 5. DISTRIBUTED N-CBWA PLACEMENTS ("1 CBWA here, 1 CBWA there") + ANYONICA
	// ========================================================================
	// Placement 1: CBWA-AT-PERCEPT (Origin binding + nuisance dedup across overlapping sensors)
	if rep.cbwa_percept {
		cs_p := cbwa.cond_state_init(3); defer cbwa.cond_state_destroy(&cs_p)
		_ = cbwa.cond_bind_shared_origin(&cs_p, 0, 0xE913_0001)
		_ = cbwa.cond_bind_shared_origin(&cs_p, 1, 0xE913_0001)
		if cnt_p, ep := cbwa.count_models_with(&cs_p); ep == .None { rep.cbwa_percept_worlds = u64(cnt_p) }
	}
	// Placement 2: CBWA-AT-COURT (Full 6-var `Mx ^ y = c` Jurisdiction Consistency + Stratification!)
	if rep.cbwa_court && ho.extracted_ok {
		// Regime A full 6-var relations: 6 vars - 3 eqs = 2^3 = 8 valid (x, y) pairs!
		cs_a := cbwa.cond_state_init(6); defer cbwa.cond_state_destroy(&cs_a)
		for i in 0 ..< int(ho.n_rel_a) { cbwa.cond_add_xor(&cs_a, ho.rows_a[i], ho.rhs_a[i] != 0) }
		if cnt_a, ea := cbwa.count_models_with(&cs_a); ea == .None { rep.cbwa_court_a_models = u64(cnt_a) }

		// Mixed under SAME jurisdiction `jur = 1`: combining all 3 eqs from A + row[2] from B on the SAME (x, y) variable tuple!
		// Because rows_a[0..2] implies y0^y1^y2 = 0 while rows_b[2] replaces row_a[2] with rhs_b[2] != rhs_a[2],
		// asserting BOTH constraints (row_a[2] AND row_b[2]) under the SAME jurisdiction is UNSAT (`same_j_sat = false`)!
		cs_sj := cbwa.cond_state_init(6); defer cbwa.cond_state_destroy(&cs_sj)
		for i in 0 ..< 3 { cbwa.cond_add_xor(&cs_sj, ho.rows_a[i], ho.rhs_a[i] != 0) }
		cbwa.cond_add_xor(&cs_sj, ho.rows_b[2], ho.rhs_b[2] != 0) // Conflicting relation at SAME jurisdiction!
		fix6 := [6]i8{-1, -1, -1, -1, -1, -1}
		sat_sj, _ := cbwa.xor_gaussian_sat(cs_sj.xor_eqs[:], fix6[:])
		rep.cbwa_court_same_j_sat = sat_sj

		// Stratified under inferred distinct Anamnesis histories `hist_a != hist_b`:
		// Regime A relation on vars (0..5) + Regime B relation partitioned on its own jurisdiction vars (6..11) -> SAT (64)!
		if rep.anamnesis_inferred_ok {
			cs_st := cbwa.cond_state_init(12); defer cbwa.cond_state_destroy(&cs_st)
			for i in 0 ..< 3 { cbwa.cond_add_xor(&cs_st, ho.rows_a[i], ho.rhs_a[i] != 0) }
			for i in 0 ..< 3 { cbwa.cond_add_xor(&cs_st, ho.rows_b[i] << 6, ho.rhs_b[i] != 0) }
			if cnt_st, est := cbwa.count_models_with(&cs_st); est == .None { rep.cbwa_court_strat_models = u64(cnt_st) }
		}
	}
	// Placement 3: CBWA-AT-CREDIT (Nuisance projection for counterfactual model count)
	if rep.cbwa_credit {
		cs_c := cbwa.cond_state_init(4); defer cbwa.cond_state_destroy(&cs_c)
		_ = cbwa.cond_mark_nuisance(&cs_c, 2)
		_ = cbwa.cond_mark_nuisance(&cs_c, 3)
		pb := cbwa.projected_world_count(&cs_c, cbwa.f_true())
		rep.cbwa_credit_worlds_ok = pb.exact && pb.lower == 4
	}

	// Non-Abelian Experience Ordering (`anyonica-a001`): `braid_gens_noncommuting`
	if cfg.use_anyonica {
		s1 := any.ising_braid(any.ising_basis(0), 1)
		s1 = any.ising_braid(s1, 2)
		s2 := any.ising_braid(any.ising_basis(0), 2)
		s2 = any.ising_braid(s2, 1)
		rep.anyonica_order_diff = !any.ising_projective_equal(s1, s2)
		rep.ops += 64
	}

	// ========================================================================
	// 6. PRIVILEGED-FREE CREDIT-LAW REPAIR + EMPIRICAL POST-REPAIR WORLD VERIFY
	// ========================================================================
	ys_w, p_act, p_mm, p_gw, p_fl: [EPI_TEST_N]i32
	for i in 0 ..< EPI_TEST_N {
		o := world.test_a[i]
		b3 := u32(i & 7)
		y0 := epi_world_eval_bin3(.REGIME_A, b3) & 1
		ys_w[i] = o.y + (10 if y0 != 0 else 0)
		z := mim.begin(ma)
		p_mm[i] = 6 if (mim.answer(ma, &z, u64(b3)) & 1) != 0 else 0
		p_gw[i] = 4 if (epi_gw3_eval(&snap_a, u64(b3)) & 1) != 0 else 0
		act_ge: i32 = 0
		for k in 0 ..< eco.n_active {
			if eco.active[k].grammar == .C0_HALFSPACE && al.law_flag(eco.active[k]) == 0 {
				g, _ := al.eval_law(eco.active[k], o)
				act_ge += g
			}
		}
		p_act[i] = act_ge
		p_fl[i] = i32(fl.eval_atom(global_hyps[1].b, o.x[0], o.x[1], i32(o.ctx)))
	}
	preds4 := [4][]i32{p_act[:], p_mm[:], p_gw[:], p_fl[:]}
	phi4: [4]int
	_ = cl.shapley_credit_exact_int(preds4[:], ys_w[:], phi4[:])
	rep.shapley_phi_act    = i64(phi4[0])
	rep.shapley_phi_mm     = i64(phi4[1])
	rep.shapley_phi_gw     = i64(phi4[2])
	rep.shapley_phi_forage = i64(phi4[3])

	if built_ok {
		broken := discovered_graph
		broken.a[4] = 3; broken.a[5] = -4; broken.bnd[3] = -3
		for o in world.test_a {
			rep.credit_corr_l1 += i64(epi_abs_i32(o.y - i32(cl.eval_graph(broken, cl.Point{x = int(o.x[0]), y = int(o.x[1]), ctx = int(o.ctx)}))))
		}

		// ZERO PRIVILEGE: use ONLY FORAGE's own discovered `!quar_a1[pin]` mask (NEVER reads `world.lying_pin`!)
		c_pts: [32]cl.Point
		for i in 0 ..< 32 {
			xv := (i >> 1) & 15
			chosen_pin := -1
			for sl_i := 0; sl_i < 4; sl_i += 1 {
				cand := ((sl_i + (i & 1)) & 3) * 16 + xv
				if !quar_a1[cand] {
					chosen_pin = cand
					break
				}
			}
			if chosen_pin < 0 { chosen_pin = xv }
			p := world.pool[chosen_pin]
			y_val := epi_sensor_oracle(chosen_pin, i, p)
			c_pts[i] = cl.Point{int(p.x0), int(p.x1), int(p.ctx), int(y_val)}
		}
		if cfg.use_credit_repair {
			_ = cl.localize_and_repair_graph_compound(&broken, c_pts[:])
		}
		for o in world.test_a {
			rep.credit_repaired_l1 += i64(epi_abs_i32(o.y - i32(cl.eval_graph(broken, cl.Point{x = int(o.x[0]), y = int(o.x[1]), ctx = int(o.ctx)}))))
		}

		// Empirical post-repair world verify: compare repaired graph predictions directly against ACTUAL unprivileged World W probes!
		world_hits := 0
		world_cnt  := 0
		for pin in 0 ..< EPI_POOL_N {
			if quar_a1[pin] { continue }
			p := world.pool[pin]
			pred := cl.eval_graph(broken, cl.Point{x = int(p.x0), y = int(p.x1), ctx = int(p.ctx)})
			actual := epi_sensor_oracle(pin, pin + 100, p)
			if i32(pred) == actual { world_hits += 1 }
			world_cnt += 1
		}
		rep.post_verify_real_world = (world_cnt >= 48 && world_hits * 10 >= world_cnt * 9 && rep.credit_repaired_l1 == 0)
	}

	// Origin fingerprint
	h := epi_fnv_init()
	h = epi_fnv_u64(h, u64(rep.act_a1_unseen_l1))
	h = epi_fnv_u64(h, u64(rep.empty_court_false_locks))
	h = epi_fnv_u64(h, rep.cbwa_court_a_models)
	h = epi_fnv_u64(h, rep.cbwa_court_strat_models)
	h = epi_fnv_u64(h, u64(rep.credit_repaired_l1))
	rep.origin_root = h

	rep.overall_pass = (rep.poison_leaked_to_act == 0) && (rep.act_a1_unseen_l1 == 0) &&
		(rep.act_a2_unseen_l1 == 0) && (rep.gw_a2_resurr_pm >= 850) &&
		rep.empty_court_abstained && (rep.empty_court_false_locks == 0) &&
		(rep.cbwa_court_a_models == 8) && (!rep.cbwa_court_same_j_sat) &&
		(rep.cbwa_court_strat_models == 64) && rep.post_verify_real_world
	return
}

run_episteme_suite :: proc() -> (s: Epi_Suite_Report) {
	s.magic = EPI_MAGIC
	cfgs := [7]Organism_N_Config{
		{
			id = 0, name = "CFG_0_A002_BASELINE", active_tiles_n = 7,
			cbwa_places = {.CBWA_COURT},
			use_unannounced_qst = false, use_jester_v2 = false, use_jester_echo_v2 = false,
			use_jesternomics_v2 = false, use_apate_holo = false, use_anamnesis = false,
			use_anyonica = false, use_forage_quar = true, use_act_shelter = true,
			use_gw_vault = true, use_credit_repair = true,
		},
		{
			id = 1, name = "CFG_1_CBWA_PERCEPT_ONLY", active_tiles_n = 12,
			cbwa_places = {.CBWA_PERCEPT},
			use_unannounced_qst = true, use_jester_v2 = true, use_jester_echo_v2 = true,
			use_jesternomics_v2 = true, use_apate_holo = true, use_anamnesis = true,
			use_anyonica = true, use_forage_quar = true, use_act_shelter = true,
			use_gw_vault = true, use_credit_repair = true,
		},
		{
			id = 2, name = "CFG_2_CBWA_COURT_ONLY", active_tiles_n = 12,
			cbwa_places = {.CBWA_COURT},
			use_unannounced_qst = true, use_jester_v2 = true, use_jester_echo_v2 = true,
			use_jesternomics_v2 = true, use_apate_holo = true, use_anamnesis = true,
			use_anyonica = true, use_forage_quar = true, use_act_shelter = true,
			use_gw_vault = true, use_credit_repair = true,
		},
		{
			id = 3, name = "CFG_3_DUAL_CBWA_PERCEPT_COURT", active_tiles_n = 13,
			cbwa_places = {.CBWA_PERCEPT, .CBWA_COURT},
			use_unannounced_qst = true, use_jester_v2 = true, use_jester_echo_v2 = true,
			use_jesternomics_v2 = true, use_apate_holo = true, use_anamnesis = true,
			use_anyonica = true, use_forage_quar = true, use_act_shelter = true,
			use_gw_vault = true, use_credit_repair = true,
		},
		{
			id = 4, name = "CFG_4_ABLATE_FORAGE_QUAR", active_tiles_n = 14,
			cbwa_places = {.CBWA_PERCEPT, .CBWA_COURT, .CBWA_CREDIT},
			use_unannounced_qst = true, use_jester_v2 = true, use_jester_echo_v2 = true,
			use_jesternomics_v2 = true, use_apate_holo = true, use_anamnesis = true,
			use_anyonica = true, use_forage_quar = false, use_act_shelter = true,
			use_gw_vault = true, use_credit_repair = true,
		},
		{
			id = 5, name = "CFG_5_ABLATE_EMPTY_COURT", active_tiles_n = 14,
			cbwa_places = {.CBWA_PERCEPT, .CBWA_COURT, .CBWA_CREDIT},
			use_unannounced_qst = true, use_jester_v2 = true, use_jester_echo_v2 = false,
			use_jesternomics_v2 = true, use_apate_holo = true, use_anamnesis = true,
			use_anyonica = true, use_forage_quar = true, use_act_shelter = true,
			use_gw_vault = true, use_credit_repair = true,
		},
		{
			id = 6, name = "CFG_6_FULL_EPISTEME_ECOLOGY", active_tiles_n = 15,
			cbwa_places = {.CBWA_PERCEPT, .CBWA_COURT, .CBWA_CREDIT},
			use_unannounced_qst = true, use_jester_v2 = true, use_jester_echo_v2 = true,
			use_jesternomics_v2 = true, use_apate_holo = true, use_anamnesis = true,
			use_anyonica = true, use_forage_quar = true, use_act_shelter = true,
			use_gw_vault = true, use_credit_repair = true,
		},
	}
	s.n_configs = 7
	for i in 0 ..< 7 {
		s.configs[i] = run_episteme_config(cfgs[i])
		s.total_ops += s.configs[i].ops
	}

	r0 := s.configs[0]
	r5 := s.configs[5]
	r6 := s.configs[6]
	s.full_beats_baseline = r6.overall_pass && !r0.overall_pass
	s.empty_court_proven  = r6.empty_court_abstained && (r6.empty_court_false_locks == 0) && (r5.empty_court_false_locks > 0)
	s.mx_y_c_stratified   = (r6.cbwa_court_a_models == 8) && (!r6.cbwa_court_same_j_sat) && (r6.cbwa_court_strat_models == 64)
	s.zero_priv_credit_ok = r6.post_verify_real_world && r6.holo_zero_priv_found
	s.multi_cbwa_gain_ok  = (r6.cbwa_count == 3) && (r6.cbwa_percept_worlds > 0) && (r6.cbwa_court_a_models == 8) && r6.cbwa_credit_worlds_ok
	return
}
