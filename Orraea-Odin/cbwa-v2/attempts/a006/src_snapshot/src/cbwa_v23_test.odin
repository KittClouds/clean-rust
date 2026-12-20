package cbwa_v2

import "core:testing"
import "core:math"
import "core:fmt"

@(test)
test_a005_shared_origin_and_nuisance_projection :: proc(t: ^testing.T) {
	// Two UI/root IDs from one attested assertion are tied to one Boolean root.
	cs_roots := cond_state_init(2)
	defer cond_state_destroy(&cs_roots)
	testing.expect(t, cond_bind_shared_origin(&cs_roots, 0, 0xB10_0001), "first root origin binds")
	testing.expect(t, cond_bind_shared_origin(&cs_roots, 1, 0xB10_0001), "duplicate root shares origin")
	testing.expect(t, !cond_bind_shared_origin(&cs_roots, 1, 0xB10_0002), "a bound root cannot be laundered into a second origin")
	p_same := cond_vantage_prob(&cs_roots, f_var(&cs_roots, 0), f_var(&cs_roots, 1))
	testing.expect(t, p_same.exact && p_same.lower == 1.0, "shared-origin duplicate cannot count as independent corroboration")

	// Branch A has 10 free nuisance bits; branch B fixes them all to zero.
	// Ordinary #SAT gives A 1024 representations and B one. Projected worlds
	// correctly retain only the two root assignments and assign each once.
	cs := cond_state_init(12)
	defer cond_state_destroy(&cs)
	cond_add_partition(&cs, 0, 2)
	for v in 2..<12 {
		_ = cond_mark_nuisance(&cs, u16(v))
		cl := [2]Literal{{var_idx = 0}, {var_idx = u16(v), negated = true}}
		cond_add_clause(&cs, cl[:])
	}
	a := f_var(&cs, 0)
	b := f_var(&cs, 1)
	legacy_a, legacy_a_err := count_models_with(&cs, a)
	legacy_b, legacy_b_err := count_models_with(&cs, b)
	testing.expect(t, legacy_a_err == .None && legacy_a == 1024, "full assignment count exposes nuisance multiplicity on A")
	testing.expect(t, legacy_b_err == .None && legacy_b == 1, "full assignment count exposes the fixed nuisance branch on B")
	p_projected := cond_vantage_prob(&cs, 1, a)
	testing.expect(t, p_projected.exact && math.abs(p_projected.lower - 0.5) < 1e-12,
		"existential nuisance projection gives equal weight to the two primary worlds")
}

@(test)
test_a005_recursive_solver_depth_fails_closed :: proc(t: ^testing.T) {
	cs := cond_state_init(1)
	defer cond_state_destroy(&cs)
	node := f_var(&cs, 0)
	for _ in 0..<300 do node = f_or(&cs, node, f_var(&cs, 0))
	status := cond_sat_with_status(&cs, node, work_budget = 1_000_000)
	testing.expect(t, status == .Unresolved, "deep formula encoding stops at the explicit recursion ceiling")
	testing.expect(t, cond_safe_action(&cs, node) == .Solver_Unresolved,
		"action authorization fails closed when its formula exceeds the recursion ceiling")
}

@(test)
test_a005_solver_budget_returns_honest_interval :: proc(t: ^testing.T) {
	// PHP(6,5) is a connected non-XOR 3-CNF-ish refutation surface. The small
	// work cap must terminate with an interval rather than exploring DPLL forever.
	cs := cond_state_init(30)
	defer cond_state_destroy(&cs)
	for pigeon in 0..<6 {
		lits := make([]Literal, 5, context.temp_allocator)
		for hole in 0..<5 do lits[hole] = Literal{var_idx = u16(pigeon * 5 + hole)}
		cond_add_clause(&cs, lits)
	}
	for hole in 0..<5 {
		for p1 in 0..<6 {
			for p2 := p1 + 1; p2 < 6; p2 += 1 {
				pair := [2]Literal{{var_idx = u16(p1 * 5 + hole), negated = true}, {var_idx = u16(p2 * 5 + hole), negated = true}}
				cond_add_clause(&cs, pair[:])
			}
		}
	}
	value := f_var(&cs, 0)
	count := count_models_with_bounds(&cs, value, work_budget = 128)
	testing.expect(t, !count.exact && count.status == .Budget_Exhausted && count.lower == 0 && count.upper == (u128(1) << 30),
		"non-XOR CNF bomb is cut off with a conservative model-count interval")
	p := cond_vantage_prob(&cs, 1, value, work_budget = 128)
	testing.expect(t, !p.exact && p.status == .Budget_Exhausted && p.lower == 0 && p.upper == 1,
		"uncertain probability is reported as an interval, never as a point estimate")
}

@(test)
test_a005_seven_tick_regime_does_not_rent_thrash :: proc(t: ^testing.T) {
	law := Law_Record{routed = false, admission_cost = 8, probe_cooldown_ticks = RENT_REENTRY_COOLDOWN_TICKS, eviction_count = 1}
	for tick in 0..<280 {
		positive_phase := (tick % 14) < 7
		if law.routed {
			saved: i64 = 0
			if positive_phase do saved = 12
			_ = router_update_rent(&law, saved, per_attempt_cost = 3, w_warm = 8, tau_evict = 10)
		} else {
			saved: i64 = 0
			if positive_phase do saved = 12
			_ = router_probe_rent(&law, saved, probe_cost = 1)
		}
	}
	testing.expect(t, law.readmission_count <= 1 && law.eviction_count == 1,
		fmt.tprintf("seven-tick oscillation must not thrash; evictions=%d readmissions=%d routed=%v",
			law.eviction_count, law.readmission_count, law.routed))
}

@(test)
test_a005_history_reclaim_releases_generation :: proc(t: ^testing.T) {
	ctx := epoch_clock_ctx_init(max_events = 8, epoch_spill_cap = 4)
	events := make([dynamic]Cbwa_Event, 0, 4)
	defer {
		for &ev in events do poset_event_destroy(&ev, ctx.allocator)
		delete(events)
	}
	append(&events, Cbwa_Event{id = 0, stream_id = 0, psi_node = f_true(), mat = make_mat1(7)})
	testing.expect(t, poset_finalize_event(&events, 0, &ctx) == .None, "current generation event finalizes")
	old_clock := events[0].clock
	old_event := events[0] // retained only as a stale-handle rejection fixture
	testing.expect(t, poset_epoch_compact(events[:], &ctx) == .None, "complete prefix seals before reclamation")
	active := [1]u32{0}
	testing.expect(t, poset_history_reclaim(&events, &ctx, active[:]) == .History_Reclaim_Refused,
		"reclamation refuses while any query anchor remains active")
	testing.expect(t, len(events) == 1 && ctx.history_generation == 0, "refused reclamation leaves history untouched")
	testing.expect(t, poset_history_reclaim(&events, &ctx) == .None, "retired sealed generation reclaims cleanly")
	testing.expect(t, len(events) == 0 && ctx.history_generation == 1 && ctx.finalized_count == 0,
		"cold cut frees old event arrays and advances the generation")

	append(&events, Cbwa_Event{id = 0, stream_id = 0, psi_node = f_true(), mat = make_mat1(9)})
	testing.expect(t, poset_finalize_event(&events, 0, &ctx) == .None, "new generation restarts event IDs")
	testing.expect(t, events[0].clock.history_generation == 1 && !clock_leq(old_clock, events[0].clock),
		"reused event IDs cannot compare across generation boundaries")
	cs := cond_state_init(0)
	defer cond_state_destroy(&cs)
	assign: [0]i8
	mixed := [2]Cbwa_Event{old_event, events[0]}
	_, _, err := query_interval_single_world(mixed[:], &cs, assign[:], 0, 1)
	testing.expect(t, err == .History_Generation_Mismatch, "stale event pairing is rejected before history access")
}
