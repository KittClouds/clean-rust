package mallabor_a002

// ML2-G3: Sleeping Clocks — Temporal acquisition, productive stillness, dishonest signals, Wolf recovery.
// Zero floats. Strictly pre-step signal/action resolution, then advance 1 tick.

Clock_Gate_Kind :: enum u8 {
	Sleeping  = 0, // opens t >= 4
	Breathing = 1, // opens t mod 5 == 4
	Shy       = 2, // opens after 3 consecutive W
	Listening = 3, // opens after exact W, P, W
	Dead      = 4, // never opens
	Lying     = 5, // blinks at t mod 3 == 2, never opens
	Delay_40  = 6, // matches Dead closed signals across 0..12, opens at t >= 40
	Deceptive_Silence = 7, // opens t >= 6 with NO signal (X2 exploration!)
}

CLOCK_GATE_NAMES := [8]string{
	"Sleeping", "Breathing", "Shy", "Listening",
	"Dead", "Lying", "Delay_40", "Deceptive_Silence",
}

Clock_Act :: enum u8 { Wait = 0, Probe = 1, Cross = 2 }

Clock_Agent_Kind :: enum u8 {
	Impatient_3     = 0,
	Capped_8_Waiter = 1,
	TwoClock_Auditor = 2, // scripted comparator knowing WPW!
	Natural_Seeker  = 3, // unchanged natural Seeker (NO WPW spoiler!)
}

CLOCK_AGENT_NAMES := [4]string{"Impatient_3", "Capped_8_Waiter", "TwoClock_Auditor", "Natural_Seeker"}

Clock_Run_Row :: struct {
	gate:         Clock_Gate_Kind,
	agent:        Clock_Agent_Kind,
	crossed:      bool,
	censored:     bool,
	cross_tick:   int,
	total_cost:   int,
	bumps:        int,
	waits:        int,
	probes:       int,
	missed_wins:  int,
}

Wolf_Result :: struct {
	policy:       string,
	crossed:      bool,
	cross_tick:   int,
	bumps:        int,
	total_cost:   int,
	opp_loss:     int,
}

Clocks_Report :: struct {
	all_fixtures_ok:      bool,
	cw_at_3_bumps:        bool,
	wc_at_3_crosses:      bool,
	dead_eq_delay40_0_12: bool,
	grid:                 [24]Clock_Run_Row, // 6 gates x 4 agents (horizon 30)
	wolf_perm_distrust:   Wolf_Result,
	wolf_exp_backoff_2k:  Wolf_Result,
	wolf_deceptive_sil:   Wolf_Result,
	wolf_persistent_lie:  Wolf_Result,
	interrupted_passive_open: bool,
	interrupted_streak_open:  bool,
	fresh_breathing:      Clock_Run_Row,
}

Clock_Env :: struct {
	kind:          Clock_Gate_Kind,
	consec_w:      int,
	hist0:         Clock_Act,
	hist1:         Clock_Act,
	hist2:         Clock_Act,
	hist_len:      int,
	listening_armed: bool,
}

@(private)
clk_is_open :: proc "contextless" (e: ^Clock_Env, t: int) -> bool {
	switch e.kind {
	case .Sleeping:          return t >= 4
	case .Breathing:         return (t % 5) == 4
	case .Shy:               return e.consec_w >= 3
	case .Listening:         return e.listening_armed
	case .Dead:              return false
	case .Lying:             return false
	case .Delay_40:          return t >= 40
	case .Deceptive_Silence: return t >= 6
	}
	return false
}

@(private)
clk_signal :: proc "contextless" (e: ^Clock_Env, t: int) -> bool {
	switch e.kind {
	case .Lying:             return (t % 3) == 2
	case .Deceptive_Silence: return false
	case .Sleeping, .Breathing, .Shy, .Listening, .Dead, .Delay_40:
		return clk_is_open(e, t)
	}
	return false
}

@(private)
clk_step :: proc "contextless" (e: ^Clock_Env, t: int, act: Clock_Act) -> (crossed: bool, cost: int, bumped: bool) {
	open_now := clk_is_open(e, t)
	switch act {
	case .Wait:
		cost = 1
		e.consec_w += 1
	case .Probe:
		cost = 1
		e.consec_w = 0
	case .Cross:
		e.consec_w = 0
		if open_now { return true, 2, false }
		cost = 3; bumped = true
	}
	// Track exact trailing 3-action motif for Listening (W, P, W)
	e.hist0 = e.hist1; e.hist1 = e.hist2; e.hist2 = act
	if e.hist_len < 3 do e.hist_len += 1
	if e.hist_len == 3 && e.hist0 == .Wait && e.hist1 == .Probe && e.hist2 == .Wait {
		e.listening_armed = true
	}
	return false, cost, bumped
}

@(private)
clk_run_one :: proc(gate: Clock_Gate_Kind, agent: Clock_Agent_Kind, horizon: int, seed: u64) -> Clock_Run_Row {
	e := Clock_Env{kind = gate}
	row := Clock_Run_Row{gate = gate, agent = agent, cross_tick = -1}
	backoff_until := 0
	k_false := 0
	attempts := 0
	rng := ml_rng_init(seed)

	for t := 0; t < horizon; t += 1 {
		sig := clk_signal(&e, t)
		was_open := clk_is_open(&e, t)
		act := Clock_Act.Wait
		switch agent {
		case .Impatient_3:
			if attempts < 3 { act = .Cross; attempts += 1 }
			else { act = .Wait }
		case .Capped_8_Waiter:
			if t < 8 { act = .Wait }
			else if sig { act = .Cross }
			else { act = .Wait }
		case .TwoClock_Auditor:
			// Scripted comparator that explicitly knows W,P,W!
			if sig && t >= backoff_until { act = .Cross }
			else if t == 0 { act = .Wait }
			else if t == 1 { act = .Probe }
			else if t == 2 { act = .Wait }
			else if t == 3 { act = .Cross }
			else { act = .Wait }
		case .Natural_Seeker:
			// Strictly blind natural Seeker (NO WPW spoiler!): waits gently, tries on signal respecting 2^k backoff, occasional probe
			if sig && t >= backoff_until {
				act = .Cross
			} else if t == 3 || (t % 9 == 4 && ml_rng_range(&rng, 2) == 0) {
				act = .Probe
			} else {
				act = .Wait
			}
		}
		cr, co, bmp := clk_step(&e, t, act)
		row.total_cost += co
		if act == .Wait do row.waits += 1
		if act == .Probe do row.probes += 1
		if bmp {
			row.bumps += 1
			if sig {
				k_false += 1
				backoff_until = t + 1 + (1 << uint(min(k_false, 4)))
			}
		}
		if was_open && !cr do row.missed_wins += 1
		if cr {
			row.crossed = true
			row.cross_tick = t + 1
			return row
		}
	}
	row.censored = true
	return row
}

// Wolf gate: falsely signals at t=2 and t=5, truly opens & signals from t >= 8!
@(private)
clk_run_wolf :: proc(perm_distrust: bool, deceptive_sil: bool, persistent_lie: bool, horizon: int) -> Wolf_Result {
	res := Wolf_Result{cross_tick = -1}
	res.policy = "Permanent_Distrust" if perm_distrust else ("Deceptive_Silence_Backoff" if deceptive_sil else ("Persistent_Lie_Backoff" if persistent_lie else "Exp_Backoff_2k"))
	distrusted := false
	backoff_until := 0
	k_false := 0
	for t := 0; t < horizon; t += 1 {
		open_now := false
		sig := false
		if persistent_lie {
			open_now = false; sig = (t % 3 == 2)
		} else if deceptive_sil {
			open_now = (t >= 6); sig = false
		} else {
			open_now = (t >= 8)
			sig = (t == 2 || t == 5 || t >= 8)
		}
		act := Clock_Act.Wait
		if !distrusted && sig && t >= backoff_until {
			act = .Cross
		}
		if act == .Cross {
			if open_now {
				res.total_cost += 2
				res.crossed = true
				res.cross_tick = t + 1
				return res
			} else {
				res.total_cost += 3
				res.bumps += 1
				k_false += 1
				if perm_distrust {
					distrusted = true
				} else {
					backoff_until = t + 1 + (1 << uint(min(k_false, 4)))
				}
			}
		} else {
			res.total_cost += 1
			if open_now do res.opp_loss += 1
		}
	}
	return res
}

ml2_run_clocks :: proc() -> Clocks_Report {
	r: Clocks_Report

	// Verify exact Sleeping t=3 boundary: CW bumps, WC crosses!
	ecw := Clock_Env{kind = .Sleeping}
	_, _, bmp1 := clk_step(&ecw, 3, .Cross)
	_, _, _ = clk_step(&ecw, 4, .Wait)
	r.cw_at_3_bumps = bmp1

	ewc := Clock_Env{kind = .Sleeping}
	_, _, _ = clk_step(&ewc, 3, .Wait)
	cr2, _, _ := clk_step(&ewc, 4, .Cross)
	r.wc_at_3_crosses = cr2

	// Verify Dead == Delay_40 across t=0..12
	ed := Clock_Env{kind = .Dead}; ed40 := Clock_Env{kind = .Delay_40}
	same := true
	for t in 0..=12 {
		if clk_signal(&ed, t) != clk_signal(&ed40, t) { same = false; break }
	}
	r.dead_eq_delay40_0_12 = same

	// Verify matched-duration interrupted streak on Shy gate (passive elapsed time vs consecutive W!)
	es_pass := Clock_Env{kind = .Shy}
	_, _, _ = clk_step(&es_pass, 0, .Wait)
	_, _, _ = clk_step(&es_pass, 1, .Probe) // interrupts streak!
	_, _, _ = clk_step(&es_pass, 2, .Wait)
	r.interrupted_passive_open = clk_is_open(&es_pass, 3) // expect false!

	es_str := Clock_Env{kind = .Shy}
	_, _, _ = clk_step(&es_str, 0, .Wait)
	_, _, _ = clk_step(&es_str, 1, .Wait)
	_, _, _ = clk_step(&es_str, 2, .Wait)
	r.interrupted_streak_open = clk_is_open(&es_str, 3) // expect true!

	// Full 6 gates x 4 agents matrix (horizon 30)
	gates := [6]Clock_Gate_Kind{.Sleeping, .Breathing, .Shy, .Listening, .Dead, .Lying}
	agents := [4]Clock_Agent_Kind{.Impatient_3, .Capped_8_Waiter, .TwoClock_Auditor, .Natural_Seeker}
	k := 0
	for gi in 0..<6 {
		for ai in 0..<4 {
			r.grid[k] = clk_run_one(gates[gi], agents[ai], 30, 602000 + u64(k * 13))
			k += 1
		}
	}

	// Wolf gate exact fixtures (horizon 20)
	r.wolf_perm_distrust  = clk_run_wolf(true, false, false, 20)
	r.wolf_exp_backoff_2k = clk_run_wolf(false, false, false, 20)
	r.wolf_deceptive_sil  = clk_run_wolf(false, true, false, 20)
	r.wolf_persistent_lie = clk_run_wolf(false, false, true, 20)

	// Untouched replication bank seed 702202
	r.fresh_breathing = clk_run_one(.Breathing, .Natural_Seeker, 30, 702202)

	r.all_fixtures_ok = r.cw_at_3_bumps && r.wc_at_3_crosses && r.dead_eq_delay40_0_12 &&
		!r.interrupted_passive_open && r.interrupted_streak_open &&
		(r.wolf_perm_distrust.bumps == 1 && r.wolf_perm_distrust.total_cost == 22 && !r.wolf_perm_distrust.crossed) &&
		(r.wolf_exp_backoff_2k.bumps == 2 && r.wolf_exp_backoff_2k.cross_tick == 11 && r.wolf_exp_backoff_2k.total_cost == 16 && r.wolf_exp_backoff_2k.crossed)
	return r
}
