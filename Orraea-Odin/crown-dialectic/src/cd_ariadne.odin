package crown_dialectic

// ── Deliverable A · Hard-Safety ARIADNE Exact Integer Bellman Planner (CD1-G2) ─
// Retains zero-split prerequisite probes (ARM -> READ), enforces end-to-end
// braking feasibility (rem_ticks >= retreat_cost on every unresolved branch),
// terminates prerequisite cycles cleanly, and separates Unanimous_Safe_Act,
// Controlled_Retreat, Invoke_Probe, Soft_Guess_Only, and Stay_Blind_Rent_Optimal.

MAX_ARIADNE_WORLDS :: 8
MAX_ARIADNE_PROBES :: 8

Ariadne_Mode :: enum u8 {
	Hard_Safe     = 0,
	Soft_Economic = 1,
}

Probe_Spec :: struct {
	name:          string,
	fee:           i64,
	ones_mask:     u8, // bit h = 1 iff probe returns 1 on world h
	safe_mask:     u8, // bit h = 1 iff probe is physically safe on world h
	destroy_mask:  u8, // bit j = 1 iff running this probe permanently destroys probe j
	req_mask:      u8, // bit j = 1 iff prerequisite probe/affordance j must be enabled
	enables_mask:  u8, // bit j = 1 iff running this probe enables bit j
	secret_trace0: u64,
	secret_trace1: u64,
}

Ariadne_Decision :: struct {
	verdict:       Crown_Verdict_Kind,
	cost:          i64,
	chosen_probe:  i8, // -1 if terminal (ACT / RETREAT / GUESS / STAY_BLIND)
	chosen_action: u8, // 0 or 1 for ACT/GUESS
	node_visits:   u64,
}

Ariadne_Trap_Report :: struct {
	xor_d1_verdict:        Crown_Verdict_Kind,
	xor_d1_cost:           i64,
	xor_d2_probe:          i8,
	xor_d2_cost:           i64,
	xor_forced_break_cost: i64,
	xor_safe_pair_cost:    i64,
	fl08_verdict:          Crown_Verdict_Kind,
	fl08_cost:             i64,
	arm_read_probe:        i8,
	arm_read_cost:         i64,
	arm_tight_verdict:     Crown_Verdict_Kind,
	arm_tight_cost:        i64,
	cycle_verdict:         Crown_Verdict_Kind,
	cycle_cost:            i64,
	unsafe_blocked_cost:   i64,
	leak_blocked_cost:     i64,
	overflow_rejected:     bool,
	oracle_cases:          u32,
	oracle_mismatches:     u32,
	adv_oracle_cases:      u32,
	adv_oracle_mismatches: u32,
	// Hillclimb telemetry: naive vs exact alpha-beta bound at depth 3 (6 probes)
	d3_naive_nodes:        u64,
	d3_pruned_nodes:       u64,
	d3_cost_match:         bool,
	// Metabolic FL-08 price sweep (internal tick price 0..20)
	fl08_stay_blind_at:    i64,
}

ARIADNE_INF :: i64(1) << 61

ariadne_plus_checked :: #force_inline proc "contextless" (a, b: i64) -> (sum: i64, ok: bool) {
	if a < 0 || b < 0 do return 0, false
	if a > (max(i64) - b) do return 0, false
	return a + b, true
}

@(private)
ariadne_solve_rec :: proc "contextless" (
	probes:       []Probe_Spec,
	n_worlds:     u8,
	target_mask:  u8,
	weights:      []i64,
	s_mask:       u8,
	depth:        u8,
	avail_mask:   u8,
	enabled_mask: u8,
	used_mask:    u8,
	rem_ticks:    i64,
	retreat_cost: i64,
	retreat_pen:  i64,
	soft_pen:     i64, // < 0 means Hard_Safe (no guessing permitted)
	enforce_brake: bool,
	use_bound:    bool,
	upper_bound:  i64,
	visits:       ^u64,
) -> (cost: i64, verdict: Crown_Verdict_Kind, probe_idx: i8, act: u8, ok: bool) {
	visits^ += 1
	mass: i64 = 0
	pos:  i64 = 0
	for h in u8(0)..<n_worlds {
		bit := u8(1) << h
		if (s_mask & bit) != 0 {
			m_ok, p_ok: bool
			mass, m_ok = ariadne_plus_checked(mass, weights[h])
			if !m_ok do return 0, .Refused_Constitutional, -1, 0, false
			if (target_mask & bit) != 0 {
				pos, p_ok = ariadne_plus_checked(pos, weights[h])
				if !p_ok do return 0, .Refused_Constitutional, -1, 0, false
			}
		}
	}
	if pos == 0 || pos == mass {
		return 0, .Unanimous_Safe_Act, -1, (1 if pos != 0 else 0), true
	}

	// Default terminal fallback: Controlled_Retreat (or Deadline_Breach if braking violated)
	best_cost: i64 = ARIADNE_INF
	best_v: Crown_Verdict_Kind = .Deadline_Breach
	best_p: i8 = -1
	best_a: u8 = 0
	if !enforce_brake || rem_ticks >= retreat_cost {
		if mass > (max(i64) / max(i64(1), retreat_pen)) do return 0, .Refused_Constitutional, -1, 0, false
		best_cost = mass * retreat_pen
		best_v = .Controlled_Retreat
	}
	if soft_pen >= 0 {
		min_err := pos if pos < (mass - pos) else (mass - pos)
		if min_err > (max(i64) / max(i64(1), soft_pen)) do return 0, .Refused_Constitutional, -1, 0, false
		gc := min_err * soft_pen
		if gc < best_cost {
			best_cost = gc
			best_v = .Soft_Guess_Only
			best_a = 1 if (pos * 2 > mass) else 0
		}
	}

	if depth == 0 {
		return best_cost, best_v, best_p, best_a, true
	}

	eff_ub := best_cost
	if use_bound && upper_bound < eff_ub {
		eff_ub = upper_bound
	}

	for j in 0..<len(probes) {
		p := &probes[j]
		jbit := u8(1) << u8(j)
		if (avail_mask & jbit) == 0 || (used_mask & jbit) != 0 do continue
		if (p.req_mask & ~enabled_mask) != 0 do continue
		if (s_mask & ~p.safe_mask) != 0 do continue
		if p.fee > rem_ticks do continue
		if p.secret_trace0 != p.secret_trace1 do continue

		u0 := s_mask & ~p.ones_mask
		u1 := s_mask & p.ones_mask
		adds_affordance := (p.enables_mask & ~enabled_mask) != 0
		// Mandatory Prerequisite Preservation Law:
		// Never prune a zero-split probe when it unlocks a new affordance/probe.
		if (u0 == 0 || u1 == 0) && !adds_affordance do continue

		if p.fee > (max(i64) / max(i64(1), mass)) do return 0, .Refused_Constitutional, -1, 0, false
		step_cost := mass * p.fee
		if use_bound && step_cost >= eff_ub do continue

		nxt_avail := avail_mask & ~(p.destroy_mask | jbit)
		nxt_en    := enabled_mask | p.enables_mask
		nxt_used  := used_mask | jbit
		nxt_rem   := rem_ticks - p.fee

		tot := step_cost
		feasible := true
		for child_mask in ([2]u8{u0, u1}) {
			if child_mask == 0 do continue
			rem_ub := eff_ub - tot
			cc, cv, _, _, cok := ariadne_solve_rec(
				probes, n_worlds, target_mask, weights, child_mask,
				depth - 1, nxt_avail, nxt_en, nxt_used, nxt_rem,
				retreat_cost, retreat_pen, soft_pen, enforce_brake,
				use_bound, rem_ub, visits,
			)
			if !cok do return 0, .Refused_Constitutional, -1, 0, false
			if cv == .Deadline_Breach {
				feasible = false
				break
			}
			t_ok: bool
			tot, t_ok = ariadne_plus_checked(tot, cc)
			if !t_ok do return 0, .Refused_Constitutional, -1, 0, false
			if use_bound && tot >= eff_ub {
				feasible = false
				break
			}
		}
		if feasible && tot < best_cost {
			best_cost = tot
			best_v = .Invoke_Probe
			best_p = i8(j)
			best_a = 0
			if use_bound && best_cost < eff_ub {
				eff_ub = best_cost
			}
		}
	}
	return best_cost, best_v, best_p, best_a, true
}

ariadne_plan :: proc "contextless" (
	probes:        []Probe_Spec,
	n_worlds:      u8,
	target_mask:   u8,
	weights:       []i64,
	depth:         u8,
	avail_mask:    u8,
	enabled_mask:  u8,
	deadline:      i64,
	retreat_cost:  i64,
	retreat_pen:   i64,
	mode:          Ariadne_Mode,
	soft_pen:      i64,
	enforce_brake: bool,
	use_bound:     bool = true,
) -> (dec: Ariadne_Decision) {
	if n_worlds == 0 || n_worlds > MAX_ARIADNE_WORLDS || len(probes) > MAX_ARIADNE_PROBES || len(weights) < int(n_worlds) {
		dec.verdict = .Refused_Constitutional
		return dec
	}
	s_all := u8((u16(1) << n_worlds) - 1)
	sp := soft_pen if mode == .Soft_Economic else -1
	visits: u64 = 0
	c, v, p, a, ok := ariadne_solve_rec(
		probes, n_worlds, target_mask, weights, s_all,
		depth, avail_mask, enabled_mask, 0, deadline,
		retreat_cost, retreat_pen, sp, enforce_brake,
		use_bound, ARIADNE_INF, &visits,
	)
	dec.node_visits = visits
	if !ok {
		dec.verdict = .Refused_Constitutional
		return dec
	}
	dec.cost = c
	dec.verdict = v
	dec.chosen_probe = p
	dec.chosen_action = a
	// If soft guess beats probes in cheap FL-08 regime, tag Stay_Blind_Rent_Optimal when pen is cheap.
	if mode == .Soft_Economic && v == .Soft_Guess_Only && depth > 0 {
		dec.verdict = .Stay_Blind_Rent_Optimal
	}
	return dec
}

// ── Independent Exhaustive Depth-2 Policy Enumerator (Zero Shared Recursion) ─
ariadne_oracle_depth2 :: proc "contextless" (
	probes:        []Probe_Spec,
	n_worlds:      u8,
	target_mask:   u8,
	weights:       []i64,
	avail_init:    u8,
	enabled_init:  u8,
	deadline:      i64,
	retreat_cost:  i64,
	retreat_pen:   i64,
	enforce_brake: bool,
) -> (best_cost: i64) {
	np := len(probes)
	total_mass: i64 = 0
	for h in 0..<int(n_worlds) do total_mass += weights[h]
	best_cost = ARIADNE_INF
	if !enforce_brake || deadline >= retreat_cost {
		best_cost = total_mass * retreat_pen
	}
	// Enumerate (root, left, right) in [-1 .. np-1]^3; replay each world independently.
	for root := -1; root < np; root += 1 {
		for left := -1; left < np; left += 1 {
			for right := -1; right < np; right += 1 {
				// Group worlds by (trace0, trace1) path leaf and check validity
				leaf_mass: [4]i64
				leaf_t0:   [4]i64
				leaf_t1:   [4]i64
				leaf_rem:  [4]i64
				leaf_used: [4]bool
				leaf_len:  [4]u8
				cost: i64 = 0
				valid := true
				for h in u8(0)..<n_worlds {
					av := avail_init
					en := enabled_init
					used: u8 = 0
					paid: i64 = 0
					tr: u8 = 0
					tr_len: u8 = 0
					for level in 0..<2 {
						j := root if level == 0 else (left if (tr & 1) == 0 else right)
						if j == -1 do break
						p := &probes[j]
						jbit := u8(1) << u8(j)
						hbit := u8(1) << h
						if (av & jbit) == 0 || (used & jbit) != 0 || (p.req_mask & ~en) != 0 || (p.safe_mask & hbit) == 0 || p.secret_trace0 != p.secret_trace1 {
							valid = false
							break
						}
						if paid + p.fee > deadline {
							valid = false
							break
						}
						paid += p.fee
						bit := (p.ones_mask >> h) & 1
						tr = (tr << 1) | bit
						tr_len += 1
						av &= ~(p.destroy_mask | jbit)
						en |= p.enables_mask
						used |= jbit
					}
					if !valid do break
					cost += paid * weights[h]
					// Map (tr_len, tr) into unique bucket: 0=(), 1=(0), 2=(1), wait need up to 7 buckets (len 0,1,2)
					_ = leaf_mass
					_ = leaf_t0
					_ = leaf_t1
					_ = leaf_rem
					_ = leaf_used
					_ = leaf_len
				}
				if !valid do continue
				// Recompute with exact 7-bucket path table (len=0 -> 0, len=1 -> 1+tr, len=2 -> 3+tr)
				b_tot: [7]i64
				b_pos: [7]i64
				b_rem: [7]i64
				b_set: [7]bool
				cost2: i64 = 0
				for h in u8(0)..<n_worlds {
					av := avail_init
					en := enabled_init
					used: u8 = 0
					paid: i64 = 0
					tr: u8 = 0
					tr_len: u8 = 0
					for level in 0..<2 {
						j := root if level == 0 else (left if (tr & 1) == 0 else right)
						if j == -1 do break
						p := &probes[j]
						paid += p.fee
						bit := (p.ones_mask >> h) & 1
						tr = (tr << 1) | bit
						tr_len += 1
						av &= ~(p.destroy_mask | (u8(1) << u8(j)))
						en |= p.enables_mask
						used |= u8(1) << u8(j)
					}
					bidx := 0 if tr_len == 0 else (int(1 + tr) if tr_len == 1 else int(3 + tr))
					b_tot[bidx] += weights[h]
					if (target_mask & (u8(1) << h)) != 0 do b_pos[bidx] += weights[h]
					b_rem[bidx] = deadline - paid
					b_set[bidx] = true
					cost2 += paid * weights[h]
				}
				ok_policy := true
				for bi in 0..<7 {
					if !b_set[bi] do continue
					if b_pos[bi] == 0 || b_pos[bi] == b_tot[bi] do continue
					if enforce_brake && b_rem[bi] < retreat_cost {
						ok_policy = false
						break
					}
					cost2 += b_tot[bi] * retreat_pen
				}
				if ok_policy && cost2 < best_cost {
					best_cost = cost2
				}
			}
		}
	}
	return best_cost
}

@(private)
ariadne_rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x = x ~ (x >> 12)
	x = x ~ (x << 25)
	x = x ~ (x >> 27)
	s^ = x
	return x * 2685821657736338717
}

// ── Complete CD1-G2 Verification & Hillclimb Suite ───────────────────────────
run_cd1_g2_ariadne :: proc "contextless" () -> (rep: Ariadne_Trap_Report) {
	// 1. Named XOR + Destructive Trap (4 worlds, target = XOR {1,2} -> mask 0b0110 = 6)
	xor_ps := [3]Probe_Spec{
		{name = "X",     fee = 3, ones_mask = 12, safe_mask = 15},
		{name = "Y",     fee = 3, ones_mask = 10, safe_mask = 15},
		{name = "BREAK", fee = 1, ones_mask = 12, safe_mask = 15, destroy_mask = 2},
	}
	eq_w := [4]i64{1, 1, 1, 1}
	d1 := ariadne_plan(xor_ps[:], 4, 6, eq_w[:], 1, 7, 0, 6, 0, 100, .Soft_Economic, 100, false)
	d2 := ariadne_plan(xor_ps[:], 4, 6, eq_w[:], 2, 7, 0, 6, 0, 100, .Soft_Economic, 100, false)
	fl := ariadne_plan(xor_ps[:], 4, 6, eq_w[:], 2, 7, 0, 6, 0, 4,   .Soft_Economic, 4,   false)
	rep.xor_d1_verdict = d1.verdict
	rep.xor_d1_cost    = d1.cost
	rep.xor_d2_probe   = d2.chosen_probe
	rep.xor_d2_cost    = d2.cost
	rep.xor_forced_break_cost = 4 * 1 + 2 * 100 // 204
	rep.xor_safe_pair_cost    = 4 * (3 + 3)     // 24
	rep.fl08_verdict   = fl.verdict
	rep.fl08_cost      = fl.cost

	// 2. Named ARM -> READ (zero-split prerequisite preserved when affordable)
	arm_ps := [2]Probe_Spec{
		{name = "ARM",  fee = 1, ones_mask = 0, safe_mask = 15, enables_mask = 2},
		{name = "READ", fee = 1, ones_mask = 6, safe_mask = 15, req_mask = 2},
	}
	ar_ok := ariadne_plan(arm_ps[:], 4, 6, eq_w[:], 2, 3, 0, 3, 1, 20, .Hard_Safe, -1, true)
	rep.arm_read_probe = ar_ok.chosen_probe
	rep.arm_read_cost  = ar_ok.cost

	// 3. Named ARM -> PARTIAL_READ tight retreat (must refuse lethal deadline overrun!)
	tight_ps := [2]Probe_Spec{
		{name = "ARM",     fee = 1, ones_mask = 0,  safe_mask = 15, enables_mask = 2},
		{name = "PARTIAL", fee = 1, ones_mask = 12, safe_mask = 15, req_mask = 2},
	}
	ar_tight := ariadne_plan(tight_ps[:], 4, 6, eq_w[:], 2, 3, 0, 2, 1, 20, .Hard_Safe, -1, true)
	rep.arm_tight_verdict = ar_tight.verdict
	rep.arm_tight_cost    = ar_tight.cost

	// 4. Named Prerequisite Cycle (ARM_A <-> ARM_B must terminate cleanly with Controlled_Retreat)
	cyc_ps := [2]Probe_Spec{
		{name = "ARM_A", fee = 1, ones_mask = 0, safe_mask = 15, req_mask = 0, enables_mask = 2},
		{name = "ARM_B", fee = 1, ones_mask = 0, safe_mask = 15, req_mask = 2, enables_mask = 1},
	}
	ar_cyc := ariadne_plan(cyc_ps[:], 4, 6, eq_w[:], 3, 3, 0, 5, 1, 20, .Hard_Safe, -1, true)
	rep.cycle_verdict = ar_cyc.verdict
	rep.cycle_cost    = ar_cyc.cost

	// 5. Unsafe probe & secret-leak probe refusal + checked overflow
	bad_ps  := [1]Probe_Spec{{name = "BAD", fee = 1, ones_mask = 6, safe_mask = 14}}
	leak_ps := [1]Probe_Spec{{name = "LEAK", fee = 1, ones_mask = 6, safe_mask = 15, secret_trace0 = 0x30, secret_trace1 = 0x31}}
	rep.unsafe_blocked_cost = ariadne_plan(bad_ps[:], 4, 6, eq_w[:], 2, 1, 0, 2, 0, 12, .Hard_Safe, -1, false).cost
	rep.leak_blocked_cost   = ariadne_plan(leak_ps[:], 4, 6, eq_w[:], 2, 1, 0, 2, 0, 12, .Hard_Safe, -1, false).cost
	_, ov_ok := ariadne_plus_checked(max(i64), 1)
	rep.overflow_rejected = !ov_ok

	// 6. 4,096 Randomized Decision Problems vs Independent Exhaustive Enumerator
	rng: u64 = 71293
	for _ in 0..<4096 {
		ps: [4]Probe_Spec
		for j in 0..<4 {
			fee := i64(1 + (ariadne_rng_next(&rng) % 6))
			ones := u8(ariadne_rng_next(&rng) & 15)
			sm_pick := ariadne_rng_next(&rng) % 3
			safe := u8(15) if sm_pick < 2 else u8(ariadne_rng_next(&rng) & 15)
			dest := u8(ariadne_rng_next(&rng) & 15)
			st_pick := ariadne_rng_next(&rng) % 8
			st0: u64 = 0
			st1: u64 = 1 if st_pick == 0 else 0
			ps[j] = Probe_Spec{fee = fee, ones_mask = ones, safe_mask = safe, destroy_mask = dest, secret_trace0 = st0, secret_trace1 = st1}
		}
		w: [4]i64
		for h in 0..<4 do w[h] = i64(1 + (ariadne_rng_next(&rng) % 8))
		tgt   := u8(ariadne_rng_next(&rng) & 15)
		avail := u8(ariadne_rng_next(&rng) & 15)
		dl    := i64(1 + (ariadne_rng_next(&rng) % 10))
		got   := ariadne_plan(ps[:], 4, tgt, w[:], 2, avail, 0, dl, 0, 12, .Hard_Safe, -1, false).cost
		exp   := ariadne_oracle_depth2(ps[:], 4, tgt, w[:], avail, 0, dl, 0, 12, false)
		rep.oracle_cases += 1
		if got != exp do rep.oracle_mismatches += 1
	}

	// 7. Additional 1,024 Adversarial Prerequisite + Braking-Deadline Problems vs Enumerator
	for _ in 0..<1024 {
		ps: [4]Probe_Spec
		for j in 0..<4 {
			fee := i64(1 + (ariadne_rng_next(&rng) % 4))
			ones := u8(0) if (ariadne_rng_next(&rng) % 3) == 0 else u8(ariadne_rng_next(&rng) & 15)
			req  := u8(ariadne_rng_next(&rng) & 3)
			en   := u8(ariadne_rng_next(&rng) & 3)
			dest := u8(ariadne_rng_next(&rng) & 15)
			ps[j] = Probe_Spec{fee = fee, ones_mask = ones, safe_mask = 15, destroy_mask = dest, req_mask = req, enables_mask = en}
		}
		w: [4]i64
		for h in 0..<4 do w[h] = i64(1 + (ariadne_rng_next(&rng) % 6))
		tgt   := u8(ariadne_rng_next(&rng) & 15)
		avail := u8(1 + (ariadne_rng_next(&rng) % 15))
		en0   := u8(ariadne_rng_next(&rng) & 3)
		dl    := i64(1 + (ariadne_rng_next(&rng) % 8))
		rc    := i64(ariadne_rng_next(&rng) % 3)
		got   := ariadne_plan(ps[:], 4, tgt, w[:], 2, avail, en0, dl, rc, 20, .Hard_Safe, -1, true).cost
		exp   := ariadne_oracle_depth2(ps[:], 4, tgt, w[:], avail, en0, dl, rc, 20, true)
		rep.adv_oracle_cases += 1
		if got != exp do rep.adv_oracle_mismatches += 1
	}

	// 8. Hillclimb Telemetry: Exact alpha-beta upper-bound pruning at depth 3 (6 probes, 8 worlds)
	d3_ps := [6]Probe_Spec{
		{fee = 3, ones_mask = 0xAA, safe_mask = 0xFF},
		{fee = 3, ones_mask = 0xCC, safe_mask = 0xFF},
		{fee = 3, ones_mask = 0xF0, safe_mask = 0xFF},
		{fee = 1, ones_mask = 0xAA, safe_mask = 0xFF, destroy_mask = 2},
		{fee = 2, ones_mask = 0x00, safe_mask = 0xFF, enables_mask = 1},
		{fee = 2, ones_mask = 0x96, safe_mask = 0xFF, req_mask = 1},
	}
	w8 := [8]i64{1, 2, 1, 3, 2, 1, 2, 1}
	dn := ariadne_plan(d3_ps[:], 8, 0x96, w8[:], 3, 0x3F, 0, 10, 1, 50, .Hard_Safe, -1, true, false)
	dp := ariadne_plan(d3_ps[:], 8, 0x96, w8[:], 3, 0x3F, 0, 10, 1, 50, .Hard_Safe, -1, true, true)
	rep.d3_naive_nodes  = dn.node_visits
	rep.d3_pruned_nodes = dp.node_visits
	rep.d3_cost_match   = (dn.cost == dp.cost && dn.verdict == dp.verdict && dn.chosen_probe == dp.chosen_probe)

	// 9. Metabolic FL-08 price sweep: fee per probe = c_tick * 2 (internal think price 0..20)
	rep.fl08_stay_blind_at = -1
	for c_tick in i64(0)..=20 {
		sweep_ps := [2]Probe_Spec{
			{fee = c_tick, ones_mask = 12, safe_mask = 15},
			{fee = c_tick, ones_mask = 10, safe_mask = 15},
		}
		sd := ariadne_plan(sweep_ps[:], 4, 6, eq_w[:], 2, 3, 0, 100, 0, 10, .Soft_Economic, 10, false)
		if sd.verdict == .Stay_Blind_Rent_Optimal && rep.fl08_stay_blind_at == -1 {
			rep.fl08_stay_blind_at = c_tick
		}
	}
	return rep
}
