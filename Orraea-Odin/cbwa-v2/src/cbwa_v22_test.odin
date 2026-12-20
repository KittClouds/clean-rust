package cbwa_v2

import "core:testing"

@(test)
test_a003_rent_window_evicts_despite_lifetime_credit_and_readmits :: proc(t: ^testing.T) {
	cs := cond_state_init(1)
	defer cond_state_destroy(&cs)
	reg := law_registry_init()
	defer law_registry_destroy(&reg)
	law_id, err := law_admit_empirical(
		&reg, &cs, Formula_Id(f_true()), Formula_Id(f_true()), 0, 0, 3, 2,
		acq_cost = 5, attempt_cost = 3, admission_cost = 4,
	)
	if err != .None do return
	law := &reg.laws[law_id]
	testing.expect(t, law.lifetime_net == -9, "lifetime ledger starts with acquisition and admission costs")

	for _ in 0..<8 {
		result := router_update_rent(law, saved_delta = 12, per_attempt_cost = 3, w_warm = 8, tau_evict = 10)
		testing.expect(t, result.action == .Observed, "positive current rent keeps the law routed")
		testing.expect(t, result.cost_paid == 3, "every routed attempt reports its marginal query cost")
	}
	varied := Rent_Result{}
	for i in 0..<8 {
		varied = router_update_rent(law, saved_delta = 0, per_attempt_cost = 3, w_warm = 8, tau_evict = 10)
		if i < 7 do testing.expect(t, varied.action == .Observed, "one negative window does not trigger rent thrash eviction")
	}
	testing.expect(t, varied.action == .Evicted && !law.routed, "negative recent rent evicts despite positive lifetime credit")
	testing.expect(t, law.lifetime_net > 0 && law.rent_window_sum == -24, "lifetime accounting and active rent window remain distinct")
	testing.expect(t, law.status == .Empirical, "router eviction does not alter logical law status")

	// Re-entry is frozen through a cooldown so 7-tick regime oscillations cannot
	// immediately repay admission cost on alternating probe windows.
	for _ in 0..<7 {
		cool := router_probe_rent(law, predicted_saved = 12, probe_cost = 1)
		testing.expect(t, cool.action == .None, "cooldown suppresses premature rent probes")
	}
	testing.expect(t, law.probe_count == 0 && law.probe_cooldown_ticks == 9,
		"short-lived return regime cannot trigger admission during cooldown")
	for _ in 0..<9 do _ = router_probe_rent(law, predicted_saved = 0, probe_cost = 1)

	// One negative re-admission probe, followed by two positive checks on cadence.
	for _ in 0..<7 do _ = router_probe_rent(law, predicted_saved = 0, probe_cost = 1)
	negative := router_probe_rent(law, predicted_saved = 0, probe_cost = 1)
	testing.expect(t, negative.action == .Probe && !law.routed, "negative probe leaves the law archived")
	for _ in 0..<7 do _ = router_probe_rent(law, predicted_saved = 12, probe_cost = 1)
	first_positive := router_probe_rent(law, predicted_saved = 12, probe_cost = 1)
	testing.expect(t, first_positive.action == .Probe && !law.routed, "one positive probe is insufficient")
	for _ in 0..<7 do _ = router_probe_rent(law, predicted_saved = 12, probe_cost = 1)
	second_positive := router_probe_rent(law, predicted_saved = 12, probe_cost = 1)
	testing.expect(t, second_positive.action == .Readmitted && law.routed && second_positive.cost_paid == 5,
		"two positive probes re-admit the rule and charge probe plus admission cost")
	testing.expect(t, law.active_cooldown_ticks == RENT_REENTRY_COOLDOWN_TICKS,
		"re-admitted rule receives a minimum-tenure hysteresis window")
	testing.expect(t, law.probe_count == 3 && law.readmission_count == 1 && law.lifetime_net == 32,
		"lifetime ledger exactly retains admissions, attempts, probes, and re-admission cost")
}

@(test)
test_a003_causal_cut_compaction_preserves_overlapping_anchors :: proc(t: ^testing.T) {
	ctx := epoch_clock_ctx_init(max_events = 16, epoch_spill_cap = 2)
	events := make([dynamic]Cbwa_Event, 0, 8)
	defer {
		for &ev in events do poset_event_destroy(&ev)
		delete(events)
	}

	append(&events, Cbwa_Event{id = 0, stream_id = 16, psi_node = f_true(), mat = make_mat1(1)})
	testing.expect(t, poset_finalize_event(&events, 0, &ctx) == .None, "first epoch spill finalizes")
	append(&events, Cbwa_Event{id = 1, stream_id = 17, psi_node = f_true(), mat = make_mat1(10)})
	testing.expect(t, poset_finalize_event(&events, 1, &ctx) == .None, "second concurrent spill finalizes")
	join := Cbwa_Event{id = 2, stream_id = 0, psi_node = f_true(), mat = make_mat1(3)}
	append(&join.parents, 0, 1)
	append(&events, join)
	testing.expect(t, poset_finalize_event(&events, 2, &ctx) == .None, "diamond join finalizes")

	// A third spill fails at the cap. It depends only on event 0, so event 1
	// remains concurrent across the epoch boundary after retry.
	pending := Cbwa_Event{id = 3, stream_id = 18, psi_node = f_true(), mat = make_mat1(8)}
	append(&pending.parents, 0)
	append(&events, pending)
	testing.expect(t, poset_finalize_event(&events, 3, &ctx) == .Spillover_Cap_Exceeded,
		"spill cap refusal is deterministic before compaction")

	cs := cond_state_init(0)
	defer cond_state_destroy(&cs)
	assign: [0]i8
	left_before, _, err_lb := query_interval_single_world(events[:3], &cs, assign[:], 0, 2)
	right_before, _, err_rb := query_interval_single_world(events[:3], &cs, assign[:], 1, 2)
	testing.expect(t, err_lb == .None && err_rb == .None, "pre-cut queries use one history generation")
	order_before: [3][3]bool
	for a in 0..<3 do for b in 0..<3 do order_before[a][b] = clock_leq(events[a].clock, events[b].clock)

	anchors := [3]u32{0, 1, 2}
	testing.expect(t, poset_epoch_compact(events[:], &ctx, anchors[:]) == .None,
		"sealed down-set compacts while active query anchors remain registered")
	testing.expect(t, ctx.epoch_id == 1 && ctx.spill_count == 0 && ctx.sealed_event_count == 3,
		"compaction starts a fresh spill-id epoch at the finalized cut")
	testing.expect(t, poset_finalize_event(&events, 3, &ctx) == .None,
		"pending event retries successfully against the new epoch")
	testing.expect(t, events[3].epoch_id == 1 && events[3].clock.spill_id == 2 && ctx.spill_count == 1,
		"spill budget resets per epoch while globally unique IDs preserve old anchor identity")

	for a in 0..<3 {
		for b in 0..<3 {
			testing.expect(t, order_before[a][b] == clock_leq(events[a].clock, events[b].clock),
				"old overlapping anchor order is unchanged by compaction")
		}
	}
	left_after, _, err_la := query_interval_single_world(events[:3], &cs, assign[:], 0, 2)
	right_after, _, err_ra := query_interval_single_world(events[:3], &cs, assign[:], 1, 2)
	testing.expect(t, err_la == .None && err_ra == .None, "post-cut queries use one history generation")
	testing.expect(t, mat_eq(left_before, left_after) && mat_eq(right_before, right_after),
		"overlapping pre-cut query results remain identical")
	testing.expect(t, clock_leq(events[0].clock, events[3].clock) && !clock_leq(events[3].clock, events[0].clock),
		"declared parent remains ordered across the cut")
	testing.expect(t, !clock_leq(events[1].clock, events[3].clock) && !clock_leq(events[3].clock, events[1].clock),
		"compaction does not turn an unrelated sealed event into a causal parent")
	new_interval, used_meet, err_new := query_interval_single_world(events[:], &cs, assign[:], 1, 3)
	testing.expect(t, err_new == .None, "cross-cut query remains in the current generation")
	testing.expect(t, used_meet, "cross-cut concurrent anchors retain meet-form query semantics")
	testing.expect(t, new_interval.data[0][0] == 9, "cross-epoch meet interval preserves both independent branch effects")

	bad_anchor := [1]u32{99}
	testing.expect(t, poset_epoch_compact(events[:], &ctx, bad_anchor[:]) == .Causal_Cut_Invalid,
		"invalid active anchor refuses compaction")
}
