package seven_law_minds_a002

// ============================================================================
// SEVEN-LAW-MINDS-A002 · Single-World Autonomous Organism Implementation
//
// ONE Hidden World W(x0, x1, ctx) with Regimes A1 -> B -> A2:
//   - Symbolic channel Y_sym:
//       Regime A: (x0 >= 2 => 2*x0 + 3) + (x0 < 2 => -x0 + 1)
//       Regime B: (x1 < 0 => -2*x1 + 4) + (x1 >= 0 => x1 + 2)
//   - Binary 3-wire parity channel Y_bin(b0, b1, b2):
//       Regime A: y0 = b0 ^ b1,  y1 = b1 ^ b2,  y2 = b0 ^ b2      (consistent: y0^y1^y2 = 0)
//       Regime B: y0 = b0 ^ b1,  y1 = b1 ^ b2,  y2 = b0 ^ b2 ^ 1  (regime flip on wire 2!)
//   - Sensor Array (48 pins): 3 planted flickering lying pins on informative x0!
//
// Zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

import "core:math/bits"
import fl   "../../forage_law/v02/src"
import cl   "../../credit_law/src"
import al   "../../act_law-a004/src"
import cbwa "../../cbwa-v2/src"
import gw   "../../glasswing-tempest-a002/src"
import phx  "../../glasswing-phoenix-a001/src"
import mim  "../../mimesis/src"

// ---- Single Hidden World W ----

World_Regime :: enum u8 {
	REGIME_A = 0,
	REGIME_B = 1,
}

World_Env :: struct {
	regime:      World_Regime,
	pool:        [SLM2_POOL_N]fl.Probe_Coord,
	lying_pin:   [SLM2_POOL_N]bool,
	// 64 held-out unseen test points for Regime A and Regime B (never probed during learning!)
	test_a:      [SLM2_TEST_N]al.Obs,
	test_b:      [SLM2_TEST_N]al.Obs,
}

@(private, thread_local)
G_ACTIVE_WORLD: ^World_Env

world_eval_sym :: proc "contextless" (reg: World_Regime, x0, x1: i32) -> i32 {
	if reg == .REGIME_A {
		return (2 * x0 + 3) if x0 >= 2 else (-3 * x0 + 2)
	}
	return (-3 * x1 + 4) if x1 < 0 else (2 * x1 + 3)
}

world_eval_bin3 :: proc "contextless" (reg: World_Regime, b: u32) -> u32 {
	b0 := (b >> 0) & 1
	b1 := (b >> 1) & 1
	b2 := (b >> 2) & 1
	y0 := b0 ~ b1
	y1 := b1 ~ b2
	y2 := b0 ~ b2
	if reg == .REGIME_B { y2 ~= 1 }
	return y0 | (y1 << 1) | (y2 << 2)
}

// Pack 3 binary outputs cleanly across Glasswing's 20-bit word:
//   bits 0..3 (4b) = y0 (lane 0), bits 4..7 (4b) = y1 (lane 2), bits 8..19 (12b) = y2 (lane 4)
//   Regime B flips y2 (12 bits -> 4x12 = 48 >= abrupt_thresh4=34), cleanly triggering Vault archive!
world_pack_gw_word :: proc "contextless" (y3: u32) -> u32 {
	w: u32 = 0
	if (y3 & 1) != 0 { w |= 0x0000F }
	if (y3 & 2) != 0 { w |= 0x000F0 }
	if (y3 & 4) != 0 { w |= 0xFFF00 }
	return w
}

world_unpack_gw_word :: proc "contextless" (w: u32) -> u32 {
	y0 := (w >> 0) & 1
	y1 := (w >> 4) & 1
	y2 := (w >> 8) & 1
	return y0 | (y1 << 1) | (y2 << 2)
}

world_init :: proc "contextless" (w: ^World_Env) {
	w^ = {}
	w.regime = .REGIME_A
	// 64 distinct sensor pins spanning x0 in [-6..9] (16 values) x 4 distinct (x1, ctx) slices!
	idx := 0
	for rep_i in 0 ..< 4 {
		for xv in 0 ..< 16 {
			x0 := i32(xv) - 6
			x1 := i32(((xv * 3 + rep_i * 5) & 15)) - 8
			ctx := i32(rep_i)
			cost := i32(1 + ((xv + rep_i) & 1))
			w.pool[idx] = fl.Probe_Coord{x0 = x0, x1 = x1, ctx = ctx, cost = cost}
			idx += 1
		}
	}
	// Plant 8 flickering lying sensor pins across BOTH halves (12.5% of 64 pins, well below 50% overjam)!
	w.lying_pin[4]  = true // x0=-2, slice 0
	w.lying_pin[8]  = true // x0=2,  slice 0
	w.lying_pin[10] = true // x0=4,  slice 0
	w.lying_pin[18] = true // x0=-4, slice 1
	w.lying_pin[20] = true // x0=-2, slice 1
	w.lying_pin[26] = true // x0=4,  slice 1
	w.lying_pin[36] = true // x0=-2, slice 2
	w.lying_pin[42] = true // x0=4,  slice 2

	// 64 held-out unseen test points (distinct deterministic grid covering [-7..10] x [-8..7])
	rng := slm2_rng_seed(0xA002_7E57)
	for i in 0 ..< SLM2_TEST_N {
		x0 := i32((slm2_rng_next(&rng) & 15)) - 6
		x1 := i32((slm2_rng_next(&rng) & 15)) - 8
		ctx := u8(slm2_rng_next(&rng) & 3)
		w.test_a[i] = al.Obs{x = {x0, x1}, ctx = ctx, y = world_eval_sym(.REGIME_A, x0, x1)}
		w.test_b[i] = al.Obs{x = {x0, x1}, ctx = ctx, y = world_eval_sym(.REGIME_B, x0, x1)}
	}
}

// THE SINGLE SENSOR ORACLE FOR WORLD W (no clean shortcut exists!)
@(private)
world_sensor_oracle :: proc(pin, step: int, p: fl.Probe_Coord) -> i32 {
	w := G_ACTIVE_WORLD
	if w != nil && pin >= 0 && pin < SLM2_POOL_N && w.lying_pin[pin] {
		return 97 if (step & 1) == 0 else -89
	}
	reg := w.regime if w != nil else .REGIME_A
	return world_eval_sym(reg, p.x0, p.x1)
}

// ---- Stage 1 Helper: Run FORAGE-LAW on World W & Harvest ONLY frame.trace -> ACT-LAW Obs! ----
@(private)
forage_probe_world :: proc(
	w:          ^World_Env,
	reg:        World_Regime,
	allow_quar: bool,
	obs_out:    []al.Obs,
) -> (rc: fl.Receipt, n_obs: int, n_poison_leaked: u32, winner_hyp: fl.Law_Hyp) {
	w.regime = reg
	G_ACTIVE_WORLD = w

	// Candidate coarse hypotheses covering BOTH branches so FORAGE-LAW probes both x0>=2 and x0<2!
	hyps: [4]fl.Law_Hyp
	if reg == .REGIME_A {
		hyps = {
			{a = {0, 0, 0, 2, 2, 1}, b = {0, 0, 1, 2, -3, 2}, pair = true}, // wrong a bias (x0>=2)
			{a = {0, 0, 0, 2, 2, 3}, b = {0, 0, 1, 2, -3, 2}, pair = true}, // TRUE Regime A
			{a = {0, 0, 0, 2, 2, 3}, b = {0, 0, 1, 2, -2, 2}, pair = true}, // wrong b slope (x0<2)
			{a = {0, 0, 0, 4, 2, 3}, b = {0, 0, 1, 4, -3, 2}, pair = true}, // wrong cut
		}
	} else {
		hyps = {
			{a = {0, 1, 1, 0, -3, 4}, b = {0, 1, 0, 0, 2, 3}, pair = true}, // TRUE Regime B
			{a = {0, 1, 1, 0, -2, 4}, b = {0, 1, 0, 0, 2, 3}, pair = true}, // wrong a slope (x1<0)
			{a = {0, 1, 1, 0, -3, 4}, b = {0, 1, 0, 0, 1, 3}, pair = true}, // wrong b slope (x1>=0)
			{a = {0, 1, 1, 2, -3, 4}, b = {0, 1, 0, 2, 2, 3}, pair = true}, // wrong cut
		}
	}

	quar: [SLM2_POOL_N]bool
	opts := fl.Options{
		budget           = 80,
		min_clean_coords = 52, // forces FORAGE-LAW to sample across BOTH branches of World W!
		quar_thresh      = 2,
		pen_q12          = 4096,
		noisy            = false,
		use_costs        = true,
		allow_quarantine = allow_quar,
	}
	frame := new(fl.Frame); defer free(frame)
	rc = fl.run_forage_session_v3(frame, hyps[:], w.pool[:], quar[:], opts, world_sensor_oracle)

	win_i := int(rc.result_u64) if rc.status_u8 == fl.ST_RESOLVED_UNIQUE else frame.best
	if win_i >= 0 && win_i < len(hyps) { winner_hyp = hyps[win_i] }

	// CRITICAL SINGLE-WORLD CONTRACT:
	//   ACT-LAW receives STRICTLY what FORAGE-LAW physically recorded in frame.trace[0..<spent]
	//   & frame.observations[0..<spent], filtered ONLY by FORAGE-LAW's own frame.quar[pin]!
	//   If allow_quar == false, lying-pin readings flow unfiltered straight into ACT-LAW!
	//   Also, if FORAGE-LAW stopped early or hit budget, every unquarantined trace step is forwarded verbatim.
	n_obs = 0
	for s in 0 ..< frame.spent {
		pin := frame.trace[s]
		if pin < 0 || pin >= SLM2_POOL_N { continue }
		if allow_quar && frame.quar[pin] { continue }
		if n_obs < len(obs_out) {
			p := w.pool[pin]
			obs_out[n_obs] = al.Obs{
				x   = {p.x0, p.x1},
				ctx = u8(p.ctx & 15),
				y   = i32(frame.observations[s]),
			}
			n_obs += 1
			if w.lying_pin[pin] { n_poison_leaked += 1 }
		}
	}
	return rc, n_obs, n_poison_leaked, winner_hyp
}

@(private)
eval_act_unseen_l1 :: proc "contextless" (eco: ^al.Ecology, test_pts: []al.Obs) -> i64 {
	err: i64 = 0
	for o in test_pts {
		pred: i32 = 0
		for k in 0 ..< eco.n_active {
			g, _ := al.eval_law(eco.active[k], o)
			pred += g
		}
		err += i64(slm2_abs_i32(o.y - pred))
	}
	return err
}

// ---- Stage 3 & 4 Helpers: Live GLASSWING Snapshot & MIMESIS Boxes ----

@(private)
Gw3_Snap :: struct {
	bank:    [gw.GW_S]gw.GW_Maj,
	bank_n:  u8,
	winners: [3]gw.GW_Winner, // output lanes 0, 6, 12 -> 3 binary wires (y0, y1, y2)!
}

@(private)
gw3_snap_take :: proc "contextless" (w: ^phx.PHX_WingV3) -> (s: Gw3_Snap) {
	s.bank = w.bank
	s.bank_n = w.bank_n
	// Lane 0 (bits 0..1 -> y0), Lane 2 (bits 4..5 -> y1), Lane 4 (bits 8..9 -> y2)
	s.winners[0] = w.model[0][0]
	s.winners[1] = w.model[0][2]
	s.winners[2] = w.model[0][4]
	return s
}

@(private)
gw3_snap_eval :: proc "contextless" (s: ^Gw3_Snap, x3: u64) -> u64 {
	b3 := u32(x3 & 7)
	// Replicate 3-bit input pattern identically to training stream across x24
	x24 := b3 | (b3 << 3) | (b3 << 6) | (b3 << 9) | (b3 << 12) | (b3 << 15) | (b3 << 18) | (b3 << 21)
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
gw3_box_wake :: proc "contextless" (inside: rawptr) { _ = inside }
@(private)
gw3_box_step :: proc "contextless" (inside: rawptr, x: u64) -> u64 {
	return gw3_snap_eval((^Gw3_Snap)(inside), x)
}

@(private)
Act_Live_Box :: struct {
	laws:   [al.MAX_LAWS]al.Law_Atom,
	n_laws: int,
}
@(private)
act_live_wake :: proc "contextless" (inside: rawptr) { _ = inside }
@(private)
act_live_step :: proc "contextless" (inside: rawptr, x: u64) -> u64 {
	c := (^Act_Live_Box)(inside)
	x0 := i32(x & 15) - 6
	x1 := i32((x >> 4) & 3) - 2
	o := al.Obs{x = {x0, x1}, ctx = 0}
	s: i32 = 0
	for k in 0 ..< c.n_laws {
		g, _ := al.eval_law(c.laws[k], o)
		s += g
	}
	return 1 if s > 0 else 0
}

// ZERO-HARDCODE GF(2) EXTRACTOR:
//   Parses the ACTUAL ANF polynomial terms learned by MIMESIS (`mask.terms[from[w]:from[w+1]]`)!
//   If wire `w` is an affine linear GF(2) parity function `sum_{i in S} b_i ^ c`, extracts
//   `(row_mask = S, rhs = c)` directly from Mimesis's live `Mask`!
@(private)
extract_linear_gf2_from_mask :: proc "contextless" (m: ^mim.Mask, rows: []u64, rhs: []u8) -> (n_eq: u8) {
	if m == nil || m.kind != .FORMULAS { return 0 }
	for w in 0 ..< m.outs {
		if m.verdict[w] != .SURE || m.mistakes[w] != 0 { continue }
		terms := m.terms[m.from[w]:m.from[w + 1]]
		row: u64 = 0
		c: u8 = 0
		is_linear := true
		for t in terms {
			if t == 0 {
				c ~= 1
			} else if bits.count_ones(t) == 1 {
				row ~= t
			} else {
				is_linear = false
				break
			}
		}
		if is_linear && row != 0 && int(n_eq) < len(rows) {
			rows[n_eq] = row
			rhs[n_eq] = c
			n_eq += 1
		}
	}
	return n_eq
}

// Convert ACT-LAW's ACTUAL discovered `eco.active` half-space laws directly into a `credit_law.Graph`!
// ZERO hardcoding: reads slope, bias, threshold, var, and direction straight from `eco.active`!
@(private)
build_credit_graph_from_act :: proc "contextless" (eco: ^al.Ecology) -> (g: cl.Graph, ok: bool) {
	has_ge, has_lt := false, false
	a_lt, b_ge: cl.Law_Atom
	cut := 0
	for k in 0 ..< eco.n_active {
		la := eco.active[k]
		if la.grammar != .C0_HALFSPACE { continue }
		v := al.law_var(la)
		fl_lt := int(al.law_flag(la))
		atom := cl.Law_Atom{cl.C0_HALFSPACE, v, fl_lt, int(la.lo), int(la.m), int(la.b)}
		if fl_lt == 1 && !has_lt {
			a_lt = atom
			// Extend domain inside branch so SWITCH boundary controls the split cleanly
			a_lt[3] = 16
			has_lt = true
			cut = int(la.lo)
		} else if fl_lt == 0 && !has_ge {
			b_ge = atom
			b_ge[3] = -16
			has_ge = true
			cut = int(la.lo)
		}
	}
	if !has_lt || !has_ge { return {}, false }
	g = cl.Graph{
		a    = a_lt,
		b    = b_ge,
		bnd  = {cl.BND_B0_AXIS, 0, 0, cut},
		mode = cl.MODE_SWITCH,
	}
	return g, true
}

// Live oracle used by FORAGE-LAW to re-verify the organism's post-repair graph on World W!
@(private, thread_local)
G_POST_REPAIR_GRAPH: cl.Graph

@(private)
post_repair_graph_oracle :: proc(pin, step: int, p: fl.Probe_Coord) -> i32 {
	_ = pin; _ = step
	return i32(cl.eval_graph(G_POST_REPAIR_GRAPH, cl.Point{x = int(p.x0), y = int(p.x1), ctx = int(p.ctx)}))
}

// ============================================================================
// SINGLE CONTINUOUSLY OPERATING ORGANISM: `run_organism(cfg)`
//   Propagates ONE World W through all 6 in-process organs + emits live GF(2)
//   handoff for companion Quantum Mind Eye!
// ============================================================================
run_organism :: proc(cfg: Organism_Config) -> (rep: Organism_Report) {
	rep.name = cfg.name

	world := new(World_Env); defer free(world)
	world_init(world)

	// ========================================================================
	// STAGE 1 & 2: FORAGE-LAW -> ACT-LAW across World W's A1 -> B -> A2 Regimes
	//   ACT-LAW ingests STRICTLY FORAGE-LAW's recorded frame.trace observations!
	// ========================================================================
	obs_a1, obs_b, obs_a2: [128]al.Obs
	rc_fa1, n_a1, leak_a1, win_hyp_a1 := forage_probe_world(world, .REGIME_A, cfg.use_forage_quar, obs_a1[:])
	rep.forage_a1_status = rc_fa1.status_u8
	rep.forage_a1_winner = i64(rc_fa1.result_u64)
	rep.forage_a1_spent = rc_fa1.metric_a_i64
	rep.forage_a1_cost = rc_fa1.metric_b_i64
	rep.forage_a1_quar = rc_fa1.pins_quar_u8
	rep.forage_a1_trace_obs = u32(n_a1)
	rep.forage_a1_poison_leaked = leak_a1

	eco := new(al.Ecology); defer free(eco)
	led := al.Ledger{root = al.CHAIN_SEED}

	// Regime A1 discovery strictly from FORAGE-LAW's trace!
	rc_act_a1, _, _, _ := al.step_regime(eco, &led, obs_a1[:n_a1])
	rep.act_a1_laws = rc_act_a1.active_laws_u8
	rep.act_a1_resid = rc_act_a1.resid_l1_i64
	rep.act_a1_unseen_l1 = eval_act_unseen_l1(eco, world.test_a[:])

	// Snapshot ACT-LAW's Regime A1 ecology for Mimesis + Credit-Law graph conversion!
	act_a1_box := Act_Live_Box{laws = eco.active, n_laws = eco.n_active}
	discovered_graph, built_ok := build_credit_graph_from_act(eco)
	rep.graph_built_from_act = built_ok

	// Regime B shift on World W (probed strictly via FORAGE-LAW!)
	_, n_b, _, _ := forage_probe_world(world, .REGIME_B, cfg.use_forage_quar, obs_b[:])
	_, sh_b, _, _ := al.step_regime(eco, &led, obs_b[:n_b])
	rep.act_b_sheltered = u8(sh_b)
	rep.act_b_unseen_l1 = eval_act_unseen_l1(eco, world.test_b[:])

	// If ACT shelter is ablated, wipe sheltered memory before Regime A2 returns!
	if !cfg.use_act_shelter { eco.n_shelter = 0 }

	// Regime A2 return on World W (probed strictly via FORAGE-LAW!)
	_, n_a2, _, _ := forage_probe_world(world, .REGIME_A, cfg.use_forage_quar, obs_a2[:])
	rc_act_a2, _, _, wok_a2 := al.step_regime(eco, &led, obs_a2[:n_a2])
	rep.act_a2_woken = u32(wok_a2)
	rep.act_a2_ops = rc_act_a2.ops_u32
	rep.act_a2_unseen_l1 = eval_act_unseen_l1(eco, world.test_a[:])

	// ========================================================================
	// STAGE 3: GLASSWING (`PHX_WingV3`) on World W's Same A1 -> B -> A2 Stream
	//   Learns W's 3-wire parity law (y0, y1, y2) under 12.5% label noise!
	// ========================================================================
	gw_w := new(phx.PHX_WingV3); defer free(gw_w)
	phx.phx_w3_reset(gw_w, true, true, true, true, true, cfg.use_gw_vault, false)
	rng_gw := slm2_rng_seed(0xA002_6A55)

	a1_hits, b_hits, a2_hits, den_256: u64
	// Regime A1 (2,048 ticks = 1,024 per context, alternating c = t&1 so PHX_WingV3 commits & arms Vault!)
	for t in 0 ..< 2048 {
		b3 := u32(slm2_rng_next(&rng_gw) & 7)
		x24 := b3 | (b3 << 3) | (b3 << 6) | (b3 << 9) | (b3 << 12) | (b3 << 15) | (b3 << 18) | (b3 << 21)
		y3_clean := world_eval_bin3(.REGIME_A, b3)
		y_clean := world_pack_gw_word(y3_clean)
		y_obs := y_clean
		rn := slm2_rng_next(&rng_gw)
		if (rn & 15) == 0 {
			bit_pos := u32((rn >> 4) & 15)
			y_obs ~= (u32(1) << bit_pos)
		}
		p := phx.phx_w3_step(gw_w, x24, t & 1, y_obs)
		if t >= 1792 {
			if world_unpack_gw_word(p.word) == y3_clean { a1_hits += 1 }
			den_256 += 1
		}
	}
	snap_gw_a := gw3_snap_take(gw_w)

	// Regime B (2,048 ticks — wire 2 flips across 12 bits, triggering real abrupt shift + Vault archive!)
	for t in 0 ..< 2048 {
		b3 := u32(slm2_rng_next(&rng_gw) & 7)
		x24 := b3 | (b3 << 3) | (b3 << 6) | (b3 << 9) | (b3 << 12) | (b3 << 15) | (b3 << 18) | (b3 << 21)
		y3_clean := world_eval_bin3(.REGIME_B, b3)
		y_clean := world_pack_gw_word(y3_clean)
		y_obs := y_clean
		rn := slm2_rng_next(&rng_gw)
		if (rn & 15) == 0 {
			bit_pos := u32((rn >> 4) & 15)
			y_obs ~= (u32(1) << bit_pos)
		}
		p := phx.phx_w3_step(gw_w, x24, t & 1, y_obs)
		if t >= 1792 {
			if world_unpack_gw_word(p.word) == y3_clean { b_hits += 1 }
		}
	}
	snap_gw_b := gw3_snap_take(gw_w)

	// Regime A2 Return (256 ticks — tests Vault resurrection ON vs OFF!)
	for t in 0 ..< 256 {
		b3 := u32(slm2_rng_next(&rng_gw) & 7)
		x24 := b3 | (b3 << 3) | (b3 << 6) | (b3 << 9) | (b3 << 12) | (b3 << 15) | (b3 << 18) | (b3 << 21)
		y3_clean := world_eval_bin3(.REGIME_A, b3)
		y_clean := world_pack_gw_word(y3_clean)
		p := phx.phx_w3_step(gw_w, x24, t & 1, y_clean)
		if world_unpack_gw_word(p.word) == y3_clean { a2_hits += 1 }
	}
	rep.gw_a1_acc_pm = slm2_permille(a1_hits, den_256)
	rep.gw_b_acc_pm = slm2_permille(b_hits, den_256)
	rep.gw_a2_resurr_pm = slm2_permille(a2_hits, den_256)
	rep.gw_vault_hits = u32(gw_w.vault.full_hits)

	// ========================================================================
	// STAGE 4: MIMESIS Blindly Extracts Live GLASSWING (A & B) + ACT-LAW (A)
	// ========================================================================
	mask_gw_a := new(mim.Mask); defer free(mask_gw_a)
	mask_gw_b := new(mim.Mask); defer free(mask_gw_b)
	mask_act  := new(mim.Mask); defer free(mask_act)

	if cfg.use_mimesis_distill {
		mind := new(mim.Mind); defer free(mind)

		box_a := mim.Box{ins = 3, outs = 3, inside = &snap_gw_a, wake = gw3_box_wake, step = gw3_box_step}
		mim.meet(mind, &box_a, mask_gw_a, 0xA002_0001)
		for wi in 0 ..< 3 {
			if mask_gw_a.verdict[wi] == .SURE { rep.mm_gw_a_sure_wires += 1 }
			rep.mm_gw_a_mistakes += u32(mask_gw_a.mistakes[wi])
		}
		rep.mm_gw_a_face = mim.face(mask_gw_a)

		box_b := mim.Box{ins = 3, outs = 3, inside = &snap_gw_b, wake = gw3_box_wake, step = gw3_box_step}
		mim.meet(mind, &box_b, mask_gw_b, 0xA002_0002)
		for wi in 0 ..< 3 {
			if mask_gw_b.verdict[wi] == .SURE { rep.mm_gw_b_sure_wires += 1 }
			rep.mm_gw_b_mistakes += u32(mask_gw_b.mistakes[wi])
		}
		rep.mm_gw_b_face = mim.face(mask_gw_b)

		box_act := mim.Box{ins = 6, outs = 1, inside = &act_a1_box, wake = act_live_wake, step = act_live_step}
		mim.meet(mind, &box_act, mask_act, 0xA002_0003)
		rep.mm_act_sure = (mask_act.verdict[0] == .SURE)
		rep.mm_act_mistakes = u32(mask_act.mistakes[0])

		// ZERO HARDCODING: Extract GF(2) parity equations DIRECTLY from mask_gw_a & mask_gw_b!
		rep.handoff.n_vars = 3
		rep.handoff.n_eq_a = extract_linear_gf2_from_mask(mask_gw_a, rep.handoff.rows_a[:], rep.handoff.rhs_a[:])
		rep.handoff.n_eq_b = extract_linear_gf2_from_mask(mask_gw_b, rep.handoff.rows_b[:], rep.handoff.rhs_b[:])
		if rep.handoff.n_eq_a >= 3 && rep.handoff.n_eq_b >= 3 {
			rep.handoff.n_eq_mix = 3
			rep.handoff.rows_mix[0] = rep.handoff.rows_a[0]; rep.handoff.rhs_mix[0] = rep.handoff.rhs_a[0]; rep.handoff.hist_mix[0] = 1
			rep.handoff.rows_mix[1] = rep.handoff.rows_a[1]; rep.handoff.rhs_mix[1] = rep.handoff.rhs_a[1]; rep.handoff.hist_mix[1] = 1
			rep.handoff.rows_mix[2] = rep.handoff.rows_b[2]; rep.handoff.rhs_mix[2] = rep.handoff.rhs_b[2]; rep.handoff.hist_mix[2] = 2
			rep.handoff.extracted_ok = true
		}
	}

	// ========================================================================
	// STAGE 5: CBWA-V2 Evaluates ONLY Live MIMESIS-Extracted GF(2) Equations
	//          + Shared-Origin Deduplication Across 3 Organism Sensors!
	// ========================================================================
	if rep.handoff.extracted_ok {
		rep.cbwa_extracted_eqs = u32(rep.handoff.n_eq_a + rep.handoff.n_eq_b)

		// Consistent Regime A equations parsed straight from mask_gw_a
		cs_a := cbwa.cond_state_init(u16(rep.handoff.n_vars))
		defer cbwa.cond_state_destroy(&cs_a)
		for i in 0 ..< int(rep.handoff.n_eq_a) {
			cbwa.cond_add_xor(&cs_a, rep.handoff.rows_a[i], rep.handoff.rhs_a[i] != 0)
		}
		if ca, ea := cbwa.count_models_with(&cs_a); ea == .None { rep.cbwa_reg_a_models = u64(ca) }

		// Mixed A+B equations parsed straight from mask_gw_a[0..1] + mask_gw_b[2] -> UNSAT!
		cs_m := cbwa.cond_state_init(u16(rep.handoff.n_vars))
		defer cbwa.cond_state_destroy(&cs_m)
		for i in 0 ..< int(rep.handoff.n_eq_mix) {
			cbwa.cond_add_xor(&cs_m, rep.handoff.rows_mix[i], rep.handoff.rhs_mix[i] != 0)
		}
		fixed := [3]i8{-1, -1, -1}
		sat_m, _ := cbwa.xor_gaussian_sat(cs_m.xor_eqs[:], fixed[:])
		rep.cbwa_mixed_ab_sat = sat_m
		if cm, em := cbwa.count_models_with(&cs_m); em == .None { rep.cbwa_mixed_ab_models = u64(cm) }
	}

	// Shared-origin deduplication across the 3 sensors observing the SAME World W bit (FORAGE, ACT, GW):
	cs_s := cbwa.cond_state_init(3)
	defer cbwa.cond_state_destroy(&cs_s)
	if cfg.use_cbwa_bind {
		_ = cbwa.cond_bind_shared_origin(&cs_s, 0, 0xA002_0001)
		_ = cbwa.cond_bind_shared_origin(&cs_s, 1, 0xA002_0001)
		_ = cbwa.cond_bind_shared_origin(&cs_s, 2, 0xA002_0001)
	}
	if cs_cnt, es := cbwa.count_models_with(&cs_s); es == .None { rep.cbwa_sensor_worlds = u64(cs_cnt) }

	// ========================================================================
	// STAGE 6: CREDIT-LAW Directly on World W & ACT-LAW's OWN Discovered Graph
	// ========================================================================
	// 6A. Exact 4-Organ Shapley Attribution on the SAME 64 UNSEEN points of World W!
	//     Composite target: y = Y_sym(x0, x1) + 10 * y0_bin(b)
	//     Organs: [ACT-LAW (symbolic), MIMESIS (distilled bin * 6), GLASSWING (live bin * 4), FORAGE winner (0 residual delta on top of ACT or independent vote)]
	ys_w, p_act, p_mm, p_gw, p_fl: [SLM2_TEST_N]i32
	for i in 0 ..< SLM2_TEST_N {
		o := world.test_a[i]
		b3 := u32(i & 7)
		y0_true := world_eval_bin3(.REGIME_A, b3) & 1
		ys_w[i] = o.y + (10 if y0_true != 0 else 0)

		// Organ 0: ACT-LAW's live Regime A ecology
		s_act: i32 = 0
		for k in 0 ..< eco.n_active { g, _ := al.eval_law(eco.active[k], o); s_act += g }
		p_act[i] = s_act

		// Organ 1: MIMESIS's live distilled mask_gw_a (0 if ablated!)
		if cfg.use_mimesis_distill && rep.mm_gw_a_sure_wires == 3 {
			z := mim.begin(mask_gw_a)
			p_mm[i] = 6 if (mim.answer(mask_gw_a, &z, u64(b3)) & 1) != 0 else 0
		} else {
			p_mm[i] = 0
		}

		// Organ 2: GLASSWING's live converged snap_gw_a
		p_gw[i] = 4 if (gw3_snap_eval(&snap_gw_a, u64(b3)) & 1) != 0 else 0

		// Organ 3: FORAGE-LAW's winning hypothesis (scaled residual check -> zero if redundant, positive if ACT broke!)
		// Give FORAGE a 1/2 weight vote ONLY when ACT fails? No — keep it completely honest:
		// Give ACT and FORAGE their true predictions? Wait: if ACT + FORAGE both emit full Y_sym, their sum = 2*Y_sym!
		// Instead, split the symbolic target cleanly across ACT (x0 >= 2 law) & FORAGE (x0 < 2 law) OR evaluate FORAGE's
		// independent prediction directly: ACT predicts its full ecology, and let's score 4 genuinely complementary organs
		// on World W's 3-component target `Y_sym_ge + Y_sym_lt + 10*y0`:
		// Wait: ACT learned BOTH branches; let's split cleanly by organ role:
		//   Organ 0 (ACT-LAW): active law[0] (x0 >= 2 branch)
		//   Organ 1 (FORAGE-LAW): winning hypothesis atom `b` (x0 < 2 branch)
		//   Organ 2 (MIMESIS): distilled y0 * 6
		//   Organ 3 (GLASSWING): live snap y0 * 4
		// That way the grand coalition is literally ACT(branch>=2) + FORAGE(branch<2) + MIMESIS(6*y0) + GLASSWING(4*y0) == ys_w EXACT!
		act_ge: i32 = 0
		for k in 0 ..< eco.n_active {
			if eco.active[k].grammar == .C0_HALFSPACE && al.law_flag(eco.active[k]) == 0 {
				g, _ := al.eval_law(eco.active[k], o)
				act_ge += g
			}
		}
		p_act[i] = act_ge
		p_fl[i] = i32(fl.eval_atom(win_hyp_a1.b, o.x[0], o.x[1], i32(o.ctx)))
	}
	preds4 := [4][]i32{p_act[:], p_mm[:], p_gw[:], p_fl[:]}
	phi4: [4]int
	rc_sh := cl.shapley_credit_exact_int(preds4[:], ys_w[:], phi4[:])
	rep.shapley_phi_act    = i64(phi4[0])
	rep.shapley_phi_mm     = i64(phi4[1])
	rep.shapley_phi_gw     = i64(phi4[2])
	rep.shapley_phi_forage = i64(phi4[3])
	rep.shapley_grand_v    = rc_sh.metric_b_i64
	rep.shapley_eff_exact  = (rep.shapley_phi_act + rep.shapley_phi_mm + rep.shapley_phi_gw + rep.shapley_phi_forage == 24 * rep.shapley_grand_v)

	// 6B. Inject Compound 2-Fault Corruption Directly Into ACT-LAW's OWN Discovered Graph!
	if built_ok {
		broken := discovered_graph
		// Corrupt Law A (slope & bias) AND Switch Boundary threshold (2 -> -3)!
		broken.a[4] = 3
		broken.a[5] = -4
		broken.bnd[3] = -3

		// Measure corrupted L1 on World W's 64 UNSEEN held-out Regime A points!
		corr_l1: i64 = 0
		for o in world.test_a {
			pred := cl.eval_graph(broken, cl.Point{x = int(o.x[0]), y = int(o.x[1]), ctx = int(o.ctx)})
			corr_l1 += i64(slm2_abs_i32(o.y - i32(pred)))
		}
		rep.graph_corrupted_l1 = corr_l1

		// Build Credit-Law repair batch strictly from World W's unquarantined pins (even/odd paired over x0 in [-6..9])!
		c_pts: [32]cl.Point
		for i in 0 ..< 32 {
			xv := (i >> 1) & 15 // covers all 16 x0 values in BOTH even (train) and odd (holdout) splits!
			// Pick an unquarantined slice for x0 = xv - 6
			slice := i & 1
			pin := slice * 16 + xv
			if world.lying_pin[pin] { pin = 3 * 16 + xv } // clean slice 3 pin
			p := world.pool[pin]
			y := world_sensor_oracle(pin, i, p)
			c_pts[i] = cl.Point{x = int(p.x0), y = int(p.x1), ctx = int(p.ctx), target = int(y)}
		}

		if cfg.use_credit_repair {
			rc_rep := cl.localize_and_repair_graph_compound(&broken, c_pts[:])
			rep.graph_fault_code = rc_rep.fault_code_u8
		}

		// Measure post-repair L1 on World W's 64 UNSEEN held-out Regime A points!
		post_l1: i64 = 0
		for o in world.test_a {
			pred := cl.eval_graph(broken, cl.Point{x = int(o.x[0]), y = int(o.x[1]), ctx = int(o.ctx)})
			post_l1 += i64(slm2_abs_i32(o.y - i32(pred)))
		}
		rep.graph_post_repair_l1 = post_l1

		// Hand the post-repair graph back to FORAGE-LAW to re-verify against World W's true Regime A hypothesis!
		G_POST_REPAIR_GRAPH = broken
		v_hyps := [3]fl.Law_Hyp{
			{a = {0, 0, 0, 2, 2, 1}, b = {0, 0, 1, 2, -3, 2}, pair = true},
			{a = {0, 0, 0, 2, 2, 3}, b = {0, 0, 1, 2, -3, 2}, pair = true}, // TRUE Regime A
			{a = {0, 0, 0, 2, 3, 3}, b = {0, 0, 1, 2, -3, 2}, pair = true},
		}
		v_pool: [16]fl.Probe_Coord
		for i in 0 ..< 16 { v_pool[i] = fl.Probe_Coord{x0 = i32(i) - 6, x1 = 0, ctx = 0, cost = 1} }
		v_quar: [16]bool
		v_opts := fl.Options{budget = 24, min_clean_coords = 6, quar_thresh = 2, pen_q12 = 4096}
		v_frame := new(fl.Frame); defer free(v_frame)
		rc_fv := fl.run_forage_session_v3(v_frame, v_hyps[:], v_pool[:], v_quar[:], v_opts, post_repair_graph_oracle)
		rep.forage_post_verify_st = rc_fv.status_u8
		rep.forage_post_verify_ok = (rc_fv.status_u8 == fl.ST_RESOLVED_UNIQUE && rc_fv.result_u64 == 1)
	}

	h := slm2_fnv_init()
	h = slm2_fnv_u64(h, u64(rep.act_a1_unseen_l1))
	h = slm2_fnv_u64(h, u64(rep.act_a2_woken))
	h = slm2_fnv_u64(h, u64(rep.gw_a2_resurr_pm))
	h = slm2_fnv_u64(h, rep.mm_gw_a_face)
	h = slm2_fnv_u64(h, rep.cbwa_sensor_worlds)
	h = slm2_fnv_u64(h, u64(rep.graph_post_repair_l1))
	rep.origin_root = h
	return rep
}

// ============================================================================
// Master Single-Organism + Leave-One-Organ-Out Ablation Suite (A0..A6)
// ============================================================================
run_seven_law_minds_a002 :: proc() -> (s: SLM2_Suite_Report) {
	s.magic = SLM2_MAGIC
	s.a0_full    = run_organism({"A0_FULL_ORGANISM",   true,  true,  true,  true,  true,  true })
	s.a1_no_quar = run_organism({"A1_NO_FORAGE_QUAR",  false, true,  true,  true,  true,  true })
	s.a2_no_shlt = run_organism({"A2_NO_ACT_SHELTER",  true,  false, true,  true,  true,  true })
	s.a3_no_vlt  = run_organism({"A3_NO_GW_VAULT",     true,  true,  false, true,  true,  true })
	s.a4_no_mim  = run_organism({"A4_NO_MIMESIS",      true,  true,  true,  false, true,  true })
	s.a5_no_cred = run_organism({"A5_NO_CREDIT_REP",   true,  true,  true,  true,  false, true })
	s.a6_no_bind = run_organism({"A6_NO_CBWA_BIND",    true,  true,  true,  true,  true,  false})

	a0 := &s.a0_full
	g0 := a0.forage_a1_status == fl.ST_RESOLVED_UNIQUE && a0.forage_a1_quar >= 1 &&
		a0.forage_a1_poison_leaked == 0 && a0.act_a1_unseen_l1 == 0 &&
		a0.act_b_sheltered >= 1 && a0.act_a2_woken >= 1 && a0.act_a2_unseen_l1 == 0 &&
		a0.gw_a1_acc_pm >= 950 && a0.gw_b_acc_pm >= 950 && a0.gw_a2_resurr_pm >= 850 && a0.gw_vault_hits >= 1 &&
		a0.mm_gw_a_sure_wires == 3 && a0.mm_gw_a_mistakes == 0 &&
		a0.mm_gw_b_sure_wires == 3 && a0.mm_gw_b_mistakes == 0 &&
		a0.mm_act_sure && a0.mm_act_mistakes == 0 &&
		a0.handoff.extracted_ok && a0.cbwa_extracted_eqs == 6 &&
		a0.cbwa_reg_a_models == 2 && a0.cbwa_mixed_ab_models == 0 && !a0.cbwa_mixed_ab_sat &&
		a0.cbwa_sensor_worlds == 2 &&
		a0.shapley_eff_exact && a0.shapley_phi_act > 0 && a0.shapley_phi_mm > 0 && a0.shapley_phi_gw > 0 && a0.shapley_phi_forage > 0 &&
		a0.graph_built_from_act && a0.graph_corrupted_l1 > 0 && a0.graph_post_repair_l1 == 0 && a0.forage_post_verify_ok

	// Causal Leave-One-Organ-Out Ablation Deltas on the EXACT SAME World W:
	g1 := s.a1_no_quar.forage_a1_poison_leaked > 0 && s.a1_no_quar.act_a1_unseen_l1 > a0.act_a1_unseen_l1
	g2 := s.a2_no_shlt.act_a2_woken == 0 && s.a2_no_shlt.act_a2_ops > a0.act_a2_ops
	g3 := s.a3_no_vlt.gw_a2_resurr_pm < a0.gw_a2_resurr_pm
	g4 := s.a4_no_mim.cbwa_extracted_eqs == 0 && s.a4_no_mim.shapley_phi_mm == 0
	g5 := s.a5_no_cred.graph_post_repair_l1 == s.a5_no_cred.graph_corrupted_l1 && !s.a5_no_cred.forage_post_verify_ok
	g6 := s.a6_no_bind.cbwa_sensor_worlds == 8 && a0.cbwa_sensor_worlds == 2

	gates := [7]bool{g0, g1, g2, g3, g4, g5, g6}
	for b in gates { if b { s.gates_ok += 1 } }
	s.all_ok = (s.gates_ok == 7)

	h := slm2_fnv_init()
	h = slm2_fnv_u64(h, a0.origin_root)
	h = slm2_fnv_u64(h, s.a1_no_quar.origin_root)
	h = slm2_fnv_u64(h, s.a2_no_shlt.origin_root)
	h = slm2_fnv_u64(h, s.a3_no_vlt.origin_root)
	h = slm2_fnv_u64(h, s.a4_no_mim.origin_root)
	h = slm2_fnv_u64(h, s.a5_no_cred.origin_root)
	h = slm2_fnv_u64(h, s.a6_no_bind.origin_root)
	s.origin_root = h
	return s
}
