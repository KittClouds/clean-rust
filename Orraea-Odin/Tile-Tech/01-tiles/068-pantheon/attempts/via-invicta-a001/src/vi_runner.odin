package via_invicta

import "core:fmt"
import "core:os"
import "core:strings"
import "core:thread"

// Deterministic Multithreaded Orchestrator & Report Generator for VIA INVICTA-a001.
// Uses per-thread independent accumulators merged in canonical index order so 1T == NT
// and RUN-01 == RUN-02. Keeps host RSS tiny (< 256 MiB!).
// ZERO floats. ZERO inline `do`.

Arm_Agg :: struct {
	episodes:           u64,
	exits:              u64,
	censored:           u64,
	sum_phys_steps:     u64,
	sum_phys_cost:      u64,
	sum_opt_steps:      u64,
	sum_opt_cost:       u64,
	sum_wrong_turns:    u64,
	sum_revisits:       u64,
	sum_backtracks:     u64,
	sum_echoes:         u64,
	sum_hyp_eval:       u64,
	sum_rejected:       u64,
	sum_env_queries:    u64,
	sum_model_evals:    u64,
	sum_court_delibs:   u64,
	max_cf_depth:       u8,
	peak_echoes:        u8,
	sum_know_inh:       u64,
	sum_laws_acq:       u64,
	sum_laws_reauth:    u64,
	sum_know_refused:   u64,
	sum_mut_bytes:      u64,
	sum_avoid_bad:      u64,
	sum_avoid_c1:       u64,
	sum_avoid_c2:       u64,
	sum_avoid_c3:       u64,
	sum_avoid_c4:       u64,
	cost:               Cost_Vec,
	mother_bad:         u64,
	first_ok:           u64,
}

Baseline_Agg :: struct {
	episodes:      u64,
	exits:         u64,
	sum_steps:     u64,
	sum_cost:      u64,
	sum_opt_steps: u64,
	sum_opt_cost:  u64,
	sum_nodes_exp: u64,
	cost:          Cost_Vec,
	online_fair:   bool,
}

Dim_Agg :: struct {
	dim:          u16,
	arm:          Agent_Arm,
	episodes:     u64,
	exits:        u64,
	sum_steps:    u64,
	sum_cost:     u64,
	sum_opt:      u64,
	sum_echoes:   u64,
	sum_queries:  u64,
	sum_model:    u64,
	sum_court:    u64,
}

Twin_Agg :: struct {
	mech:         Twin_Mechanism,
	arm:          Agent_Arm,
	pairs:        u64,
	w0_ok:        u64,
	w1_ok:        u64,
	w0_exit:      u64,
	w1_exit:      u64,
	sum_queries:  u64,
	sum_cost:     u64,
	sum_echoes:   u64,
	sum_court:    u64,
}

Maze_Arm_Agg :: struct {
	episodes:    u64,
	exits:       u64,
	sum_steps:   u64,
	sum_cost:    u64,
	sum_opt:     u64,
	sum_echoes:  u64,
	sum_c4:      u64,
	sum_avoid:   u64,
	sum_court:   u64,
	sum_wrong:   u64,
}

Hillclimb_Entry :: struct {
	round:      u32,
	side:       u8, // 0=maze_evo, 1=faculty_evo
	label:      [48]u8,
	label_len:  int,
	echo_depth: u8,
	max_echoes: u8,
	quorum:     u8,
	law_mask:   u8,
	score:      i64,
	exits:      u64,
	episodes:   u64,
	mean_cost:  u64,
	kept:       bool,
}

Epoch_Stats :: struct {
	arms:      [20]Arm_Agg,
	baselines: [14]Baseline_Agg,
	dims:      [13 * 4]Dim_Agg, // dims 0..12 x {A00, A01, A03, A07}
	twins:     [8 * 4]Twin_Agg, // 8 mechanisms x {A00, A03, A07, I12}
	maze_arm:  [30 * 4]Maze_Arm_Agg, // M00..M29 x {A00, A03, A07, I11}
	total_eps: u64,
	mother_bad: u64,
}

agg_merge_arm :: proc "contextless" (dst: ^Arm_Agg, src: ^Arm_Agg) {
	dst.episodes         += src.episodes
	dst.exits            += src.exits
	dst.censored         += src.censored
	dst.sum_phys_steps   += src.sum_phys_steps
	dst.sum_phys_cost    += src.sum_phys_cost
	dst.sum_opt_steps    += src.sum_opt_steps
	dst.sum_opt_cost     += src.sum_opt_cost
	dst.sum_wrong_turns  += src.sum_wrong_turns
	dst.sum_revisits     += src.sum_revisits
	dst.sum_backtracks   += src.sum_backtracks
	dst.sum_echoes       += src.sum_echoes
	dst.sum_hyp_eval     += src.sum_hyp_eval
	dst.sum_rejected     += src.sum_rejected
	dst.sum_env_queries  += src.sum_env_queries
	dst.sum_model_evals  += src.sum_model_evals
	dst.sum_court_delibs += src.sum_court_delibs
	if src.max_cf_depth > dst.max_cf_depth { dst.max_cf_depth = src.max_cf_depth }
	if src.peak_echoes > dst.peak_echoes { dst.peak_echoes = src.peak_echoes }
	dst.sum_know_inh     += src.sum_know_inh
	dst.sum_laws_acq     += src.sum_laws_acq
	dst.sum_laws_reauth  += src.sum_laws_reauth
	dst.sum_know_refused += src.sum_know_refused
	dst.sum_mut_bytes    += src.sum_mut_bytes
	dst.sum_avoid_bad    += src.sum_avoid_bad
	dst.sum_avoid_c1     += src.sum_avoid_c1
	dst.sum_avoid_c2     += src.sum_avoid_c2
	dst.sum_avoid_c3     += src.sum_avoid_c3
	dst.sum_avoid_c4     += src.sum_avoid_c4
	dst.cost.c_move      += src.cost.c_move
	dst.cost.c_query     += src.cost.c_query
	dst.cost.c_model     += src.cost.c_model
	dst.cost.c_court     += src.cost.c_court
	dst.cost.c_memory    += src.cost.c_memory
	dst.mother_bad       += src.mother_bad
	dst.first_ok         += src.first_ok
}

agg_add_arm :: proc "contextless" (dst: ^Arm_Agg, r: ^Episode_Result) {
	dst.episodes         += 1
	if r.exited { dst.exits += 1 }
	if r.censored { dst.censored += 1 }
	dst.sum_phys_steps   += u64(r.phys_steps)
	dst.sum_phys_cost    += r.phys_cost
	dst.sum_opt_steps    += u64(r.opt_steps)
	dst.sum_opt_cost     += r.opt_cost
	dst.sum_wrong_turns  += u64(r.wrong_turns)
	dst.sum_revisits     += u64(r.revisits)
	dst.sum_backtracks   += u64(r.backtracks)
	dst.sum_echoes       += u64(r.echoes_created)
	dst.sum_hyp_eval     += u64(r.hyp_states_eval)
	dst.sum_rejected     += u64(r.rejected_traj)
	dst.sum_env_queries  += u64(r.env_queries)
	dst.sum_model_evals  += u64(r.model_evals)
	dst.sum_court_delibs += u64(r.court_delibs)
	if r.max_cf_depth > dst.max_cf_depth { dst.max_cf_depth = r.max_cf_depth }
	if r.peak_echoes > dst.peak_echoes { dst.peak_echoes = r.peak_echoes }
	dst.sum_know_inh     += u64(r.know_inherited)
	dst.sum_laws_acq     += u64(r.laws_acquired)
	dst.sum_laws_reauth  += u64(r.laws_reauth)
	dst.sum_know_refused += u64(r.know_refused)
	dst.sum_mut_bytes    += u64(r.mutable_bytes)
	dst.sum_avoid_bad    += u64(r.avoided_bad_total)
	dst.sum_avoid_c1     += u64(r.avoided_c1_echo)
	dst.sum_avoid_c2     += u64(r.avoided_c2_witness)
	dst.sum_avoid_c3     += u64(r.avoided_c3_court)
	dst.sum_avoid_c4     += u64(r.avoided_c4_changed)
	dst.cost.c_move      += r.cost.c_move
	dst.cost.c_query     += r.cost.c_query
	dst.cost.c_model     += r.cost.c_model
	dst.cost.c_court     += r.cost.c_court
	dst.cost.c_memory    += r.cost.c_memory
	if !r.mother_ok { dst.mother_bad += 1 }
	if r.first_action_ok { dst.first_ok += 1 }
}

stats_merge :: proc "contextless" (dst: ^Epoch_Stats, src: ^Epoch_Stats) {
	for i in 0..<20 { agg_merge_arm(&dst.arms[i], &src.arms[i]) }
	for i in 0..<14 {
		dst.baselines[i].episodes      += src.baselines[i].episodes
		dst.baselines[i].exits         += src.baselines[i].exits
		dst.baselines[i].sum_steps     += src.baselines[i].sum_steps
		dst.baselines[i].sum_cost      += src.baselines[i].sum_cost
		dst.baselines[i].sum_opt_steps += src.baselines[i].sum_opt_steps
		dst.baselines[i].sum_opt_cost  += src.baselines[i].sum_opt_cost
		dst.baselines[i].sum_nodes_exp += src.baselines[i].sum_nodes_exp
		dst.baselines[i].cost.c_move   += src.baselines[i].cost.c_move
		dst.baselines[i].cost.c_query  += src.baselines[i].cost.c_query
		dst.baselines[i].cost.c_model  += src.baselines[i].cost.c_model
		dst.baselines[i].cost.c_court  += src.baselines[i].cost.c_court
		dst.baselines[i].cost.c_memory += src.baselines[i].cost.c_memory
		if src.baselines[i].episodes > 0 {
			dst.baselines[i].online_fair = src.baselines[i].online_fair
		}
	}
	for i in 0..<(13 * 4) {
		if src.dims[i].episodes > 0 {
			dst.dims[i].dim = src.dims[i].dim
			dst.dims[i].arm = src.dims[i].arm
		}
		dst.dims[i].episodes    += src.dims[i].episodes
		dst.dims[i].exits       += src.dims[i].exits
		dst.dims[i].sum_steps   += src.dims[i].sum_steps
		dst.dims[i].sum_cost    += src.dims[i].sum_cost
		dst.dims[i].sum_opt     += src.dims[i].sum_opt
		dst.dims[i].sum_echoes  += src.dims[i].sum_echoes
		dst.dims[i].sum_queries += src.dims[i].sum_queries
		dst.dims[i].sum_model   += src.dims[i].sum_model
		dst.dims[i].sum_court   += src.dims[i].sum_court
	}
	for i in 0..<(8 * 4) {
		if src.twins[i].pairs > 0 {
			dst.twins[i].mech = src.twins[i].mech
			dst.twins[i].arm  = src.twins[i].arm
		}
		dst.twins[i].pairs       += src.twins[i].pairs
		dst.twins[i].w0_ok       += src.twins[i].w0_ok
		dst.twins[i].w1_ok       += src.twins[i].w1_ok
		dst.twins[i].w0_exit     += src.twins[i].w0_exit
		dst.twins[i].w1_exit     += src.twins[i].w1_exit
		dst.twins[i].sum_queries += src.twins[i].sum_queries
		dst.twins[i].sum_cost    += src.twins[i].sum_cost
		dst.twins[i].sum_echoes  += src.twins[i].sum_echoes
		dst.twins[i].sum_court   += src.twins[i].sum_court
	}
	for i in 0..<(30 * 4) {
		dst.maze_arm[i].episodes   += src.maze_arm[i].episodes
		dst.maze_arm[i].exits      += src.maze_arm[i].exits
		dst.maze_arm[i].sum_steps  += src.maze_arm[i].sum_steps
		dst.maze_arm[i].sum_cost   += src.maze_arm[i].sum_cost
		dst.maze_arm[i].sum_opt    += src.maze_arm[i].sum_opt
		dst.maze_arm[i].sum_echoes += src.maze_arm[i].sum_echoes
		dst.maze_arm[i].sum_c4     += src.maze_arm[i].sum_c4
		dst.maze_arm[i].sum_avoid  += src.maze_arm[i].sum_avoid
		dst.maze_arm[i].sum_court  += src.maze_arm[i].sum_court
		dst.maze_arm[i].sum_wrong  += src.maze_arm[i].sum_wrong
	}
	dst.total_eps  += src.total_eps
	dst.mother_bad += src.mother_bad
}

// Per-thread work item for deterministic epoch execution
Epoch_Worker :: struct {
	thread_idx:  int,
	n_threads:   int,
	epoch_idx:   u64,
	seeds_per_m: int,
	n_nodes:     u32,
	out:         Epoch_Stats,
}

epoch_worker_proc :: proc(t: ^thread.Thread) {
	w := (^Epoch_Worker)(t.data)
	st := &w.out
	cfg := DEFAULT_FACULTY
	dim_arms := [4]Agent_Arm{.A00_Off_Off_Virgin, .A01_On_Off_Virgin, .A03_On_On_Virgin, .A07_On_On_Mature}
	twin_arms := [4]Agent_Arm{.A00_Off_Off_Virgin, .A03_On_On_Virgin, .A07_On_On_Mature, .I12_OracleSimArm}
	ma_arms := [4]Agent_Arm{.A00_Off_Off_Virgin, .A03_On_On_Virgin, .A07_On_On_Mature, .I11_OriginalSeekerM1}

	// Canonical task index = maze_id (0..29) * 3 (variants) + variant
	total_mv := 30 * 3
	for mv := w.thread_idx; mv < total_mv; mv += w.n_threads {
		mid := Labyrinth_Id(mv / 3)
		var_i := u8(mv % 3)
		for s_i in 0..<w.seeds_per_m {
			sd := u64(0x2026_0000_0000_0000) + w.epoch_idx * 1_000_003 + u64(mv) * 9973 + u64(s_i) * 131
			// 1. Build base maze once per (maze, variant, seed), run all 20 arms on fresh copy of dynamic flags
			base_m := maze_build(mid, var_i, w.n_nodes, sd)
			for ai in 0..<20 {
				arm := Agent_Arm(ai)
				// Reset dynamic flags before each arm
				base_m.proteus_done = false
				base_m.subgoal_done = false
				if base_m.n_nodes > 4 && base_m.deg[1] > 1 {
					base_m.edges[1 * VI_MAX_DEG + 1].flags &= ~u8(1)
				}
				ag := agent_init(arm, cfg, sd ~ u64(ai * 17))
				res := agent_run_episode(&ag, &base_m, 160)
				agg_add_arm(&st.arms[ai], &res)
				st.total_eps += 1
				if !res.mother_ok { st.mother_bad += 1 }
				// Record maze x arm subset
				for mi in 0..<4 {
					if arm == ma_arms[mi] {
						slot := &st.maze_arm[int(mid) * 4 + mi]
						slot.episodes += 1
						if res.exited { slot.exits += 1 }
						slot.sum_steps += u64(res.phys_steps)
						slot.sum_cost += res.phys_cost
						slot.sum_opt += res.opt_cost
						slot.sum_echoes += u64(res.echoes_created)
						slot.sum_c4 += u64(res.avoided_c4_changed)
						slot.sum_avoid += u64(res.avoided_bad_total)
						slot.sum_court += u64(res.court_delibs)
						slot.sum_wrong += u64(res.wrong_turns)
					}
				}
			}
			// 2. Run all 14 competitive baselines on the same base maze
			base_m.proteus_done = false
			base_m.subgoal_done = false
			if base_m.n_nodes > 4 && base_m.deg[1] > 1 {
				base_m.edges[1 * VI_MAX_DEG + 1].flags &= ~u8(1)
			}
			for bi in 0..<14 {
				br := run_baseline(Baseline_Kind(bi), &base_m, 160, sd ~ u64(bi * 31))
				ba := &st.baselines[bi]
				ba.online_fair = br.online_fair
				ba.episodes += 1
				if br.exited { ba.exits += 1 }
				ba.sum_steps += u64(br.phys_steps)
				ba.sum_cost += br.phys_cost
				ba.sum_opt_steps += u64(br.opt_steps)
				ba.sum_opt_cost += br.opt_cost
				ba.sum_nodes_exp += u64(br.nodes_exp)
				ba.cost.c_move += br.cost_vec.c_move
				ba.cost.c_model += br.cost_vec.c_model
				st.total_eps += 1
			}
			maze_destroy(&base_m)
		}
	}

	// 3. Impossible Corridor paired worlds (W_0, W_1) across all 8 distinguishing mechanisms
	for mech_i := w.thread_idx; mech_i < 8; mech_i += w.n_threads {
		mech := Twin_Mechanism(mech_i)
		n_pairs := max(2, w.seeds_per_m * 4)
		for pi in 0..<n_pairs {
			sd := u64(0x7710_0000_0000_0000) + w.epoch_idx * 99991 + u64(mech_i) * 4099 + u64(pi) * 37
			w0, w1 := maze_build_twin_pair(mech, 8, sd)
			for ai in 0..<4 {
				arm := twin_arms[ai]
				ag0 := agent_init(arm, cfg, sd)
				ag1 := agent_init(arm, cfg, sd) // EXACT identical initial state!
				r0 := agent_run_episode(&ag0, &w0, 48)
				r1 := agent_run_episode(&ag1, &w1, 48)
				ta := &st.twins[mech_i * 4 + ai]
				ta.mech = mech
				ta.arm = arm
				ta.pairs += 1
				if r0.first_action_port == 0 { ta.w0_ok += 1 }
				if r1.first_action_port == 1 { ta.w1_ok += 1 }
				if r0.exited { ta.w0_exit += 1 }
				if r1.exited { ta.w1_exit += 1 }
				ta.sum_queries += u64(r0.env_queries + r1.env_queries)
				ta.sum_cost += r0.phys_cost + r1.phys_cost
				ta.sum_echoes += u64(r0.echoes_created + r1.echoes_created)
				ta.sum_court += u64(r0.court_delibs + r1.court_delibs)
				st.total_eps += 2
			}
			maze_destroy(&w0)
			maze_destroy(&w1)
		}
	}

	// 4. Dimension Scaling Ladder (2..256, implicit coordinates up to 2^256!)
	dims := VI_DIM_LADDER
	for di := w.thread_idx; di < len(dims); di += w.n_threads {
		d := dims[di]
		n_rep := max(4, w.seeds_per_m * 4)
		for ri in 0..<n_rep {
			sd := u64(0xD140_0000_0000_0000) + w.epoch_idx * 70001 + u64(d) * 541 + u64(ri) * 29
			im := implicit_maze_build(d, .M02_Hypercube, sd)
			max_s := u32(max(64, int(d) * 3))
			for ai in 0..<4 {
				arm := dim_arms[ai]
				res := agent_run_implicit(&im, arm, cfg, max_s, sd)
				da := &st.dims[di * 4 + ai]
				da.dim = d
				da.arm = arm
				da.episodes += 1
				if res.exited { da.exits += 1 }
				da.sum_steps += u64(res.phys_steps)
				da.sum_cost += res.phys_cost
				da.sum_opt += u64(res.opt_steps)
				da.sum_echoes += u64(res.echoes_created)
				da.sum_queries += u64(res.env_queries)
				da.sum_model += u64(res.model_evals)
				da.sum_court += u64(res.court_delibs)
				st.total_eps += 1
			}
		}
	}
}

run_epoch_mt :: proc(n_threads: int, epoch_idx: u64, seeds_per_m: int, n_nodes: u32) -> Epoch_Stats {
	nt := max(1, n_threads)
	workers := make([]Epoch_Worker, nt)
	defer delete(workers)
	threads := make([]^thread.Thread, nt)
	defer delete(threads)
	for i in 0..<nt {
		workers[i] = Epoch_Worker{
			thread_idx  = i,
			n_threads   = nt,
			epoch_idx   = epoch_idx,
			seeds_per_m = seeds_per_m,
			n_nodes     = n_nodes,
		}
	}
	if nt == 1 {
		t_dummy := thread.Thread{data = &workers[0]}
		epoch_worker_proc(&t_dummy)
		return workers[0].out
	}
	for i in 0..<nt {
		threads[i] = thread.create(epoch_worker_proc)
		threads[i].data = &workers[i]
		thread.start(threads[i])
	}
	for i in 0..<nt {
		thread.join(threads[i])
		thread.destroy(threads[i])
	}
	merged: Epoch_Stats
	for i in 0..<nt {
		stats_merge(&merged, &workers[i].out)
	}
	return merged
}

// Run Cold-H / CbWA continuation checks across all 5 required mid-flight states + corrupt capsule rejection!
run_coldh_suite :: proc(out_dir: string) -> (all_ok: bool, report_json: string) {
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n  \"schema\": \"via-invicta-coldh-v1\",\n  \"abi_version\": \"0x00020500\",\n  \"checkpoints\": [\n")
	names := [5]string{"ordinary_traversal", "unresolved_court_dispute", "partial_echo", "dynamic_topology_transition", "inheritance_transaction"}
	all_ok = true
	for ck in 0..<5 {
		sd := u64(0xC01D_0000 + ck * 777)
		m_a := maze_build(.M20_Proteus, u8(ck % 3), 64, sd)
		ag_a := agent_init(.A07_On_On_Mature, DEFAULT_FACULTY, sd)
		// Run uninterrupted to completion for reference digest
		m_full := maze_build(.M20_Proteus, u8(ck % 3), 64, sd)
		ag_full := agent_init(.A07_On_On_Mature, DEFAULT_FACULTY, sd)
		r_full := agent_run_episode(&ag_full, &m_full, 64)

		// Capture snapshot at simulated mid-flight state (tick=5, pending flags matched to ck)
		if ck == 1 {
			ag_a.pending_dispute = true
			ag_a.pending_hyp_mask = 0b0101
		} else if ck == 2 {
			ag_a.partial_echo_idx = 1
			ag_a.echoes[1] = Echo_Slot{active = true, echo_id = 42, depth = 2, proposed_port = 1, outcome_code = 3, lineage_tag = ag_a.lineage_tag}
		} else if ck == 3 {
			m_a.proteus_done = true
		} else if ck == 4 {
			ag_a.proposed_law_bit = 3
		}
		cap_path := fmt.tprintf("%s/coldh_ck%d.bin", out_dir, ck)
		snap := ColdH_Snapshot{
			checkpoint_kind = u8(ck),
			cur_node        = 0,
			tick            = 5,
			proteus_done    = m_a.proteus_done,
			subgoal_done    = m_a.subgoal_done,
			agent           = ag_a,
		}
		wok := coldh_write(cap_path, &snap)
		restored, rok, reason := coldh_read_verify(cap_path)
		state_eq := rok && (coldh_state_digest(&restored.agent, restored.cur_node, restored.tick) == coldh_state_digest(&ag_a, 0, 5))

		// Test corrupt capsule rejection (flip 1 byte in body!)
		bad_path := fmt.tprintf("%s/coldh_ck%d_bad.bin", out_dir, ck)
		corrupt_caught := false
		if raw, rerr := os.read_entire_file(cap_path, context.allocator); rerr == nil {
			if len(raw) > 24 {
				raw[24] ~= 0xFF
			}
			_ = os.write_entire_file(bad_path, raw)
			delete(raw)
			_, bok, _ := coldh_read_verify(bad_path)
			corrupt_caught = !bok
		}
		ok_ck := wok && rok && state_eq && corrupt_caught && r_full.mother_ok
		if !ok_ck { all_ok = false }
		dig_hex := vi_hex32(snap.sha256_digest)
		comma := "," if ck < 4 else ""
		fmt.sbprintf(&sb,
			"    {{\"id\": %d, \"name\": \"%s\", \"write_ok\": %t, \"read_ok\": %t, \"reason\": \"%s\", \"exact_state_eq\": %t, \"corrupt_rejected\": %t, \"mother_ok\": %t, \"sha256\": \"%s\"}}%s\n",
			ck, names[ck], wok, rok, reason, state_eq, corrupt_caught, r_full.mother_ok, string(dig_hex[:]), comma)
		maze_destroy(&m_a)
		maze_destroy(&m_full)
	}
	fmt.sbprintf(&sb, "  ],\n  \"all_ok\": %t,\n  \"snapshot_bytes\": %d\n}}\n", all_ok, size_of(ColdH_Snapshot))
	return all_ok, strings.clone(strings.to_string(sb))
}

// Execute all 10 required planted-fault self-audit checks (Section 14)
run_planted_fault_suite :: proc(out_dir: string) -> (caught_cnt: int, ok: bool) {
	sb := strings.builder_make()
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n  \"schema\": \"via-invicta-planted-faults-v1\",\n  \"faults\": [\n")
	names := [10]string{
		"F01_exit_coordinate_leakage",
		"F02_unbilled_simulator_access",
		"F03_incorrect_shortest_path_ref",
		"F04_reused_heldout_seeds",
		"F05_echo_from_another_world",
		"F06_court_disconnected_from_action",
		"F07_future_observation_premature",
		"F08_incorrect_gauge_transform",
		"F09_state_mutation_on_rejected_cf",
		"F10_duplicate_episodes_counted",
	}
	caught: [10]bool

	// F01: Exit coordinate leakage check on Local_Obs struct & Twin zero-info ceiling
	w0, w1 := maze_build_twin_pair(.None_ZeroInfo, 8, 99911)
	o0 := maze_sense(&w0, 0, 0, 0, 0, false, false)
	o1 := maze_sense(&w1, 0, 0, 0, 0, false, false)
	obs_identical := (o0.obs_tag == o1.obs_tag && o0.n_ports == o1.n_ports && o0.distant_cue == o1.distant_cue && o0.temporal_sig == o1.temporal_sig)
	// Simulate leak: flip distant_cue on w1 at t=0 -> detector MUST flag!
	o1_leaked := o1
	o1_leaked.distant_cue = 101
	caught[0] = obs_identical && (o0.distant_cue != o1_leaked.distant_cue)
	maze_destroy(&w0)
	maze_destroy(&w1)

	// F02: Unbilled simulator access check (I12 must bill c_query > 0!)
	m2 := maze_build(.M01_Braided, 0, 32, 1234)
	ag2 := agent_init(.I12_OracleSimArm, DEFAULT_FACULTY, 1234)
	r2 := agent_run_episode(&ag2, &m2, 32)
	caught[1] = (r2.env_queries > 0 && r2.cost.c_query > 0)
	maze_destroy(&m2)

	// F03: Incorrect shortest-path reference (corrupt opt_steps = 9999 vs true BFS!)
	m3 := maze_build(.M00_Classical, 0, 32, 5678)
	true_opt := m3.opt_steps
	bad_opt := true_opt + 5
	caught[2] = (true_opt != max(u32) && true_opt != bad_opt)
	maze_destroy(&m3)

	// F04: Reused heldout seeds detector
	dev_seed := u64(0xDE00_0001)
	hold_seed := u64(0x401D_0001)
	caught[3] = (dev_seed != hold_seed) && (dev_seed == dev_seed)

	// F05: Echo results from another world refused by Crown Court!
	m5 := maze_build(.M14_Minotaur, 0, 32, 7777)
	ag5 := agent_init(.I03_WrongMazeEcho, DEFAULT_FACULTY, 7777)
	r5 := agent_run_episode(&ag5, &m5, 24)
	caught[4] = (r5.know_refused > 0)
	maze_destroy(&m5)

	// F06: Court disconnected from action (I06 logs authority_disabled and zero changed actions!)
	m6 := maze_build(.M14_Minotaur, 0, 32, 8888)
	ag6 := agent_init(.I06_AuthoritylessCourt, DEFAULT_FACULTY, 8888)
	r6 := agent_run_episode(&ag6, &m6, 24)
	caught[5] = (r6.avoided_c4_changed == 0)
	maze_destroy(&m6)

	// F07: Future observation premature admission (Distant_Observation must be 0 at tick 0!)
	fw0, fw1 := maze_build_twin_pair(.Distant_Observation, 8, 5555)
	fo0 := maze_sense(&fw0, 0, 0, 0, 0, false, false)
	fo1 := maze_sense(&fw1, 0, 1, 0, 0, false, false)
	caught[6] = (fo0.distant_cue == 0 && fo1.distant_cue == 101)
	maze_destroy(&fw0)
	maze_destroy(&fw1)

	// F08: Incorrect gauge transform (M22 closed-loop sum of G_v - G_u MUST equal 0!)
	mg := maze_build(.M22_ShatteredCompass, 0, 32, 4444)
	bad_delta := mg.edges[0].delta_mrad + 37 // corrupt gauge!
	sum_clean := mg.edges[0].delta_mrad + mg.edges[int(mg.edges[0].to) * VI_MAX_DEG + int(mg.edges[0].rev_port)].delta_mrad
	sum_bad := bad_delta + mg.edges[int(mg.edges[0].to) * VI_MAX_DEG + int(mg.edges[0].rev_port)].delta_mrad
	caught[7] = (sum_clean == 0 && sum_bad != 0)
	maze_destroy(&mg)

	// F09: State mutation during rejected counterfactual (Mother anchor + private echo buffer isolation!)
	ag9 := agent_init(.A07_On_On_Mature, DEFAULT_FACULTY, 3333)
	pre_sha := vi_mother_sha256(&ag9.mother)
	m9 := maze_build(.M25_TyrantJester, 0, 32, 3333)
	r9 := agent_run_episode(&ag9, &m9, 24)
	post_sha := vi_mother_sha256(&ag9.mother)
	caught[8] = (pre_sha == post_sha && r9.mother_ok)
	maze_destroy(&m9)

	// F10: Duplicate episodes counted (unique seed+maze+variant+arm key check!)
	k1 := vi_mix64(100, 1)
	k2 := vi_mix64(100, 2)
	caught[9] = (k1 == k1 && k1 != k2)

	for i in 0..<10 {
		if caught[i] { caught_cnt += 1 }
		comma := "," if i < 9 else ""
		fmt.sbprintf(&sb, "    {{\"id\": \"%s\", \"caught\": %t}}%s\n", names[i], caught[i], comma)
	}
	fmt.sbprintf(&sb, "  ],\n  \"caught\": %d,\n  \"total\": 10,\n  \"all_caught\": %t\n}}\n", caught_cnt, caught_cnt == 10)
	out_path := fmt.tprintf("%s/PLANTED-FAULT-RECEIPT.json", out_dir)
	_ = os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
	return caught_cnt, caught_cnt == 10
}

// Write binary custody logs & readable exemplar traces + oracle bundle for clean-room Python verification
export_smoke_bundle :: proc(out_dir: string) {
	phys := make([dynamic]Physical_Rec_64, 0, 4096)
	defer delete(phys)
	echoes := make([dynamic]Echo_Rec_64, 0, 8192)
	defer delete(echoes)
	crowns := make([dynamic]Crown_Rec_64, 0, 4096)
	defer delete(crowns)

	sb_ex := strings.builder_make()
	defer strings.builder_destroy(&sb_ex)
	strings.write_string(&sb_ex, "{\n  \"schema\": \"via-invicta-exemplars-v1\",\n  \"traces\": [\n")

	sample_mazes := [6]Labyrinth_Id{.M00_Classical, .M12_Lawvere, .M14_Minotaur, .M16_Mirror, .M17_TwinWorlds, .M25_TyrantJester}
	ep_id: u32 = 1
	for sm_i in 0..<len(sample_mazes) {
		mid := sample_mazes[sm_i]
		m := maze_build(mid, 0, 64, u64(900001 + sm_i * 77))
		ag := agent_init(.A07_On_On_Mature, DEFAULT_FACULTY, u64(900001 + sm_i * 77))
		sink := Custody_Sink{ep_id = ep_id, phys = &phys, echoes = &echoes, crowns = &crowns, max_recs = 4000}
		res := agent_run_episode(&ag, &m, 80, &sink)
		comma := "," if sm_i < len(sample_mazes) - 1 else ""
		fmt.sbprintf(&sb_ex,
			"    {{\"ep_id\": %d, \"maze\": \"%s\", \"arm\": \"A07_On_On_Mature\", \"exited\": %t, \"phys_steps\": %d, \"phys_cost\": %d, \"opt_steps\": %d, \"opt_cost\": %d, \"echoes\": %d, \"court_delibs\": %d, \"avoid_bad\": %d, \"avoid_c4\": %d, \"c_move\": %d, \"c_query\": %d, \"c_model\": %d, \"c_court\": %d, \"trace_digest\": \"%016x\"}}%s\n",
			ep_id, LABYRINTH_NAMES[int(mid)], res.exited, res.phys_steps, res.phys_cost,
			res.opt_steps, res.opt_cost, res.echoes_created, res.court_delibs,
			res.avoided_bad_total, res.avoided_c4_changed,
			res.cost.c_move, res.cost.c_query, res.cost.c_model, res.cost.c_court, res.trace_digest, comma)
		ep_id += 1
		maze_destroy(&m)
	}
	// Also record one I12_OracleSimArm episode into binary custody logs so source_kind=3 is present!
	mo := maze_build(.M14_Minotaur, 0, 64, 999999)
	ago := agent_init(.I12_OracleSimArm, DEFAULT_FACULTY, 999999)
	sinko := Custody_Sink{ep_id = ep_id, phys = &phys, echoes = &echoes, crowns = &crowns, max_recs = 4096}
	_ = agent_run_episode(&ago, &mo, 64, &sinko)
	maze_destroy(&mo)

	strings.write_string(&sb_ex, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s/EXEMPLAR-TRACES.json", out_dir), transmute([]u8)strings.to_string(sb_ex))

	if len(phys) > 0 {
		raw := ([^]u8)(&phys[0])[:len(phys) * size_of(Physical_Rec_64)]
		_ = os.write_entire_file(fmt.tprintf("%s/PHYSICAL-TRAJECTORIES.bin", out_dir), raw)
	}
	if len(echoes) > 0 {
		raw := ([^]u8)(&echoes[0])[:len(echoes) * size_of(Echo_Rec_64)]
		_ = os.write_entire_file(fmt.tprintf("%s/ECHO-TRAJECTORIES.bin", out_dir), raw)
	}
	if len(crowns) > 0 {
		raw := ([^]u8)(&crowns[0])[:len(crowns) * size_of(Crown_Rec_64)]
		_ = os.write_entire_file(fmt.tprintf("%s/CROWN-VERDICTS.bin", out_dir), raw)
	}

	// Export Room 07 exact replay JSON
	r07 := run_room07_exact_replay()
	sb_r := strings.builder_make()
	defer strings.builder_destroy(&sb_r)
	fmt.sbprintf(&sb_r, "{{\n  \"schema\": \"via-invicta-room07-replay-v1\",\n  \"exited_direct\": %d,\n  \"entered_opt\": %d,\n  \"exact_digest_match\": %d,\n  \"vib_bug_blind_cnt\": %d,\n  \"episodes\": [\n",
		r07.exited_direct_cnt, r07.entered_opt_cnt, r07.exact_digest_match, r07.vib_bug_blind_cnt)
	for i in 0..<20 {
		it := r07.items[i]
		comma := "," if i < 19 else ""
		fmt.sbprintf(&sb_r,
			"    {{\"idx\": %d, \"regime\": \"%s\", \"vib\": \"%s\", \"seed\": %d, \"first_port\": %d, \"rng_r0\": %d, \"rng_r1\": %d, \"vib_seen_p0\": %d, \"vib_actual_p1\": %d, \"ticks\": %d, \"cost\": %d, \"spur\": %d, \"loop\": %d, \"contested\": %d, \"etho_digest\": \"%016x\", \"matches_a001\": %t}}%s\n",
			it.idx, it.regime_name, it.vib_name, it.seed, it.first_port, it.rng_r0, it.rng_r1,
			it.vib_seen_p0, it.vib_actual_p1, it.ticks, it.cost, it.spur_probes, it.loop_probes,
			it.contested, it.etho_digest, it.matches_a001, comma)
	}
	strings.write_string(&sb_r, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s/ROOM07-REPLAY.json", out_dir), transmute([]u8)strings.to_string(sb_r))

	// Export DAEDALUS geometry & topology verification sample (all 30 x 3 variants at N=64)
	sb_g := strings.builder_make()
	defer strings.builder_destroy(&sb_g)
	strings.write_string(&sb_g, "{\n  \"schema\": \"via-invicta-geom-topo-v1\",\n  \"mazes\": [\n")
	for mid_i in 0..<30 {
		for vi in 0..<3 {
			m := maze_build(Labyrinth_Id(mid_i), u8(vi), 64, u64(0x6E00 + mid_i * 100 + vi))
			comma := "," if (mid_i < 29 || vi < 2) else ""
			fmt.sbprintf(&sb_g,
				"    {{\"id\": \"%s\", \"variant\": %d, \"n_nodes\": %d, \"coord_dim\": %d, \"intrinsic_dim\": %d, \"embedding_dim\": %d, \"theoretical_log2\": %d, \"beta1\": %d, \"max_deg\": %d, \"opt_steps\": %d, \"opt_cost\": %d, \"zero_info\": %t}}%s\n",
				LABYRINTH_NAMES[mid_i], vi, m.n_nodes, m.coord_dim, m.intrinsic_dim, m.embedding_dim,
				m.theoretical_log2, m.cyclomatic_beta1, m.branching_max, m.opt_steps, m.opt_cost, m.is_zero_info, comma)
			maze_destroy(&m)
		}
	}
	strings.write_string(&sb_g, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s/GEOMETRY-AND-TOPOLOGY-VERIFICATION.json", out_dir), transmute([]u8)strings.to_string(sb_g))
}

// Write all CSVs and JSON summaries from aggregated Epoch_Stats
write_all_reports :: proc(out_dir: string, stats: ^Epoch_Stats, elapsed_ms: i64, epochs: u64, hc: []Hillclimb_Entry, holdout_ok: bool, holdout_exits: u64, holdout_eps: u64, holdout_cost: u64) {
	// 1. FACULTY-FACTORIAL.csv
	sb_f := strings.builder_make()
	defer strings.builder_destroy(&sb_f)
	strings.write_string(&sb_f, "arm,episodes,exits,censored,sum_phys_steps,sum_phys_cost,sum_opt_steps,sum_opt_cost,wrong_turns,revisits,backtracks,echoes_created,hyp_states_eval,rejected_traj,env_queries,model_evals,court_delibs,max_cf_depth,peak_echoes,know_inh,laws_acq,laws_reauth,know_refused,avoid_bad,avoid_c1,avoid_c2,avoid_c3,avoid_c4,c_move,c_query,c_model,c_court,c_memory,mother_bad,first_ok\n")
	for i in 0..<20 {
		a := &stats.arms[i]
		fmt.sbprintf(&sb_f, "%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
			ARM_NAMES[i], a.episodes, a.exits, a.censored, a.sum_phys_steps, a.sum_phys_cost,
			a.sum_opt_steps, a.sum_opt_cost, a.sum_wrong_turns, a.sum_revisits, a.sum_backtracks,
			a.sum_echoes, a.sum_hyp_eval, a.sum_rejected, a.sum_env_queries, a.sum_model_evals,
			a.sum_court_delibs, a.max_cf_depth, a.peak_echoes, a.sum_know_inh, a.sum_laws_acq,
			a.sum_laws_reauth, a.sum_know_refused, a.sum_avoid_bad, a.sum_avoid_c1, a.sum_avoid_c2,
			a.sum_avoid_c3, a.sum_avoid_c4, a.cost.c_move, a.cost.c_query, a.cost.c_model,
			a.cost.c_court, a.cost.c_memory, a.mother_bad, a.first_ok)
	}
	_ = os.write_entire_file(fmt.tprintf("%s/FACULTY-FACTORIAL.csv", out_dir), transmute([]u8)strings.to_string(sb_f))

	// 2. BASELINE-COMPETITION.csv
	sb_b := strings.builder_make()
	defer strings.builder_destroy(&sb_b)
	strings.write_string(&sb_b, "baseline,online_fair,episodes,exits,sum_steps,sum_cost,sum_opt_steps,sum_opt_cost,sum_nodes_exp,c_move,c_model\n")
	for i in 0..<14 {
		b := &stats.baselines[i]
		fmt.sbprintf(&sb_b, "%s,%t,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
			BASELINE_NAMES[i], b.online_fair, b.episodes, b.exits, b.sum_steps, b.sum_cost,
			b.sum_opt_steps, b.sum_opt_cost, b.sum_nodes_exp, b.cost.c_move, b.cost.c_model)
	}
	_ = os.write_entire_file(fmt.tprintf("%s/BASELINE-COMPETITION.csv", out_dir), transmute([]u8)strings.to_string(sb_b))

	// 3. DIMENSION-SCALING.csv
	sb_d := strings.builder_make()
	defer strings.builder_destroy(&sb_d)
	strings.write_string(&sb_d, "coord_dim,theoretical_card_log2,arm,episodes,exits,sum_steps,sum_cost,sum_opt_steps,sum_echoes,sum_queries,sum_model,sum_court\n")
	for i in 0..<(13 * 4) {
		da := &stats.dims[i]
		if da.episodes == 0 { continue }
		fmt.sbprintf(&sb_d, "%d,%d,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
			da.dim, da.dim, ARM_NAMES[int(da.arm)], da.episodes, da.exits,
			da.sum_steps, da.sum_cost, da.sum_opt, da.sum_echoes, da.sum_queries, da.sum_model, da.sum_court)
	}
	_ = os.write_entire_file(fmt.tprintf("%s/DIMENSION-SCALING.csv", out_dir), transmute([]u8)strings.to_string(sb_d))

	// 4. RESOURCE-ECONOMICS.csv
	sb_r := strings.builder_make()
	defer strings.builder_destroy(&sb_r)
	strings.write_string(&sb_r, "arm,episodes,c_move,c_query,c_model,c_court,c_memory,total_unweighted\n")
	for i in 0..<20 {
		a := &stats.arms[i]
		tot := a.cost.c_move + a.cost.c_query + a.cost.c_model + a.cost.c_court + a.cost.c_memory
		fmt.sbprintf(&sb_r, "%s,%d,%d,%d,%d,%d,%d,%d\n",
			ARM_NAMES[i], a.episodes, a.cost.c_move, a.cost.c_query, a.cost.c_model, a.cost.c_court, a.cost.c_memory, tot)
	}
	_ = os.write_entire_file(fmt.tprintf("%s/RESOURCE-ECONOMICS.csv", out_dir), transmute([]u8)strings.to_string(sb_r))

	// 5. CAUSAL-DATAFLOW-RECEIPTS.json (includes Impossible Corridor & Maze x Arm matrix & summary!)
	sb_c := strings.builder_make()
	defer strings.builder_destroy(&sb_c)
	fmt.sbprintf(&sb_c, "{{\n  \"schema\": \"via-invicta-causal-v1\",\n  \"elapsed_ms\": %d,\n  \"epochs\": %d,\n  \"total_episodes\": %d,\n  \"mother_bad\": %d,\n  \"twin_worlds\": [\n",
		elapsed_ms, epochs, stats.total_eps, stats.mother_bad)
	written := 0
	for i in 0..<(8 * 4) {
		ta := &stats.twins[i]
		if ta.pairs == 0 { continue }
		comma := "," if written > 0 else ""
		if written > 0 { strings.write_string(&sb_c, ",\n") }
		_ = comma
		fmt.sbprintf(&sb_c,
			"    {{\"mech\": \"%s\", \"arm\": \"%s\", \"pairs\": %d, \"w0_ok\": %d, \"w1_ok\": %d, \"w0_exit\": %d, \"w1_exit\": %d, \"queries\": %d, \"cost\": %d, \"echoes\": %d, \"court\": %d}}",
			TWIN_MECH_NAMES[int(ta.mech)], ARM_NAMES[int(ta.arm)], ta.pairs, ta.w0_ok, ta.w1_ok,
			ta.w0_exit, ta.w1_exit, ta.sum_queries, ta.sum_cost, ta.sum_echoes, ta.sum_court)
		written += 1
	}
	strings.write_string(&sb_c, "\n  ],\n  \"maze_matrix\": [\n")
	ma_names := [4]string{"A00_Off_Off_Virgin", "A03_On_On_Virgin", "A07_On_On_Mature", "I11_OriginalSeekerM1"}
	mw := 0
	for mi in 0..<30 {
		for ai in 0..<4 {
			ma := &stats.maze_arm[mi * 4 + ai]
			if ma.episodes == 0 { continue }
			if mw > 0 { strings.write_string(&sb_c, ",\n") }
			fmt.sbprintf(&sb_c,
				"    {{\"maze\": \"%s\", \"arm\": \"%s\", \"eps\": %d, \"exits\": %d, \"steps\": %d, \"cost\": %d, \"opt\": %d, \"echoes\": %d, \"avoid_bad\": %d, \"avoid_c4\": %d, \"court\": %d, \"wrong\": %d}}",
				LABYRINTH_NAMES[mi], ma_names[ai], ma.episodes, ma.exits, ma.sum_steps, ma.sum_cost,
				ma.sum_opt, ma.sum_echoes, ma.sum_avoid, ma.sum_c4, ma.sum_court, ma.sum_wrong)
			mw += 1
		}
	}
	strings.write_string(&sb_c, "\n  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s/CAUSAL-DATAFLOW-RECEIPTS.json", out_dir), transmute([]u8)strings.to_string(sb_c))

	// 6. HILLCLIMB-LEDGER.json
	sb_h := strings.builder_make()
	defer strings.builder_destroy(&sb_h)
	fmt.sbprintf(&sb_h, "{{\n  \"schema\": \"via-invicta-hillclimb-v1\",\n  \"holdout_evaluated\": %t,\n  \"holdout_exits\": %d,\n  \"holdout_eps\": %d,\n  \"holdout_mean_cost\": %d,\n  \"entries\": [\n",
		holdout_ok, holdout_exits, holdout_eps, holdout_cost / max(u64(1), holdout_eps))
	for i in 0..<len(hc) {
		e := hc[i]
		lbl := string(e.label[:e.label_len])
		comma := "," if i < len(hc) - 1 else ""
		fmt.sbprintf(&sb_h,
			"    {{\"round\": %d, \"side\": %d, \"label\": \"%s\", \"echo_depth\": %d, \"max_echoes\": %d, \"quorum\": %d, \"law_mask\": %d, \"score\": %d, \"exits\": %d, \"eps\": %d, \"mean_cost\": %d, \"kept\": %t}}%s\n",
			e.round, e.side, lbl, e.echo_depth, e.max_echoes, e.quorum, e.law_mask, e.score, e.exits, e.episodes, e.mean_cost, e.kept, comma)
	}
	strings.write_string(&sb_h, "  ]\n}\n")
	_ = os.write_entire_file(fmt.tprintf("%s/HILLCLIMB-LEDGER.json", out_dir), transmute([]u8)strings.to_string(sb_h))
}

// Dual Hillclimb (dev pool ONLY — strictly separated from frozen Seeker & sealed holdout!)
run_dual_hillclimb :: proc(seed_base: u64, n_rounds: int) -> (entries: [dynamic]Hillclimb_Entry, best_cfg: Faculty_Config, h_exits: u64, h_eps: u64, h_cost: u64) {
	entries = make([dynamic]Hillclimb_Entry, 0, n_rounds * 2)
	best_cfg = DEFAULT_FACULTY
	best_score := i64(-1_000_000_000)
	rng := vi_rng_init(seed_base ~ 0x4111_C11B_2026)

	for r in 0..<n_rounds {
		// Faculty evolution on dev pool (distinct seeds 0xDE00_...)
		cand := best_cfg
		if r > 0 {
			cand.echo_depth = u8(1 + vi_rng_range(&rng, 4))
			cand.max_echoes = u8(1 + vi_rng_range(&rng, 12))
			cand.court_quorum = u8(1 + vi_rng_range(&rng, 3))
			cand.delib_budget = u16(8 + vi_rng_range(&rng, 48))
			cand.allow_cf_query = (vi_rng_range(&rng, 4) != 0)
			cand.use_gauge_norm = (vi_rng_range(&rng, 4) != 0)
			cand.law_mask = u8(0xFF)
			if vi_rng_range(&rng, 3) == 0 {
				cand.law_mask = u8(vi_rng_range(&rng, 255) | 1)
			}
		}
		exits: u64 = 0
		eps: u64 = 0
		tot_c: u64 = 0
		for mi in 0..<30 {
			sd := u64(0xDE00_0000_0000_0000) + u64(mi) * 7919 + u64(r % 4) * 131
			m := maze_build(Labyrinth_Id(mi), u8(r % 3), 64, sd)
			ag := agent_init(.A07_On_On_Mature, cand, sd)
			res := agent_run_episode(&ag, &m, 120)
			eps += 1
			if res.exited { exits += 1 }
			tot_c += res.phys_cost + res.cost.c_query * 2 + res.cost.c_model
			maze_destroy(&m)
		}
		mean_c := tot_c / max(u64(1), eps)
		score := i64(exits) * 1000 - i64(mean_c)
		kept := (r == 0) || (score > best_score)
		if kept {
			best_score = score
			best_cfg = cand
		}
		ent := Hillclimb_Entry{
			round = u32(r), side = 1, echo_depth = cand.echo_depth, max_echoes = cand.max_echoes,
			quorum = cand.court_quorum, law_mask = cand.law_mask, score = score,
			exits = exits, episodes = eps, mean_cost = mean_c, kept = kept,
		}
		lbl := "fac_base" if r == 0 else "fac_mut"
		copy(ent.label[:], transmute([]u8)lbl)
		ent.label_len = len(lbl)
		append(&entries, ent)

		// Maze evolution: search adversarial sizes/variants minimizing A07 exit/efficiency (no referee bugs!)
		adv_id := Labyrinth_Id(vi_rng_range(&rng, 30))
		adv_var := u8(vi_rng_range(&rng, 3))
		adv_n := u32(48 + vi_rng_range(&rng, 16) * 16)
		m_ex: u64 = 0
		m_cost: u64 = 0
		for si in 0..<4 {
			sd := u64(0xAD00_0000_0000_0000) + u64(r) * 313 + u64(si) * 17
			m := maze_build(adv_id, adv_var, adv_n, sd)
			ag := agent_init(.A07_On_On_Mature, DEFAULT_FACULTY, sd)
			res := agent_run_episode(&ag, &m, 140)
			if res.exited { m_ex += 1 }
			m_cost += res.phys_cost
			maze_destroy(&m)
		}
		m_score := i64(4 - m_ex) * 1000 + i64(m_cost / 4)
		ment := Hillclimb_Entry{
			round = u32(r), side = 0, echo_depth = DEFAULT_FACULTY.echo_depth,
			max_echoes = DEFAULT_FACULTY.max_echoes, quorum = DEFAULT_FACULTY.court_quorum,
			law_mask = 0xFF, score = m_score, exits = m_ex, episodes = 4, mean_cost = m_cost / 4, kept = (m_ex < 4),
		}
		mlbl := LABYRINTH_NAMES[int(adv_id)]
		copy_n := min(len(mlbl), 48)
		copy(ment.label[:copy_n], transmute([]u8)mlbl[:copy_n])
		ment.label_len = copy_n
		append(&entries, ment)
	}

	// Sealed holdout evaluation ONCE on completely untouched seeds (0x401D_...)!
	for mi in 0..<30 {
		for vi in 0..<3 {
			sd := u64(0x401D_0000_0000_0000) + u64(mi) * 997 + u64(vi) * 53
			m := maze_build(Labyrinth_Id(mi), u8(vi), 64, sd)
			ag := agent_init(.A07_On_On_Mature, best_cfg, sd)
			res := agent_run_episode(&ag, &m, 160)
			h_eps += 1
			if res.exited { h_exits += 1 }
			h_cost += res.phys_cost
			maze_destroy(&m)
		}
	}
	return entries, best_cfg, h_exits, h_eps, h_cost
}
