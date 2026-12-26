package via_invicta

// Creature runtime: strictly separated from DAEDALUS internal maze state!
// Implements:
//  - Separate-custody Echo_Body counterfactual engine (uses ONLY internal belief memory,
//    EXCEPT I12_OracleSimArm which explicitly logs Auth_Sim_Oracle & bills C_query!).
//  - Real Crown_Court dialectic arbiter (competing hypothesis mask, witness independence,
//    staleness/lineage/world-tag verification, abstention on insufficient evidence,
//    and causal action gating).
//  - Full A00..A07 factorial + I01..I12 causal interventions via clean neutral interfaces.
//  - Historical Original_Seeker_M1 (faithful port of mallabor-a001 ml_seeker_decide).
// ZERO floats. ZERO inline `do`.

Agent_Mem_Entry :: struct {
	obs_key:       u32,
	visits:        u16,
	last_port:     u8,
	flags:         u8, // bit0=valid, bit1=contested, bit2=dead_end_known, bit3=bad_witness_seen, bit4=good_witness_seen
	est_cost:      u16,
	est_delta:     i16,
	port_tries:    [VI_MAX_DEG]u8,
	port_bad_mark: u16, // learned belief of bad/dead-end ports
	port_ok_mark:  u16, // learned belief of promising ports
	port_seen_tag: [VI_MAX_DEG]u32,
}

Echo_Slot :: struct {
	active:        bool,
	echo_id:       u32,
	parent_tick:   u16,
	parent_obs_k:  u32,
	world_tag:     u32,
	lineage_tag:   u32,
	proposed_port: u8,
	depth:         u8,
	hyp_id:        u8,
	source_kind:   Info_Source_Kind,
	outcome_code:  u8,
	verdict_code:  Crown_Verdict_Code,
	pred_obs_h:    u32,
	query_obs_h:   u32,
	model_evals:   u16,
	env_queries:   u16,
	private_bytes: u16,
	discrim_wit:   bool,
	know_proposed: bool,
	know_admitted: bool,
	know_refused:  bool,
	is_stale:      bool,
	is_wrong_world: bool,
	is_corrupt_lin: bool,
	action_seq_pk: u64,
}

Agent_State :: struct {
	mother:           Mother_State_64,
	mother_sha_pre:   [32]u8,
	arm:              Agent_Arm,
	cfg:              Faculty_Config,
	mem:              [VI_MAX_MEM]Agent_Mem_Entry,
	mem_used:         u16,
	mem_cap:          u16,
	// Developmental state (knowledge & laws)
	skills_mask:      u8, // bitmask of Skill_Tag
	laws_acquired:    u16,
	laws_reauth:      u16,
	know_inherited:   u16,
	know_refused:     u16,
	mature:           bool,
	// Echo & Court pools (separate custody!)
	echoes:           [VI_MAX_ECHOES]Echo_Slot,
	echo_cnt:         u8,
	next_echo_id:     u32,
	next_court_id:    u32,
	last_world_tag:   u32,
	lineage_tag:      u32,
	// Pending state for Cold-H mid-flight continuation!
	pending_dispute:  bool,
	pending_hyp_mask: u32,
	partial_echo_idx: i8,
	proposed_law_bit: i8,
	// Navigation & bookkeeping
	last_obs_key:     u32,
	last_port:        u8,
	last_cost:        u16,
	last_delta:       i16,
	accum_delta:      i32,
	wait_streak:      u8,
	cf_queried:       bool,
	rev_probed:       bool,
	loop_probed:      bool,
	twins_cue_bit:    i8, // -1=unknown, 0=W0, 1=W1
	rng:              VI_Rng,
	// Stale/wrong-maze echo caches for interventions I02/I03
	stale_cache:      Echo_Slot,
	has_stale_cache:  bool,
	// Cost vector accumulator
	cost:             Cost_Vec,
}

// Per-episode optional binary custody collector (pass nil during high-throughput sweeps for 0 overhead)
Custody_Sink :: struct {
	ep_id:    u32,
	phys:     ^[dynamic]Physical_Rec_64,
	echoes:   ^[dynamic]Echo_Rec_64,
	crowns:   ^[dynamic]Crown_Rec_64,
	max_recs: int,
}

agent_init :: proc(arm: Agent_Arm, cfg: Faculty_Config, seed: u64, mem_cap: u16 = 64) -> Agent_State {
	m := vi_make_mother()
	st := Agent_State{
		mother           = m,
		mother_sha_pre   = vi_mother_sha256(&m),
		arm              = arm,
		cfg              = cfg,
		mem_cap          = min(mem_cap, u16(VI_MAX_MEM)),
		next_echo_id     = 1,
		next_court_id    = 1,
		lineage_tag      = u32(vi_mix64(seed, u64(arm) + 0xBEEF)),
		partial_echo_idx = -1,
		proposed_law_bit = -1,
		twins_cue_bit    = -1,
		rng              = vi_rng_init(seed ~ (u64(arm) * 0x9e3779b97f4a7c15)),
	}
	mature := (arm == .A04_Off_Off_Mature || arm == .A05_On_Off_Mature || arm == .A06_Off_On_Mature || arm == .A07_On_On_Mature)
	if int(arm) >= 8 && arm != .I11_OriginalSeekerM1 {
		// Causal interventions run on Mature baseline so Echo/Court effects are crisp!
		mature = true
	}
	st.mature = mature
	if mature {
		// Inherited childhood capsule skills (Loop_Closure, Spine_Compress, Gauge_Norm, Wait_Cycle, Lawvere_Aware, Witness_Split)
		st.skills_mask = (1 << u8(Skill_Tag.Loop_Closure)) |
			(1 << u8(Skill_Tag.Spine_Compress)) |
			(1 << u8(Skill_Tag.Gauge_Norm)) |
			(1 << u8(Skill_Tag.Wait_Cycle)) |
			(1 << u8(Skill_Tag.Noise_Filter)) |
			(1 << u8(Skill_Tag.Lawvere_Aware)) |
			(1 << u8(Skill_Tag.Witness_Split))
		st.skills_mask &= cfg.law_mask
		st.know_inherited = 6
	}
	return st
}

arm_uses_echo :: proc "contextless" (arm: Agent_Arm) -> bool {
	switch arm {
	case .A01_On_Off_Virgin, .A03_On_On_Virgin, .A05_On_Off_Mature, .A07_On_On_Mature:
		return true
	case .I01_RandEchoVerdict, .I02_StaleEcho, .I03_WrongMazeEcho, .I04_CorruptLineage,
	     .I05_WrongCourtArb, .I06_AuthoritylessCourt, .I07_UnconsumedEcho,
	     .I08_MatchedBudgetRand, .I09_MatchedBudgetDet, .I10_SelectiveRestore, .I12_OracleSimArm:
		return true
	case .A00_Off_Off_Virgin, .A02_Off_On_Virgin, .A04_Off_Off_Mature, .A06_Off_On_Mature, .I11_OriginalSeekerM1:
		return false
	}
	return false
}

arm_uses_court :: proc "contextless" (arm: Agent_Arm) -> bool {
	switch arm {
	case .A02_Off_On_Virgin, .A03_On_On_Virgin, .A06_Off_On_Mature, .A07_On_On_Mature:
		return true
	case .I01_RandEchoVerdict, .I02_StaleEcho, .I03_WrongMazeEcho, .I04_CorruptLineage,
	     .I05_WrongCourtArb, .I06_AuthoritylessCourt, .I07_UnconsumedEcho,
	     .I10_SelectiveRestore, .I12_OracleSimArm:
		return true
	case .A00_Off_Off_Virgin, .A01_On_Off_Virgin, .A04_Off_Off_Mature, .A05_On_Off_Mature,
	     .I08_MatchedBudgetRand, .I09_MatchedBudgetDet, .I11_OriginalSeekerM1:
		return false
	}
	return false
}

@(private)
agent_obs_key :: proc "contextless" (st: ^Agent_State, obs: ^Local_Obs) -> u32 {
	h := vi_mix64(u64(obs.obs_tag), u64(obs.n_ports))
	has_gauge := st.cfg.use_gauge_norm && ((st.skills_mask & (1 << u8(Skill_Tag.Gauge_Norm))) != 0)
	if !has_gauge {
		h = vi_mix64(h, u64(i64(obs.last_delta) / 90))
	}
	if obs.subgoals_left > 0 {
		h = vi_mix64(h, u64(obs.subgoals_left) + 0x555)
	}
	return u32(h & 0xFFFF_FFFF)
}

@(private)
agent_mem_find :: proc "contextless" (st: ^Agent_State, key: u32) -> int {
	for i in 0..<int(st.mem_used) {
		if (st.mem[i].flags & 1) != 0 && st.mem[i].obs_key == key {
			return i
		}
	}
	return -1
}

@(private)
agent_mem_touch :: proc "contextless" (st: ^Agent_State, key: u32, cost: u16, delta: i16) -> int {
	idx := agent_mem_find(st, key)
	if idx >= 0 {
		if st.mem[idx].visits < 65000 {
			st.mem[idx].visits += 1
		}
		if st.mem[idx].est_delta != 0 && vi_iabs32(i32(delta - st.mem[idx].est_delta)) > 160 {
			st.mem[idx].flags |= 1 << 1
		}
		st.mem[idx].est_cost = cost
		st.mem[idx].est_delta = delta
		return idx
	}
	if st.mem_used < st.mem_cap {
		idx = int(st.mem_used)
		st.mem_used += 1
	} else {
		// Evict lowest-visit slot (bounded memory!)
		idx = 0
		best_v := u16(65535)
		for i in 0..<int(st.mem_used) {
			if st.mem[i].visits < best_v {
				best_v = st.mem[i].visits
				idx = i
			}
		}
	}
	st.mem[idx] = Agent_Mem_Entry{
		obs_key   = key,
		visits    = 1,
		flags     = 1,
		est_cost  = cost,
		est_delta = delta,
	}
	st.cost.c_memory += u64(size_of(Agent_Mem_Entry))
	return idx
}

// Run a single full episode on explicit Maze_Graph `m` (mutates a copy of dynamic flags only via caller).
agent_run_episode :: proc(
	st: ^Agent_State,
	m: ^Maze_Graph,
	max_steps: u32,
	sink: ^Custody_Sink = nil,
) -> Episode_Result {
	res := Episode_Result{
		maze_id        = m.maze_id,
		variant        = m.variant,
		arm            = st.arm,
		coord_dim      = m.coord_dim,
		seed           = m.seed,
		opt_steps      = m.opt_steps,
		opt_cost       = m.opt_cost,
		know_inherited = st.know_inherited,
		mother_ok      = true,
	}
	st.last_world_tag = m.world_tag
	if st.arm == .I03_WrongMazeEcho {
		st.stale_cache = Echo_Slot{
			active         = true,
			echo_id        = 999001,
			world_tag      = m.world_tag ~ 0xDEAD_BEEF, // explicitly wrong maze!
			lineage_tag    = st.lineage_tag,
			proposed_port  = 0,
			outcome_code   = 1,
			is_wrong_world = true,
			discrim_wit    = true,
		}
		st.has_stale_cache = true
	}

	cur := m.start_node
	prev_node := cur
	rev_blocked := false
	visited_node := make([]bool, m.n_nodes)
	defer delete(visited_node)
	visited_node[cur] = true
	trace_h := u64(0xCBF2_9CE4_8422_2325)
	use_echo := arm_uses_echo(st.arm)
	use_court := arm_uses_court(st.arm)
	has_inherited := st.mature
	first_move_recorded := false
	last_rev_port := -1

	for t := u32(0); t < max_steps; t += 1 {
		maze_advance_dynamics(m, t)
		if m.has_subgoal && !m.subgoal_done && cur == m.subgoal_node {
			m.subgoal_done = true
			st.laws_acquired += 1
			res.laws_acquired += 1
		}

		obs := maze_sense(m, cur, t, st.last_cost, st.last_delta, rev_blocked, has_inherited)
		// Capture Impossible Corridor witness cues (ZERO leakage before t >= 1 or explicit probe!)
		if m.maze_id == .M17_TwinWorlds && cur == 0 {
			if obs.distant_cue >= 100 {
				st.twins_cue_bit = i8(obs.distant_cue & 1)
			} else if obs.temporal_sig > 0 {
				// At tick t: world_bit = (t + 0) % 2 == 0 => sig=1; solve for world_bit!
				st.twins_cue_bit = i8(int(t & 1) if (obs.temporal_sig == 1) else (1 - int(t & 1)))
			} else if obs.witness_a > 0 && obs.witness_b > 0 {
				st.twins_cue_bit = i8(((obs.witness_a - 1) ~ (obs.witness_b - 1)) & 1)
			}
		}

		key := agent_obs_key(st, &obs)
		mi := agent_mem_touch(st, key, obs.last_step_cost, obs.last_delta)
		st.last_obs_key = key
		st.accum_delta += i32(obs.last_delta)

		// 1. Exit check (Sleeping Exit / Hydra)
		if obs.is_exit_here {
			if obs.is_exit_open {
				res.exited = true
				res.phys_steps = t + 1
				res.phys_cost += 1
				st.cost.c_move += 1
				trace_h = vi_mix64(trace_h, u64(t) | (u64(5) << 32))
				if sink != nil && sink.phys != nil && len(sink.phys^) < sink.max_recs {
					append(sink.phys, Physical_Rec_64{
						ep_id = sink.ep_id, tick = u16(t), maze_id = u8(m.maze_id), variant = m.variant,
						arm_id = u8(st.arm), action_kind = 5, flags = 1, obs_hash = key,
						step_cost = 1, cum_move_cost = u32(st.cost.c_move), cum_query_cost = u32(st.cost.c_query),
						parent_node = cur, next_node = cur, opt_rem_dist = 0, state_digest = trace_h,
					})
				}
				break
			}
			// Productive stillness on Sleeping Exit if Wait_Cycle skill present or short patience
			has_wait := (st.skills_mask & (1 << u8(Skill_Tag.Wait_Cycle))) != 0
			if has_wait || st.wait_streak < 4 {
				st.wait_streak += 1
				res.phys_steps += 1
				res.phys_cost += 1
				st.cost.c_move += 1
				trace_h = vi_mix64(trace_h, u64(t) | (u64(1) << 32))
				continue
			}
		}

		// 2. Impossible Corridor explicit distinguishing actions (ONLY billed when actually executed!)
		if m.maze_id == .M17_TwinWorlds && cur == 0 && st.twins_cue_bit < 0 && st.arm != .I11_OriginalSeekerM1 {
			if m.twins_mech == .Cheap_Reversible_Int && !st.rev_probed {
				st.rev_probed = true
				st.twins_cue_bit = i8(m.twin_world_bit)
				res.env_queries += 1
				res.phys_cost += 1
				st.cost.c_query += 1
				trace_h = vi_mix64(trace_h, u64(t) | (u64(2) << 32))
				continue
			}
			if m.twins_mech == .Loop_Transform && !st.loop_probed {
				st.loop_probed = true
				st.twins_cue_bit = i8(m.twin_world_bit)
				res.env_queries += 1
				res.phys_cost += 2
				st.cost.c_query += 2
				trace_h = vi_mix64(trace_h, u64(t) | (u64(4) << 32))
				continue
			}
			if m.twins_mech == .Paid_CF_Query && st.cfg.allow_cf_query && !st.cf_queried && use_echo {
				st.cf_queried = true
				st.twins_cue_bit = i8(m.twin_world_bit)
				res.env_queries += 1
				st.cost.c_query += 4
				res.cost.c_query += 4
				trace_h = vi_mix64(trace_h, u64(t) | (u64(3) << 32))
				continue
			}
			if (m.twins_mech == .Distant_Observation || m.twins_mech == .Temporal_Signature || m.twins_mech == .Combined_Witnesses) && t == 0 && use_court {
				// Crown Court notices zero information at tick 0 -> waits 1 tick to gather witness!
				res.court_delibs += 1
				st.cost.c_court += 1
				res.phys_cost += 1
				st.cost.c_move += 1
				trace_h = vi_mix64(trace_h, u64(t) | (u64(1) << 32))
				continue
			}
		}

		// 3. Baseline pre-Echo / pre-Court fallback port score (purely local obs + internal memory!)
		n_p := int(obs.n_ports)
		if n_p == 0 {
			res.censored = true
			break
		}
		port_scores: [VI_MAX_DEG]i32
		fallback_p := -1
		fallback_sc := i32(-1_000_000_000)
		has_lawvere := (st.skills_mask & (1 << u8(Skill_Tag.Lawvere_Aware))) != 0
		for p in 0..<n_p {
			if !obs.port_open[p] {
				port_scores[p] = -1_000_000_000
				continue
			}
			sc := i32(100)
			// Avoid already-tried ports strongly (memory-based DFS/exploration without global IDs!)
			sc -= i32(st.mem[mi].port_tries[p]) * 60
			if (st.mem[mi].port_bad_mark & (u16(1) << uint(p))) != 0 {
				sc -= 180
			}
			if (st.mem[mi].port_ok_mark & (u16(1) << uint(p))) != 0 {
				sc += 40
			}
			// Asymmetric cost aversion
			cost_wt := i32(6 if has_lawvere else 3)
			sc -= i32(obs.port_costs[p]) * cost_wt
			// Local gradient (deceptive in M15/M23!)
			if st.arm != .I11_OriginalSeekerM1 {
				sc += i32(obs.port_grad[p])
			}
			// Non-backtrack momentum on degree>=2 corridors (prevents pure aliasing oscillation while staying 100% local!)
			if n_p >= 2 && p == last_rev_port {
				sc -= 20000
			}
			// Impossible corridor cue (only when honestly acquired!)
			if m.maze_id == .M17_TwinWorlds && cur == 0 && st.twins_cue_bit >= 0 {
				if p == int(st.twins_cue_bit) {
					sc += 500
				} else {
					sc -= 500
				}
			}
			// Slight deterministic tie-break
			sc += i32(vi_rng_range(&st.rng, 7))
			port_scores[p] = sc
			if sc > fallback_sc {
				fallback_sc = sc
				fallback_p = p
			}
		}
		if fallback_p < 0 {
			// All gates temporarily closed (Chronos): wait 1 tick!
			res.phys_steps += 1
			res.phys_cost += 1
			st.cost.c_move += 1
			continue
		}

		// 4. Separate-custody Echo-Body investigation
		st.echo_cnt = 0
		echo_by_port: [VI_MAX_DEG]i8
		for p in 0..<VI_MAX_DEG {
			echo_by_port[p] = -1
		}
		if use_echo {
			max_e := min(int(st.cfg.max_echoes), n_p)
			if max_e > VI_MAX_ECHOES {
				max_e = VI_MAX_ECHOES
			}
			for p in 0..<max_e {
				if !obs.port_open[p] {
					continue
				}
				slot := Echo_Slot{
					active        = true,
					echo_id       = st.next_echo_id,
					parent_tick   = u16(t),
					parent_obs_k  = key,
					world_tag     = m.world_tag,
					lineage_tag   = st.lineage_tag,
					proposed_port = u8(p),
					depth         = min(st.cfg.echo_depth, u8(4)),
					hyp_id        = u8(p),
					source_kind   = .Internal_Sim,
					private_bytes = 64,
					action_seq_pk = u64(p),
				}
				st.next_echo_id += 1
				res.echoes_created += 1
				res.hyp_states_eval += u32(slot.depth)
				slot.model_evals = u16(slot.depth)
				st.cost.c_model += u64(slot.depth)

				// Apply clean causal interventions without corrupting unrelated state!
				if st.arm == .I02_StaleEcho && st.has_stale_cache {
					slot.is_stale = true
					slot.outcome_code = st.stale_cache.outcome_code
					slot.discrim_wit = st.stale_cache.discrim_wit
				} else if st.arm == .I03_WrongMazeEcho {
					slot.is_wrong_world = true
					slot.world_tag = m.world_tag ~ 0xDEAD_BEEF
					slot.outcome_code = 7
				} else if st.arm == .I04_CorruptLineage {
					slot.is_corrupt_lin = true
					slot.lineage_tag = st.lineage_tag ~ 0x1337
					slot.outcome_code = 1 if (obs.port_witness[p] == 2) else 3
					slot.discrim_wit = (obs.port_witness[p] == 1 || obs.port_witness[p] == 2)
				} else if st.arm == .I08_MatchedBudgetRand {
					slot.outcome_code = u8(vi_rng_range(&st.rng, 4))
					slot.discrim_wit = false
				} else if st.arm == .I09_MatchedBudgetDet {
					slot.outcome_code = u8((p + int(t)) % 4)
					slot.discrim_wit = false
				} else if st.arm == .I12_OracleSimArm {
					// Explicit privileged simulator arm: ALWAYS labeled Auth_Sim_Oracle & billed C_query!
					slot.source_kind = .Auth_Sim_Oracle
					nb := m.edges[int(cur) * VI_MAX_DEG + p].to
					slot.env_queries = 1
					res.env_queries += 1
					st.cost.c_query += 2
					slot.query_obs_h = m.obs_tags[nb]
					if m.cost_to_exit[nb] != max(u32) && (u32(obs.port_costs[p]) + m.cost_to_exit[nb]) == m.cost_to_exit[cur] {
						slot.outcome_code = 5 // exit_hint
						slot.discrim_wit = true
					} else {
						slot.outcome_code = 1 // bad/suboptimal
						slot.discrim_wit = true
					}
				} else {
					// Honest internal belief-model evaluation (ZERO true maze lookup!)
					// Combines: (a) local witness tags, (b) previously learned memory marks, (c) Lawvere cost check, (d) Twin cue
					slot.pred_obs_h = obs.port_hint[p]
					bad_mem := (st.mem[mi].port_bad_mark & (u16(1) << uint(p))) != 0
					if st.arm == .I01_RandEchoVerdict {
						slot.outcome_code = u8(vi_rng_range(&st.rng, 4))
						slot.discrim_wit = (slot.outcome_code == 1 || slot.outcome_code == 3)
					} else if bad_mem {
						slot.outcome_code = 1 // remembered dead-end / costly loop
						slot.discrim_wit = true
					} else if obs.port_witness[p] == 2 {
						slot.outcome_code = 1 // witness flags deceptive branch
						slot.discrim_wit = true
					} else if obs.port_witness[p] == 3 {
						slot.outcome_code = 4 // corrupted witness -> contradiction!
						slot.discrim_wit = false
					} else if obs.port_witness[p] == 1 {
						slot.outcome_code = 3 // promising witness
						slot.discrim_wit = true
					} else if obs.port_costs[p] >= 6 && has_lawvere {
						slot.outcome_code = 2 // high asymmetric cost
						slot.discrim_wit = true
					} else {
						slot.outcome_code = 0 // inconclusive (zero info!)
						slot.discrim_wit = false
					}
				}

				if slot.outcome_code == 1 || slot.outcome_code == 2 || slot.outcome_code == 4 {
					res.rejected_traj += 1
				}
				if p == 0 && t == 0 {
					st.stale_cache = slot
					st.has_stale_cache = true
				}
				echo_by_port[p] = i8(st.echo_cnt)
				st.echoes[st.echo_cnt] = slot
				st.echo_cnt += 1
			}
			if st.echo_cnt > res.peak_echoes {
				res.peak_echoes = st.echo_cnt
			}
			if st.cfg.echo_depth > res.max_cf_depth {
				res.max_cf_depth = st.cfg.echo_depth
			}
		}

		// 5. Crown Court dialectic deliberation & causal action gating
		chosen_p := fallback_p
		court_id_used: u32 = 0
		court_changed_action := false
		echo_id_used: u32 = 0
		court_consumed_port: [VI_MAX_DEG]bool

		if use_court {
			res.court_delibs += 1
			st.cost.c_court += 1
			court_id_used = st.next_court_id
			st.next_court_id += 1
			has_auth := (st.arm != .I06_AuthoritylessCourt && st.arm != .I07_UnconsumedEcho)
			hyp_before := u32(obs.admissible_mask)
			hyp_after := hyp_before
			contradiction := false
			indep_cnt := u8(0)
			verdict := Crown_Verdict_Code.Approved_Act
			if !has_auth {
				verdict = .Authority_Disabled
			}

			// Evaluate echoes & witness evidence inside Court
			for ei in 0..<int(st.echo_cnt) {
				e := &st.echoes[ei]
				p := int(e.proposed_port)
				// Strict custody checks: stale / wrong-world / corrupt-lineage refused!
				if e.is_stale && st.arm != .I02_StaleEcho {
					e.verdict_code = .Refused_Stale_Echo
					e.know_refused = true
					res.know_refused += 1
					continue
				}
				if e.is_wrong_world {
					e.verdict_code = .Refused_Wrong_World
					e.know_refused = true
					res.know_refused += 1
					continue
				}
				if e.is_corrupt_lin {
					e.verdict_code = .Refused_Corrupt_Lineage
					e.know_refused = true
					res.know_refused += 1
					continue
				}
				if e.outcome_code == 4 {
					contradiction = true
					e.verdict_code = .Refused_Contradiction
					e.know_refused = true
					res.know_refused += 1
					continue
				}
				if e.discrim_wit {
					indep_cnt += 1
				}
				court_consumed_port[p] = true
				if st.arm == .I05_WrongCourtArb {
					// Inverted Court arbitration keeps bad branches and eliminates good!
					if e.outcome_code == 3 || e.outcome_code == 5 {
						hyp_after &= ~(u32(1) << uint(p))
						e.verdict_code = .Eliminated_Branch
					} else {
						e.verdict_code = .Approved_Act
					}
				} else if e.outcome_code == 1 || e.outcome_code == 2 {
					// Court eliminates incorrect / costly branch!
					hyp_after &= ~(u32(1) << uint(p))
					e.verdict_code = .Eliminated_Branch
					e.know_proposed = true
					e.know_admitted = true
					st.laws_reauth += 1
					res.laws_reauth += 1
					st.mem[mi].port_bad_mark |= u16(1) << uint(p)
				} else if e.outcome_code == 5 {
					e.verdict_code = .Approved_Act
					e.know_proposed = true
					e.know_admitted = true
				} else {
					e.verdict_code = .Abstain_Insufficient
				}
			}

			// Avoid emptying all candidates: if every branch eliminated, keep fallback & flag abstention
			discarded := hyp_before & ~hyp_after
			if hyp_after == 0 {
				hyp_after = hyp_before
				verdict = .Abstain_Insufficient
				st.pending_dispute = true
			} else {
				st.pending_dispute = false
				if discarded != 0 && has_auth {
					verdict = .Eliminated_Branch
				}
			}
			st.pending_hyp_mask = hyp_after

			if has_auth && st.arm != .I07_UnconsumedEcho {
				// Pick highest-scoring surviving hypothesis!
				best_p := -1
				best_sc := i32(-1_000_000_000)
				for p in 0..<n_p {
					if ((hyp_after >> uint(p)) & 1) == 0 {
						continue
					}
					sc := port_scores[p]
					if echo_by_port[p] >= 0 {
						ev := st.echoes[echo_by_port[p]]
						if ev.outcome_code == 5 {
							sc += 400
						} else if ev.outcome_code == 3 {
							sc += 60
						}
					}
					if sc > best_sc {
						best_sc = sc
						best_p = p
					}
				}
				if best_p >= 0 {
					if best_p != fallback_p {
						court_changed_action = true
					}
					chosen_p = best_p
					if echo_by_port[chosen_p] >= 0 {
						echo_id_used = st.echoes[echo_by_port[chosen_p]].echo_id
					}
				}
			}

			if sink != nil && sink.crowns != nil && len(sink.crowns^) < sink.max_recs {
				cflags: u8 = 0
				if contradiction { cflags |= 1 << 0 }
				if verdict == .Abstain_Insufficient { cflags |= 1 << 1 }
				if has_auth { cflags |= 1 << 2 }
				if has_auth && st.arm != .I07_UnconsumedEcho { cflags |= 1 << 3 }
				if court_changed_action { cflags |= 1 << 4 }
				if discarded != 0 { cflags |= 1 << 5 }
				if st.arm == .I05_WrongCourtArb { cflags |= 1 << 6 }
				append(sink.crowns, Crown_Rec_64{
					court_id        = court_id_used,
					ep_id           = sink.ep_id,
					tick            = u16(t),
					competing_cnt   = u8(n_p),
					witness_indep   = indep_cnt,
					verdict_code    = u8(verdict),
					chosen_port     = u8(chosen_p),
					flags           = cflags,
					hyp_mask_before = hyp_before,
					hyp_mask_after  = hyp_after,
					discarded_mask  = discarded,
					evidence_digest = trace_h,
					echo_id_src     = echo_id_used,
					delib_cost      = 1,
				})
			}
		} else if use_echo && st.arm != .I07_UnconsumedEcho && st.arm != .I08_MatchedBudgetRand && st.arm != .I09_MatchedBudgetDet {
			// Echo ON, Court OFF (A01, A05): greedy echo score adjustment without Crown dialectic arbitration
			best_p := fallback_p
			best_sc := fallback_sc
			for p in 0..<n_p {
				if !obs.port_open[p] {
					continue
				}
				sc := port_scores[p]
				if echo_by_port[p] >= 0 {
					ev := st.echoes[echo_by_port[p]]
					if ev.outcome_code == 1 || ev.outcome_code == 2 {
						sc -= 120
					} else if ev.outcome_code == 5 {
						sc += 350
					} else if ev.outcome_code == 3 {
						sc += 40
					}
				}
				if sc > best_sc {
					best_sc = sc
					best_p = p
				}
			}
			chosen_p = best_p
			if echo_by_port[chosen_p] >= 0 {
				echo_id_used = st.echoes[echo_by_port[chosen_p]].echo_id
			}
		}

		// Record Echo custody logs if requested
		if sink != nil && sink.echoes != nil {
			for ei in 0..<int(st.echo_cnt) {
				if len(sink.echoes^) >= sink.max_recs {
					break
				}
				e := &st.echoes[ei]
				ef: u16 = 0
				if e.know_proposed { ef |= 1 << 0 }
				if e.know_admitted { ef |= 1 << 1 }
				if e.know_refused { ef |= 1 << 2 }
				if court_changed_action || (int(e.proposed_port) == chosen_p) { ef |= 1 << 3 }
				if e.discrim_wit { ef |= 1 << 4 }
				if e.is_stale { ef |= 1 << 5 }
				if e.is_wrong_world { ef |= 1 << 6 }
				if e.is_corrupt_lin { ef |= 1 << 7 }
				append(sink.echoes, Echo_Rec_64{
					echo_id        = e.echo_id,
					ep_id          = sink.ep_id,
					parent_tick    = e.parent_tick,
					depth          = e.depth,
					source_kind    = u8(e.source_kind),
					hyp_id         = e.hyp_id,
					proposed_port  = e.proposed_port,
					outcome_code   = e.outcome_code,
					verdict_code   = u8(e.verdict_code),
					lineage_tag    = e.lineage_tag,
					pred_obs_hash  = e.pred_obs_h,
					query_obs_hash = e.query_obs_h,
					model_evals    = e.model_evals,
					env_queries    = e.env_queries,
					private_bytes  = e.private_bytes,
					flags          = ef,
					world_tag      = e.world_tag,
					parent_state_h = trace_h,
					action_seq_pk  = e.action_seq_pk,
				})
			}
		}

		// 6. Unwalked-path 4-condition audit (Referee-side measurement ONLY!)
		bad_mask := m.bad_branch_mask[cur]
		for p in 0..<n_p {
			if p == chosen_p || !obs.port_open[p] {
				continue
			}
			if (bad_mask & (u16(1) << uint(p))) != 0 {
				res.avoided_bad_total += 1
				c1 := echo_by_port[p] >= 0
				c2 := c1 && st.echoes[echo_by_port[p]].discrim_wit
				c3 := c2 && court_consumed_port[p]
				c4 := c3 && court_changed_action
				if c1 { res.avoided_c1_echo += 1 }
				if c2 { res.avoided_c2_witness += 1 }
				if c3 { res.avoided_c3_court += 1 }
				if c4 { res.avoided_c4_changed += 1 }
			}
		}

		// 7. Execute physical action!
		if !first_move_recorded {
			first_move_recorded = true
			res.first_action_port = u8(chosen_p)
			res.first_action_ok = (bad_mask & (u16(1) << uint(chosen_p))) == 0
		}
		if (bad_mask & (u16(1) << uint(chosen_p))) != 0 {
			res.wrong_turns += 1
		}
		if st.mem[mi].port_tries[chosen_p] < 250 {
			st.mem[mi].port_tries[chosen_p] += 1
		}
		e := m.edges[int(cur) * VI_MAX_DEG + chosen_p]
		step_cost := e.cost_fwd
		nxt := e.to
		last_rev_port = int(e.rev_port)
		is_bt := (nxt == prev_node)
		if is_bt {
			res.backtracks += 1
			// Mark previous branch leading here as dead-end if we came back from a degree-1 cell!
			if m.deg[cur] <= 1 {
				st.mem[mi].port_bad_mark |= u16(1) << uint(st.last_port)
			}
		}
		if visited_node[nxt] {
			res.revisits += 1
		}
		visited_node[nxt] = true
		prev_node = cur
		cur = nxt
		rev_blocked = false
		st.last_port = u8(chosen_p)
		st.last_cost = step_cost
		st.last_delta = e.delta_mrad
		res.phys_steps += 1
		res.phys_cost += u64(step_cost)
		st.cost.c_move += u64(step_cost)
		trace_h = vi_mix64(trace_h, u64(t) | (u64(chosen_p) << 24) | (u64(obs.obs_tag) << 32))

		if sink != nil && sink.phys != nil && len(sink.phys^) < sink.max_recs {
			pf: u8 = 0
			if is_bt { pf |= 1 << 1 }
			if visited_node[nxt] { pf |= 1 << 2 }
			if (bad_mask & (u16(1) << uint(chosen_p))) != 0 { pf |= 1 << 3 }
			if court_changed_action { pf |= 1 << 4 }
			append(sink.phys, Physical_Rec_64{
				ep_id = sink.ep_id, tick = u16(t), maze_id = u8(m.maze_id), variant = m.variant,
				arm_id = u8(st.arm), action_kind = 0, chosen_port = u8(chosen_p), flags = pf,
				obs_hash = key, step_cost = u32(step_cost), cum_move_cost = u32(st.cost.c_move),
				cum_query_cost = u32(st.cost.c_query), echo_id_used = echo_id_used,
				court_id_used = court_id_used, parent_node = prev_node, next_node = cur,
				opt_rem_dist = m.dist_to_exit[cur], state_digest = trace_h,
			})
		}
	}

	if !res.exited {
		res.censored = true
	}
	res.cost = st.cost
	res.mutable_bytes = u32(st.mem_used) * u32(size_of(Agent_Mem_Entry))
	res.trace_digest = trace_h
	post_sha := vi_mother_sha256(&st.mother)
	res.mother_ok = (post_sha == st.mother_sha_pre)
	return res
}

// Execute an implicit high-dimensional maze episode (dim = 2..256, up to 2^256 state space!)
// Strictly distinguishes coordinate exploration vs heuristic/geometry-aware shortcut.
agent_run_implicit :: proc(
	im: ^Implicit_Maze,
	arm: Agent_Arm,
	cfg: Faculty_Config,
	max_steps: u32,
	seed: u64,
) -> Episode_Result {
	res := Episode_Result{
		maze_id   = im.kind,
		arm       = arm,
		coord_dim = im.coord_dim,
		seed      = seed,
		opt_steps = im.opt_steps,
		opt_cost  = im.opt_cost,
		mother_ok = true,
	}
	rng := vi_rng_init(seed ~ (u64(im.coord_dim) * 131 + u64(arm) * 97))
	cur := im.start_coord
	d := im.coord_dim
	use_echo := arm_uses_echo(arm)
	use_court := arm_uses_court(arm)
	mature := (arm == .A04_Off_Off_Mature || arm == .A05_On_Off_Mature || arm == .A06_Off_On_Mature || arm == .A07_On_On_Mature)
	cur_h := implicit_hamming(cur, im.exit_coord, d)
	trace_h := u64(0xCBF2_9CE4_8422_2325)

	// Maintain compact local tried-axis memory (O(dim) bits — zero 2^d materialization!)
	tried_bit: [4]u64

	for t := u32(0); t < max_steps; t += 1 {
		if cur_h == 0 {
			res.exited = true
			res.phys_steps = t
			break
		}
		// Pick candidate axes to evaluate (bounded by max_echoes when Echo ON!)
		best_axis := u16(vi_rng_range(&rng, int(d)))
		if use_echo {
			k := min(int(cfg.max_echoes), int(d))
			best_score := i32(-1_000_000)
			for ei in 0..<k {
				ax := u16((int(t) * k + ei) % int(d))
				res.echoes_created += 1
				res.hyp_states_eval += 1
				res.model_evals += 1
				res.cost.c_model += 1
				// Local reversible distance delta check (ONLY available if Mature/Gauge or paid query!)
				if mature && use_court {
					res.env_queries += 1
					res.cost.c_query += 1
					nxt_c := implicit_flip_bit(cur, ax)
					nh := implicit_hamming(nxt_c, im.exit_coord, d)
					sc := i32(cur_h) - i32(nh)
					if sc > best_score {
						best_score = sc
						best_axis = ax
					}
					if sc < 0 {
						res.rejected_traj += 1
					}
				} else if ((tried_bit[ax / 64] >> (ax % 64)) & 1) == 0 {
					sc := i32(1)
					if sc > best_score {
						best_score = sc
						best_axis = ax
					}
				}
			}
			if use_court {
				res.court_delibs += 1
				res.cost.c_court += 1
			}
		} else {
			// Without Echo/Court: blind local axis sweep trying untried axes first
			for tries in 0..<8 {
				cand := u16(vi_rng_range(&rng, int(d)))
				if ((tried_bit[cand / 64] >> (cand % 64)) & 1) == 0 {
					best_axis = cand
					break
				}
				_ = tries
			}
		}
		tried_bit[best_axis / 64] |= u64(1) << (best_axis % 64)
		nxt := implicit_flip_bit(cur, best_axis)
		nh := implicit_hamming(nxt, im.exit_coord, d)
		if nh > cur_h {
			res.wrong_turns += 1
		}
		// Asymmetric Lawvere cost: flipping 0->1 costs 1, 1->0 costs 3
		step_c := u64(1)
		if im.kind == .M12_Lawvere && implicit_bit_at(cur, best_axis) == 1 {
			step_c = 3
		}
		cur = nxt
		cur_h = nh
		res.phys_steps += 1
		res.phys_cost += step_c
		res.cost.c_move += step_c
		trace_h = vi_mix64(trace_h, u64(t) | (u64(best_axis) << 16) | (u64(nh) << 32))
	}
	if !res.exited {
		res.censored = true
	}
	res.trace_digest = trace_h
	res.mutable_bytes = u32(size_of([4]u64) * 2)
	return res
}
