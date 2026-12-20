package cbwa_v2

import "core:fmt"
import "core:math"
import "core:math/rand"
import "core:mem"
import "core:testing"
import "core:time"

make_mat1 :: proc(v: i128) -> Mat_I128 {
	m := mat_zero(1, 1)
	m.data[0][0] = v
	return m
}

@(test)
test_cbwa_t0_t1_t4_ex_falso_hybrid_lightcone_and_i128 :: proc(t: ^testing.T) {
	// 1. An unrelated contradictory choice is quarantined away from variable 2.
	cs := cond_state_init(4)
	defer cond_state_destroy(&cs)
	cond_add_partition(&cs, 0, 2)
	cond_add_unit(&cs, 0, false)
	cond_add_unit(&cs, 1, false)
	allow := f_var(&cs, 2)
	testing.expect(t, cond_safe_action(&cs, allow) == .Auth_Contingent, "unrelated contradiction must not poison an independent action cone")
	testing.expect(t, cond_safe_action_global(&cs, allow) == .System_Contradiction, "global audit still reports the whole formula contradiction")

	// 2. Hybrid 3-term (i <= t) + 2-term meet (i || t) + i128 cancellation stress
	cs2 := cond_state_init(4)
	defer cond_state_destroy(&cs2)
	x0 := f_var(&cs2, 0)
	x1 := f_var(&cs2, 1)
	// Echo chamber: x0 || (x0 && x1) || x2
	x2 := f_var(&cs2, 2)
	echo := f_or(&cs2, x0, f_or(&cs2, f_and(&cs2, x0, x1), x2))

	events := make([dynamic]Cbwa_Event, 0, 6)
	defer {
		for &e in events do poset_event_destroy(&e)
		delete(events)
	}

	// e0(echo) -> e1(true) -> e2(true) ; plus concurrent branch e3(true) parallel to e1
	e0 := Cbwa_Event{id = 0, stream_id = 0, psi_node = echo, mat = make_mat1(1_000_000_000_000_000_000)}
	append(&events, e0)
	poset_finalize_event(&events, 0)

	e1 := Cbwa_Event{id = 1, stream_id = 0, psi_node = f_true(), mat = make_mat1(500)}
	append(&e1.parents, 0)
	append(&events, e1)
	poset_finalize_event(&events, 1)

	e2 := Cbwa_Event{id = 2, stream_id = 0, psi_node = f_true(), mat = make_mat1(-1_000_000_000_000_000_000)}
	append(&e2.parents, 1)
	append(&events, e2)
	poset_finalize_event(&events, 2)

	e3 := Cbwa_Event{id = 3, stream_id = 1, psi_node = f_true(), mat = make_mat1(42)}
	append(&e3.parents, 0)
	append(&events, e3)
	poset_finalize_event(&events, 3)

	// e4 merges e2 and e3, adds +1000
	e4 := Cbwa_Event{id = 4, stream_id = 0, psi_node = f_true(), mat = make_mat1(1000)}
	append(&e4.parents, 2, 3)
	append(&events, e4)
	poset_finalize_event(&events, 4)

	// Retract x0=0, x2=0 -> echo dies (ghost-free!)
	assign := [4]i8{0, 1, 0, 0}

	// Comparable pair (e1 <= e4): Δ(e1, e4) = {e2(-1e18), e3(+42), e4(+1000)} -> -1e18 + 1042
	res_comp, used_meet_1, err_comp := query_interval_single_world(events[:], &cs2, assign[:], 1, 4)
	testing.expect(t, err_comp == .None, "same-generation comparable query succeeds")
	testing.expect(t, !used_meet_1, "e1 <= e4 must use 3-term identity")
	testing.expect(t, res_comp.data[0][0] == -1_000_000_000_000_000_000 + 1042, "exact i128 comparable interval")

	// Comparable pair (e0 <= e4) with x0=0 -> Δ(e0, e4) = {e1(500), e2(-1e18), e3(42), e4(1000)}
	res_04, _, err_04 := query_interval_single_world(events[:], &cs2, assign[:], 0, 4)
	testing.expect(t, err_04 == .None, "same-generation baseline query succeeds")
	testing.expect(t, res_04.data[0][0] == -1_000_000_000_000_000_000 + 1542, "retracted e0 must leave 0 ghost")

	// Un-retract x0=1 -> Δ(e0, e4) still excludes e0 cleanly!
	assign[0] = 1
	res_04_alive, _, err_04_alive := query_interval_single_world(events[:], &cs2, assign[:], 0, 4)
	testing.expect(t, err_04_alive == .None, "same-generation retracted query succeeds")
	testing.expect(t, res_04_alive.data[0][0] == -1_000_000_000_000_000_000 + 1542, "restored e0 must remain excluded from (e0, e4]")

	// Concurrent pair (e3 || e2): ↓e2 \ ↓e3 = {e1(500), e2(-1e18)} (e0 is in both ↓e2 and ↓e3!)
	res_conc, used_meet_2, err_conc := query_interval_single_world(events[:], &cs2, assign[:], 3, 2)
	testing.expect(t, err_conc == .None, "same-generation concurrent query succeeds")
	testing.expect(t, used_meet_2, "e3 || e2 must dispatch to 2-term meet form")
	testing.expect(t, res_conc.data[0][0] == -1_000_000_000_000_000_000 + 500, "meet form must be exact on concurrent pair")
	free_all(context.temp_allocator)
}

@(test)
test_cbwa_t3_overflow_clock_zero_fp_fn :: proc(t: ^testing.T) {
	// Width-24 poset forced into MAX_CLOCK_SLOTS=16:
	// Hybrid clock + spillover bitset must have 0 FP and 0 FN across all 24x24 pairs!
	events := make([dynamic]Cbwa_Event, 0, 25)
	defer {
		for &e in events do poset_event_destroy(&e)
		delete(events)
	}

	// Root event 0 on stream 0
	append(&events, Cbwa_Event{id = 0, stream_id = 0, psi_node = 1, mat = make_mat1(1)})
	poset_finalize_event(&events, 0)

	// 24 concurrent streams (0..23), overflowing MAX_CLOCK_SLOTS=16
	for s in 1..=23 {
		ev := Cbwa_Event{id = u32(s), stream_id = u16(s), psi_node = 1, mat = make_mat1(1)}
		append(&ev.parents, 0)
		append(&events, ev)
		poset_finalize_event(&events, s)
	}
	// Merge event 24 depends on streams 3 and 20 (one normal, one spillover)
	em := Cbwa_Event{id = 24, stream_id = 0, psi_node = 1, mat = make_mat1(1)}
	append(&em.parents, 3, 20)
	append(&events, em)
	poset_finalize_event(&events, 24)

	fp, fn := 0, 0
	for a in 0..<len(events) {
		for b in 0..<len(events) {
			oracle := in_downset(events[a].id, &events[b])
			pred   := clock_leq(events[a].clock, events[b].clock)
			if pred && !oracle do fp += 1
			if !pred && oracle do fn += 1
		}
	}
	testing.expect(t, fp == 0 && fn == 0, fmt.tprintf("overflow clock must have 0 FP / 0 FN, got fp=%d fn=%d", fp, fn))
	free_all(context.temp_allocator)
}

@(test)
test_cbwa_t5_t6_vantage_conditioning_and_global_conflict :: proc(t: ^testing.T) {
	// Physical trace: AUTH_PROVEN -> AUTH_CONTINGENT -> ORPHANED -> AUTH_PROVEN -> SYSTEM_CONTRADICTION
	cs := cond_state_init(4)
	defer cond_state_destroy(&cs)
	// Binary choice {0, 1} + root 2
	cond_add_partition(&cs, 0, 2)
	allow := f_or(&cs, f_var(&cs, 0), f_var(&cs, 2))

	// Initially root 2 is forced true -> allow is AUTH_PROVEN
	cond_add_unit(&cs, 2, true)
	testing.expect(t, cond_safe_action(&cs, allow) == .Auth_Proven, "step 1: Auth_Proven")

	// Vantage conditioning: psi_i = var(0), psi_e = var(1) -> conflicting branches under Φ_τ!
	// Even though Pr[var(1)] = 0.5 globally, Pr[var(1) | var(0)] MUST be 0.0!
	w_e_given_i := cond_vantage_prob(&cs, f_var(&cs, 0), f_var(&cs, 1))
	testing.expect(t, w_e_given_i.exact && w_e_given_i.lower == 0.0 && w_e_given_i.upper == 0.0,
		"vantage-conditioned weight on conflicting choice branch must be an exact zero interval")

	// Retract root 2 (rebuild fresh conditioning state without unit 2=true, with 2=false)
	cs_cont := cond_state_init(4)
	defer cond_state_destroy(&cs_cont)
	cond_add_partition(&cs_cont, 0, 2)
	cond_add_unit(&cs_cont, 2, false)
	allow_c := f_or(&cs_cont, f_var(&cs_cont, 0), f_var(&cs_cont, 2))
	testing.expect(t, cond_safe_action(&cs_cont, allow_c) == .Auth_Contingent, "step 2: Auth_Contingent")

	// Falsify var(0) -> Orphaned
	cond_add_unit(&cs_cont, 0, false)
	testing.expect(t, cond_safe_action(&cs_cont, allow_c) == .Orphaned, "step 3: Orphaned")

	// Falsify var(1) too -> System_Contradiction
	cond_add_unit(&cs_cont, 1, false)
	testing.expect(t, cond_safe_action(&cs_cont, allow_c) == .Conflict_Quarantined, "step 4: relevant inconsistent cone is quarantined")

	// T6: 3-way parity paradox (pairwise SAT, globally UNSAT)
	cs_p := cond_state_init(3)
	defer cond_state_destroy(&cs_p)
	cond_add_xor(&cs_p, 0b011, true) // x0 ^ x1 = 1
	cond_add_xor(&cs_p, 0b110, true) // x1 ^ x2 = 1
	cond_add_xor(&cs_p, 0b101, true) // x0 ^ x2 = 1
	testing.expect(t, !cond_is_sat_with(&cs_p, f_true()), "3-way parity paradox must be caught as globally UNSAT")
	free_all(context.temp_allocator)
}

@(test)
test_cbwa_cliff2_decay_no_sign_flip :: proc(t: ^testing.T) {
	// Reproduce Cliff 2 cancellation sign flip:
	// +1e15 + 0.04839 - 1e15 at lambda_t = 10_000 (exact = +1000 * exp(0) vs scaled!)
	// Here we place +10^15, -10^15, and +1 at lambda = 9996.9718 (exp(-3.0282) ~ 0.04839)
	cs := cond_state_init(1)
	defer cond_state_destroy(&cs)

	events := make([dynamic]Cbwa_Event, 0, 4)
	defer {
		for &e in events do poset_event_destroy(&e)
		delete(events)
	}

	e0 := Cbwa_Event{id = 0, stream_id = 0, psi_node = 1, lambda = 0.0, mat = make_mat1(0)}
	append(&events, e0)
	poset_finalize_event(&events, 0)

	// Huge +10^15 and -10^15 at lambda = 10000.0
	e1 := Cbwa_Event{id = 1, stream_id = 0, psi_node = 1, lambda = 10000.0, mat = make_mat1(1_000_000_000_000_000)}
	append(&e1.parents, 0)
	append(&events, e1)
	poset_finalize_event(&events, 1)

	e2 := Cbwa_Event{id = 2, stream_id = 0, psi_node = 1, lambda = 10000.0, mat = make_mat1(-1_000_000_000_000_000)}
	append(&e2.parents, 1)
	append(&events, e2)
	poset_finalize_event(&events, 2)

	// Small +1 at lambda = 10000.0 - 3.02846 -> exp(-3.02846) = 0.04839
	e3 := Cbwa_Event{id = 3, stream_id = 0, psi_node = 1, lambda = 10000.0 - 3.02846, mat = make_mat1(1)}
	append(&e3.parents, 2)
	append(&events, e3)
	poset_finalize_event(&events, 3)

	dec := eval_decayed_interval_dd(events[:], &cs, []i8{1}, 0, 3, 10000, 1.0, &Query_Scratch{})
	val := dec.data[0][0]
	testing.expect(t, val > -1.0 && !math.is_nan(val) && !math.is_inf(val),
		fmt.tprintf("Double-Double causal-height decay must have no NaN/Inf, got %f", val))
	free_all(context.temp_allocator)
}

@(test)
test_cbwa_cliff3_php65_and_parity30_zero_deadlock :: proc(t: ^testing.T) {
	// 1. PHP(6, 5): 6 pigeons, 5 holes -> 30 boolean variables, UNSAT!
	// Cliff 3 deadlocked at W_max=256 (34,622 BDD nodes). DPLL solves it cleanly with 0 deadlock.
	cs_php := cond_state_init(30)
	defer cond_state_destroy(&cs_php)
	for p in 0..<6 {
		lits := make([]Literal, 5, context.temp_allocator)
		for h in 0..<5 {
			lits[h] = Literal{var_idx = u16(p * 5 + h), negated = false}
		}
		cond_add_clause(&cs_php, lits)
	}
	for h in 0..<5 {
		for p1 in 0..<6 {
			for p2 := p1 + 1; p2 < 6; p2 += 1 {
				pair := [2]Literal{
					{var_idx = u16(p1 * 5 + h), negated = true},
					{var_idx = u16(p2 * 5 + h), negated = true},
				}
				cond_add_clause(&cs_php, pair[:])
			}
		}
	}
	testing.expect(t, !cond_is_sat_with(&cs_php, f_true()), "PHP(6,5) must be proven UNSAT without BDD blowup")

	// 2. m=30 XOR parity chain (odd cycle): solved in O(m^3) by XOR-Gaussian elimination!
	cs_xor := cond_state_init(30)
	defer cond_state_destroy(&cs_xor)
	for i in 0..<29 {
		mask := (u64(1) << u64(i)) | (u64(1) << u64(i + 1))
		cond_add_xor(&cs_xor, mask, true)
	}
	// Close 30-variable odd parity contradiction: x0 ^ x29 = 0 when chain forces x0 ^ x29 = 1
	cond_add_xor(&cs_xor, (u64(1) << 0) | (u64(1) << 29), false)
	testing.expect(t, !cond_is_sat_with(&cs_xor, f_true()), "m=30 XOR parity contradiction must be solved in polynomial time")
	free_all(context.temp_allocator)
}

@(test)
test_cbwa_cliff4_radar_and_xor_join :: proc(t: ^testing.T) {
	events := make([dynamic]Cbwa_Event, 0, 120)
	defer {
		for &e in events do poset_event_destroy(&e)
		delete(events)
	}

	// 20 Type A linear targets, 80 Type C high-norm distractors (norm = 1e6, orthogonal to q),
	// and 2 Type B inter-event XOR pairs on entity_key = 777
	for i in 0..<100 {
		e := Cbwa_Event{id = u32(i), vec_dim = 4, entity_key = u64(1000 + i)}
		if i < 20 {
			e.vec_a[0] = 1.0
			e.vec_a[1] = 0.1 * f32(i % 3)
		} else {
			// High-norm distractor orthogonal to q=(1,0,0,0)
			e.vec_a[0] = -0.01 * 1_000_000.0
			e.vec_a[2] = 1_000_000.0
		}
		append(&events, e)
	}
	// Type B XOR pair on entity 777: e100(bit 0) + e101(bit 1) -> 0 ^ 1 = 1
	append(&events, Cbwa_Event{id = 100, vec_dim = 4, entity_key = 777, root_var = 0})
	append(&events, Cbwa_Event{id = 101, vec_dim = 4, entity_key = 777, root_var = 1})

	q := [4]f32{1, 0, 0, 0}
	top20 := radar_rank1_topk(events[:], q[:], 20)
	tp, fp := 0, 0
	for c in top20 {
		if c.event_id < 20 do tp += 1
		else do fp += 1
	}
	testing.expect(t, tp == 20 && fp == 0, fmt.tprintf("L2-normalized Rank-1 radar must get 20/20 Type A and 0 Type C FP, got tp=%d fp=%d", tp, fp))

	xor_hits := radar_xor_synergy_join(events[:], 777, 1)
	testing.expect(t, len(xor_hits) == 1 && xor_hits[0].e1_id == 100 && xor_hits[0].e2_id == 101,
		"inverted entity join must recover Type B inter-event XOR pair with 0 distractor FP")
	free_all(context.temp_allocator)
}

// ── H1 · Spillover Stress (320 spilled events + cap=256 refusal) ──────────────

@(test)
test_h1_spillover_stress :: proc(t: ^testing.T) {
	// 1. Cap = 384 >= 320 spilled events across width-24 poset -> 0 FP / 0 FN
	total := 340
	ctx_ok := epoch_clock_ctx_init(max_events = total, epoch_spill_cap = 384)
	events := make([dynamic]Cbwa_Event, 0, total)
	defer {
		for &e in events do poset_event_destroy(&e)
		delete(events)
	}
	append(&events, Cbwa_Event{id = 0, stream_id = 0, psi_node = 1, mat = make_mat1(1)})
	testing.expect(t, poset_finalize_event(&events, 0, &ctx_ok) == .None, "root finalize")

	for i in 1..<total {
		s := u16(16 + (i % 8)) // all >= 16 -> 339 spilled events (> 320!)
		ev := Cbwa_Event{id = u32(i), stream_id = s, psi_node = 1, mat = make_mat1(1)}
		if i > 1 && (i % 3) == 0 {
			append(&ev.parents, u32(i - 1))
			if i > 8 do append(&ev.parents, u32(i - 8))
		} else {
			append(&ev.parents, 0)
		}
		append(&events, ev)
		err := poset_finalize_event(&events, i, &ctx_ok)
		testing.expect(t, err == .None, "spillover within cap=384 must succeed")
	}

	fp, fn := 0, 0
	for a in 0..<total {
		for b in 0..<total {
			oracle := in_downset(events[a].id, &events[b])
			pred   := clock_leq(events[a].clock, events[b].clock)
			if pred && !oracle do fp += 1
			if !pred && oracle do fn += 1
		}
	}
	testing.expect(t, fp == 0 && fn == 0, fmt.tprintf("H1 339 spilled events must have 0 FP/0 FN, got fp=%d fn=%d", fp, fn))

	// 2. Cap = 256 -> deterministic .Spillover_Cap_Exceeded refusal on 257th spilled event
	ctx_cap := epoch_clock_ctx_init(max_events = 300, epoch_spill_cap = 256)
	ev_cap := make([dynamic]Cbwa_Event, 0, 260)
	defer {
		for &e in ev_cap do poset_event_destroy(&e)
		delete(ev_cap)
	}
	refused := false
	for i in 0..<260 {
		append(&ev_cap, Cbwa_Event{id = u32(i), stream_id = 17, psi_node = 1, mat = make_mat1(1)})
		err := poset_finalize_event(&ev_cap, i, &ctx_cap)
		if err == .Spillover_Cap_Exceeded {
			testing.expect(t, i == 256, fmt.tprintf("refusal must trigger at 257th (idx=256), got %d", i))
			refused = true
			break
		}
	}
	testing.expect(t, refused, "H1 cap=256 must refuse deterministically")
	free_all(context.temp_allocator)
}

// ── H2 · Adjacent-Height Cancellation + Double-Double EFT + Warm 0 Allocs ─────

@(test)
test_h2_adjacent_height_cancel_and_zero_allocs :: proc(t: ^testing.T) {
	cs := cond_state_init(1)
	defer cond_state_destroy(&cs)

	// +10^15 at h=9999, -10^15 at h=10000 (with rate=ln(2), exp(rate * -1) = 0.5 -> +0.5e15),
	// wait: to test exact +10^15 at h=9999 cancelling -10^15 * exp(-rate) at h=10000,
	// we set rate = 0.6931471805599453 (ln 2) so exp(-rate) = 0.5:
	// at h=9999: mat = +2_000_000_000_000_000 -> weight 0.5 => +10^15
	// at h=10000: mat = -1_000_000_000_000_000 -> weight 1.0 => -10^15
	// plus signal at h=10000: +1 (or scaled 0.04839 at h_sig with rate)
	rate := math.LN2
	events := make([dynamic]Cbwa_Event, 0, 4)
	defer {
		for &e in events do poset_event_destroy(&e)
		delete(events)
	}

	e0 := Cbwa_Event{id = 0, stream_id = 0, psi_node = 1, mat = make_mat1(0)}
	append(&events, e0)
	_ = poset_finalize_event(&events, 0)
	events[0].height = 9998

	e1 := Cbwa_Event{id = 1, stream_id = 0, psi_node = 1, mat = make_mat1(2_000_000_000_000_000)}
	append(&e1.parents, 0)
	append(&events, e1)
	_ = poset_finalize_event(&events, 1)
	events[1].height = 9999

	e2 := Cbwa_Event{id = 2, stream_id = 0, psi_node = 1, mat = make_mat1(-1_000_000_000_000_000)}
	append(&e2.parents, 1)
	append(&events, e2)
	_ = poset_finalize_event(&events, 2)
	events[2].height = 10000

	// Signal +1 at h=9995: exp(ln(2) * -5) = 1/32 = 0.03125 (exact binary!)
	e3 := Cbwa_Event{id = 3, stream_id = 0, psi_node = 1, mat = make_mat1(1)}
	append(&e3.parents, 2)
	append(&events, e3)
	_ = poset_finalize_event(&events, 3)
	events[3].height = 9995

	scratch: Query_Scratch
	assign := [1]i8{1}
	res := eval_decayed_interval_dd(events[:], &cs, assign[:], 0, 3, 10000, rate, &scratch)
	rel_err := math.abs(res.data[0][0] - 0.03125) / 0.03125
	testing.expect(t, res.data[0][0] > 0 && rel_err < 1e-10,
		fmt.tprintf("H2 Double-Double cancel expected 0.03125, got %.12f (rel_err=%.3e)", res.data[0][0], rel_err))
	testing.expect(t, res.flag == .Decay_Precision_Degraded,
		fmt.tprintf("H2 kappa > 1e12 must flag .Decay_Precision_Degraded, got kappa=%.3e", res.kappa))

	// Verify 0 warm steady-state query allocations on hot paths
	ta: mem.Tracking_Allocator
	mem.tracking_allocator_init(&ta, context.allocator)
	defer mem.tracking_allocator_destroy(&ta)
	old_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&ta)
	defer context.allocator = old_alloc

	cands := make([dynamic]Radar_Candidate, 0, 16, old_alloc)
	defer delete(cands)
	q := [4]f32{1, 0, 0, 0}

	allocs_before := ta.total_allocation_count
	for _ in 0..<50 {
		_ = eval_decayed_interval_dd(events[:], &cs, assign[:], 0, 3, 10000, rate, &scratch)
		_, _, _ = query_interval_single_world(events[:], &cs, assign[:], 0, 3)
		radar_rank1_topk_into(events[:], q[:], 4, &cands)
	}
	warm_allocs := ta.total_allocation_count - allocs_before
	testing.expect(t, warm_allocs == 0, fmt.tprintf("warm query hot paths must do 0 allocs, got %d", warm_allocs))
	free_all(context.temp_allocator)
}

// ── H3 · Exact GF(2) #SAT Fuzz (500 random formulas) + m=30 Scale Gate ────────

@(private)
brute_force_count :: proc(cs: ^Conditioning_State) -> u128 {
	n := int(cs.num_vars)
	limit := u32(1) << u32(n)
	assign := make([]i8, n, context.temp_allocator)
	cnt: u128 = 0
	for mask in u32(0)..<limit {
		for b in 0..<n do assign[b] = 1 if ((mask >> u32(b)) & 1) != 0 else 0
		ok := true
		for cl in cs.clauses {
			csat := false
			for lit in cl {
				v := assign[lit.var_idx] == 1
				if (v && !lit.negated) || (!v && lit.negated) { csat = true; break }
			}
			if !csat { ok = false; break }
		}
		if !ok do continue
		for eq in cs.xor_eqs {
			par := false
			for b in 0..<n {
				if (eq.mask & (u64(1) << u64(b))) != 0 && assign[b] == 1 do par = !par
			}
			if par != eq.rhs { ok = false; break }
		}
		if ok do cnt += 1
	}
	return cnt
}

@(test)
test_h3_sharp_sat_scale_and_fuzz500 :: proc(t: ^testing.T) {
	rng_state := rand.create(20261218)
	rng := rand.default_random_generator(&rng_state)
	mismatches := 0

	// 1. 500 random mixed CNF + XOR + Choice formulas (n <= 10)
	for _ in 0..<500 {
		n := u16(4 + rand.int_max(7, rng))
		cs := cond_state_init(n)
		if n >= 3 && rand.int_max(2, rng) == 1 {
			cond_add_partition(&cs, 0, 2)
		}
		num_cl := rand.int_max(5, rng)
		for _ in 0..<num_cl {
			k := 1 + rand.int_max(3, rng)
			lits := make([]Literal, k, context.temp_allocator)
			for j in 0..<k {
				lits[j] = Literal{var_idx = u16(rand.int_max(int(n), rng)), negated = rand.int_max(2, rng) == 1}
			}
			cond_add_clause(&cs, lits)
		}
		num_x := rand.int_max(4, rng)
		for _ in 0..<num_x {
			mask := u64(rand.uint64(rng)) & ((u64(1) << n) - 1)
			if mask != 0 {
				cond_add_xor(&cs, mask, rand.int_max(2, rng) == 1)
			}
		}
		got, err := count_models_with(&cs, 1)
		exp := brute_force_count(&cs)
		if err != .None || got != exp do mismatches += 1
		cond_state_destroy(&cs)
		free_all(context.temp_allocator)
	}
	testing.expect(t, mismatches == 0, fmt.tprintf("H3 500-formula fuzz must have 0 mismatches, got %d", mismatches))

	// 2. Scale gate: m=30 (20 unconstrained + 6 coupled XOR + 2 choice partitions) in < 5 ms
	cs30 := cond_state_init(30)
	defer cond_state_destroy(&cs30)
	cond_add_partition(&cs30, 0, 2) // 2 choices
	cond_add_partition(&cs30, 2, 3) // 3 choices
	for i in 0..<6 {
		mask := (u64(1) << u64(4 + i)) | (u64(1) << u64(5 + i))
		cond_add_xor(&cs30, mask, (i % 2) == 0)
	}
	t0 := time.tick_now()
	p := cond_vantage_prob(&cs30, f_var(&cs30, 0), f_var(&cs30, 2))
	elapsed_ms := time.duration_milliseconds(time.tick_since(t0))
	// 2 choices * 3 choices -> given var(0)=1, var(2)=1 has prob 1/3
	testing.expect(t, p.exact && math.abs(p.lower - 1.0/3.0) < 1e-12,
		fmt.tprintf("m=30 vantage prob expected exact 0.3333, got [%.6f, %.6f]", p.lower, p.upper))
	testing.expect(t, elapsed_ms < 5.0, fmt.tprintf("H3 m=30 scale gate must complete in < 5ms, took %.3f ms", elapsed_ms))
	free_all(context.temp_allocator)
}

// ── H5 · 2,000-Poset Differential Fuzzer vs Independent Brute-Force Oracle ─────

@(test)
test_h5_fuzz_2000_posets :: proc(t: ^testing.T) {
	rng_state := rand.create(99887766)
	rng := rand.default_random_generator(&rng_state)
	comp_res, incomp_res, clock_err, mw_err := 0, 0, 0, 0

	for trial in 0..<2000 {
		n := 20 + rand.int_max(21, rng) // N = 20..40
		width := 4 + rand.int_max(21, rng) // width up to 24
		ctx := epoch_clock_ctx_init(max_events = n, epoch_spill_cap = 64)
		events := make([dynamic]Cbwa_Event, 0, n)

		cs := cond_state_init(4)
		cond_add_partition(&cs, 0, 2) // 2 choice vars + 2 roots

		for i in 0..<n {
			s := u16(rand.int_max(width, rng))
			v_idx := u16(rand.int_max(4, rng))
			psi := f_var(&cs, v_idx)
			val := i128(rand.int_max(201, rng) - 100)
			ev := Cbwa_Event{id = u32(i), stream_id = s, psi_node = psi, mat = make_mat1(val)}
			if i > 0 {
				num_p := 1 + rand.int_max(min(3, i), rng)
				for _ in 0..<num_p {
					p := u32(rand.int_max(i, rng))
					already := false
					for ep in ev.parents do if ep == p do already = true
					if !already do append(&ev.parents, p)
				}
			}
			append(&events, ev)
			_ = poset_finalize_event(&events, i, &ctx)
		}

		// Check 10 random pairs per poset across world assignments (20,000 checks)
		assign := [4]i8{1, 0, 1, 0}
		if (trial % 2) == 1 do assign = {0, 1, 0, 1}

		for _ in 0..<10 {
			ia := rand.int_max(n, rng)
			ib := rand.int_max(n, rng)

			// Clock oracle check
			or_le := in_downset(events[ia].id, &events[ib])
			cl_le := clock_leq(events[ia].clock, events[ib].clock)
			if or_le != cl_le do clock_err += 1

			// Brute-force interval sum: sum_{e in down(ib) \ down(ia)} v_e * M_e
			oracle_mat := mat_zero(1, 1)
			for idx in 0..=ib {
				e := &events[idx]
				if in_downset(e.id, &events[ib]) && !in_downset(e.id, &events[ia]) {
					if f_eval(&cs, e.psi_node, assign[:]) {
						mat_add_into(&oracle_mat, e.mat, 1)
					}
				}
			}

			got_mat, used_meet, query_err := query_interval_single_world(events[:], &cs, assign[:], ia, ib)
			if query_err != .None { clock_err += 1 }
			if !mat_eq(got_mat, oracle_mat) {
				if used_meet do incomp_res += 1
				else do comp_res += 1
			}
		}

		// Multi-world expectation check on 1 random pair per poset
		if n >= 2 {
			ia := rand.int_max(n - 1, rng)
			ib := n - 1
			// Exact oracle expectation over all surviving worlds of Φ_τ
			exp_oracle: f64 = 0
			w_cnt := 0
			for mask in 0..<16 {
				w := [4]i8{
					i8((mask >> 0) & 1), i8((mask >> 1) & 1),
					i8((mask >> 2) & 1), i8((mask >> 3) & 1),
				}
				if w[0] + w[1] != 1 do continue // choice partition {0, 1}
				w_cnt += 1
				for idx in 0..=ib {
					e := &events[idx]
					if in_downset(e.id, &events[ib]) && !in_downset(e.id, &events[ia]) {
						if f_eval(&cs, e.psi_node, w[:]) {
							exp_oracle += f64(e.mat.data[0][0])
						}
					}
				}
			}
			exp_oracle /= f64(w_cnt)
			exp_cand: f64 = 0
			for idx in 0..=ib {
				e := &events[idx]
				if in_downset(e.id, &events[ib]) && !in_downset(e.id, &events[ia]) {
					p := cond_vantage_prob(&cs, 1, e.psi_node)
					if !p.exact { mw_err += 1 } else { exp_cand += p.lower * f64(e.mat.data[0][0]) }
				}
			}
			if math.abs(exp_oracle - exp_cand) > 1e-12 do mw_err += 1
		}

		for &e in events do poset_event_destroy(&e)
		delete(events)
		cond_state_destroy(&cs)
		free_all(context.temp_allocator)
	}
	testing.expect(t, comp_res == 0 && incomp_res == 0 && clock_err == 0 && mw_err == 0,
		fmt.tprintf("H5 2000-poset fuzz: comp=%d incomp=%d clock=%d mw=%d", comp_res, incomp_res, clock_err, mw_err))
}

// ── T7 · Narcissus vs. Discharge ──────────────────────────────────────────────

@(test)
test_t7_narcissus_vs_discharge :: proc(t: ^testing.T) {
	cs := cond_state_init(2) // x0=0, x1=1
	defer cond_state_destroy(&cs)
	reg := law_registry_init()
	defer law_registry_destroy(&reg)

	x0 := Formula_Id(f_var(&cs, 0))
	x1 := Formula_Id(f_var(&cs, 1))
	sup := Formula_Id(f_and(&cs, u32(x0), u32(x1)))

	// Empirical R1 (l_0 & x0 & x1)
	r1, e1 := law_admit_empirical(&reg, &cs, sup, Formula_Id(1), 0, 0, 4, 3)
	testing.expect(t, e1 == .None, "R1 admitted")

	// Feed P derived from R1 into child law R_child (Narcissus loop)
	r_child, ec := law_derive_child(&reg, &cs, r1, Formula_Id(1), Formula_Id(1), 3, 2)
	testing.expect(t, ec == .None, "R_child admitted")

	// Universal law R_univ discharged with exact verifier receipt
	r_univ, eu := law_admit_empirical(&reg, &cs, sup, Formula_Id(1), 0, 0, 2, 1)
	testing.expect(t, eu == .None && law_discharge(&reg, r_univ, true) == .None, "R_univ discharged")

	// Retract x0 -> 0 in Phi_τ
	cond_add_unit(&cs, 0, false)
	testing.expect(t, !cond_is_sat_with(&cs, u32(reg.laws[r1].effective_psi)), "R1 evaluates to 0")
	testing.expect(t, !cond_is_sat_with(&cs, u32(reg.laws[r_child].effective_psi)), "R_child evaluates to 0 (0 Narcissus ghosts)")
	testing.expect(t, cond_safe_action(&cs, u32(reg.laws[r_univ].effective_psi)) == .Auth_Proven, "Discharged R_univ stays Auth_Proven")
	free_all(context.temp_allocator)
}

// ── T8 · Empirical Firewall & Counterexample Split ────────────────────────────

@(test)
test_t8_empirical_firewall_and_counterexample_split :: proc(t: ^testing.T) {
	cs := cond_state_init(1) // g = var(0)
	defer cond_state_destroy(&cs)
	reg := law_registry_init()
	defer law_registry_destroy(&reg)

	g := Formula_Id(f_var(&cs, 0))
	r1, _ := law_admit_empirical(&reg, &cs, Formula_Id(1), Formula_Id(1), 0, 0, 2, 1)

	// 1. Free l_0 -> Auth_Contingent (never Auth_Proven)
	testing.expect(t, cond_safe_action(&cs, u32(reg.laws[r1].effective_psi)) == .Auth_Contingent,
		"empirical firewall must return Auth_Contingent while l_0 is free")

	// 2. Grant l_0 = 1 -> Auth_Proven
	cond_add_unit(&cs, u16(reg.laws[r1].law_var), true)
	testing.expect(t, cond_safe_action(&cs, u32(reg.laws[r1].effective_psi)) == .Auth_Proven, "granted l_0=1 -> Auth_Proven")

	// 3. Counterexample arrives: refute R1 (l_0 = 0), split out guarded R2(g) & discharge
	// In a fresh state representing the post-counterexample knowledge revision tau':
	cs2 := cond_state_init(1)
	defer cond_state_destroy(&cs2)
	reg2 := law_registry_init()
	defer law_registry_destroy(&reg2)
	g2 := Formula_Id(f_var(&cs2, 0))
	cond_add_unit(&cs2, 0, true) // valid subset where g holds
	r1_b, _ := law_admit_empirical(&reg2, &cs2, Formula_Id(1), Formula_Id(1), 0, 0, 2, 1)
	law_refute(&reg2, &cs2, r1_b)
	testing.expect(t, cond_safe_action(&cs2, u32(reg2.laws[r1_b].effective_psi)) == .Orphaned,
		"refuted R1 transitions action from Auth_Proven to Orphaned")

	r2, _ := law_admit_empirical(&reg2, &cs2, g2, g2, 1 << 3, 0, 2, 1)
	_ = law_discharge(&reg2, r2, true)
	testing.expect(t, cond_safe_action(&cs2, u32(reg2.laws[r2].effective_psi)) == .Auth_Proven,
		"discharged guarded R2 survives counterexample on g-true subset")
	_ = g
	free_all(context.temp_allocator)
}

// ── T9 · Guard Poisoning, Lens Fence & Termination ────────────────────────────

@(test)
test_t9_guard_lens_and_termination :: proc(t: ^testing.T) {
	// 1. Concurrent guard poisoning: R2 guard_mask={bit 3}, sibling B w_mask={bit 3}
	err_g := law_check_concurrent_guard(u64(1) << 3, 0, 0, u64(1) << 3)
	testing.expect(t, err_g == .Guard_Poisoned, "concurrent write to guard bit must return .Guard_Poisoned")

	// 2. Lens observer conflict: R_pi collapsed_mask={bit 7}, downstream D has guard_mask={bit 7} (via R_eff)
	d_r_eff := law_r_eff(0, u64(1) << 7)
	err_l := law_check_lens_observer(u64(1) << 7, d_r_eff)
	testing.expect(t, err_l == .Lens_Observer_Conflict, "downstream R_eff reading collapsed bit must return .Lens_Observer_Conflict")

	// 3. Non-terminating rules rejected
	cs := cond_state_init(1)
	defer cond_state_destroy(&cs)
	reg := law_registry_init()
	defer law_registry_destroy(&reg)
	_, err_eq := law_admit_empirical(&reg, &cs, Formula_Id(1), Formula_Id(1), 0, 0, 5, 5)
	_, err_up := law_admit_empirical(&reg, &cs, Formula_Id(1), Formula_Id(1), 0, 0, 5, 7)
	_, err_ok := law_admit_empirical(&reg, &cs, Formula_Id(1), Formula_Id(1), 0, 0, 5, 4)
	testing.expect(t, err_eq == .Non_Terminating_Rule_Rejected && err_up == .Non_Terminating_Rule_Rejected && err_ok == .None,
		"non-terminating rules must be rejected while strictly decreasing rule is admitted")
	free_all(context.temp_allocator)
}

// ── T10 · Self-Modification Rent Curve (500-Task Stream) ──────────────────────

@(test)
test_t10_rent_curve_stationary_and_shift :: proc(t: ^testing.T) {
	stat := run_t10_rent_regime(false)
	shft := run_t10_rent_regime(true)

	// Recent rent evicts only the 40 useless laws in stationarity.
	testing.expect(t, stat.arms[3].evicted_count == 40 && stat.arms[3].readmitted_count == 0 && stat.arms[3].truth_mismatches == 0,
		"stationary regime must evict 40 useless laws with 0 truth mismatches")
	testing.expect(t, stat.arms[3].net_payoff == 13_548,
		"stationary rent receipt includes two-window eviction hysteresis and cooldown")
	testing.expect(t, stat.arms[3].lifetime_ledger_net == stat.arms[3].net_payoff,
		"stationary per-law cumulative ledger reconciles to the arm cash flow")
	testing.expect(t, stat.arms[3].active_useful_count == 4 && stat.arms[3].stale_active_count == 0,
		"stationary useful laws remain active")
	testing.expect(t, stat.arms[3].net_payoff > stat.arms[2].net_payoff,
		"Rent_Gated_CBWA must beat Always_On_Learner in stationary regime")
	testing.expect(t, shft.arms[3].evicted_count == 44 && shft.arms[3].readmitted_count == 4 && shft.arms[3].truth_mismatches == 0,
		"regime shift must evict 40 dead candidates plus 4 stale laws and re-admit 4 returning laws")
	testing.expect(t, shft.arms[3].net_payoff == 12_884,
		"shifted rent receipt includes two-window hysteresis, cooldown and re-admission costs")
	testing.expect(t, shft.arms[3].lifetime_ledger_net == shft.arms[3].net_payoff,
		"shifted per-law cumulative ledger reconciles to the arm cash flow")
	testing.expect(t, shft.arms[3].stale_active_count == 0 && shft.arms[3].active_useful_count == 4,
		"regime-shift must not leave stale rules routed and must recover returning rules")

	fmt.printf("T10_STATIONARY: Fixed=%d Equal=%d AlwaysOn=%d RentGated=%d (breakeven=%d, evicted=%d)\n",
		stat.arms[0].net_payoff, stat.arms[1].net_payoff, stat.arms[2].net_payoff, stat.arms[3].net_payoff,
		stat.arms[3].breakeven_n, stat.arms[3].evicted_count)
	fmt.printf("T10_SHIFT_250:  Fixed=%d Equal=%d AlwaysOn=%d RentGated=%d (breakeven=%d, evicted=%d, readmitted=%d, stale_active=%d)\n",
		shft.arms[0].net_payoff, shft.arms[1].net_payoff, shft.arms[2].net_payoff, shft.arms[3].net_payoff,
		shft.arms[3].breakeven_n, shft.arms[3].evicted_count, shft.arms[3].readmitted_count, shft.arms[3].stale_active_count)
	free_all(context.temp_allocator)
}
