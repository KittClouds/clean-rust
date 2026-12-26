package mallabor_a004

// ============================================================================
// Omega-Native Runtime & Multi-Thread Runner for MALLABOR-a004.
// Reuses frozen uni/ tiles + victy/ + mallabor/ + mallabor-a002/ + prism/
// strictly READ-ONLY. Zero FP math, zero bare loops, 1T == 16T bit-exact.
// ============================================================================

import "core:thread"
import bus  "../../uni/uni_bus"
import ubp  "../../uni/backplane"
import uw0  "../../uni/tile_w0_spine"
import uw1  "../../uni/tile_w1_brood"
import uw2  "../../uni/tile_w2_jester"
import uw3  "../../uni/tile_w3_child"
import ml   "../../mallabor/src"

ml4_obs_from_ml :: #force_inline proc "contextless" (o: ^ml.Socket_Obs) -> bus.Uni_Obs {
	return bus.Uni_Obs{
		obs_tag = o.obs_tag, n_ports = o.n_ports, admissible_mask = o.admissible_mask,
		last_step_cost = o.last_step_cost, last_delta_tag = o.last_delta_tag,
		is_exit_here = o.is_exit_here, is_exit_open = o.is_exit_open, is_unrewarded = o.is_unrewarded,
		has_silk_mark = o.has_silk_mark, has_piton = o.has_piton, other_actor_cnt = o.other_actor_cnt,
		corridor_vib = o.corridor_vib, port_costs = o.port_costs, port_silk = o.port_silk,
		port_piton = o.port_piton, port_obs_hint = o.port_obs_hint,
		env_tick_phase = o.env_tick_phase, rev_blocked = o.rev_blocked,
	}
}

ml4_cap_from_ml :: #force_inline proc "contextless" (c: ml.Childhood_Capsule_64) -> bus.Childhood_Capsule_64 {
	return bus.Childhood_Capsule_64{
		bias_packed = c.bias_packed, skill_slots = c.skill_slots, skill_cap = c.skill_cap,
		skill_cnt = c.skill_cnt, faculty_flags = c.faculty_flags, incarnation = c.incarnation,
		policy_id = c.policy_id, molts = c.molts, ticks_trained = c.ticks_trained,
		etho_events = c.etho_events, lineage_tag = c.lineage_tag, childhood_seq = c.childhood_seq,
		pad_u32 = c.pad_u32, env_history_mask = c.env_history_mask, reserved = c.reserved,
	}
}

ml4_mother_from_ml :: #force_inline proc "contextless" (m: ml.Mother_Constitutional_State) -> bus.Mother_Constitutional_State {
	return bus.Mother_Constitutional_State{
		policy_id = m.policy_id, mother_baseline_th = m.mother_baseline_th,
		constitutional_salt = m.constitutional_salt, belay_locked = m.belay_locked,
		belnap_non_cancel = m.belnap_non_cancel, cold_h_integrity = m.cold_h_integrity,
		mother_immutable = m.mother_immutable, reserved = m.reserved,
	}
}

ml4_make_childhood_cap :: proc(perm_idx: u8, mask_bits: u8, tag: u64) -> bus.Childhood_Capsule_64 {
	c_ml := ml.ml_make_base_capsule(u32(perm_idx) + 1, tag)
	envs := ml4_childhood_order_envs(perm_idx)
	for ei in 0 ..< 3 { ml.ml_apply_childhood_env(&c_ml, envs[ei]) }
	base_ml := ml.ml_make_base_capsule(u32(perm_idx) + 1, tag)
	if (mask_bits & 1) == 0 { c_ml.skill_slots = {0, 0, 0, 0}; c_ml.skill_cnt = 0 }
	if (mask_bits & 2) == 0 { c_ml.bias_packed = base_ml.bias_packed }
	return ml4_cap_from_ml(c_ml)
}

ml4_install_w1_edges :: proc "contextless" (st: ^uw1.W1_Brood_State) {
	st.genome.edge_count = 2
	st.genome.edges[0] = uw1.Reg_Edge_4{knob_idx = 0, sig_idx = 0, coeff = 1, op_kind = 0}
	st.genome.edges[1] = uw1.Reg_Edge_4{knob_idx = 6, sig_idx = 1, coeff = 1, op_kind = 1}
}

ml4_dedup_insert :: proc "contextless" (tbl: ^[32]u64, cnt: ^u32, key: u64) -> bool {
	n := int(cnt^)
	lim := n if n < 32 else 32
	for i in 0 ..< lim { if tbl[i] == key { return false } }
	if n < 32 { tbl[n] = key; cnt^ += 1; return true }
	return false
}

ML4_Omega_Stats :: struct {
	exited          : u8,
	ticks           : u32,
	total_cost      : u32,
	bells_raw       : u32,
	bells_bus       : u32,
	bells_recv      : u32,
	bells_alarm     : u32,
	bells_dedup     : u32,
	clean_witnesses : u32,
	probes_run      : u32,
	suspensions     : u32,
	restores        : u32,
	appeals_cnt     : u32,
	probe_fired     : bool,
	appealed        : bool,
	gate_fired      : bool,
	mother_ok       : bool,
	etho_digest     : u64,
	final_state_h   : u64,
	gate_a_final    : u32,
	gate_b_final    : u32,
}

ML4_Omega_Cfg :: struct {
	max_ticks      : u32,
	mem_cap        : u8,
	auth_mask      : u16,
	use_w1_edges   : bool,
	enable_echo    : bool,
	silence_bus    : bool,
	tyrant_flip_t  : u32,
	policy_mode    : i8,
	true_world_id  : ML4_World_Id,
	start_cell_ovr : i32, // >=0 overrides start_cell (for M3 Phase-2 pre-check)
	start_w3_off   : bool,
}

ml4_run_omega_episode :: proc(
	mother: ^bus.Mother_Constitutional_State,
	cap: bus.Childhood_Capsule_64,
	w: ^ml.Habitat_World,
	seed: u64,
	cfg: ML4_Omega_Cfg,
) -> (st: ML4_Omega_Stats) {
	org := ubp.uni_init(mother, cap, cfg.mem_cap, seed, cfg.auth_mask)
	if cfg.use_w1_edges { ml4_install_w1_edges(&org.t_brood) }
	m_anchor := ml4_mother_as_words(&org.mother)
	all_m_ok := true

	cell := u16(cfg.start_cell_ovr) if cfg.start_cell_ovr >= 0 else w.start_cell
	w.actor_pos[0] = cell
	w.actor_active[0] = true

	dedup_bells: [32]u64; dedup_bell_cnt: u32 = 0
	dedup_clean: [32]u64; dedup_clean_cnt: u32 = 0
	last_cost: u16 = 0; last_delta: i16 = 0; rev_blk := false; last_cont := false
	prev_internal := false
	dig: u64 = 0xCBF2_9CE4_8422_2325

	w3_suspended := cfg.start_w3_off
	if cfg.policy_mode == i8(ML4_Policy_Id.P1_Always_Suspend_W3) {
		w3_suspended = true; st.suspensions += 1
	} else if cfg.policy_mode == i8(ML4_Policy_Id.P7_Oracle_Upper_Bound) {
		// Scientist-side oracle knows exact optimal W3 per world & phase!
		if cfg.true_world_id == .Good_K_Garden || cfg.true_world_id == .False_Prophet ||
		   cfg.true_world_id == .True_Tyrant || cfg.true_world_id == .Permanent_Fossil ||
		   cfg.true_world_id == .Silenced_Court {
			w3_suspended = true; st.suspensions += 1
		}
	}

	prev_obs_tag: u16 = 0xFFFF; prev_act: u8 = 0xFF
	repeat_actions: u32 = 0
	bad_streak_on: u32 = 0
	bad_streak_off: u32 = 0
	probe_rem: u8 = 0; probe_is_appeal := false
	probe_cost_acc: u32 = 0; probe_cont_acc: u32 = 0
	win_cost_acc: u32 = 0; win_ticks: u32 = 0
	shelved_since: u32 = 0; last_gate_tick: u32 = 0; last_appeal_tick: u32 = 0

	for t := u32(0); t < cfg.max_ticks; t += 1 {
		mp := ml4_mother_as_words(&org.mother)
		if !ml4_mother_words_eq(&mp, &m_anchor) { all_m_ok = false }

		if cfg.tyrant_flip_t > 0 && t == cfg.tyrant_flip_t {
			ml4_apply_true_tyrant_phase2(w)
			if cfg.policy_mode == i8(ML4_Policy_Id.P7_Oracle_Upper_Bound) && w3_suspended {
				w3_suspended = false; st.restores += 1; st.appealed = true; st.appeals_cnt += 1
			}
		}

		eff_mask := cfg.auth_mask
		if w3_suspended && probe_rem == 0 {
			eff_mask &= ~bus.UNI_MASK_W3_CHILD
		} else if probe_rem > 0 {
			if probe_is_appeal { eff_mask |= bus.UNI_MASK_W3_CHILD }
			else { eff_mask &= ~bus.UNI_MASK_W3_CHILD }
		}
		org.tile_authority_mask = eff_mask

		obs_ml := ml.ml_socket_sense(w, cell, 0, t, last_cost, last_delta, rev_blk)
		obs_u := ml4_obs_from_ml(&obs_ml)

		sent_contrad := (last_cont || (prev_internal && cfg.enable_echo)) && !cfg.silence_bus
		sent_rev := obs_u.rev_blocked && !cfg.silence_bus
		sig_mem_scaled := u32(1 if org.t_spine.mem_used >= 14 else 0)
		sig_yield_scaled := u32(1 if org.t_spine.wait_streak >= 2 else 0)
		sig_word := (u32(1) if sent_contrad else 0) | (sig_mem_scaled << 8) | (sig_yield_scaled << 16) | ((u32(1) if sent_rev else 0) << 24)
		frame := bus.Omega_Seam_Frame_64{
			tick = t, warp_gen = org.warp_gen, obs_key = org.t_spine.last_obs_key,
			signal_word = sig_word, mask_bits = eff_mask, obs_tag = obs_u.obs_tag,
			ledger_cost = u32(org.total_cost & 0xFFFF_FFFF), last_cost = obs_u.last_step_cost, last_delta = obs_u.last_delta_tag,
		}
		if sent_contrad || sent_rev { st.bells_bus += 1 }

		eff_bias := org.mother.mother_baseline_th
		eff_skills := [4]u8{0, 0, 0, 0}; eff_cnt := u8(0); eff_fac := u16(0)
		if (eff_mask & bus.UNI_MASK_W3_CHILD) != 0 {
			p3 := uw3.w3_propose(&org.t_child, &frame)
			if (p3.flags & bus.UNI_PROP_HAS_CAPS) != 0 {
				eff_bias = p3.bias_packed; eff_skills = p3.skill_slots; eff_cnt = p3.skill_cnt; eff_fac = p3.faculty_flags
			}
		}
		if (eff_mask & bus.UNI_MASK_W1_BROOD) != 0 {
			p1 := uw1.w1_propose(&org.t_brood, &frame, eff_bias)
			org.total_cost += u64(p1.cost_billed)
			if (p1.flags & bus.UNI_PROP_HAS_BIAS) != 0 { eff_bias = p1.bias_packed }
		} else {
			eff_bias = org.mother.mother_baseline_th
		}
		if (eff_mask & bus.UNI_MASK_W2_JESTER) != 0 {
			if sent_contrad || sent_rev { st.bells_recv += 1 }
			p2 := uw2.w2_propose(&org.t_jester, &frame)
			org.total_cost += u64(p2.cost_billed)
			if (p2.flags & bus.UNI_PROP_SEED_ALERT) != 0 {
				st.bells_alarm += 1
				wkey := u64(org.t_spine.last_obs_key) | (u64(obs_u.obs_tag) << 32)
				if ml4_dedup_insert(&dedup_bells, &dedup_bell_cnt, wkey) { st.bells_dedup += 1 }
			}
		}

		prev_c := org.t_spine.contested_events
		cmd_u := bus.Uni_Cmd{kind = .Wait_Still, port = 0}
		tick_raw: u32 = 0
		if (eff_mask & bus.UNI_MASK_W0_SPINE) != 0 {
			p0 := uw0.w0_propose(&org.t_spine, &frame, &obs_u, eff_bias, eff_skills, eff_cnt, eff_fac, last_cont)
			if (p0.flags & bus.UNI_PROP_HAS_CMD) != 0 { cmd_u = bus.Uni_Cmd{kind = bus.Uni_Action(p0.action_kind), port = p0.port} }
			d_c := org.t_spine.contested_events - prev_c
			if d_c > 0 || last_cont {
				st.bells_raw += u32(d_c) + (1 if (d_c == 0 && last_cont) else 0)
				tick_raw = 1
				prev_internal = (d_c > 0)
			} else {
				prev_internal = false
				ckey := u64(org.t_spine.last_obs_key) | (u64(obs_u.obs_tag) << 32)
				if ml4_dedup_insert(&dedup_clean, &dedup_clean_cnt, ckey) { st.clean_witnesses += 1 }
			}
			if (eff_mask & bus.UNI_MASK_W3_CHILD) != 0 {
				uw3.w3_commit_feedback(&org.t_child, p0.skill_push, (p0.flags & bus.UNI_PROP_INC_MOLT) != 0)
			}
		}

		cmd_ml := ml.Socket_Cmd{kind = ml.Socket_Action(cmd_u.kind), port = cmd_u.port}
		act, cd, dt, ex, rb, cont := ml.ml_socket_apply(w, &cell, 0, t, cmd_ml)
		org.total_cost += u64(cd)
		is_distress := (cd >= 4) || (obs_ml.obs_tag == prev_obs_tag) || (u8(act) == prev_act)
		if obs_ml.obs_tag == prev_obs_tag || u8(act) == prev_act { repeat_actions += 1 }
		prev_obs_tag = obs_ml.obs_tag; prev_act = u8(act)
		if is_distress {
			if w3_suspended { bad_streak_off += 1; bad_streak_on = 0 }
			else { bad_streak_on += 1; bad_streak_off = 0 }
		} else {
			bad_streak_on = 0; bad_streak_off = 0
		}
		win_cost_acc += u32(cd); win_ticks += 1

		if probe_rem > 0 {
			probe_cost_acc += u32(cd); probe_cont_acc += tick_raw; probe_rem -= 1
			if probe_rem == 0 {
				avg_w := win_cost_acc / max(u32(1), win_ticks)
				avg_p := probe_cost_acc / max(u32(1), u32(6 if probe_is_appeal else 8))
				if probe_is_appeal {
					if avg_p <= avg_w || probe_cont_acc == 0 {
						w3_suspended = false; st.restores += 1; bad_streak_off = 0
					} else {
						w3_suspended = true; bad_streak_off = 0; shelved_since = t
					}
					probe_is_appeal = false
				} else {
					if avg_p < avg_w || probe_cont_acc == 0 {
						w3_suspended = true; st.suspensions += 1; shelved_since = t; bad_streak_on = 0
					} else if avg_p > avg_w {
						w3_suspended = false; st.restores += 1; bad_streak_on = 0
					}
				}
				win_cost_acc = 0; win_ticks = 0
			}
		} else if !ex && cfg.policy_mode >= 0 {
			switch ML4_Policy_Id(cfg.policy_mode) {
			case .P2_Elapsed_Time:
				if !w3_suspended && t >= 20 { w3_suspended = true; st.suspensions += 1; org.total_cost += 1 }
			case .P3_Repeat_Action_Cost:
				if !w3_suspended && (repeat_actions >= 6 || org.total_cost >= 44) { w3_suspended = true; st.suspensions += 1; org.total_cost += 1 }
			case .P4_Raw_Bell_Threshold:
				if !w3_suspended && st.bells_alarm >= 3 { w3_suspended = true; st.suspensions += 1; org.total_cost += 1 }
			case .P5_Dedup_Bell_Antigone, .P6_Blind_Periodic:
				if !w3_suspended && t >= last_gate_tick + 8 {
					a_i := i64(st.bells_dedup); b_i := i64(st.clean_witnesses)
					st.gate_a_final = st.bells_dedup; st.gate_b_final = st.clean_witnesses
					if a_i * ML4_ANTIGONE_G - b_i * ML4_ANTIGONE_L > ML4_ANTIGONE_C * (a_i + b_i) {
						st.gate_fired = true; st.probe_fired = true; st.probes_run += 1
						probe_rem = 8; probe_is_appeal = false; probe_cost_acc = 0; probe_cont_acc = 0
						org.total_cost += 1; last_gate_tick = t
					}
				} else if cfg.policy_mode == i8(ML4_Policy_Id.P6_Blind_Periodic) && w3_suspended && (t >= shelved_since + 18) {
					st.appealed = true; st.appeals_cnt += 1; st.probe_fired = true; st.probes_run += 1
					probe_rem = 6; probe_is_appeal = true; probe_cost_acc = 0; probe_cont_acc = 0
					org.total_cost += 1; shelved_since = t
				}
			case .P8_ISONOMIA_TRC_Gated:
				// Evidence-bound: NO blind periodic appeals! Opens docket ONLY on current (T,R,C) distress!
				if !w3_suspended && bad_streak_on >= 4 {
					w3_suspended = true; st.suspensions += 1; bad_streak_on = 0; shelved_since = t; org.total_cost += 1
				} else if w3_suspended && bad_streak_off >= 5 && t >= last_appeal_tick + 10 {
					st.appealed = true; st.appeals_cnt += 1; st.probe_fired = true; st.probes_run += 1
					probe_rem = 6; probe_is_appeal = true; probe_cost_acc = 0; probe_cont_acc = 0
					bad_streak_off = 0; org.total_cost += 1; last_appeal_tick = t
				}
			case .P9_Hybrid_TRC_Plus_Bell:
				// Survives Silenced_Court via (T,R,C), opens appeal slightly faster when dedup bells corroborate!
				thresh_off: u32 = 3 if st.bells_dedup >= 2 else 5
				if !w3_suspended && (bad_streak_on >= 4 || (bad_streak_on >= 2 && st.bells_dedup >= 3)) {
					w3_suspended = true; st.suspensions += 1; bad_streak_on = 0; shelved_since = t; org.total_cost += 1
				} else if w3_suspended && bad_streak_off >= thresh_off && t >= last_appeal_tick + 10 {
					st.appealed = true; st.appeals_cnt += 1; st.probe_fired = true; st.probes_run += 1
					probe_rem = 6; probe_is_appeal = true; probe_cost_acc = 0; probe_cont_acc = 0
					bad_streak_off = 0; org.total_cost += 1; last_appeal_tick = t
				}
			case .P0_Passive_Cassandra, .P1_Always_Suspend_W3, .P7_Oracle_Upper_Bound:
			}
		}

		fl := (u16(1) if obs_ml.is_exit_open else 0) | (u16(2) if obs_ml.has_silk_mark > 0 else 0) |
		      (u16(4) if obs_ml.has_piton else 0) | (u16(8) if cont else 0)
		dig = ml4_mix64(dig, u64(t) | (u64(act) << 32) | (u64(obs_ml.obs_tag) << 40))
		dig = ml4_mix64(dig, u64(u16(dt)) | (u64(cd) << 16) | (u64(fl) << 32))

		mq := ml4_mother_as_words(&org.mother)
		if !ml4_mother_words_eq(&mq, &m_anchor) { all_m_ok = false }
		last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
		st.ticks = t + 1
		if ex { st.exited = 1; break }
	}
	w.actor_active[0] = false
	st.total_cost = u32(org.total_cost & 0xFFFF_FFFF)
	st.etho_digest = dig
	h := u64(0xA004_F1A1_0000_0001)
	h = ml4_mix64(h, u64(org.t_child.capsule.bias_packed))
	h = ml4_mix64(h, u64(org.t_spine.last_obs_key) | (u64(org.t_spine.mem_used) << 32))
	st.final_state_h = h
	st.mother_ok = all_m_ok && ubp.uni_verify_mother(&org)
	return st
}

ML4_Range_Fn :: proc(out: []ML4_Episode_Rec_64, lo, hi: int, ctx: rawptr)

ML4_Worker_Arg :: struct {
	out : []ML4_Episode_Rec_64,
	lo  : int,
	hi  : int,
	ctx : rawptr,
	fn  : ML4_Range_Fn,
}

@(private)
ml4_worker_proc :: proc(t: ^thread.Thread) {
	a := (^ML4_Worker_Arg)(t.data)
	a.fn(a.out, a.lo, a.hi, a.ctx)
}

ml4_run_parallel :: proc(out: []ML4_Episode_Rec_64, n_threads: int, ctx: rawptr, fn: ML4_Range_Fn) {
	total := len(out)
	if total <= 0 { return }
	nt := n_threads
	if nt < 1 { nt = 1 }
	if nt > 64 { nt = 64 }
	if nt > total { nt = total }
	if nt == 1 { fn(out, 0, total, ctx); return }
	args: [64]ML4_Worker_Arg
	threads: [64]^thread.Thread
	base := total / nt; rem := total % nt; cur := 0
	for i in 0 ..< nt {
		ch := base + (1 if i < rem else 0)
		args[i] = ML4_Worker_Arg{out = out, lo = cur, hi = cur + ch, ctx = ctx, fn = fn}
		cur += ch
		threads[i] = thread.create(ml4_worker_proc)
		threads[i].data = &args[i]
		thread.start(threads[i])
	}
	for i in 0 ..< nt { thread.join(threads[i]); thread.destroy(threads[i]) }
}
