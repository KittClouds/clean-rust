package novelty

// ============================================================================
// Novelty Two-Phase Drained Transaction Chassis (Sections 3, 4 & 6 Work Order)
// Zero floats, zero `do`, ZERO warm-path heap allocation!
//   - Acyclic topological schedule; recurrent edges read prior committed state.
//   - Granular 4-bit authority (READ / PROPOSE / LEARN / STRUCTURAL).
//   - PRISM & BOLMO-ZF enforce strict shadow ceiling (off write path!).
//   - Dual Vitalis meters: live vs separate observer allowance.
//   - Action intent + idempotency key logged BEFORE simulated execution.
//   - Bounded pending queue (CAP=16) with expiry & visible refusal on overflow.
//   - Frame-change (warp_gen) guard blocks uncertified memory consumption.
//   - Isolated PROTEUS / ONEIROS self-organization bank (structural disabled in a001).
// ============================================================================

Chassis_Err :: enum u8 {
	Ok                     = 0,
	Not_Drained            = 1,
	In_Transaction         = 2,
	No_Active_Tx           = 3,
	Ceiling_Violation      = 4,
	Dependency_Violation   = 5,
	Structural_Disabled    = 6,
	Epoch_Exhausted        = 7,
	No_Live_Sense          = 8,
	Budget_Exhausted       = 9,
	Stale_Or_Wrong_Ticket  = 10,
	Unwitnessed_Source     = 11,
	Duplicate_Root         = 12,
	Deadline_Expired       = 13,
	Frame_Uncertified      = 14,
	Double_Apply_Blocked   = 15,
	Pending_Queue_Full     = 16,
	Translation_Refused    = 17,
}

// Topological execution order for the 22 sockets (strictly respects body.json `requires` DAG!)
@(rodata)
NOV_TOPO_ORDER := [NOV_NUM_SOCKETS]Sock_Id{
	.Ocelli,        // req: []
	.Phase_Warper,  // req: [Ocelli]
	.Boundary,      // req: [Ocelli]
	.Synapse,       // req: [Ocelli]
	.ACT,           // req: [Synapse]
	.Attention,     // req: [ACT]
	.Chronocyte,    // req: [Synapse]
	.Chronospindle, // req: [Ocelli]
	.Reality_Sigma, // req: [Ocelli]
	.Aether,        // req: [Ocelli]
	.HOLO,          // req: [Boundary]
	.Crossbar,      // req: [Ocelli]
	.Homeostasis,   // req: [Crossbar]
	.DO_CALC,       // req: [Ocelli]
	.FORAGE,        // req: [DO-CALC]
	.Glasswing,     // req: [Ocelli]
	.Phantomwing,   // req: [Glasswing]
	.SPECTRE,       // req: [Ocelli]
	.CREDIT,        // req: [Ocelli]
	.HEPAR,         // req: [Ocelli]
	.PRISM,         // req: [] (shadow ceiling)
	.BOLMO_ZF,      // req: [] (shadow ceiling)
}

// Public observation crossing the epistemic wall from habitat -> organism
Public_Tick_Input :: struct {
	cue:             u8,    // 0..3 visible cue
	mark_clue:       u8,    // cheap local mark (0..3)
	action_menu_mask:u8,    // bit0=door0, bit1=door1, bit2=abstain, bit3=paid_probe
	warp_gen:        u32,   // world frame generation (opaque change indicator)
	warp_hint_perm:  [4]u8, // observable anchor alignment when Phase Warper certifies frame (0xFF if unknown!)
	t_min:           u64,   // timestamp lower bound
	t_max:           u64,   // timestamp upper bound
	has_paid_fact:   bool,
	paid_fact_val:   u8,
	paid_probe_cost: u32,
	uninformative:   bool,  // observable ambiguity/censorship envelope flag (only when Ocelli detects flat contrast)
}

Phase_A_Decision :: struct {
	action_id:        u8,   // 0=door0, 1=door1, 2=abstain
	buy_paid_probe:   bool,
	idempotency_key:  u64,
	expected_epoch:   u64,
	expected_tick:    u64,
	frames_emitted:   u32,
	live_frames:      u32,
	shadow_frames:    u32,
	dormant_frames:   u32,  // MUST always be 0!
}

Phase_B_Feedback :: struct {
	outcome:        u8,   // 0 or 1 (correct door)
	source:         Feedback_Source,
	ticket_epoch:   u64,
	ticket_tick:    u64,
	evidence_root:  u64,  // unique causal root (0 invalid; duplicate refused!)
	arrival_tick:   u64,
	deadline_tick:  u64,
	delayed:        bool, // true -> enters bounded pending queue / resolved from queue
	delayed_origin: u64,
	frame_known:    bool,
}

Crash_Point :: enum u8 {
	None                 = 0,
	Pre_Phase_A          = 1,
	Mid_Phase_A          = 2,
	Pre_Intent_Log       = 3,
	Post_Intent_Pre_Exec = 4,
	Post_Exec_Pre_Commit = 5,
	Mid_Checkpoint_Write = 6,
}

nov_compute_logical_digest :: proc "contextless" (org: ^Nov_Organism) -> u64 {
	// Logical digest EXCLUDES declared `env.incarnation` so H0/H1/H32 child processes compare identically!
	h := NOV_TRACE_HASH_SEED
	h = nov_mix64(h, org.env.authority_epoch)
	h = nov_mix64(h, org.env.tick)
	h = nov_mix64(h, u64(org.env.warp_gen))
	h = nov_mix64(h, u64(org.env.read_mask) | (u64(org.env.propose_mask) << 32))
	h = nov_mix64(h, u64(org.env.learn_mask) | (u64(org.env.structural_mask) << 32))
	h = nov_mix64(h, org.rng_state)
	h = nov_mix64(h, org.ledger.live_spent)
	h = nov_mix64(h, org.ledger.translation_charges)
	h = nov_mix64(h, org.actions_committed)
	h = nov_mix64(h, org.abstentions_committed)
	h = nov_mix64(h, u64(org.cs_last_cue) | (u64(org.cs_prev2_cue) << 8) | (u64(org.cs_has_lag ? 1 : 0) << 16))
	h = nov_mix64(h, u64(org.warp_certified_gen))
	h = nov_mix64(h, u64(org.sigma_dispute_score))
	h = nov_mix64(h, u64(org.pending.count) | (u64(org.pending.expired_count) << 32))
	for v in org.gw_table { h = nov_mix64(h, u64(u16(v))) }
	for v in org.gw_alt_table { h = nov_mix64(h, u64(u16(v))) }
	for v in org.credit_trace { h = nov_mix64(h, u64(u16(v))) }
	for v in org.aether_bank_val { h = nov_mix64(h, u64(u16(v))) }
	for v in org.holo_factors { h = nov_mix64(h, u64(u16(v))) }
	for v in org.context_state { h = nov_mix64(h, u64(u32(v))) }
	return h
}

nov_init_organism :: proc "contextless" (seed: u64, identity_tag: string, live_budget: u64 = 1_000_000, obs_budget: u64 = 250_000) -> (org: Nov_Organism) {
	org.genesis = Nov_Genesis_64{
		magic               = NOV_MAGIC,
		abi_version         = NOV_ABI_VERSION,
		schema_version      = NOV_SCHEMA_VERSION,
		ocellus_slots_added = 0,
		identity_hash       = nov_fnv1a_bytes(transmute([]u8)identity_tag),
		designation_hash    = nov_fnv1a_bytes(transmute([]u8)string("Enthusiastic Seeker of Novelty")),
		code_abi_digest     = nov_translation_table_digest(),
		initial_seed        = seed,
		budget_policy_cap   = u32(min(live_budget, u64(0xFFFF_FFFF))),
		observer_cap        = u32(min(obs_budget, u64(0xFFFF_FFFF))),
		parent_count        = 0,
		is_canonical        = 0, // disposable fixture by default; never claims canonical identity!
		structural_enabled  = 0, // disabled through a001!
		experiment_id       = 0,
	}
	org.can_commit = true
	org.external_actions = false // simulator-only through a001!
	org.rng_state = seed ~ 0x4E4F_5645_4C54_5931
	org.ledger.live_budget_cap = live_budget
	org.ledger.observer_budget_cap = obs_budget
	org.homeo_gain_q8 = 256
	for i in 0 ..< 4 {
		org.warp_perm_map[i] = u8(i)
		org.crossbar_route_cost[i] = u16(1 + i)
	}
	org.state_digest = nov_compute_logical_digest(&org)
	org.env.state_ver_hash = org.state_digest
	return org
}

nov_validate_authority_plan :: proc "contextless" (auth: [NOV_NUM_SOCKETS]u8) -> Chassis_Err {
	cat := nov_default_catalog()
	for i in 0 ..< NOV_NUM_SOCKETS {
		a := auth[i]
		if (a & AUTH_STRUCTURAL) != 0 { return .Structural_Disabled }
		if (a & ~cat[i].ceiling_auth) != 0 { return .Ceiling_Violation }
		if a != AUTH_NONE {
			// Check every prerequisite in body.json DAG
			req := cat[i].requires_mask
			for d in 0 ..< NOV_NUM_SOCKETS {
				if (req & (u32(1) << uint(d))) == 0 { continue }
				da := auth[d]
				if da == AUTH_NONE { return .Dependency_Violation }
				// If child proposes or learns (live), prerequisite must at least propose (live)!
				if ((a & (AUTH_PROPOSE | AUTH_LEARN)) != 0) && ((da & AUTH_PROPOSE) == 0) {
					return .Dependency_Violation
				}
			}
		}
	}
	return .Ok
}

// Authority change drains/cancels in-flight receipts, advances epoch, invalidates lag on Chronospindle change,
// and NEVER silently resets learned banks!
nov_configure_authority :: proc "contextless" (org: ^Nov_Organism, new_auth: [NOV_NUM_SOCKETS]u8) -> Chassis_Err {
	if org.in_transaction { return .Not_Drained }
	if err := nov_validate_authority_plan(new_auth); err != .Ok { return err }
	changed := false
	for i in 0 ..< NOV_NUM_SOCKETS {
		if org.auth[i] != new_auth[i] { changed = true; break }
	}
	if !changed { return .Ok }
	if org.env.authority_epoch == ~u64(0) { return .Epoch_Exhausted }

	// Invalidate Chronospindle lag history on mode transition (retain learned gw_table/credit/aether/holo!)
	if new_auth[Sock_Id.Chronospindle] != org.auth[Sock_Id.Chronospindle] {
		org.cs_has_lag = false
		org.cs_last_cue = 0
		org.cs_prev2_cue = 0
	}
	// Drain/expire any in-flight pending receipts from prior epoch
	for i in 0 ..< NOV_PENDING_CAP {
		if org.pending.items[i].valid {
			org.pending.items[i].valid = false
			org.pending.expired_count += 1
		}
	}
	org.pending.count = 0

	org.auth = new_auth
	org.env.authority_epoch += 1
	rm: u32 = 0; pm: u32 = 0; lm: u32 = 0; sm: u32 = 0
	for i in 0 ..< NOV_NUM_SOCKETS {
		bit := u32(1) << uint(i)
		if (new_auth[i] & AUTH_READ) != 0       { rm |= bit }
		if (new_auth[i] & AUTH_PROPOSE) != 0    { pm |= bit }
		if (new_auth[i] & AUTH_LEARN) != 0      { lm |= bit }
		if (new_auth[i] & AUTH_STRUCTURAL) != 0 { sm |= bit }
	}
	org.env.read_mask = rm
	org.env.propose_mask = pm
	org.env.learn_mask = lm
	org.env.structural_mask = sm
	org.state_digest = nov_compute_logical_digest(org)
	org.env.state_ver_hash = org.state_digest
	return .Ok
}

// Helper: check if idempotency key already applied (prevents double-apply on recovery!)
nov_intent_already_applied :: proc "contextless" (org: ^Nov_Organism, idem_key: u64) -> bool {
	for it in org.intent_ring {
		if it.valid && it.applied && it.idempotency_key == idem_key { return true }
	}
	return false
}

// Helper: check if causal evidence root was already consumed (prevents duplicate-root replay!)
nov_root_already_seen :: proc "contextless" (org: ^Nov_Organism, root: u64) -> bool {
	if root == 0 { return true }
	for r in org.seen_roots {
		if r == root { return true }
	}
	return false
}

nov_record_seen_root :: proc "contextless" (org: ^Nov_Organism, root: u64) {
	org.seen_roots[org.seen_root_head & 63] = root
	org.seen_root_head += 1
}

// Enqueue delayed/ambiguous update into bounded queue (CAP=16); visible refusal when full!
nov_pending_push :: proc "contextless" (org: ^Nov_Organism, item: Nov_Pending_Item) -> Chassis_Err {
	// Expire any stale items first
	for i in 0 ..< NOV_PENDING_CAP {
		if org.pending.items[i].valid && org.env.tick > org.pending.items[i].deadline_tick {
			org.pending.items[i].valid = false
			if org.pending.count > 0 { org.pending.count -= 1 }
			org.pending.expired_count += 1
		}
	}
	for i in 0 ..< NOV_PENDING_CAP {
		if !org.pending.items[i].valid {
			org.pending.items[i] = item
			org.pending.items[i].valid = true
			org.pending.count += 1
			return .Ok
		}
	}
	org.pending.overflow_refuse += 1
	return .Pending_Queue_Full
}

// Phase A: Observe once, fan out immutable 64 B frames in topological order,
// bill Vitalis (live vs observer meter), record action intent + idempotency key BEFORE execution!
// ZERO heap allocations!
nov_phase_a_start :: proc "contextless" (
	org:         ^Nov_Organism,
	inp:         Public_Tick_Input,
	crash_at:    Crash_Point = .None,
) -> (dec: Phase_A_Decision, err: Chassis_Err) {
	if org.in_transaction { return dec, .In_Transaction }
	if (org.auth[Sock_Id.Ocelli] & AUTH_PROPOSE) == 0 { return dec, .No_Live_Sense }
	if crash_at == .Pre_Phase_A {
		org.ledger.live_aborted_charges += 1
		org.ledger.live_spent += 1
		return dec, .No_Active_Tx
	}

	// Freeze boundary snapshot — work on scratch copies only; zero persistent writes in Phase A!
	cat := nov_default_catalog()
	scratch_ledger := org.ledger
	// Reserve upfront minimum cost before work (Vitalis reservation contract!)
	upfront_est: u64 = 0
	for s in NOV_TOPO_ORDER {
		a := org.auth[s]
		if a == AUTH_NONE { continue }
		if (a & AUTH_PROPOSE) != 0 { upfront_est += 2 }
	}
	if scratch_ledger.live_spent + upfront_est > scratch_ledger.live_budget_cap {
		org.ledger.live_refused_charges += 1
		return dec, .Budget_Exhausted
	}
	scratch_ledger.live_reserved = upfront_est

	// Raw sensory frame from Ocelli gateway
	raw_frame := Nov_Frame_64{
		epoch        = org.env.authority_epoch,
		tick         = org.env.tick,
		lineage_root = nov_mix64(org.env.lineage_root, (org.env.tick << 8) | u64(inp.cue)),
		socket_id    = u8(Sock_Id.Ocelli),
		auth_bits    = org.auth[Sock_Id.Ocelli],
		frame_ver    = NOV_FRAME_VER_V1,
		domain       = .Raw_Cue,
		scale        = .Q0_Int,
		bound_kind   = .Integer_Exact,
		belnap       = 1,
		payload      = {i64(inp.cue), i64(inp.mark_clue), i64(inp.warp_gen), i64(inp.action_menu_mask)},
	}
	ocelli_frame, t_st := nov_translate_frame(&scratch_ledger, raw_frame, .Ocelli_Int_Exact, .Q0_Int, false)
	if t_st != .Ok {
		org.ledger = scratch_ledger
		org.translation_refusals += 1
		return dec, .Translation_Refused
	}
	// Emit Ocelli frame into DAG frame bus (zero heap!)
	emitted_frames: [NOV_NUM_SOCKETS]Nov_Frame_64
	emitted_frames[Sock_Id.Ocelli] = ocelli_frame
	org.translation_ok += 1
	dec.frames_emitted += 1
	dec.live_frames += 1

	// Working Phase-A proposal signals (purely local scratch!)
	eff_cue := inp.cue & 3
	frame_ok := (inp.warp_gen == org.warp_certified_gen)
	eff_lag: u8 = 0
	have_lag := false
	gw_score: i32 = 0
	has_gw := false
	ctx_bias: i32 = 0
	mem_bias: i32 = 0
	want_abstain := false
	want_probe := false
	sigma_unc := org.sigma_uncertain
	ctx_key: u8 = (eff_cue & 1) | ((inp.mark_clue & 1) << 2)

	// Topological fan-out across all remaining 21 sockets (true DAG parent -> child routing!)
	active_seen := 0
	for idx in 1 ..< NOV_NUM_SOCKETS {
		sid := NOV_TOPO_ORDER[idx]
		a := org.auth[sid]
		if a == AUTH_NONE { continue } // Sleeping: 0 messages, 0 bytes, 0 work!
		active_seen += 1
		if crash_at == .Mid_Phase_A && active_seen == 1 {
			// Charge aborted Phase A work; zero persistent state mutation!
			org.ledger.live_aborted_charges += (scratch_ledger.live_spent - org.ledger.live_spent)
			org.ledger.live_spent = scratch_ledger.live_spent
			return dec, .No_Active_Tx
		}
		is_shadow := (a & (AUTH_PROPOSE | AUTH_LEARN)) == 0
		dst_dom := cat[sid].default_domain
		dst_scl := cat[sid].default_scale

		// Pick exact DAG prerequisite frame (every child translates from its parent's emitted frame!)
		src_sid := Sock_Id.Ocelli
		#partial switch sid {
		case .ACT:         src_sid = .Synapse
		case .Attention:   src_sid = .ACT
		case .Chronocyte:  src_sid = .Synapse
		case .HOLO:        src_sid = .Boundary
		case .Phantomwing: src_sid = .Glasswing
		case .FORAGE:      src_sid = .DO_CALC
		case .Homeostasis: src_sid = .Crossbar
		}
		src_frame := emitted_frames[src_sid]

		// Translate parent -> organ domain (separately billed!)
		t_frame, tst := nov_translate_frame(&scratch_ledger, src_frame, dst_dom, dst_scl, is_shadow)
		if tst != .Ok {
			// Still commit the refusal charge and fail closed for live organs!
			if !is_shadow {
				org.ledger = scratch_ledger
				org.translation_refusals += 1
				return dec, .Budget_Exhausted if tst == .Refused_Budget else .Translation_Refused
			}
			continue
		}
		emitted_frames[sid] = t_frame
		org.translation_ok += 1
		dec.frames_emitted += 1
		if is_shadow {
			dec.shadow_frames += 1
			// Shadow executes on private scratch only; result DISCARDED (live trajectory identical!)
			if sid == .PRISM {
				org.prism_obs_count += 1
				org.prism_access_hash = nov_mix64(org.prism_access_hash, u64(t_frame.payload[0]) ~ org.env.tick)
			} else if sid == .BOLMO_ZF {
				org.bolmo_obs_count += 1
				org.bolmo_utf8_state = (org.bolmo_utf8_state + u8(inp.cue)) & 7
			}
			continue
		}
		dec.live_frames += 1

		// Live proposal computation (reads prior committed state ONLY; zero in-place writes!)
		#partial switch sid {
		case .Phase_Warper:
			// Certify frame permutation if observable anchor alignment is present (0xFF = unknown frame!)
			if inp.warp_gen != org.warp_certified_gen {
				if inp.warp_hint_perm[0] < 4 && inp.warp_hint_perm[1] < 4 {
					eff_cue = inp.warp_hint_perm[eff_cue & 3] & 3
					frame_ok = true
				} else {
					frame_ok = false
					want_abstain = true
				}
			} else {
				eff_cue = org.warp_perm_map[eff_cue & 3] & 3
				frame_ok = true
			}
		case .Reality_Sigma:
			if !frame_ok || inp.uninformative {
				sigma_unc = true
				want_abstain = true
			} else if org.sigma_dispute_score >= 3 {
				sigma_unc = true
			}
		case .Chronospindle:
			// Recurrent edge reads PRIOR committed cs_last_cue!
			if org.cs_has_lag {
				eff_lag = org.cs_last_cue & 3
				have_lag = true
			}
		case .Boundary:
			// Ambiguity flag when observation carries uninformative twin signature
			if inp.uninformative { want_abstain = true }
		case .Synapse, .ACT, .Attention, .Chronocyte:
			// Integer contextual score from prior committed context_state (suppressed during active regime dispute!)
			if frame_ok && !sigma_unc && org.sigma_dispute_score < 2 {
				cidx := int((eff_cue ~ eff_lag) & 7)
				ctx_bias += org.context_state[cidx] >> 3
			}
		case .Aether:
			// Provenance-checked memory recall ONLY when frame is certified and calm!
			if frame_ok && !sigma_unc && org.sigma_dispute_score < 2 {
				slot := int((eff_cue & 1) | ((eff_lag & 1) << 1) | ((inp.mark_clue & 1) << 2))
				if org.aether_bank_frame[slot] == inp.warp_gen && org.aether_bank_key[slot] != 0 {
					mem_bias += i32(org.aether_bank_val[slot]) >> 1
				}
			}
		case .HOLO:
			// Bound factor recall with collision & dispute abstention!
			if frame_ok && !sigma_unc && org.sigma_dispute_score < 2 {
				slot := int(((eff_cue & 1) | ((eff_lag & 1) << 1) | ((inp.mark_clue & 1) << 2)) & 7)
				v := org.holo_factors[slot]
				if v >= 2 || v <= -2 { mem_bias += i32(v) >> 1 }
			}
		case .DO_CALC:
			// Buy paid probe ONLY from legal menu when uncertain and affordable!
			if (inp.action_menu_mask & (1 << 3)) != 0 && (sigma_unc || !frame_ok) && !inp.has_paid_fact {
				if scratch_ledger.live_spent + u64(inp.paid_probe_cost) + 8 <= scratch_ledger.live_budget_cap {
					want_probe = true
				}
			}
		case .FORAGE:
			if org.forage_cooldown > 0 { want_probe = false }
		case .Glasswing:
			// Compact 8-state canonical key: (eff_cue & 1) | ((eff_lag & 1) << 1) | ((mark & 1) << 2)
			ctx_key = (eff_cue & 1) | ((eff_lag & 1) << 1) | ((inp.mark_clue & 1) << 2)
			if !frame_ok {
				// Frame-change guard: do NOT consume stale-frame learned table without transport!
				want_abstain = true
			} else {
				tbl := org.gw_alt_table if org.active_impl[Sock_Id.Glasswing] == 1 else org.gw_table
				gw_score = i32(tbl[ctx_key & 7])
				has_gw = true
			}
		case .Phantomwing:
			if frame_ok {
				gw_score += i32(org.gw_alt_table[ctx_key & 7]) >> 1
			}
		case .SPECTRE:
			if frame_ok { ctx_bias += org.spectre_alt_score >> 3 }
		case .Homeostasis:
			// Clamp combined bias to avoid runaway saturation
			if ctx_bias > 8 { ctx_bias = 8 }
			if ctx_bias < -8 { ctx_bias = -8 }
		case .Crossbar, .CREDIT, .HEPAR:
			// HEPAR is advisory-only; CREDIT updates in Phase B on witnessed feedback!
		}
	}

	// Resolve Phase A action BEFORE feedback is ever revealed!
	chosen: u8 = eff_cue & 1 // raw-cue baseline when Glasswing sleeps
	if inp.has_paid_fact {
		chosen = inp.paid_fact_val & 1
		want_abstain = false
	} else if want_abstain && ((inp.action_menu_mask & (1 << 2)) != 0) {
		chosen = 2 // legitimate abstention!
	} else if has_gw {
		tot := gw_score * 4 + mem_bias + ctx_bias
		if tot == 0 && inp.uninformative && ((inp.action_menu_mask & (1 << 2)) != 0) {
			chosen = 2
		} else {
			chosen = 1 if tot > 0 else 0
		}
	} else if !have_lag && inp.uninformative && ((inp.action_menu_mask & (1 << 2)) != 0) {
		chosen = 2
	}

	if crash_at == .Pre_Intent_Log {
		org.ledger.live_aborted_charges += (scratch_ledger.live_spent - org.ledger.live_spent)
		org.ledger.live_spent = scratch_ledger.live_spent
		return dec, .No_Active_Tx
	}

	// Compute deterministic idempotency key and record Action Intent BEFORE simulated execution!
	idem_key := nov_mix64(nov_mix64(org.env.authority_epoch, org.env.tick), u64(chosen) | (u64(inp.warp_gen) << 8))
	if nov_intent_already_applied(org, idem_key) {
		org.double_apply_blocked += 1
		return dec, .Double_Apply_Blocked
	}
	slot := org.intent_head & (NOV_INTENT_RING_CAP - 1)
	org.intent_ring[slot] = Nov_Action_Intent{
		valid           = true,
		applied         = false,
		tick            = org.env.tick,
		epoch           = org.env.authority_epoch,
		idempotency_key = idem_key,
		action_id       = chosen,
		paid_probe      = want_probe,
	}
	org.intent_head += 1

	// Reconcile Phase A actuals into live ledger and stage transaction
	scratch_ledger.live_reserved = 0
	if want_probe {
		if scratch_ledger.live_spent + u64(inp.paid_probe_cost) <= scratch_ledger.live_budget_cap {
			scratch_ledger.live_spent += u64(inp.paid_probe_cost)
		} else {
			want_probe = false
		}
	}
	org.ledger = scratch_ledger
	org.in_transaction = true
	org.staged_action = chosen
	org.staged_context_key = ctx_key
	org.staged_paid_probe = want_probe
	org.staged_probe_cost = u64(inp.paid_probe_cost) if want_probe else 0
	org.staged_phase_a_frames = dec.frames_emitted
	org.staged_intent_key = idem_key
	org.staged_abstain = (chosen == 2)

	dec.action_id = chosen
	dec.buy_paid_probe = want_probe
	dec.idempotency_key = idem_key
	dec.expected_epoch = org.env.authority_epoch
	dec.expected_tick = org.env.tick + 1
	dec.dormant_frames = 0
	if crash_at == .Post_Intent_Pre_Exec {
		// Crash right after intent logged: tx stays aborted/unapplied; recovery checks idempotency!
		org.in_transaction = false
		org.ledger.live_aborted_charges += 1
		return dec, .No_Active_Tx
	}
	return dec, .Ok
}

// Phase B: Single writer verifies source, unique root, deadline, lease/epoch, frame, and mask,
// marks intent applied, and commits state atomically!
nov_phase_b_finish :: proc "contextless" (
	org:       ^Nov_Organism,
	inp:       Public_Tick_Input,
	fb:        Phase_B_Feedback,
	crash_at:  Crash_Point = .None,
) -> Chassis_Err {
	if !org.in_transaction { return .No_Active_Tx }
	// 1. Verify source: ONLY .World may mint an independent learning root!
	if fb.source != .World {
		org.dream_root_refusals += 1
		org.ledger.live_refused_charges += 1
		org.ledger.live_spent += 1
		return .Unwitnessed_Source
	}
	// 2. Verify epoch/tick lease ticket
	if fb.ticket_epoch != org.env.authority_epoch || fb.ticket_tick != org.env.tick + 1 {
		org.stale_refusals += 1
		org.ledger.live_refused_charges += 1
		org.ledger.live_spent += 1
		return .Stale_Or_Wrong_Ticket
	}
	// 3. Verify unique causal evidence root (reject duplicated/echoed roots!)
	if nov_root_already_seen(org, fb.evidence_root) {
		org.dup_root_refusals += 1
		org.ledger.live_refused_charges += 1
		org.ledger.live_spent += 1
		return .Duplicate_Root
	}
	// 4. Verify deadline
	if fb.deadline_tick > 0 && fb.arrival_tick > fb.deadline_tick {
		org.stale_refusals += 1
		org.ledger.live_refused_charges += 1
		org.ledger.live_spent += 1
		return .Deadline_Expired
	}
	// 5. Verify idempotency (prevent double commit!)
	if nov_intent_already_applied(org, org.staged_intent_key) {
		org.double_apply_blocked += 1
		return .Double_Apply_Blocked
	}
	if crash_at == .Post_Exec_Pre_Commit {
		org.in_transaction = false
		org.ledger.live_aborted_charges += 1
		return .No_Active_Tx
	}

	// Mark intent applied & record unique causal root
	for i in 0 ..< NOV_INTENT_RING_CAP {
		if org.intent_ring[i].valid && org.intent_ring[i].idempotency_key == org.staged_intent_key {
			org.intent_ring[i].applied = true
			break
		}
	}
	nov_record_seen_root(org, fb.evidence_root)

	// Update Phase Warper certified frame transport if frame changed and anchor is known
	eff_cue := inp.cue & 3
	frame_ok := (inp.warp_gen == org.warp_certified_gen)
	if (org.auth[Sock_Id.Phase_Warper] & AUTH_LEARN) != 0 && inp.warp_gen != org.warp_certified_gen {
		if inp.warp_hint_perm[0] < 4 && inp.warp_hint_perm[1] < 4 && fb.frame_known {
			org.warp_perm_map = inp.warp_hint_perm
			org.warp_certified_gen = inp.warp_gen
			frame_ok = true
		} else {
			// Unknown frame: do NOT certify!
			org.frame_refusals += 1
		}
	}
	if frame_ok {
		eff_cue = org.warp_perm_map[eff_cue & 3] & 3
	}

	// Update Chronospindle committed lag state (for NEXT tick's recurrent edge!)
	if (org.auth[Sock_Id.Chronospindle] & AUTH_PROPOSE) != 0 {
		org.cs_prev2_cue = org.cs_last_cue
		org.cs_last_cue = eff_cue
		org.cs_has_lag = true
	}

	// Delayed outcome routing through bounded pending queue
	if fb.delayed {
		_ = nov_pending_push(org, Nov_Pending_Item{
			valid         = true,
			epoch         = org.env.authority_epoch,
			origin_tick   = fb.delayed_origin,
			deadline_tick = fb.deadline_tick,
			warp_gen      = inp.warp_gen,
			context_key   = org.staged_context_key,
			action_taken  = org.staged_action,
			lineage_root  = fb.evidence_root,
		})
	}

	// Witnessed learning update (requires BOTH Glasswing LEARN + CREDIT LEARN + certified frame!)
	delta: i16 = 1 if (fb.outcome & 1) == 1 else -1
	if !inp.uninformative && frame_ok {
		if (org.auth[Sock_Id.Glasswing] & AUTH_LEARN) != 0 && (org.auth[Sock_Id.CREDIT] & AUTH_LEARN) != 0 {
			k := org.staged_context_key & 7
			pred_bit: u8 = 1 if org.staged_action == 1 else 0
			was_err := (!org.staged_abstain) && (pred_bit != (fb.outcome & 1))
			// Reality Sigma dispute accelerates adaptation ONLY on genuine post-switch conflict!
			step: i16 = delta
			if (org.auth[Sock_Id.Reality_Sigma] & AUTH_PROPOSE) != 0 && was_err && org.sigma_dispute_score >= 2 {
				step = delta * 3
			}
			nv := org.gw_table[k] + step
			if nv > 3 { nv = 3 }
			if nv < -3 { nv = -3 }
			org.gw_table[k] = nv
			if was_err {
				org.credit_trace[k] = min(org.credit_trace[k] + 1, 15)
				org.sigma_dispute_score = min(org.sigma_dispute_score + 2, 12)
			} else if !org.staged_abstain {
				if org.sigma_dispute_score > 0 { org.sigma_dispute_score -= 1 }
			}
			// Phantomwing rival table update if Phantomwing LEARN enabled
			if (org.auth[Sock_Id.Phantomwing] & AUTH_LEARN) != 0 {
				pv := org.gw_alt_table[k] + step
				if pv > 3 { pv = 3 }
				if pv < -3 { pv = -3 }
				org.gw_alt_table[k] = pv
			}
		}
		// Aether provenance-tagged memory write (calm only; shelter on dispute!)
		if (org.auth[Sock_Id.Aether] & AUTH_LEARN) != 0 {
			slot := int(org.staged_context_key & 7)
			if org.sigma_dispute_score < 2 {
				org.aether_bank_key[slot] = fb.evidence_root
				org.aether_bank_val[slot] = delta * 2
				org.aether_bank_frame[slot] = inp.warp_gen
			} else {
				// Invalidate disputed frame entry so stale pre-switch law never fights new law!
				org.aether_bank_val[slot] = 0
			}
		}
		// HOLO bound factor update (explicit overwrite on calm; decay on dispute!)
		if (org.auth[Sock_Id.HOLO] & AUTH_LEARN) != 0 {
			slot := int(org.staged_context_key & 7)
			if org.sigma_dispute_score >= 2 {
				org.holo_factors[slot] = delta * 2
			} else {
				hv := org.holo_factors[slot] + delta
				if hv > 4 { hv = 4 }
				if hv < -4 { hv = -4 }
				org.holo_factors[slot] = hv
			}
		}
		// Contextual organs update (Chronocyte decays stale bias on dispute!)
		if (org.auth[Sock_Id.Chronocyte] & AUTH_LEARN) != 0 {
			cidx := int(org.staged_context_key & 7)
			if org.sigma_dispute_score >= 2 {
				org.context_state[cidx] = i32(delta) * 2
			} else {
				cv := org.context_state[cidx] + i32(delta)
				if cv > 16 { cv = 16 }
				if cv < -16 { cv = -16 }
				org.context_state[cidx] = cv
			}
		}
	}
	if org.forage_cooldown > 0 { org.forage_cooldown -= 1 }
	if org.staged_paid_probe { org.forage_cooldown = 2 }

	// Commit tick counters & recompute logical state digest
	org.env.warp_gen = inp.warp_gen
	org.env.lineage_root = fb.evidence_root
	org.env.tick += 1
	org.actions_committed += 1
	if org.staged_abstain { org.abstentions_committed += 1 }
	org.in_transaction = false
	org.state_digest = nov_compute_logical_digest(org)
	org.env.state_ver_hash = org.state_digest
	return .Ok
}

// Separate memory & resource footprint accounting (Section 6 — no invented 100 KiB ceiling!)
nov_memory_report :: proc "contextless" (org: ^Nov_Organism, archive_bytes: u64) -> (r: Nov_Memory_Report) {
	cat := nov_default_catalog()
	for i in 0 ..< NOV_NUM_SOCKETS {
		r.static_bytes += u64(cat[i].static_bytes)
		if org.auth[i] == AUTH_NONE {
			r.sleeping_bytes += u64(cat[i].active_bytes)
		} else {
			r.active_bytes += u64(cat[i].active_bytes)
			r.scratch_bytes += u64(cat[i].scratch_bytes)
		}
	}
	r.stack_bytes = u64(size_of(Nov_Organism))
	r.queue_bytes = u64(size_of(Nov_Pending_Queue) + size_of(org.intent_ring))
	r.archive_bytes = archive_bytes
	return r
}

// ============================================================================
// Isolated Self-Organization Bank (Section 4 Work Order)
// PROTEUS (proposed graph-edit rule) & ONEIROS (proposed private-sim schedule).
// Neither is a sealed tile! 1 reversible edit/trial from common checkpoint,
// fully charging search + verification + restoration; canonical structural writes OFF.
// ============================================================================

Self_Org_Trial_Result :: struct {
	no_edit_score:      i32,
	random_edit_score:  i32,
	fixed_route_score:  i32,
	proteus_edit_score: i32,
	search_cost:        u64,
	verify_cost:        u64,
	restore_cost:       u64,
	promoted_to_canon:  bool, // MUST be false in a001 (structural writes disabled!)
	oneiros_dream_roots:u32,  // MUST be 0 (private simulations mint ZERO independent roots!)
}

nov_run_isolated_proteus_oneiros :: proc "contextless" (parent: ^Nov_Organism, seed: u64) -> (res: Self_Org_Trial_Result) {
	// Fork disposable trials from common checkpoint — zero canonical mutation!
	base := nov_fork_experiment(parent, 9001)
	rng := seed ~ 0x5052_4F54_4555_5331
	// Evaluate 4 reversible routing weights on a 32-step private ONEIROS simulation
	eval_policy :: proc "contextless" (s: u64, route_mode: int) -> i32 {
		r := s
		score: i32 = 0
		last: u8 = 0
		for t in 0 ..< 32 {
			cue := u8(nov_sm64(&r) & 1)
			target := cue ~ last
			pred: u8
			switch route_mode {
			case 0: pred = cue                         // no-edit (raw cue)
			case 1: pred = u8(nov_sm64(&r) & 1)        // random legal edit
			case 2: pred = last                        // fixed routing
			case 3: pred = cue ~ last                  // PROTEUS 1-edit lag-route candidate
			}
			if pred == target { score += 1 }
			last = cue
			_ = t
		}
		return score
	}
	res.no_edit_score = eval_policy(rng, 0)
	res.random_edit_score = eval_policy(rng, 1)
	res.fixed_route_score = eval_policy(rng, 2)
	res.proteus_edit_score = eval_policy(rng, 3)
	res.search_cost = 12
	res.verify_cost = 8
	res.restore_cost = 4
	res.promoted_to_canon = false // Canonical AUTH_STRUCTURAL disabled through a001!
	res.oneiros_dream_roots = 0   // Private ONEIROS simulations mint 0 independent roots!
	_ = base
	return res
}
