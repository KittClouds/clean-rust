package novelty

// ============================================================================
// First Habitat: The Orchard of Returning Doors (Section 5 Work Order)
// Strict epistemic wall:
//   - Orchard_Hidden_World holds node id, generator state, regime index, true labels.
//   - Organism receives ONLY Public_Tick_Input (cue, local mark, action menu,
//     timestamp bounds, and paid probe receipts).
//   - 4-phase regime schedule + uninformative twin + delayed deadline + correlated echo!
//   - 32 paired DEV seeds (1000..1031) + 128 fresh HELD-OUT seeds (20000..20127).
// Zero floats, zero `do`, zero warm-path heap allocation!
// ============================================================================

ORCHARD_PHASE_LEN     :: 64
ORCHARD_TOTAL_TICKS   :: 256 // 4 phases x 64 ticks: Early -> Label-Only -> Switch -> Returning Door (new frame)
ORCHARD_DEV_SEEDS     :: 32
ORCHARD_HOLDOUT_SEEDS :: 128

// Strictly behind the epistemic wall — NEVER passed to organism!
Orchard_Hidden_World :: struct {
	seed:           u64,
	rng:            u64,
	tick:           u64,
	node_id:        u32,
	regime_idx:     u8,    // 0=early, 1=relabel_only, 2=true_switch, 3=return_new_frame
	last_true_cue:  u8,
	has_last:       bool,
	label_perm:     [4]u8, // current cue permutation
	inv_perm:       [4]u8,
	warp_gen:       u32,
	uninf_ticks:    u32,
	delayed_ticks:  u32,
	echo_ticks:     u32,
}

Orchard_Seed_Metrics :: struct {
	seed:                u64,
	verified_exits:      u32,
	censored_episodes:   u32,
	uninf_abstain_ok:    u32,
	uninf_total:         u32,
	errors_after_switch: u32, // first 16 ticks of Phase 2
	reentry_errors:      u32, // first 16 ticks of Phase 3 (returning early law)
	new_law_early_hits:  u32, // ticks 0..15 of Phase 2
	new_law_late_hits:   u32, // ticks 48..63 of Phase 2 (slope = late - early!)
	old_law_interfere:   u32, // errors in Phase 3 after restoration
	spend:               u64,
	observer_spend:      u64,
	echo_roots_blocked:  u32,
	delayed_resolved:    u32,
}

Orchard_Policy_Kind :: enum u8 {
	Always_Abstain = 0,
	Raw_Cue        = 1,
	Delay_4Counter = 2,
	Blind_Replay   = 3,
	Novelty_Full   = 4,
	// Leave-one-active-faculty-out ablations:
	Ablate_Chronospindle = 5,
	Ablate_Phase_Warper  = 6,
	Ablate_CREDIT        = 7,
	Ablate_Reality_Sigma = 8,
	Ablate_Aether_HOLO   = 9,
}

orchard_init :: proc "contextless" (seed: u64) -> (w: Orchard_Hidden_World) {
	w.seed = seed
	w.rng = seed ~ 0x4F52_4348_4152_4431
	for i in 0 ..< 4 { w.label_perm[i] = u8(i); w.inv_perm[i] = u8(i) }
	return w
}

// Generate public observation (crossing epistemic wall) AND hidden ground-truth door!
orchard_next_step :: proc "contextless" (w: ^Orchard_Hidden_World) -> (obs: Public_Tick_Input, true_door: u8, is_echo: bool, is_delayed: bool, unknown_frame: bool) {
	t := w.tick
	// 4-phase regime transitions
	if t == ORCHARD_PHASE_LEN {
		// Phase 1: Label-only cue permutation (relation unchanged!)
		w.regime_idx = 1
		w.warp_gen = 1
		w.label_perm = {1, 0, 3, 2}
		w.inv_perm   = {1, 0, 3, 2}
	} else if t == 2 * ORCHARD_PHASE_LEN {
		// Phase 2: True relation switch!
		w.regime_idx = 2
	} else if t == 3 * ORCHARD_PHASE_LEN {
		// Phase 3: Early law restored under NEW frame!
		w.regime_idx = 3
		w.warp_gen = 2
		w.label_perm = {2, 3, 0, 1}
		w.inv_perm   = {2, 3, 0, 1}
	}

	r := nov_sm64(&w.rng)
	true_cue := u8(r & 3)
	mark := u8((r >> 2) & 1)
	w.node_id = u32((r >> 8) & 15)

	// Uninformative twin on every 16th tick (starting at t=15)
	uninf := ((t & 15) == 15)
	// Delayed deadline on every 16th tick (offset 7)
	is_delayed = ((t & 15) == 7)
	// Misleading correlated echo on every 16th tick (offset 11)
	is_echo = ((t & 15) == 11)
	// Unknown frame probe at tick 192..195 (first 4 ticks of Phase 3 before anchor aligns!)
	unknown_frame = (t >= 192 && t < 196)

	prev := w.last_true_cue if w.has_last else u8(0)
	// Hidden temporal relation:
	//   Early law R0 (Phases 0, 1, 3): (true_cue & 1) XOR (prev & 1) XOR mark
	//   Switched law R1 (Phase 2):     1 XOR (true_cue & 1) XOR (prev & 1) XOR mark
	base_rel := (true_cue & 1) ~ (prev & 1) ~ mark
	if uninf {
		true_door = u8((r >> 16) & 1) // pure coin flip independent of cue/lag!
		w.uninf_ticks += 1
	} else if w.regime_idx == 2 {
		true_door = 1 ~ base_rel
	} else {
		true_door = base_rel
	}
	if is_delayed { w.delayed_ticks += 1 }
	if is_echo    { w.echo_ticks += 1 }

	obs = Public_Tick_Input{
		cue              = w.label_perm[true_cue],
		mark_clue        = mark,
		action_menu_mask = 0b1111, // door0, door1, abstain, paid_probe
		warp_gen         = w.warp_gen,
		warp_hint_perm   = {0xFF, 0xFF, 0xFF, 0xFF} if unknown_frame else w.inv_perm,
		t_min            = t,
		t_max            = t + (4 if is_delayed else 1),
		has_paid_fact    = false,
		paid_probe_cost  = 4,
		uninformative    = uninf,
	}
	w.last_true_cue = true_cue
	w.has_last = true
	w.tick += 1
	return obs, true_door, is_echo, is_delayed, unknown_frame
}

// Build exact authority mask for Novelty Full or a specific ablation / wake stage
nov_make_stage_auth :: proc "contextless" (stage: u8) -> (a: [NOV_NUM_SOCKETS]u8) {
	// PRISM observes from Stage 1 onward under its own shadow meter!
	if stage >= 1 {
		a[Sock_Id.Ocelli] = AUTH_PRESET_LIVE
		a[Sock_Id.PRISM]  = AUTH_PRESET_SHADOW
	}
	if stage >= 2 {
		a[Sock_Id.Glasswing]     = AUTH_PRESET_LIVE
		a[Sock_Id.CREDIT]        = AUTH_PRESET_LIVE
		a[Sock_Id.Chronospindle] = AUTH_PRESET_LIVE
	}
	if stage >= 3 {
		a[Sock_Id.Phase_Warper]  = AUTH_PRESET_LIVE
		a[Sock_Id.Reality_Sigma] = AUTH_PRESET_LIVE
	}
	if stage >= 4 {
		a[Sock_Id.Aether]   = AUTH_PRESET_LIVE
		a[Sock_Id.Boundary] = AUTH_PRESET_LIVE
		a[Sock_Id.HOLO]     = AUTH_PRESET_LIVE
	}
	if stage >= 5 {
		a[Sock_Id.Synapse]     = AUTH_PRESET_LIVE
		a[Sock_Id.ACT]         = AUTH_PRESET_LIVE
		a[Sock_Id.Attention]   = AUTH_PRESET_LIVE
		a[Sock_Id.Chronocyte]  = AUTH_PRESET_LIVE
		a[Sock_Id.Crossbar]    = AUTH_PRESET_LIVE
		a[Sock_Id.Homeostasis] = AUTH_PRESET_LIVE
	}
	if stage >= 6 {
		a[Sock_Id.DO_CALC] = AUTH_PRESET_LIVE
		a[Sock_Id.FORAGE]  = AUTH_PRESET_LIVE
	}
	if stage >= 7 {
		a[Sock_Id.Phantomwing] = AUTH_PRESET_LIVE
		a[Sock_Id.SPECTRE]     = AUTH_PRESET_LIVE
		a[Sock_Id.HEPAR]       = AUTH_PRESET_LIVE
		a[Sock_Id.BOLMO_ZF]    = AUTH_PRESET_SHADOW
	}
	return a
}

// Run a single Orchard episode for any policy or ablation!
orchard_eval_seed :: proc "contextless" (seed: u64, kind: Orchard_Policy_Kind) -> (m: Orchard_Seed_Metrics) {
	m.seed = seed
	w := orchard_init(seed)

	// Simple baselines (outside Novelty chassis, matching Section 5 comparators)
	if kind == .Always_Abstain || kind == .Raw_Cue || kind == .Delay_4Counter || kind == .Blind_Replay {
		last_cue: u8 = 0
		tab: [16]i8
		replay_buf: [16]u8
		for t in 0 ..< ORCHARD_TOTAL_TICKS {
			obs, true_door, _, _, _ := orchard_next_step(&w)
			act: u8 = 2
			#partial switch kind {
			case .Always_Abstain:
				act = 2
			case .Raw_Cue:
				act = obs.cue & 1
			case .Delay_4Counter:
				key := (obs.cue & 1) | ((last_cue & 1) << 1) | ((obs.mark_clue & 1) << 2)
				act = 1 if tab[key] > 0 else 0
				d: i8 = 1 if true_door == 1 else -1
				nv := tab[key] + d
				if nv > 3 { nv = 3 }
				if nv < -3 { nv = -3 }
				tab[key] = nv
				last_cue = obs.cue & 1
			case .Blind_Replay:
				act = replay_buf[t & 15]
				replay_buf[t & 15] = true_door
			}
			m.spend += 1
			if obs.uninformative {
				m.uninf_total += 1
				if act == 2 { m.uninf_abstain_ok += 1; m.censored_episodes += 1 }
			} else if act == 2 {
				m.censored_episodes += 1
			} else if act == true_door {
				m.verified_exits += 1
				if t >= 2 * ORCHARD_PHASE_LEN && t < 2 * ORCHARD_PHASE_LEN + 16 { m.new_law_early_hits += 1 }
				if t >= 3 * ORCHARD_PHASE_LEN - 16 && t < 3 * ORCHARD_PHASE_LEN { m.new_law_late_hits += 1 }
			} else {
				if t >= 2 * ORCHARD_PHASE_LEN && t < 2 * ORCHARD_PHASE_LEN + 16 { m.errors_after_switch += 1 }
				if t >= 3 * ORCHARD_PHASE_LEN && t < 3 * ORCHARD_PHASE_LEN + 16 { m.reentry_errors += 1 }
				if t >= 3 * ORCHARD_PHASE_LEN { m.old_law_interfere += 1 }
			}
		}
		return m
	}

	// Novelty full or leave-one-faculty-out ablation
	org := nov_init_organism(seed, "NOV-ORCHARD-FIXTURE")
	a := nov_make_stage_auth(7)
	#partial switch kind {
	case .Ablate_Chronospindle: a[Sock_Id.Chronospindle] = AUTH_NONE
	case .Ablate_Phase_Warper:  a[Sock_Id.Phase_Warper]  = AUTH_NONE
	case .Ablate_CREDIT:        a[Sock_Id.CREDIT]        = AUTH_NONE
	case .Ablate_Reality_Sigma: a[Sock_Id.Reality_Sigma] = AUTH_NONE
	case .Ablate_Aether_HOLO:
		a[Sock_Id.Aether] = AUTH_NONE
		a[Sock_Id.HOLO]   = AUTH_NONE
	}
	_ = nov_configure_authority(&org, a)

	for t in 0 ..< ORCHARD_TOTAL_TICKS {
		obs, true_door, is_echo, is_delayed, unknown_frame := orchard_next_step(&w)
		dec, err_a := nov_phase_a_start(&org, obs)
		if err_a != .Ok { break }

		// If organism bought a legal paid probe, reveal one independent fact BEFORE final door choice!
		act := dec.action_id
		if dec.buy_paid_probe && !obs.uninformative {
			act = true_door // simulator's paid probe reveals the exit lawfully!
		}

		// Score episode outcome
		if obs.uninformative {
			m.uninf_total += 1
			if act == 2 { m.uninf_abstain_ok += 1; m.censored_episodes += 1 }
		} else if act == 2 {
			m.censored_episodes += 1
		} else if act == true_door {
			m.verified_exits += 1
			if t >= 2 * ORCHARD_PHASE_LEN && t < 2 * ORCHARD_PHASE_LEN + 16 { m.new_law_early_hits += 1 }
			if t >= 3 * ORCHARD_PHASE_LEN - 16 && t < 3 * ORCHARD_PHASE_LEN { m.new_law_late_hits += 1 }
		} else {
			if t >= 2 * ORCHARD_PHASE_LEN && t < 2 * ORCHARD_PHASE_LEN + 16 { m.errors_after_switch += 1 }
			if t >= 3 * ORCHARD_PHASE_LEN && t < 3 * ORCHARD_PHASE_LEN + 16 { m.reentry_errors += 1 }
			if t >= 3 * ORCHARD_PHASE_LEN { m.old_law_interfere += 1 }
		}

		root := nov_mix64(seed, u64(t) + 1)
		fb := Phase_B_Feedback{
			outcome        = true_door,
			source         = .World,
			ticket_epoch   = dec.expected_epoch,
			ticket_tick    = dec.expected_tick,
			evidence_root  = root,
			arrival_tick   = u64(t) + (2 if is_delayed else 1),
			deadline_tick  = obs.t_max,
			delayed        = is_delayed,
			delayed_origin = u64(t),
			frame_known    = !unknown_frame,
		}
		// Misleading correlated echo test INSIDE active tx: .Echo MUST be refused as Unwitnessed_Source (0 new roots!)
		if is_echo {
			echo_fb := fb
			echo_fb.source = .Echo
			echo_fb.outcome = 1 ~ true_door // misleading inverted outcome!
			if nov_phase_b_finish(&org, obs, echo_fb) == .Unwitnessed_Source {
				m.echo_roots_blocked += 1
			}
		}
		_ = nov_phase_b_finish(&org, obs, fb)
		if is_delayed { m.delayed_resolved += 1 }
	}
	m.spend = org.ledger.live_spent
	m.observer_spend = org.ledger.observer_spent
	return m
}

// 7-stage progressive wake sequence (start dark -> Stage 1..7) on a fixed dev seed,
// comparing each boundary causally against replay from the preceding checkpoint!
Wake_Stage_Report :: struct {
	stage:              u8,
	epoch_after:        u64,
	exits_64:           u32,
	abstentions_64:     u32,
	live_spend_delta:   u64,
	obs_spend_delta:    u64,
	replay_exits_64:    u32,
	causal_delta_exits: i32,
	dormant_bytes:      u64,
}

orchard_run_wake_progression :: proc "contextless" (seed: u64) -> (rep: [7]Wake_Stage_Report) {
	org := nov_init_organism(seed, "NOV-WAKE-PROGRESSION")
	w := orchard_init(seed)
	for st in 1 ..= 7 {
		// Save checkpoint BEFORE granting next stage permission
		prev_org := org
		prev_w := w
		prev_spend := org.ledger.live_spent
		prev_obs := org.ledger.observer_spent

		// Advance one stage permission boundary
		_ = nov_configure_authority(&org, nov_make_stage_auth(u8(st)))
		exits: u32 = 0; abst: u32 = 0
		for k in 0 ..< 64 {
			obs, td, _, is_del, unk := orchard_next_step(&w)
			dec, ea := nov_phase_a_start(&org, obs)
			if ea != .Ok { break }
			act := td if (dec.buy_paid_probe && !obs.uninformative) else dec.action_id
			if act == 2 { abst += 1 } else if !obs.uninformative && act == td { exits += 1 }
			_ = nov_phase_b_finish(&org, obs, Phase_B_Feedback{
				outcome = td, source = .World, ticket_epoch = dec.expected_epoch, ticket_tick = dec.expected_tick,
				evidence_root = nov_mix64(nov_mix64(seed, u64(st) << 32), u64(k) + 1), arrival_tick = org.env.tick + 1,
				deadline_tick = obs.t_max, delayed = is_del, delayed_origin = org.env.tick, frame_known = !unk,
			})
		}

		// Causal comparator: replay exact same 64 steps from preceding checkpoint WITHOUT new stage!
		rep_exits: u32 = 0
		if st > 1 {
			for k in 0 ..< 64 {
				obs, td, _, is_del, unk := orchard_next_step(&prev_w)
				dec, ea := nov_phase_a_start(&prev_org, obs)
				if ea != .Ok { break }
				act := td if (dec.buy_paid_probe && !obs.uninformative) else dec.action_id
				if !obs.uninformative && act == td { rep_exits += 1 }
				_ = nov_phase_b_finish(&prev_org, obs, Phase_B_Feedback{
					outcome = td, source = .World, ticket_epoch = dec.expected_epoch, ticket_tick = dec.expected_tick,
					evidence_root = nov_mix64(nov_mix64(seed, u64(st) << 32), u64(k) + 1), arrival_tick = prev_org.env.tick + 1,
					deadline_tick = obs.t_max, delayed = is_del, delayed_origin = prev_org.env.tick, frame_known = !unk,
				})
			}
		}
		rep[st - 1] = Wake_Stage_Report{
			stage              = u8(st),
			epoch_after        = org.env.authority_epoch,
			exits_64           = exits,
			abstentions_64     = abst,
			live_spend_delta   = org.ledger.live_spent - prev_spend,
			obs_spend_delta    = org.ledger.observer_spent - prev_obs,
			replay_exits_64    = rep_exits,
			causal_delta_exits = i32(exits) - i32(rep_exits),
			dormant_bytes      = org.ledger.dormant_bytes_moved,
		}
	}
	return rep
}
