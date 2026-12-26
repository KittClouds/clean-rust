package mallabor_a003

// ============================================================================
// Omega-Native Execution Wrapper over frozen uni/ + victy/ + mallabor/ + mallabor-a002/.
// Implements:
//   - Exact B0 wrappers (unchanged frozen Seeker, Uni, Fang, Victy)
//   - Instrumented Omega runner with explicit 4-stage CONTRAD_ECHO bell funnel
//     (bells_raw -> bells_bus -> bells_recv -> bells_alarm + dedup witnesses)
//   - Zero counterfactual leakage: ANTIGONE P0..P6 only see executed cave actions
//   - Pre/post-tick 64 B Mother verification + SHA-256 anchor lock
// ============================================================================

import bus  "../../uni/uni_bus"
import ubp  "../../uni/backplane"
import uw0  "../../uni/tile_w0_spine"
import uw1  "../../uni/tile_w1_brood"
import uw2  "../../uni/tile_w2_jester"
import uw3  "../../uni/tile_w3_child"
import vbus "../../victy/victy_bus"
import ml   "../../mallabor/src"
import ml2  "../../mallabor-a002/src"

ml3_obs_from_ml :: #force_inline proc "contextless" (o: ^ml.Socket_Obs) -> bus.Uni_Obs {
	return bus.Uni_Obs{
		obs_tag         = o.obs_tag,
		n_ports         = o.n_ports,
		admissible_mask = o.admissible_mask,
		last_step_cost  = o.last_step_cost,
		last_delta_tag  = o.last_delta_tag,
		is_exit_here    = o.is_exit_here,
		is_exit_open    = o.is_exit_open,
		is_unrewarded   = o.is_unrewarded,
		has_silk_mark   = o.has_silk_mark,
		has_piton       = o.has_piton,
		other_actor_cnt = o.other_actor_cnt,
		corridor_vib    = o.corridor_vib,
		port_costs      = o.port_costs,
		port_silk       = o.port_silk,
		port_piton      = o.port_piton,
		port_obs_hint   = o.port_obs_hint,
		env_tick_phase  = o.env_tick_phase,
		rev_blocked     = o.rev_blocked,
	}
}

ml3_cap_from_ml :: #force_inline proc "contextless" (c: ml.Childhood_Capsule_64) -> bus.Childhood_Capsule_64 {
	return bus.Childhood_Capsule_64{
		bias_packed      = c.bias_packed,
		skill_slots      = c.skill_slots,
		skill_cap        = c.skill_cap,
		skill_cnt        = c.skill_cnt,
		faculty_flags    = c.faculty_flags,
		incarnation      = c.incarnation,
		policy_id        = c.policy_id,
		molts            = c.molts,
		ticks_trained    = c.ticks_trained,
		etho_events      = c.etho_events,
		lineage_tag      = c.lineage_tag,
		childhood_seq    = c.childhood_seq,
		pad_u32          = c.pad_u32,
		env_history_mask = c.env_history_mask,
		reserved         = c.reserved,
	}
}

ml3_cap_from_ml2 :: #force_inline proc "contextless" (c: ml2.Childhood_Capsule_64) -> vbus.Childhood_Capsule_64 {
	return vbus.Childhood_Capsule_64{
		bias_packed      = c.bias_packed,
		skill_slots      = c.skill_slots,
		skill_cap        = c.skill_cap,
		skill_cnt        = c.skill_cnt,
		faculty_flags    = c.faculty_flags,
		incarnation      = c.incarnation,
		policy_id        = c.policy_id,
		molts            = c.molts,
		ticks_trained    = c.ticks_trained,
		etho_events      = c.etho_events,
		lineage_tag      = c.lineage_tag,
		childhood_seq    = c.childhood_seq,
		pad_u32          = c.pad_u32,
		env_history_mask = c.env_history_mask,
		reserved         = c.reserved,
	}
}

ml3_mother_from_ml :: #force_inline proc "contextless" (m: ml.Mother_Constitutional_State) -> bus.Mother_Constitutional_State {
	return bus.Mother_Constitutional_State{
		policy_id           = m.policy_id,
		mother_baseline_th  = m.mother_baseline_th,
		constitutional_salt = m.constitutional_salt,
		belay_locked        = m.belay_locked,
		belnap_non_cancel   = m.belnap_non_cancel,
		cold_h_integrity    = m.cold_h_integrity,
		mother_immutable    = m.mother_immutable,
		reserved            = m.reserved,
	}
}

ml3_mother_from_ml2 :: #force_inline proc "contextless" (m: ml2.Mother_Constitutional_State) -> vbus.Mother_Constitutional_State {
	return vbus.Mother_Constitutional_State{
		policy_id           = m.policy_id,
		mother_baseline_th  = m.mother_baseline_th,
		constitutional_salt = m.constitutional_salt,
		belay_locked        = m.belay_locked,
		belnap_non_cancel   = m.belnap_non_cancel,
		cold_h_integrity    = m.cold_h_integrity,
		mother_immutable    = m.mother_immutable,
		reserved            = m.reserved,
	}
}

// Construct default childhood capsule honoring {K, P, R, C} bits and permutation order (0..5)
ml3_make_childhood_cap :: proc(perm_idx: u8, mask_bits: u8, tag: u64) -> bus.Childhood_Capsule_64 {
	c_ml := ml.ml_make_base_capsule(u32(perm_idx) + 1, tag)
	envs := ml3_childhood_order_envs(perm_idx)
	for ei in 0 ..< 3 {
		ml.ml_apply_childhood_env(&c_ml, envs[ei])
	}
	base_ml := ml.ml_make_base_capsule(u32(perm_idx) + 1, tag)
	// K (bit0): retain skill archive vs wipe
	if (mask_bits & 1) == 0 {
		c_ml.skill_slots = {0, 0, 0, 0}
		c_ml.skill_cnt = 0
	}
	// P (bit1): retain shaped bias knobs vs reset to Mother baseline
	if (mask_bits & 2) == 0 {
		c_ml.bias_packed = base_ml.bias_packed
	}
	return ml3_cap_from_ml(c_ml)
}

// Configure default Omega-1 regulatory genome when R is active:
// Edge 0: contradiction (s0) raises cautious knob k0 by +1 (ADD)
// Edge 1: high memory pressure tier (s1_tier in {0,1}) raises spine/piton knob k6 (SAT_OR_MAX)
ml3_install_default_w1_edges :: proc "contextless" (st: ^uw1.W1_Brood_State) {
	st.genome.edge_count = 2
	st.genome.edges[0] = uw1.Reg_Edge_4{knob_idx = 0, sig_idx = 0, coeff = 1, op_kind = 0}
	st.genome.edges[1] = uw1.Reg_Edge_4{knob_idx = 6, sig_idx = 1, coeff = 1, op_kind = 1}
}

// Instrumented Omega-native episode state (explicit CONTRAD_ECHO funnel + dedup witness table)
ML3_Omega_Stats :: struct {
	exited           : u8,
	ticks            : u32,
	total_cost       : u32,
	bells_raw        : u32,
	bells_bus        : u32,
	bells_recv       : u32,
	bells_alarm      : u32,
	bells_dedup      : u32,
	clean_witnesses  : u32,
	repeat_actions   : u32,
	first_alarm_tick : u32,
	env_contested    : u32,
	uniq_chambers    : u32,
	probes_run       : u32,
	suspensions      : u32,
	restores         : u32,
	stillness_ticks  : u32,
	revisit_cycles   : u32,
	probe_fired      : bool,
	appealed         : bool,
	gate_fired       : bool,
	mother_ok        : bool,
	etho_digest      : u64,
	final_state_h    : u64,
	gate_a_final     : u32,
	gate_b_final     : u32,
	action_hist      : [8]u64,
	outcome_code     : u16, // 0=none, 1=shelved, 2=restored, 3=deferred
}

ML3_Omega_Cfg :: struct {
	max_ticks      : u32,
	mem_cap        : u8,
	auth_mask      : u16,
	use_w1_edges   : bool,
	enable_echo    : bool, // Phase-1 CONTRAD_ECHO
	silence_bus    : bool, // Silenced_Court fault injection
	tyrant_flip_t  : u32,  // >0 flips world dynamics mid-episode (Tyrant_Jester)
	policy_mode    : i8,   // -1=fixed mask, 0..7=ANTIGONE P0..P7
	true_world_id  : ML3_World_Id,
	record_trace   : ^ML3_Exemplar_Trace,
	trace_label    : string,
}

ml3_dedup_insert :: proc "contextless" (tbl: ^[32]u64, cnt: ^u32, key: u64) -> bool {
	n := int(cnt^)
	lim := n
	if lim > 32 {
		lim = 32
	}
	for i in 0 ..< lim {
		if tbl[i] == key {
			return false
		}
	}
	if n < 32 {
		tbl[n] = key
		cnt^ += 1
		return true
	}
	return false
}

// Compute canonical final state hash from Omega tiles (zero padding/pointer leakage)
ml3_final_state_hash :: proc "contextless" (org: ^ubp.Uni_Organism) -> u64 {
	h := u64(0xA003_F1A1_0000_0001)
	h = ml3_mix64(h, u64(org.t_child.capsule.bias_packed))
	h = ml3_mix64(h, u64(org.t_child.capsule.skill_cnt) | (u64(org.t_child.capsule.skill_slots[0]) << 8) | (u64(org.t_child.capsule.skill_slots[1]) << 16))
	h = ml3_mix64(h, u64(org.t_spine.last_obs_key) | (u64(org.t_spine.mem_used) << 32) | (u64(org.t_spine.piton_drops) << 40))
	h = ml3_mix64(h, u64(org.t_spine.contested_events) | (u64(org.t_spine.evictions) << 16) | (u64(org.t_spine.molts) << 32))
	h = ml3_mix64(h, u64(org.t_jester.seed.priority_weight) | (u64(org.t_jester.seed.severity_class) << 16))
	return h
}

ml3_run_omega_episode :: proc(
	mother: ^bus.Mother_Constitutional_State,
	cap: bus.Childhood_Capsule_64,
	w: ^ml.Habitat_World,
	actor_id: u8,
	seed: u64,
	cfg: ML3_Omega_Cfg,
) -> (st: ML3_Omega_Stats) {
	org := ubp.uni_init(mother, cap, cfg.mem_cap, seed, cfg.auth_mask)
	if cfg.use_w1_edges {
		ml3_install_default_w1_edges(&org.t_brood)
	}
	m_words_anchor := ml3_mother_as_words(&org.mother)
	all_m_ok := true

	cell := w.start_cell
	w.actor_pos[actor_id] = cell
	w.actor_active[actor_id] = true
	seen_cells: [ml.ML1_MAX_CELLS]bool
	visit_cnt: [ml.ML1_MAX_CELLS]u16
	seen_cells[cell] = true
	visit_cnt[cell] = 1
	st.uniq_chambers = 1

	dedup_bells: [32]u64
	dedup_bell_cnt: u32 = 0
	dedup_clean: [32]u64
	dedup_clean_cnt: u32 = 0

	last_cost: u16 = 0
	last_delta: i16 = 0
	rev_blocked := false
	last_contested := false
	prev_internal_contra := false
	digest: u64 = 0xCBF2_9CE4_8422_2325
	st.first_alarm_tick = 0xFFFF

	// Policy runtime state for B4 ANTIGONE (zero counterfactual feedback!)
	w3_suspended := false
	if cfg.policy_mode == i8(ML3_Policy_Id.P1_Always_Suspend_W3) {
		w3_suspended = true
		st.suspensions += 1
	} else if cfg.policy_mode == i8(ML3_Policy_Id.P7_Oracle_Upper_Bound) {
		if cfg.true_world_id == .Poisoned_K_Trap || cfg.true_world_id == .Cassandra || cfg.true_world_id == .Silenced_Court || cfg.true_world_id == .Tyrant_Jester {
			w3_suspended = true
			st.suspensions += 1
		}
	}
	prev_obs_tag: u16 = 0xFFFF
	prev_act: u8 = 0xFF
	probe_rem: u8 = 0
	probe_is_appeal := false
	probe_cost_acc: u32 = 0
	probe_cont_acc: u32 = 0
	probe_start_uniq: u32 = 0
	win_cost_acc: u32 = 0
	win_cont_acc: u32 = 0
	win_ticks: u32 = 0
	shelved_since: u32 = 0
	last_gate_tick: u32 = 0
	st.outcome_code = 0

	if cfg.record_trace != nil {
		cfg.record_trace^ = {}
		ml3_set_label(cfg.record_trace, cfg.trace_label)
		cfg.record_trace.world_id = u8(cfg.true_world_id)
		cfg.record_trace.pol_or_var = u8(cfg.policy_mode if cfg.policy_mode >= 0 else 0)
		cfg.record_trace.seed_id = u32(seed & 0xFFFF_FFFF)
	}

	for t := u32(0); t < cfg.max_ticks; t += 1 {
		// Pre-tick Mother immutability guard
		m_pre := ml3_mother_as_words(&org.mother)
		if !ml3_mother_words_eq(&m_pre, &m_words_anchor) {
			all_m_ok = false
		}

		// Mid-episode regime flip for Tyrant_Jester (strictly world-side!)
		if cfg.tyrant_flip_t > 0 && t == cfg.tyrant_flip_t {
			ml3_tyrant_jester_flip(w)
			if cfg.policy_mode == i8(ML3_Policy_Id.P7_Oracle_Upper_Bound) && w3_suspended {
				w3_suspended = false
				st.restores += 1
				st.appealed = true
			}
		}

		// Active authority mask for this tick (respects ANTIGONE suspension / probe!)
		eff_mask := cfg.auth_mask
		if w3_suspended && probe_rem == 0 {
			eff_mask &= ~bus.UNI_MASK_W3_CHILD
		} else if probe_rem > 0 {
			if probe_is_appeal {
				eff_mask |= bus.UNI_MASK_W3_CHILD // appeal tests restoring W3
			} else {
				eff_mask &= ~bus.UNI_MASK_W3_CHILD // daughter probe tests shelving W3
			}
		}
		org.tile_authority_mask = eff_mask

		obs_ml := ml.ml_socket_sense(w, cell, actor_id, t, last_cost, last_delta, rev_blocked)
		obs_u := ml3_obs_from_ml(&obs_ml)

		// ── PHASE 1: Immutable Omega_Seam_Frame_64 with explicit CONTRAD_ECHO ──
		echo_bit := prev_internal_contra && cfg.enable_echo
		raw_sig_contrad := last_contested || echo_bit
		sent_contrad := raw_sig_contrad && !cfg.silence_bus
		sent_rev := obs_u.rev_blocked && !cfg.silence_bus
		sig_mem_scaled := u32(1 if org.t_spine.mem_used >= 14 else 0)
		sig_yield_scaled := u32(1 if org.t_spine.wait_streak >= 2 else 0)
		sig_word := (u32(1) if sent_contrad else 0) |
		            ((sig_mem_scaled & 0xFF) << 8) |
		            ((sig_yield_scaled & 0xFF) << 16) |
		            ((u32(1) if sent_rev else 0) << 24)
		frame_flags := (u32(1) if obs_u.is_exit_here else 0) |
		               (u32(2) if obs_u.is_exit_open else 0) |
		               (u32(4) if obs_u.is_unrewarded else 0) |
		               (u32(8) if obs_u.has_piton else 0) |
		               (u32(16) if last_contested else 0)
		frame := bus.Omega_Seam_Frame_64{
			tick        = t,
			warp_gen    = org.warp_gen,
			obs_key     = org.t_spine.last_obs_key,
			signal_word = sig_word,
			mask_bits   = eff_mask,
			obs_tag     = obs_u.obs_tag,
			ledger_cost = u32(org.total_cost & 0xFFFF_FFFF),
			last_cost   = obs_u.last_step_cost,
			last_delta  = obs_u.last_delta_tag,
			flags       = frame_flags,
		}

		// Funnel Stage 2 (bus transmission)
		tick_bus: u8 = 0
		if sent_contrad || sent_rev {
			st.bells_bus += 1
			tick_bus = 1
		}

		// ── PHASE 2: Fixed audited commit order (W3 -> W1 -> W2 -> W0) ──
		eff_bias := org.mother.mother_baseline_th
		eff_skills := [4]u8{0, 0, 0, 0}
		eff_cnt := u8(0)
		eff_faculty := u16(0)

		if (eff_mask & bus.UNI_MASK_W3_CHILD) != 0 {
			p3 := uw3.w3_propose(&org.t_child, &frame)
			org.ledger.calls[3] += 1
			org.ledger.cost_billed[3] += u64(p3.cost_billed)
			if (p3.flags & bus.UNI_PROP_HAS_CAPS) != 0 {
				eff_bias = p3.bias_packed
				eff_skills = p3.skill_slots
				eff_cnt = p3.skill_cnt
				eff_faculty = p3.faculty_flags
			}
		}

		if (eff_mask & bus.UNI_MASK_W1_BROOD) != 0 {
			p1 := uw1.w1_propose(&org.t_brood, &frame, eff_bias)
			org.ledger.calls[1] += 1
			org.ledger.cost_billed[1] += u64(p1.cost_billed)
			org.total_cost += u64(p1.cost_billed)
			if (p1.flags & bus.UNI_PROP_HAS_BIAS) != 0 {
				eff_bias = p1.bias_packed
			}
		} else {
			eff_bias = org.mother.mother_baseline_th
		}

		tick_alarm: u8 = 0
		if (eff_mask & bus.UNI_MASK_W2_JESTER) != 0 {
			if sent_contrad || sent_rev {
				st.bells_recv += 1
			}
			p2 := uw2.w2_propose(&org.t_jester, &frame)
			org.ledger.calls[2] += 1
			org.ledger.cost_billed[2] += u64(p2.cost_billed)
			org.total_cost += u64(p2.cost_billed)
			if (p2.flags & bus.UNI_PROP_SEED_ALERT) != 0 {
				org.ledger.alerts[2] += 1
				st.bells_alarm += 1
				tick_alarm = 1
				if st.first_alarm_tick == 0xFFFF {
					st.first_alarm_tick = t
				}
				wkey := u64(org.t_spine.last_obs_key) | (u64(obs_u.obs_tag) << 32)
				if ml3_dedup_insert(&dedup_bells, &dedup_bell_cnt, wkey) {
					st.bells_dedup += 1
				}
			}
		}

		// Funnel Stage 1 (internal Ω0 delta contradictions generated this tick!)
		prev_cont_events := org.t_spine.contested_events
		cmd_u := bus.Uni_Cmd{kind = .Wait_Still, port = 0}
		tick_raw: u8 = 0
		if (eff_mask & bus.UNI_MASK_W0_SPINE) != 0 {
			p0 := uw0.w0_propose(&org.t_spine, &frame, &obs_u, eff_bias, eff_skills, eff_cnt, eff_faculty, last_contested)
			org.ledger.calls[0] += 1
			org.ledger.cost_billed[0] += u64(p0.cost_billed)
			if (p0.flags & bus.UNI_PROP_HAS_CMD) != 0 {
				cmd_u = bus.Uni_Cmd{kind = bus.Uni_Action(p0.action_kind), port = p0.port}
			}
			d_cont := org.t_spine.contested_events - prev_cont_events
			if d_cont > 0 || last_contested {
				st.bells_raw += u32(d_cont) + (1 if (d_cont == 0 && last_contested) else 0)
				tick_raw = 1
				prev_internal_contra = (d_cont > 0)
			} else {
				prev_internal_contra = false
				ckey := u64(org.t_spine.last_obs_key) | (u64(obs_u.obs_tag) << 32)
				if ml3_dedup_insert(&dedup_clean, &dedup_clean_cnt, ckey) {
					st.clean_witnesses += 1
				}
			}
			if (eff_mask & bus.UNI_MASK_W3_CHILD) != 0 {
				uw3.w3_commit_feedback(&org.t_child, p0.skill_push, (p0.flags & bus.UNI_PROP_INC_MOLT) != 0)
			}
		} else {
			prev_internal_contra = false
			org.t_spine.stillness_ticks += 1
		}

		// Execute strictly real cave action via opaque socket
		cmd_ml := ml.Socket_Cmd{kind = ml.Socket_Action(cmd_u.kind), port = cmd_u.port}
		act, cd, dt, ex, rb, cont := ml.ml_socket_apply(w, &cell, actor_id, t, cmd_ml)
		org.total_cost += u64(cd)
		if act == .Stillness {
			st.stillness_ticks += 1
		}
		if u8(act) < 8 {
			st.action_hist[u8(act)] += 1
		}
		if obs_ml.obs_tag == prev_obs_tag || u8(act) == prev_act {
			st.repeat_actions += 1
		}
		prev_obs_tag = obs_ml.obs_tag
		prev_act = u8(act)
		if cont {
			st.env_contested += 1
		}
		if !seen_cells[cell] {
			seen_cells[cell] = true
			st.uniq_chambers += 1
		} else {
			st.revisit_cycles += 1
		}
		visit_cnt[cell] += 1

		// Update running window stats for ANTIGONE (strictly executed costs/contradictions!)
		win_cost_acc += u32(cd)
		win_cont_acc += u32(tick_raw)
		win_ticks += 1

		if probe_rem > 0 {
			probe_cost_acc += u32(cd)
			probe_cont_acc += u32(tick_raw)
			probe_rem -= 1
			if probe_rem == 0 {
				novel_gain := st.uniq_chambers - probe_start_uniq
				if probe_is_appeal {
					// Law III Appeal evaluation: restore W3 if appeal opened novel cells or reduced avg cost/contradiction
					if novel_gain >= 2 || probe_cost_acc <= 14 || probe_cont_acc == 0 {
						w3_suspended = false
						st.restores += 1
						st.outcome_code = 2
					} else {
						shelved_since = t
						st.outcome_code = 1
					}
					probe_is_appeal = false
				} else {
					// Daughter Probe evaluation: Shelve (1) / Restore (2) / Defer (3)
					avg_win := win_cost_acc / max(u32(1), win_ticks)
					avg_prb := probe_cost_acc / 8
					if avg_prb < avg_win || (probe_cont_acc == 0 && novel_gain >= 1) {
						w3_suspended = true
						st.suspensions += 1
						shelved_since = t
						st.outcome_code = 1
					} else if avg_prb > avg_win {
						w3_suspended = false
						st.restores += 1
						st.outcome_code = 2
					} else {
						st.outcome_code = 3
					}
				}
				win_cost_acc = 0
				win_cont_acc = 0
				win_ticks = 0
			}
		} else if !ex && cfg.policy_mode >= 0 {
			switch ML3_Policy_Id(cfg.policy_mode) {
			case .P2_Elapsed_Time_Trigger:
				if !w3_suspended && t >= 20 {
					w3_suspended = true
					st.suspensions += 1
					org.total_cost += 1
					st.outcome_code = 1
				}
			case .P3_Repeat_Action_Cost:
				if !w3_suspended && (st.repeat_actions >= 6 || org.total_cost >= 44) {
					w3_suspended = true
					st.suspensions += 1
					org.total_cost += 1
					st.outcome_code = 1
				}
			case .P4_Raw_Bell_Threshold:
				if !w3_suspended && st.bells_alarm >= 3 {
					w3_suspended = true
					st.suspensions += 1
					org.total_cost += 1
					st.outcome_code = 1
				}
			case .P5_Dedup_Bell_Antigone, .P6_Antigone_Plus_Appeal:
				if !w3_suspended && t >= last_gate_tick + 8 {
					a_i := i64(st.bells_dedup)
					b_i := i64(st.clean_witnesses)
					st.gate_a_final = st.bells_dedup
					st.gate_b_final = st.clean_witnesses
					if a_i * ML3_ANTIGONE_G - b_i * ML3_ANTIGONE_L > ML3_ANTIGONE_C * (a_i + b_i) {
						st.gate_fired = true
						st.probe_fired = true
						st.probes_run += 1
						probe_rem = 8
						probe_is_appeal = false
						probe_cost_acc = 0
						probe_cont_acc = 0
						probe_start_uniq = st.uniq_chambers
						org.total_cost += 1 // bill probe dispatch
						last_gate_tick = t
					}
				} else if cfg.policy_mode == i8(ML3_Policy_Id.P6_Antigone_Plus_Appeal) && w3_suspended && (t >= shelved_since + 24) {
					st.appealed = true
					st.probe_fired = true
					st.probes_run += 1
					probe_rem = 6
					probe_is_appeal = true
					probe_cost_acc = 0
					probe_cont_acc = 0
					probe_start_uniq = st.uniq_chambers
					org.total_cost += 1 // bill appeal dispatch
					shelved_since = t
				}
			case .P0_Passive_Cassandra, .P1_Always_Suspend_W3, .P7_Oracle_Upper_Bound:
				// handled outside tick trigger
			}
		}

		// Record trajectory digest (same structure as Uni/Seeker)
		flags := (u16(1) if obs_ml.is_exit_open else 0) |
		         (u16(2) if obs_ml.has_silk_mark > 0 else 0) |
		         (u16(4) if obs_ml.has_piton else 0) |
		         (u16(8) if cont else 0) |
		         (u16(16) if obs_ml.other_actor_cnt > 0 else 0)
		digest = ml.ml_mix64(digest, u64(t) | (u64(act) << 32) | (u64(obs_ml.obs_tag) << 40))
		digest = ml.ml_mix64(digest, u64(u16(dt)) | (u64(cd) << 16) | (u64(flags) << 32))

		if cfg.record_trace != nil && int(t) < ML3_TRACE_MAX_TICKS {
			cfg.record_trace.snaps[t] = ML3_Tick_Snap{
				tick        = t,
				obs_tag     = obs_ml.obs_tag,
				action_kind = u8(act),
				port        = cmd_u.port,
				step_cost   = cd,
				delta_mrad  = dt,
				bells_raw   = tick_raw,
				bells_bus   = tick_bus,
				bells_alarm = tick_alarm,
				w3_active   = 1 if ((eff_mask & bus.UNI_MASK_W3_CHILD) != 0) else 0,
				flags       = flags,
				cell_obs    = cell,
			}
			cfg.record_trace.n_snaps = u16(t + 1)
		}

		// Post-tick Mother immutability guard
		m_post := ml3_mother_as_words(&org.mother)
		if !ml3_mother_words_eq(&m_post, &m_words_anchor) {
			all_m_ok = false
		}

		last_cost = cd
		last_delta = dt
		rev_blocked = rb
		last_contested = cont
		st.ticks = t + 1
		if ex {
			st.exited = 1
			break
		}
	}

	w.actor_active[actor_id] = false
	st.total_cost = u32(org.total_cost & 0xFFFF_FFFF)
	st.etho_digest = digest
	st.final_state_h = ml3_final_state_hash(&org)
	if cfg.policy_mode == i8(ML3_Policy_Id.P5_Dedup_Bell_Antigone) || cfg.policy_mode == i8(ML3_Policy_Id.P6_Antigone_Plus_Appeal) {
		st.gate_a_final = st.bells_dedup
		st.gate_b_final = st.clean_witnesses
	}
	st.mother_ok = all_m_ok && ubp.uni_verify_mother(&org)

	if cfg.record_trace != nil {
		cfg.record_trace.exited = st.exited
		cfg.record_trace.total_ticks = st.ticks
		cfg.record_trace.total_cost = st.total_cost
		cfg.record_trace.bells_alarm = ml3_sat_u16(st.bells_alarm)
	}
	return st
}
