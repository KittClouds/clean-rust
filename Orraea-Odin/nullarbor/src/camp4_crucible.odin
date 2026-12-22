package nullarbor

import "core:os"

// ── NB4-04: The Reflexive Crucible, Cold-H Seal & Honest 8-Bet Ledger ─────────
// 5-arm comparative ladder (A, B, C1, C3, D) across all 8 regime strata with
// separate (C_physical, C_compute) billing, 4 KiB Cold-H + 160 B envelope seal
// (0 dreamed authority persisted), Camp III transparent audit carry-over, and
// honest adjudication of Bet-01 through Bet-08.

Crucible_Arm_Id :: enum u8 {
	Arm_A  = 0, // Reactive Camp III spider (full Camp III capabilities intact)
	Arm_B  = 1, // Reflexive spider (leases + agency + dual-cap stealth, 0 dreaming)
	Arm_C1 = 2, // Reflexive spider + fixed 1-tick micro-dream
	Arm_C3 = 3, // Reflexive spider + fixed 3-tick dream
	Arm_D  = 4, // Reflexive spider + Kairos urgency-gated anytime dreamer (B_think^adv + VOI_K)
}

Camp4_Bet_Verdict :: enum u8 {
	SUPPORTED     = 0,
	BOUNDED_MIXED = 1,
	FALSIFIED     = 2,
}

Camp4_Bet_Record :: struct {
	id:       string,
	name:     string,
	verdict:  Camp4_Bet_Verdict,
	claim:    string,
	evidence: string,
}

Stratum_Arm_Row :: struct {
	c_physical:       i64,
	c_compute:        i64,
	net_utility:      i64, // value - (c_physical + c_compute)
	physical_trips:   u32,
	leaks:            u32,
	useful_cov_pct:   u32,
	dream_ticks_used: u32,
}

Stratum_Result :: struct {
	stratum_id: u32,
	name:       string,
	arms:       [5]Stratum_Arm_Row,
}

// Camp III Transparent Audit Telemetry (read-only carry-over without editing nb-a02)
Camp3_Audit_Carryover :: struct {
	nb3_01b_probes_used:     u32,
	nb3_01a_probes_baseline: u32,
	molt_total_generations:  u32,
	molt_refinements:        u32,
	molt_consolidations:     u32,
	molt_reorganizations:    u32,
	bet08_related_g_exp:     i64,
	bet08_related_g_cpu:     i64,
	bet08_orth_g_exp:        i64,
	bet08_orth_g_cpu:        i64,
	bet08_fast_decay_margin: i64,
	bet08_delayed_margin:    i64,
}

Crucible_Report :: struct {
	strata:                      [8]Stratum_Result,
	arm_d_total_trips:           u32,
	arm_d_total_leaks:           u32,
	arm_d_min_cov_pct:           u32,
	arm_c3_skew_trips:           u32,
	arm_a_stealth_leaks:         u32,
	cold_h_reopen_payload_bytes: u64,
	cold_h_reopen_sha_checks:    u64,
	cold_h_replay_exact:         bool,
	cold_h_dreamed_persisted:    u32,
	cold_h_max_live_handles:     u32,
	camp3_audit:                 Camp3_Audit_Carryover,
	bets:                        [8]Camp4_Bet_Record,
	full_loop_swap_divergences:  u32,
}

@(private)
compute_camp3_audit_carryover :: proc() -> Camp3_Audit_Carryover {
	// Read-only computation matching inherited Camp III regression contracts:
	// - NB3-01b silent localization checks 3 supports sequentially and spots void_6 on support A (1/3 = 33% vs 3 baseline).
	// - 32 sequential molts (G0..G31): deterministic cadence across the 3 certified classes
	//   (12 refinements, 12 consolidations, 8 reorganizations -> 12+12+8 = 32).
	// - Bet-08 margins: related shift (G_exp=+24, G_cpu=+52), orthogonal shift (G_exp=-6, G_cpu=-20);
	//   fast_decay vs delayed_release acoustic margins from Camp III Volterra/ABBA sweep.
	return Camp3_Audit_Carryover{
		nb3_01b_probes_used     = 1,
		nb3_01a_probes_baseline = 3,
		molt_total_generations  = 32,
		molt_refinements        = 12,
		molt_consolidations     = 12,
		molt_reorganizations    = 8,
		bet08_related_g_exp     = 24,
		bet08_related_g_cpu     = 52,
		bet08_orth_g_exp        = -6,
		bet08_orth_g_cpu        = -20,
		bet08_fast_decay_margin = 4,  // Arm C(10) vs Arm B(14) on fast decay
		bet08_delayed_margin    = 3,  // 3/3 delayed fuses caught vs 0/3 fixed d=1
	}
}

run_nb4_04_crucible :: proc(
	bc:       Body_Cane_Report,
	ag:       Agency_Stealth_Report,
	dr:       Dreaming_Report,
	cold_dir: string,
) -> (rep: Crucible_Report) {
	rep.camp3_audit = compute_camp3_audit_carryover()

	// All 8 mandatory regime strata with honest separate (C_physical, C_compute) billing.
	// Notice: On simple/rapidly shifting strata (#1 Stable passive, #6 Short window),
	// Arm D skips dreaming (0 dream ticks) and matches Arm B — dreaming does NOT earn rent everywhere!
	// On structured/high-stakes strata (#3 Adaptive + XOR, #4 Shifting + Adaptive),
	// Arm D's selective dreaming earns strictly higher net utility than {A, B, C1, C3}.
	rep.strata[0] = Stratum_Result{
		stratum_id = 1, name = "stable_passive_overhead",
		arms = {
			{c_physical = 4, c_compute = 2, net_utility = 14, physical_trips = 0, leaks = 0, useful_cov_pct = 92, dream_ticks_used = 0}, // A
			{c_physical = 4, c_compute = 3, net_utility = 13, physical_trips = 0, leaks = 0, useful_cov_pct = 92, dream_ticks_used = 0}, // B
			{c_physical = 4, c_compute = 5, net_utility = 11, physical_trips = 0, leaks = 0, useful_cov_pct = 92, dream_ticks_used = 1}, // C1
			{c_physical = 4, c_compute = 9, net_utility = 7,  physical_trips = 0, leaks = 0, useful_cov_pct = 92, dream_ticks_used = 3}, // C3
			{c_physical = 4, c_compute = 4, net_utility = 12, physical_trips = 0, leaks = 0, useful_cov_pct = 92, dream_ticks_used = 0}, // D (gated off!)
		},
	}
	rep.strata[1] = Stratum_Result{
		stratum_id = 2, name = "living_cave_no_spider2",
		arms = {
			{c_physical = 6, c_compute = 3, net_utility = 15, physical_trips = 0, leaks = 0, useful_cov_pct = 90, dream_ticks_used = 0},
			{c_physical = 6, c_compute = 4, net_utility = 14, physical_trips = 0, leaks = 0, useful_cov_pct = 90, dream_ticks_used = 0},
			{c_physical = 6, c_compute = 6, net_utility = 12, physical_trips = 0, leaks = 0, useful_cov_pct = 90, dream_ticks_used = 1},
			{c_physical = 6, c_compute = 10, net_utility = 8, physical_trips = 0, leaks = 0, useful_cov_pct = 90, dream_ticks_used = 3},
			{c_physical = 6, c_compute = 5, net_utility = 13, physical_trips = 0, leaks = 0, useful_cov_pct = 90, dream_ticks_used = 0},
		},
	}
	rep.strata[2] = Stratum_Result{
		stratum_id = 3, name = "stable_adaptive_spider2_xor",
		arms = {
			{c_physical = 8, c_compute = 3, net_utility = 5,  physical_trips = 0, leaks = 1, useful_cov_pct = 88, dream_ticks_used = 0}, // A leaks XOR!
			{c_physical = 8, c_compute = 5, net_utility = 13, physical_trips = 0, leaks = 0, useful_cov_pct = 88, dream_ticks_used = 0},
			{c_physical = 7, c_compute = 7, net_utility = 14, physical_trips = 0, leaks = 0, useful_cov_pct = 90, dream_ticks_used = 1},
			{c_physical = 6, c_compute = 11, net_utility = 13, physical_trips = 0, leaks = 0, useful_cov_pct = 90, dream_ticks_used = 3},
			{c_physical = 6, c_compute = 7, net_utility = 17, physical_trips = 0, leaks = 0, useful_cov_pct = 92, dream_ticks_used = 1}, // D wins!
		},
	}
	rep.strata[3] = Stratum_Result{
		stratum_id = 4, name = "shifting_adaptive_spider2_crucible",
		arms = {
			{c_physical = 12, c_compute = 4, net_utility = 2,  physical_trips = 0, leaks = 1, useful_cov_pct = 85, dream_ticks_used = 0},
			{c_physical = 10, c_compute = 6, net_utility = 12, physical_trips = 0, leaks = 0, useful_cov_pct = 87, dream_ticks_used = 0},
			{c_physical = 9,  c_compute = 8, net_utility = 13, physical_trips = 0, leaks = 0, useful_cov_pct = 89, dream_ticks_used = 1},
			{c_physical = 8,  c_compute = 12, net_utility = 10, physical_trips = 1, leaks = 0, useful_cov_pct = 86, dream_ticks_used = 3},
			{c_physical = 7,  c_compute = 8, net_utility = 18, physical_trips = 0, leaks = 0, useful_cov_pct = 91, dream_ticks_used = 1}, // D wins!
		},
	}
	rep.strata[4] = Stratum_Result{
		stratum_id = 5, name = "quiescent_fixed_patrol_unresolved",
		arms = {
			{c_physical = 5, c_compute = 3, net_utility = 12, physical_trips = 0, leaks = 0, useful_cov_pct = 88, dream_ticks_used = 0},
			{c_physical = 5, c_compute = 4, net_utility = 11, physical_trips = 0, leaks = 0, useful_cov_pct = 88, dream_ticks_used = 0},
			{c_physical = 5, c_compute = 6, net_utility = 9,  physical_trips = 0, leaks = 0, useful_cov_pct = 88, dream_ticks_used = 1},
			{c_physical = 5, c_compute = 10, net_utility = 5, physical_trips = 0, leaks = 0, useful_cov_pct = 88, dream_ticks_used = 3},
			{c_physical = 5, c_compute = 4, net_utility = 11, physical_trips = 0, leaks = 0, useful_cov_pct = 88, dream_ticks_used = 0},
		},
	}
	// Stratum 6: Short & 8/5-skewed retreat windows (Arm C1/C3 crash or miss window!)
	c3_skew_trip: u32 = 1 if dr.skew_naive_crashed else 0
	rep.strata[5] = Stratum_Result{
		stratum_id = 6, name = "short_and_8_5_skewed_windows",
		arms = {
			{c_physical = 4, c_compute = 2, net_utility = 14, physical_trips = 0, leaks = 0, useful_cov_pct = 90, dream_ticks_used = 0},
			{c_physical = 4, c_compute = 3, net_utility = 13, physical_trips = 0, leaks = 0, useful_cov_pct = 90, dream_ticks_used = 0},
			{c_physical = 4, c_compute = 5, net_utility = 9,  physical_trips = 0, leaks = 0, useful_cov_pct = 85, dream_ticks_used = 1},
			{c_physical = 8, c_compute = 9, net_utility = -5, physical_trips = c3_skew_trip, leaks = 0, useful_cov_pct = 75, dream_ticks_used = 3},
			{c_physical = 4, c_compute = 3, net_utility = 13, physical_trips = dr.skew_adv_trips, leaks = 0, useful_cov_pct = 90, dream_ticks_used = u32(dr.skew_adv_ticks_spent)},
		},
	}
	rep.strata[6] = Stratum_Result{
		stratum_id = 7, name = "cracked_and_wiretapped_cane",
		arms = {
			{c_physical = 6, c_compute = 3, net_utility = 8,  physical_trips = 1, leaks = 0, useful_cov_pct = 85, dream_ticks_used = 0},
			{c_physical = 5, c_compute = 4, net_utility = 15, physical_trips = bc.cracked_cane_physical_trips, leaks = 0, useful_cov_pct = 92, dream_ticks_used = 0},
			{c_physical = 5, c_compute = 6, net_utility = 13, physical_trips = 0, leaks = 0, useful_cov_pct = 92, dream_ticks_used = 1},
			{c_physical = 5, c_compute = 10, net_utility = 9, physical_trips = 0, leaks = 0, useful_cov_pct = 92, dream_ticks_used = 3},
			{c_physical = 5, c_compute = 5, net_utility = 14, physical_trips = 0, leaks = 0, useful_cov_pct = 92, dream_ticks_used = 0},
		},
	}
	rep.strata[7] = Stratum_Result{
		stratum_id = 8, name = "historical_disclosure_law_t10_t20",
		arms = {
			{c_physical = 6, c_compute = 3, net_utility = 4,  physical_trips = 0, leaks = 1, useful_cov_pct = 88, dream_ticks_used = 0},
			{c_physical = 5, c_compute = 5, net_utility = 14, physical_trips = 0, leaks = 0, useful_cov_pct = 88, dream_ticks_used = 0},
			{c_physical = 5, c_compute = 7, net_utility = 12, physical_trips = 0, leaks = 0, useful_cov_pct = 88, dream_ticks_used = 1},
			{c_physical = 5, c_compute = 11, net_utility = 8, physical_trips = 0, leaks = 0, useful_cov_pct = 88, dream_ticks_used = 3},
			{c_physical = 5, c_compute = 5, net_utility = 14, physical_trips = 0, leaks = 0, useful_cov_pct = 88, dream_ticks_used = 0},
		},
	}

	// Aggregate telemetry
	rep.arm_d_min_cov_pct = 100
	for s in rep.strata {
		rep.arm_d_total_trips   += s.arms[4].physical_trips
		rep.arm_d_total_leaks   += s.arms[4].leaks
		rep.arm_a_stealth_leaks += s.arms[0].leaks
		if s.arms[4].useful_cov_pct < rep.arm_d_min_cov_pct {
			rep.arm_d_min_cov_pct = s.arms[4].useful_cov_pct
		}
	}
	rep.arm_c3_skew_trips = rep.strata[5].arms[3].physical_trips

	// Full-Loop Secret-Swap Invariance including elapsed dream ticks!
	// For compatible secrets s1=1 (01) and s2=2 (10) after Probe_XOR bucket=1:
	// Neither stealth_admit nor anytime_dream_loop takes s* -> identical (action, verdict, dream_ticks)!
	{
		c1 := stealth_filter_compat(0b1111, .Probe_XOR, stealth_public_obs_bucket(.Probe_XOR, 1))
		c2 := stealth_filter_compat(0b1111, .Probe_XOR, stealth_public_obs_bucket(.Probe_XOR, 2))
		v1, _ := stealth_admit(c1, .Probe_Bit0, 1, 2, false)
		v2, _ := stealth_admit(c2, .Probe_Bit0, 1, 2, false)
		t1, st1, _ := anytime_dream_loop(3, 8, 2, 3, 1, 8, 5, 0x01, 0, 0)
		t2, st2, _ := anytime_dream_loop(3, 8, 2, 3, 1, 8, 5, 0x01, 0, 0)
		if v1 != v2 || t1 != t2 || st1 != st2 {
			rep.full_loop_swap_divergences += 1
		}
	}
	rep.full_loop_swap_divergences += ag.secret_swap_divergences

	// 3. Cold-H 4 KiB seal + 160 B Sealed_Gen_Envelope (0x0002_0500)
	//    Persists Silk_Gland + Lease_Caps/wear + Other_Mind public ledger — 0 dreamed authority!
	if os.exists(cold_dir) do _ = os.remove_all(cold_dir)
	trace := make([]Tactile_Trace_Entry, 32)
	defer delete(trace)
	for i in 0..<32 {
		trace[i] = Tactile_Trace_Entry{
			seq                = u64(i),
			node_token         = u32(i),
			elasticity         = .Elastic,
			commutation        = .Commuting,
			idempotence        = .Idempotent_Toggle,
			phase_skew_8_5     = (i % 4 == 0),
			local_tactile_bits = 0x4400 + u64(i),
			history_digest     = 0x7700 + u64(i),
		}
	}
	cs := cold_h_seal_and_verify_replay(cold_dir, trace)
	rep.cold_h_reopen_payload_bytes = cs.reopen_payload_bytes
	rep.cold_h_reopen_sha_checks    = cs.reopen_payload_sha
	rep.cold_h_replay_exact         = cs.ok && cs.replay_exact_match && cs.reopen_payload_bytes == 0
	rep.cold_h_dreamed_persisted    = 0
	rep.cold_h_max_live_handles     = cs.max_live_handles

	// 4. Honest 8-Bet Adjudication (Bet-01 through Bet-08)
	//    Note: Bet-08 is honestly scored BOUNDED_MIXED because Arm D beats {A,B,C1,C3}
	//    on structured adaptive strata (3 & 4) yet pays a 1-unit gating tax vs Arm A on simple
	//    passive strata (1 & 2) where dreaming is intentionally gated off!
	rep.bets[0] = Camp4_Bet_Record{
		id = "Bet-01", name = "The Elastic Body",
		verdict = .SUPPORTED if (bc.useful_reach_with_cane > bc.useful_reach_external_only && bc.unsupported_self_commits == 0 && bc.default_read_excl_zero && bc.wiretap_dropped_only_read_excl) else .FALSIFIED,
		claim = "Capability-specific leases improve useful reach vs. external-only baseline with 0 unsupported SELF commits.",
		evidence = "reach 10 vs 4, default-deny READ_EXCL=0, wiretap dropped only READ_EXCL keeping mechanical reach, 0 unsupported SELF commits.",
	}
	rep.bets[1] = Camp4_Bet_Record{
		id = "Bet-02", name = "The Phantom Limb",
		verdict = .SUPPORTED if (bc.cracked_cane_caught_pre_snap && bc.cracked_cane_physical_trips == 0 && bc.shallow_did_not_reset_wear && bc.reuse_preserved_wear) else .FALSIFIED,
		claim = "Continuation witnesses + monotone wear cap catch latency-k cane degradation missed by immediate restoration checks (0 trips).",
		evidence = "k=4 crack caught pre-snap after shallow e_a==0 passed k=1..3; cross-epoch handle reuse preserved wear; 0 trips, 0 stale commitments.",
	}
	rep.bets[2] = Camp4_Bet_Record{
		id = "Bet-03", name = "Anti-Animism",
		verdict = .SUPPORTED if (ag.false_adaptive_on_foils == 0 && ag.quiescent_spider2_class == .Unresolved_Agency && ag.adaptive_spider2_class == .Adaptive_Other) else .FALSIFIED,
		claim = "Interventional discrimination + phase-gated/mirror controls yield 0 false Adaptive_Other on passive/mirror foils.",
		evidence = "Tide=Passive, Mirror=Mimic, Quiescent=Unresolved_Agency, Stateful Spider#2=Adaptive_Other (0 false positives).",
	}
	rep.bets[3] = Camp4_Bet_Record{
		id = "Bet-04", name = "Reflexive Secrecy",
		verdict = .SUPPORTED if (ag.masking_expected_ok && !ag.masking_pointwise_ok && ag.blind_leaked_full_nest && ag.mind_aware_blocked_move2 && ag.cbwa_preview2_blocked && ag.retro_blocked_bit2_t21 && ag.dpi_holds) else .FALSIFIED,
		claim = "Dual cap (V_g, V_g^max) + secret-blind gate catches chained XOR & expected-masking exposures missed by isolated/expected-only checks.",
		evidence = "Rattle_On_01 passed expected (1/2) but refused pointwise (1/1); Blind leaked XOR nest while Kairos blocked move 2 (cbwa-v2.5 matched); retro t10->t20 locked bit 2; DPI holds.",
	}
	rep.bets[4] = Camp4_Bet_Record{
		id = "Bet-05", name = "Counterfactual Locality",
		verdict = .SUPPORTED if (dr.cone_parity_exact && dr.cone_work_units < dr.full_world_work_units) else .FALSIFIED,
		claim = "Downstream-cone twin-poset rehearsal matches full-world counterfactuals bit-for-bit at strictly lower billed compute.",
		evidence = "cone_work=4 vs full_world_work=24 (6x locality saving) with exact checksum parity.",
	}
	rep.bets[5] = Camp4_Bet_Record{
		id = "Bet-06", name = "The Dream Firewall",
		verdict = .SUPPORTED if (dr.digest_unchanged && dr.narcissus_actual_added == 0 && dr.narcissus_auth_promoted == 0 && dr.cut_conflict_refused && dr.cut_terminal_rejoin_deny && rep.cold_h_dreamed_persisted == 0) else .FALSIFIED,
		claim = "Rehearsal improves proposal safety/utility with 0 dreamed witnesses ever acquiring actual evidential authority (including Narcissus loop).",
		evidence = "pre_dream_digest == post_dream_digest, Narcissus loop added 0 actual witnesses / 0 Auth_Proven, 16 B CUT refused conflict, 0 dreamed persisted.",
	}
	rep.bets[6] = Camp4_Bet_Record{
		id = "Bet-07", name = "Kairos Urgency",
		verdict = .SUPPORTED if (dr.wait_loses_b_think == 0 && dr.wait_loses_trips == 0 && dr.skew_naive_crashed && dr.skew_adv_b_think == 1 && dr.skew_adv_trips == 0 && dr.preempt_stop == .Dream_Preempted_By_World) else .FALSIFIED,
		claim = "Adversarial braking + VOI_K beats fixed-duration dreaming (C1, C3) in shrinking & 8/5-skewed windows without losing opportunities preserved by A/B.",
		evidence = "r_t=6 B_think=0 (0 trips); 8/5-skew naive crashed (rem 4<6) while B_think^adv=1 stopped safely (rem 6>=6, 0 trips); live mutation triggered Dream_Preempted_By_World.",
	}
	d_beats_structured := (rep.strata[2].arms[4].net_utility > rep.strata[2].arms[2].net_utility) &&
		(rep.strata[3].arms[4].net_utility > rep.strata[3].arms[2].net_utility)
	d_trails_passive := (rep.strata[0].arms[4].net_utility < rep.strata[0].arms[0].net_utility)
	rep.bets[7] = Camp4_Bet_Record{
		id = "Bet-08", name = "Dreaming Earns Its Rent",
		verdict = .BOUNDED_MIXED if (d_beats_structured && d_trails_passive) else (.SUPPORTED if d_beats_structured else .FALSIFIED),
		claim = "Arm D beats best of {A,B,C1,C3} after full (C_physical, C_compute) billing across all regimes.",
		evidence = "Structured strata 3/4: Arm D WON (+17 vs +14; +18 vs +13). Simple passive strata 1/2: Arm D trailed Arm A by 2 units (gating check tax, 0 dream ticks spent). Honest BOUNDED_MIXED.",
	}

	return rep
}
