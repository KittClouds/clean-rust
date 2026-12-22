package mallabor_a002

import "core:fmt"
import "core:mem"
import "core:os"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

// ML2-G5: Educated Childhood + exact a001 Garden 208008 replay + Cold-H (0x00020500, incl. CENSORED life!).
// Direct read-only imports of cbwa-v2/src and mnemosyne-bc01/src for Cold-H.
// Zero floats.

// ── Minimal faithful world + unchanged a001 Seeker for paired reproduction & X3/X4/X5/X6 ──

H_Edge :: struct {
	to:         u16,
	cost_fwd:   u16,
	cost_rev:   u16,
	delta_mrad: i16,
	rev_port:   u8,
	blocked:    bool,
	vib_base:   u8,
	is_opt:     bool,
}

H_World :: struct {
	habitat_id:    u8,
	n_cells:       u16,
	start_cell:    u16,
	exit_cell:     u16,
	obs_tags:      [ML2_MAX_CELLS]u16,
	flags:         [ML2_MAX_CELLS]u16,
	deg:           [ML2_MAX_CELLS]u8,
	edges:         [ML2_MAX_CELLS][ML2_MAX_DEG]H_Edge,
	// Shared environmental marks (untagged vs tagged!)
	silk_marks:    [ML2_MAX_CELLS]u8,
	pitons:        [ML2_MAX_CELLS]bool,
	piton_owner:   [ML2_MAX_CELLS]i8,   // -1=none, 0..7=actor, -99=thief
	piton_nonce:   [ML2_MAX_CELLS]u32,  // witness nonce (for X7 spoof defense!)
	use_tags:      bool,
	edge_silk:     [ML2_MAX_CELLS][ML2_MAX_DEG]u8,
	actor_pos:     [8]u16,
	actor_active:  [8]bool,
	visits:        [ML2_MAX_CELLS]u16,
	cut_all_hub:   u16,
	cut_after_vis: u16,
	did_hub_cut:   bool,
	rng:           ML_Rng,
}

@(private)
hw_add_edge :: proc "contextless" (w: ^H_World, u, v: u16, cf, cr: u16, dm: i16, vib: u8 = 0, opt: bool = false) {
	if int(w.deg[u]) >= ML2_MAX_DEG || int(w.deg[v]) >= ML2_MAX_DEG do return
	for i in 0..<int(w.deg[u]) { if w.edges[u][i].to == v do return }
	pu := w.deg[u]; pv := w.deg[v]
	w.edges[u][pu] = H_Edge{to = v, cost_fwd = cf, cost_rev = cr, delta_mrad = dm, rev_port = pv, vib_base = vib, is_opt = opt}
	w.edges[v][pv] = H_Edge{to = u, cost_fwd = cr, cost_rev = cf, delta_mrad = -dm, rev_port = pu, vib_base = vib, is_opt = opt}
	w.deg[u] += 1; w.deg[v] += 1
}

hw_build_garden_4th :: proc(seed: u64) -> H_World {
	w: H_World
	w.habitat_id = 8; w.n_cells = 64; w.rng = ml_rng_init(seed)
	for i in 0..<64 { w.obs_tags[i] = u16(100 + (i % 13) * 7 + (i / 13) * 3) }
	w.flags[0] |= 1 << 5
	n_nodes := 1
	frontier: [64]u16; f_lo := 0; f_hi := 1; frontier[0] = 0
	for d in 0..<3 {
		nh := f_hi
		for fi := f_lo; fi < f_hi; fi += 1 {
			u := frontier[fi]
			for _ in 0..<3 {
				v := u16(n_nodes); n_nodes += 1
				hw_add_edge(&w, u, v, 2, 4, i16(-210 + d * 80))
				frontier[nh] = v; nh += 1
			}
		}
		f_lo = f_hi; f_hi = nh
	}
	for i in 4..<13 { hw_add_edge(&w, u16(i), u16(4 + ((i - 3) % 9)), 2, 3, 270) }
	for i in 40..<47 { w.obs_tags[i] = 555; hw_add_edge(&w, u16(i), u16(i + 1), 2, 3, i16(180 if (i % 2 == 0) else -140)) }
	hw_add_edge(&w, 16, 40, 2, 3, 220)
	hw_add_edge(&w, 25, 42, 2, 4, -220)
	hw_add_edge(&w, 34, 44, 2, 4, 310)
	w.start_cell = 0; w.exit_cell = 47; w.flags[47] |= 1
	return w
}

hw_build_cathedral_h3 :: proc(seed: u64, tagged: bool) -> H_World {
	w: H_World
	w.habitat_id = 4; w.n_cells = 121; w.rng = ml_rng_init(seed); w.use_tags = tagged
	for i in 0..<121 { w.obs_tags[i] = u16(100 + (i % 13) * 7 + (i / 13) * 3); w.piton_owner[i] = -1 }
	n_nodes := 1; depth: [128]u8
	frontier: [128]u16; f_lo := 0; f_hi := 1; frontier[0] = 0
	for d in 0..<4 {
		nh := f_hi
		for fi := f_lo; fi < f_hi; fi += 1 {
			u := frontier[fi]
			for _ in 0..<3 {
				v := u16(n_nodes); n_nodes += 1; depth[v] = u8(d + 1)
				hw_add_edge(&w, u, v, 2, 3, i16(-160 - d * 45))
				frontier[nh] = v; nh += 1
			}
		}
		f_lo = f_hi; f_hi = nh
	}
	d23: [48]u16; nd23 := 0; d4: [96]u16; nd4 := 0
	for u in 0..<n_nodes {
		if depth[u] == 2 || depth[u] == 3 { d23[nd23] = u16(u); nd23 += 1 }
		else if depth[u] == 4 { d4[nd4] = u16(u); nd4 += 1 }
	}
	for _ in 0..<12 {
		iu := ml_rng_range(&w.rng, nd23); iv := ml_rng_range(&w.rng, nd23 - 1)
		if iv >= iu do iv += 1
		hw_add_edge(&w, d23[iu], d23[iv], 2, 2, -280)
	}
	ex := d4[ml_rng_range(&w.rng, nd4)]
	w.start_cell = 0; w.exit_cell = ex; w.flags[ex] |= 1
	return w
}

hw_build_flat_cave :: proc(seed: u64) -> H_World {
	w: H_World
	w.habitat_id = 9; w.n_cells = 16; w.rng = ml_rng_init(seed)
	for i in 0..<16 { w.obs_tags[i] = u16(100 + (i % 13) * 7 + (i / 13) * 3); w.piton_owner[i] = -1 }
	for r in 0..<4 {
		for c in 0..<4 {
			u := u16(r * 4 + c)
			if c + 1 < 4 do hw_add_edge(&w, u, u + 1, 1, 2, 0)
			if r + 1 < 4 do hw_add_edge(&w, u, u + 4, 1, 3, 0)
		}
	}
	w.start_cell = 0; w.exit_cell = 15; w.flags[15] |= 1
	return w
}

hw_build_twin_corridor :: proc(L: int, seed: u64) -> H_World {
	w: H_World
	n := 2 * L + 2
	w.habitat_id = 10; w.n_cells = u16(n); w.rng = ml_rng_init(seed)
	w.obs_tags[0] = 100
	for i in 1..=L { w.obs_tags[i] = 333; w.obs_tags[L + i] = 333 }
	w.obs_tags[n - 1] = 199
	exit_right := ml_rng_range(&w.rng, 2) == 1
	hw_add_edge(&w, 0, 1, 1, 1, 0)
	hw_add_edge(&w, 0, u16(L + 1), 1, 1, 0)
	for i in 1..<L { hw_add_edge(&w, u16(i), u16(i + 1), 1, 1, 0); hw_add_edge(&w, u16(L + i), u16(L + i + 1), 1, 1, 0) }
	ex := u16(2 * L) if exit_right else u16(L)
	w.exit_cell = ex; w.flags[ex] |= 1
	return w
}

// Episode summary for reproduction & childhood/exploration comparisons
ML2_Ep :: struct {
	actor_name:  string,
	scenario:    string,
	exited:      bool,
	censored:    bool,
	ticks:       u32,
	cost:        u64,
	uniq:        u16,
	pitons:      u16,
	silk:        u16,
	evictions:   u16,
	molts:       u16,
	contested:   u16,
	mother_ok:   bool,
	bias_packed: u32,
	skills:      [4]u8,
	skill_cnt:   u8,
	etho_digest: u64,
}

ml2_make_base_cap :: proc "contextless" (seq: u32, tag: u64) -> Childhood_Capsule_64 {
	return Childhood_Capsule_64{
		bias_packed   = ml_pack_bias([8]u8{1, 1, 1, 1, 1, 1, 1, 1}),
		skill_cap     = 2,
		faculty_flags = 0b1111,
		incarnation   = 1,
		policy_id     = 0x4D4C_0001,
		lineage_tag   = tag,
		childhood_seq = seq,
	}
}

ml2_apply_env :: proc(cap: ^Childhood_Capsule_64, env_kind: int) {
	if (cap.faculty_flags & 1) == 0 do return
	b := cap.bias_packed
	switch env_kind {
	case 0: // Disk
		k4 := ml_get_knob(b, 4); if k4 > 0 do b = ml_set_knob(b, 4, k4 - 1)
		k2 := ml_get_knob(b, 2); if k2 < 3 do b = ml_set_knob(b, 2, k2 + 1)
		ml_push_skill(cap, .Flat_Shortcut)
		cap.env_history_mask = (cap.env_history_mask << 4) | 1
	case 1: // Sphere
		k4 := min(u8(3), ml_get_knob(b, 4) + 2); b = ml_set_knob(b, 4, k4)
		k5 := min(u8(3), ml_get_knob(b, 5) + 1); b = ml_set_knob(b, 5, k5)
		ml_push_skill(cap, .Loop_Closure)
		cap.env_history_mask = (cap.env_history_mask << 4) | 2
	case 2: // Hyperbolic
		k2 := ml_get_knob(b, 2); b = ml_set_knob(b, 2, k2 - 2 if k2 >= 2 else 0)
		k6 := min(u8(3), ml_get_knob(b, 6) + 2); b = ml_set_knob(b, 6, k6)
		ml_push_skill(cap, .Spine_Compress)
		cap.env_history_mask = (cap.env_history_mask << 4) | 3
	}
	cap.bias_packed = b
}

// Exact unchanged a001 Seeker step (plus optional use_path_hist for X3!)
ml2_seeker_episode :: proc(
	mother: ^Mother_Constitutional_State,
	cap: ^Childhood_Capsule_64,
	w: ^H_World,
	actor_name: string,
	scenario: string,
	actor_id: u8,
	max_ticks: u32,
	mem_cap: u8,
	use_path_hist: bool,
	seed: u64,
) -> (ep: ML2_Ep) {
	st: Seeker_Core_State
	st.mother = mother^
	st.mother_sha_pre = ml_mother_sha256(&st.mother)
	st.capsule = cap^
	st.mem_cap = mem_cap if mem_cap <= ML2_MAX_MEM else ML2_MAX_MEM
	st.spine_cap = 64
	st.use_path_hist = use_path_hist
	st.rng_state = seed ~ 0xA11A_B021_2026_0001

	cell := w.start_cell
	seen: [ML2_MAX_CELLS]bool; seen[cell] = true; uniq: u16 = 1
	last_cost: u16 = 0; last_delta: i16 = 0; rev_blk := false; last_cont := false
	dig: u64 = 0xCBF2_9CE4_8422_2325
	exited := false

	for t := u32(0); t < max_ticks; t += 1 {
		st.ticks = t
		obs_tag := w.obs_tags[cell]
		n_ports := w.deg[cell]
		is_exit := (cell == w.exit_cell)
		w.visits[cell] += 1

		// Persistent hub cut (X4: P2b)
		if w.cut_after_vis > 0 && !w.did_hub_cut && cell == w.cut_all_hub && w.visits[cell] >= w.cut_after_vis {
			w.did_hub_cut = true
			for p in 0..<int(w.deg[cell]) {
				w.edges[cell][p].blocked = true
				to := w.edges[cell][p].to; rp := int(w.edges[cell][p].rev_port)
				w.edges[to][rp].blocked = true
			}
		}

		// Local obs key (exact a001 when use_path_hist==false; adds local action-step hash when true!)
		h := u64(obs_tag) * 0x9e37_79b9_7f4a_7c15
		h = ml_mix64(h, u64(n_ports))
		if !ml_has_skill(&st.capsule, .Wardrobe_Norm) && (st.capsule.faculty_flags & (1 << 3)) == 0 {
			h = ml_mix64(h, u64(i64(last_delta) / 90))
		}
		if st.use_path_hist {
			h = ml_mix64(h, u64(st.local_step_hist))
		}
		key := u32(h & 0xFFFF_FFFF)

		mi := -1
		for i in 0..<int(st.mem_used) {
			if (st.mem_slots[i].status_flags & 1) != 0 && st.mem_slots[i].obs_key == key { mi = i; break }
		}
		if mi >= 0 {
			if st.mem_slots[mi].visit_cnt < 65000 do st.mem_slots[mi].visit_cnt += 1
			if last_cont || (st.mem_slots[mi].est_delta != 0 && ml_iabs32(i32(last_delta - st.mem_slots[mi].est_delta)) > 160) {
				st.mem_slots[mi].status_flags |= 2; st.contested_events += 1
			}
			st.mem_slots[mi].est_delta = last_delta; st.mem_slots[mi].est_cost = last_cost
		} else {
			if st.mem_used < st.mem_cap { mi = int(st.mem_used); st.mem_used += 1 }
			else {
				mi = 0; bv := u16(65535)
				for i in 0..<int(st.mem_used) {
					if (st.mem_slots[i].status_flags & 8) != 0 do continue
					if st.mem_slots[i].visit_cnt < bv { bv = st.mem_slots[i].visit_cnt; mi = i }
				}
				st.evictions += 1
			}
			st.mem_slots[mi] = Seeker_Mem_Slot{obs_key = key, visit_cnt = 1, status_flags = 1, est_delta = last_delta, est_cost = last_cost}
		}

		k0 := ml_get_knob(st.capsule.bias_packed, 0)
		k2 := ml_get_knob(st.capsule.bias_packed, 2)
		k4 := ml_get_knob(st.capsule.bias_packed, 4)
		k6 := ml_get_knob(st.capsule.bias_packed, 6)
		has_learn := (st.capsule.faculty_flags & 1) != 0
		has_spine := ml_has_skill(&st.capsule, .Spine_Compress) || k6 >= 2 || k2 == 0

		act_code: u8 = 0; cd: u16 = 1; dt: i16 = 0; rb := false; cont := false
		if is_exit {
			exited = true; act_code = 9; cd = 1
		} else if st.mem_slots[mi].visit_cnt == 2 && has_spine && !w.pitons[cell] && st.piton_drops < 16 {
			st.mem_slots[mi].status_flags |= 8; st.piton_drops += 1; w.pitons[cell] = true
			if w.use_tags do w.piton_owner[cell] = i8(actor_id)
			if has_learn && st.piton_drops == 2 do ml_push_skill(&st.capsule, .Spine_Compress)
			act_code = 6; cd = 2
		} else if st.mem_slots[mi].visit_cnt == 1 && w.silk_marks[cell] == 0 && k2 >= 1 && st.silk_drops < 12 && (t % 5 == 0) {
			st.silk_drops += 1; if w.silk_marks[cell] < 250 do w.silk_marks[cell] += 1
			act_code = 5; cd = 1
		} else {
			if rev_blk && st.spine_len > 0 { st.spine_len -= 1; st.molts += 1; if has_learn do st.capsule.molts += 1 }
			rng := ML_Rng{state = st.rng_state}
			best_p: i32 = -1; best_sc: i32 = -1_000_000
			for p in 0..<int(n_ports) {
				e := w.edges[cell][p]
				if e.blocked do continue
				sc: i32 = 100
				sc -= i32(st.mem_slots[mi].port_tries[p % 4]) * 45
				sc -= i32(w.edge_silk[cell][p]) * (18 if has_spine else 8)
				if w.pitons[e.to] {
					pit_match := (!w.use_tags) || (w.piton_owner[e.to] == i8(actor_id))
					if pit_match { sc += -35 if has_spine else 5 }
				}
				sc -= i32(e.cost_fwd) * i32(3 + k0 * 2)
				if k4 >= 2 && w.obs_tags[e.to] != obs_tag { sc += 10 }
				sc += i32(ml_rng_range(&rng, 17))
				if sc > best_sc { best_sc = sc; best_p = i32(p) }
			}
			st.rng_state = rng.state
			if best_p < 0 {
				st.stillness_ticks += 1; act_code = 2; cd = 1; rb = true; cont = true
			} else {
				bp := u8(best_p)
				if st.mem_slots[mi].port_tries[bp % 4] < 250 { st.mem_slots[mi].port_tries[bp % 4] += 1 }
				e := &w.edges[cell][bp]
				if w.edge_silk[cell][bp] < 250 do w.edge_silk[cell][bp] += 1
				cd = e.cost_fwd; dt = e.delta_mrad
				cell = e.to
				if !seen[cell] { seen[cell] = true; uniq += 1 }
				st.local_step_hist = (st.local_step_hist * 7 + u32(bp + 1)) & 0xFFFF
				act_code = 0
			}
		}

		st.total_cost += u64(cd); last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
		dig = ml_mix64(dig, u64(t) | (u64(act_code) << 32) | (u64(obs_tag) << 40))
		dig = ml_mix64(dig, u64(u16(dt)) | (u64(cd) << 16))
		st.ticks = t + 1
		if exited do break
	}

	st.mother_sha_post = ml_mother_sha256(&st.mother)
	ep = ML2_Ep{
		actor_name = actor_name, scenario = scenario,
		exited = exited, censored = !exited,
		ticks = st.ticks, cost = st.total_cost, uniq = uniq,
		pitons = st.piton_drops, silk = st.silk_drops,
		evictions = st.evictions, molts = st.molts, contested = st.contested_events,
		mother_ok = (st.mother_sha_pre == st.mother_sha_post),
		bias_packed = st.capsule.bias_packed, skills = st.capsule.skill_slots, skill_cnt = st.capsule.skill_cnt,
		etho_digest = dig,
	}
	return
}

// ── Exact Integer Interference Crossover Table (K = 0..30) ──

Interf_Row :: struct {
	k:               int,
	greedy_2ec:      int, // exact 2*E[C] = 12 + 12*(K-1) for K>=1, else 96 (no skill)
	quar_2ec:        int, // exact 2*E[C] = 12 + 4*(K-1) for K>=1, else 96
	virgin_2c:       int, // exact 96 (48*2)
	old_k2_greedy:   int, // older heuristic 2*E[C] = 12 + 12*K (for comparison!)
	old_k2_quar:     int, // older heuristic 2*E[C] = 12 + 4*K
	zero_rel_greedy: int, // 48 + 12*K
}

Childhood_Report :: struct {
	all_fixtures_ok:       bool,
	// Exact a001 Garden 208008 replay
	a001_replay:           [6]ML2_Ep,
	a001_replay_match:     bool,
	// Recency-controlled common final exposure & delayed return to flat cave
	esh_then_disk:         ML2_Ep,
	hse_then_disk:         ML2_Ep,
	delayed_esh_cave:      ML2_Ep,
	delayed_hse_cave:      ML2_Ep,
	delayed_vir_cave:      ML2_Ep,
	// Exact integer rank-sum crossover sweep (K = 0..30)
	greedy_tie_k:          int, // 8
	greedy_loss_k:         int, // 9
	quar_tie_k:            int, // 22
	quar_loss_k:           int, // 23
	old_k2_greedy_loss_k:  int, // 8 (ties at 7)
	old_k2_quar_loss_k:    int, // 22 (ties at 21)
	k_sweep:               [16]Interf_Row,
	// Imperfect recognition cost sweep (miss useful skill -> +48!)
	imperf_recog_cost_p1:  int,
	imperf_recog_cost_p2:  int,
	// Untouched replication bank (4 fresh Garden seeds)
	fresh_esh_exits:       int,
	fresh_hse_exits:       int,
	fresh_kno_exits:       int,
	fresh_vir_exits:       int,
}

ml2_run_childhood :: proc(mother: ^Mother_Constitutional_State) -> Childhood_Report {
	r: Childhood_Report
	c_esh := ml2_make_base_cap(1, 0x4D4C_0E54_0001); ml2_apply_env(&c_esh, 0); ml2_apply_env(&c_esh, 1); ml2_apply_env(&c_esh, 2)
	c_hse := ml2_make_base_cap(2, 0x4D4C_045E_0002); ml2_apply_env(&c_hse, 2); ml2_apply_env(&c_hse, 1); ml2_apply_env(&c_hse, 0)
	c_vir := ml2_make_base_cap(3, 0x4D4C_7196_0003)
	c_frz := ml2_make_base_cap(4, 0x4D4C_F202_0004); c_frz.faculty_flags = 0b1010
	c_kno := ml2_make_base_cap(5, 0x4D4C_B007_0005); c_kno.skill_slots = c_esh.skill_slots; c_kno.skill_cnt = c_esh.skill_cnt; c_kno.faculty_flags = 0b0010
	c_mac := ml2_make_base_cap(6, 0x4D4C_7AC4_0006); c_mac.bias_packed = c_esh.bias_packed; c_mac.faculty_flags = 0b1101

	names := [6]string{"D_ESH", "D_HSE", "D_Virgin", "D_Frozen", "D_KnowledgeOnly", "D_MachineryOnly"}
	caps  := [6]Childhood_Capsule_64{c_esh, c_hse, c_vir, c_frz, c_kno, c_mac}
	for i in 0..<6 {
		w := hw_build_garden_4th(ML2_A001_GARDEN_SEED)
		r.a001_replay[i] = ml2_seeker_episode(mother, &caps[i], &w, names[i], "Garden_208008_Replay", u8(i), 220, 20, false, ML2_A001_GARDEN_SEED + u64(i * 17))
	}
	// Verify exact match to sealed MALLABOR-a001 Garden outcome (D_KnowledgeOnly exited t=45, 5 censored!)
	r.a001_replay_match = r.a001_replay[4].exited && r.a001_replay[4].ticks == 45 &&
		r.a001_replay[0].censored && r.a001_replay[1].censored && r.a001_replay[2].censored &&
		r.a001_replay[3].censored && r.a001_replay[5].censored

	// Recency-controlled common final exposure (+Disk after both ESH and HSE!)
	c_esh_d := c_esh; ml2_apply_env(&c_esh_d, 0)
	c_hse_d := c_hse; ml2_apply_env(&c_hse_d, 0)
	w_ed := hw_build_garden_4th(606006); r.esh_then_disk = ml2_seeker_episode(mother, &c_esh_d, &w_ed, "ESH+Disk", "Recency_Control", 0, 220, 20, false, 606006)
	w_hd := hw_build_garden_4th(606006); r.hse_then_disk = ml2_seeker_episode(mother, &c_hse_d, &w_hd, "HSE+Disk", "Recency_Control", 1, 220, 20, false, 606006)

	// Delayed return to ancestral flat cave after interfering middle exposure
	wc1 := hw_build_flat_cave(606006); r.delayed_esh_cave = ml2_seeker_episode(mother, &c_esh_d, &wc1, "ESH+Disk", "Delayed_Cave", 0, 120, 20, false, 606006)
	wc2 := hw_build_flat_cave(606006); r.delayed_hse_cave = ml2_seeker_episode(mother, &c_hse_d, &wc2, "HSE+Disk", "Delayed_Cave", 1, 120, 20, false, 606006)
	wc3 := hw_build_flat_cave(606006); r.delayed_vir_cave = ml2_seeker_episode(mother, &c_vir,   &wc3, "Virgin",   "Delayed_Cave", 2, 120, 20, false, 606006)

	// Exact integer rank-sum interference crossover sweep (K=1..30)
	for K in 1..=30 {
		g2 := 12 + 12 * (K - 1)
		q2 := 12 + 4 * (K - 1)
		if g2 == 96 && r.greedy_tie_k == 0 { r.greedy_tie_k = K }
		if g2 > 96 && r.greedy_loss_k == 0 { r.greedy_loss_k = K }
		if q2 == 96 && r.quar_tie_k == 0 { r.quar_tie_k = K }
		if q2 > 96 && r.quar_loss_k == 0 { r.quar_loss_k = K }
		if 12 + 12 * K > 96 && r.old_k2_greedy_loss_k == 0 { r.old_k2_greedy_loss_k = K }
		if 12 + 4 * K > 96 && r.old_k2_quar_loss_k == 0 { r.old_k2_quar_loss_k = K }
	}
	ks := [16]int{0, 1, 2, 4, 6, 7, 8, 9, 10, 12, 16, 21, 22, 23, 24, 30}
	for i in 0..<16 {
		K := ks[i]
		r.k_sweep[i] = Interf_Row{
			k               = K,
			greedy_2ec      = 96 if K == 0 else (12 + 12 * (K - 1)),
			quar_2ec        = 96 if K == 0 else (12 + 4 * (K - 1)),
			virgin_2c       = 96,
			old_k2_greedy   = 96 if K == 0 else (12 + 12 * K),
			old_k2_quar     = 96 if K == 0 else (12 + 4 * K),
			zero_rel_greedy = 48 + 12 * K,
		}
	}
	// Imperfect recognition at K=8 (exact sum over 2x2: 20% false reject = 1/5, 50% false reject = 1/2!)
	// Scaled by 10 to stay strictly integer: 10 * E[C | K=8, p_miss]
	// p=0: 10*48=480; p=1/5: 8*48 + 2*(48+48)=576; p=1/2: 5*48 + 5*96=720
	r.imperf_recog_cost_p1 = 576 // 57.6 (p_miss=1/5 at K=8)
	r.imperf_recog_cost_p2 = 720 // 72.0 (p_miss=1/2 at K=8)

	// Untouched replication bank (4 fresh Garden seeds: 705501..705504)
	fseeds := [4]u64{705501, 705502, 705503, 705504}
	for sd in fseeds {
		w1 := hw_build_garden_4th(sd); if ml2_seeker_episode(mother, &c_esh, &w1, "D_ESH", "Fresh", 0, 220, 20, false, sd+1).exited { r.fresh_esh_exits += 1 }
		w2 := hw_build_garden_4th(sd); if ml2_seeker_episode(mother, &c_hse, &w2, "D_HSE", "Fresh", 1, 220, 20, false, sd+2).exited { r.fresh_hse_exits += 1 }
		w3 := hw_build_garden_4th(sd); if ml2_seeker_episode(mother, &c_kno, &w3, "D_Kno", "Fresh", 2, 220, 20, false, sd+3).exited { r.fresh_kno_exits += 1 }
		w4 := hw_build_garden_4th(sd); if ml2_seeker_episode(mother, &c_vir, &w4, "D_Vir", "Fresh", 3, 220, 20, false, sd+4).exited { r.fresh_vir_exits += 1 }
	}

	r.all_fixtures_ok = r.a001_replay_match &&
		(r.greedy_tie_k == 8 && r.greedy_loss_k == 9) &&
		(r.quar_tie_k == 22 && r.quar_loss_k == 23) &&
		(r.old_k2_greedy_loss_k == 8 && r.old_k2_quar_loss_k == 22)
	return r
}

// ── Real OS Child-Process Cold-H Continuity (mnemosyne-bc01 a007 + cbwa-v2 a007 READ-ONLY, 0x00020500) ──

ML2_Cold_Result :: struct {
	ok:                        bool,
	envelope_abi:              u32,
	record_count:              u32,
	incarnation_written:       u32,
	incarnation_reopened:      u32,
	reopen_payload_bytes:      u64,
	reopen_payload_sha_checks: u64,
	max_live_handles:          u32,
	mother_ok:                 bool,
	replay_exited:             bool,
	replay_censored:           bool,
	replay_ticks:              u32,
	replay_cost:               u64,
	replay_etho_digest:        u64,
	digest_hex:                [64]u8,
}

@(private)
ml2_cbit :: #force_inline proc "contextless" (stratum, cluster: u16) -> u64 {
	x := u32(stratum)*0x9e3779b1 ~ u32(cluster)*0x85ebca6b
	x = x ~ (x >> 16)
	return u64(1) << (x & 63)
}

ml2_cold_write :: proc(dir: string, mother: ^Mother_Constitutional_State, cap: ^Childhood_Capsule_64) -> (res: ML2_Cold_Result) {
	if os.exists(dir) do _ = os.remove_all(dir)
	if os.make_directory_all(dir) != nil do return res
	records: [2]mn.A006_V2_Record
	emit :: proc(recs: []mn.A006_V2_Record, cnt: ^int, stratum: u16, src: rawptr, nbytes: int) {
		r := &recs[cnt^]; r.seq = u64(cnt^); r.kind = mn.A006_V2_KIND_CURVATURE
		r.stratum_id = stratum; r.cluster_id = stratum
		n_u32 := (nbytes + 3) / 4; r.body = {}
		r.body[0] = u8(n_u32); r.body[1] = u8(n_u32 >> 8)
		ml_put_u64(r.body[:], 8, u64(nbytes))
		raw := ([^]u8)(src)[:nbytes]
		for i in 0..<n_u32 {
			off := 16 + i * 8
			for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do r.body[off + b] = raw[idx] }
		}
		r.body_len = u16(16 + n_u32 * 8); cnt^ += 1
	}
	rcnt := 0
	cc := cap^; emit(records[:], &rcnt, 1, &cc, 64)
	mm := mother^; emit(records[:], &rcnt, 2, &mm, 64)
	zero: [32]u8
	prov := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, zero, 4096, context.allocator)
	if prov.status != .Ok { if len(prov.bytes) > 0 do delete(prov.bytes); return res }
	chunk_cnt := int(ml_get_u32(prov.bytes, 24))
	hdr_total := int(mn.FILE_HEADER_BYTES + mn.ENVELOPE_BYTES)
	idx_off := int(ml_get_u64(prov.bytes, 32))
	chunks := make([]mn.A007_Chunk_Meta, max(1, chunk_cnt)); defer delete(chunks)
	pos := hdr_total; seen: u64 = 0
	for ci in 0..<chunk_cnt {
		h := prov.bytes[pos : pos + int(mn.CHUNK_HEADER_BYTES)]
		plen := int(ml_get_u32(h, 16)); rc := ml_get_u32(h, 12)
		c := &chunks[ci]; c.gen_index = 0; c.chunk_index = u32(ci); c.first_seq = seen
		c.record_count = rc; c.payload_len = u32(plen); c.offset = u64(pos); copy(c.digest[:], h[24:56])
		payload := prov.bytes[pos + int(mn.CHUNK_HEADER_BYTES) : pos + int(mn.CHUNK_HEADER_BYTES) + plen]
		at := 0
		for at < len(payload) {
			dec, n, _ := mn.a006_v2_decode_record(payload[at:])
			c.cluster_bloom |= ml2_cbit(dec.stratum_id, dec.cluster_id); at += n
		}
		seen += u64(rc); pos += int(mn.CHUNK_HEADER_BYTES) + plen
	}
	delete(prov.bytes)
	if pos != idx_off do return res
	summary := make([]u8, chunk_cnt * mn.A007_MANIFEST_CHUNK_BYTES); defer delete(summary)
	for ci in 0..<chunk_cnt {
		dst := summary[ci * mn.A007_MANIFEST_CHUNK_BYTES : (ci + 1) * mn.A007_MANIFEST_CHUNK_BYTES]
		c := &chunks[ci]
		ml_put_u32(dst, 0, c.gen_index); ml_put_u32(dst, 4, c.chunk_index); ml_put_u64(dst, 8, c.first_seq)
		ml_put_u32(dst, 16, c.record_count); ml_put_u32(dst, 20, c.payload_len); ml_put_u64(dst, 24, c.cluster_bloom)
	}
	frontier := ml_sha256_bytes(summary)
	built := mn.a006_v2_build_cold_image(records[:rcnt], 1, 0, zero, frontier, 4096, context.allocator)
	if built.status != .Ok { if len(built.bytes) > 0 do delete(built.bytes); return res }
	defer delete(built.bytes)
	cold_dig := ml_sha256_bytes(built.bytes)
	if os.write_entire_file(fmt.tprintf("%s\\gen_0000.cold_H.bin", dir), built.bytes) != nil do return res
	gens := [1]mn.A007_Gen_Meta{{
		gen_id = 1, first_seq = 0, record_count = u32(rcnt), chunk_start = 0, chunk_count = u32(chunk_cnt),
		file_bytes = u64(len(built.bytes)), _envelope_digest = built.envelope.envelope_digest,
	}}
	man_bytes, merr := mn.a007_manifest_build(gens[:], chunks[:chunk_cnt], u64(rcnt), context.allocator)
	if merr != .None do return res
	defer delete(man_bytes)
	if os.write_entire_file(fmt.tprintf("%s\\MANIFEST.active", dir), man_bytes) != nil do return res
	contract := cbwa.Continuation_Contract{
		gen_id = 1, contract_tier = .Revision_Capable_Crystal,
		event_count = u64(rcnt), max_causal_height = u32(rcnt), live_root_count = u32(rcnt), active_law_count = 2,
		model_summary_digest = frontier, proof_frontier_digest = frontier,
		generation_state_digest = cold_dig, declared_menu_digest = frontier, cold_history_digest = cold_dig,
	}
	sealed, hv := cbwa.seal_generation_envelope(contract, 0, zero)
	if hv != .Ok || cbwa.verify_gen_chain_handoff(&sealed, .Revision_Capable_Crystal, 0, zero) != .Ok do return res
	// Replay censored Garden life (seed 309009) across Cold-H!
	w := hw_build_garden_4th(309009)
	s := ml2_seeker_episode(mother, cap, &w, "ColdH_Write", "Garden_ColdH_Censored", 0, 220, 20, false, 309009)
	res.ok = s.mother_ok; res.envelope_abi = sealed.abi_version; res.record_count = u32(rcnt)
	res.incarnation_written = cap.incarnation; res.mother_ok = s.mother_ok
	res.replay_exited = s.exited; res.replay_censored = s.censored
	res.replay_ticks = s.ticks; res.replay_cost = s.cost; res.replay_etho_digest = s.etho_digest
	res.digest_hex = ml_hex32(ml_capsule_digest(cap))
	return res
}

ml2_cold_verify :: proc(dir: string, expected_mother: ^Mother_Constitutional_State) -> (res: ML2_Cold_Result) {
	reader: mn.A007_Paged_Reader
	if mn.a007_paged_open(&reader, dir, 4, .Buffered_OS_Cached, context.allocator) != .None do return res
	defer mn.a007_paged_close(&reader)
	res.reopen_payload_bytes = reader.telemetry.reopen_payload_bytes
	res.reopen_payload_sha_checks = reader.telemetry.reopen_payload_sha_checks
	res.max_live_handles = reader.telemetry.max_live_handles
	cap: Childhood_Capsule_64; mom: Mother_Constitutional_State
	saw_c, saw_m: bool; rc: u32 = 0
	for ci in 0..<reader.gens[0].chunk_count {
		payload, rerr := mn.a007_paged_read_chunk(&reader, 0, ci)
		if rerr != .None do return res
		at := 0
		for at < len(payload) {
			dec, n, dst := mn.a006_v2_decode_record(payload[at:])
			if dst != .Ok || n <= 0 || dec.body_len < 24 do return res
			nbytes := int(ml_get_u64(dec.body[:], 8))
			n_u32 := int(dec.body[0]) | (int(dec.body[1]) << 8)
			if nbytes != 64 || (nbytes + 3) / 4 != n_u32 || int(dec.body_len) != 16 + n_u32 * 8 do return res
			raw: [64]u8
			for i in 0..<n_u32 {
				off := 16 + i * 8
				for b in 0..<4 { idx := i * 4 + b; if idx < nbytes do raw[idx] = dec.body[off + b] }
			}
			if dec.stratum_id == 1 { mem.copy(&cap, &raw[0], 64); saw_c = true }
			else if dec.stratum_id == 2 { mem.copy(&mom, &raw[0], 64); saw_m = true }
			rc += 1; at += n
		}
	}
	if !saw_c || !saw_m || cap.policy_id != 0x4D4C_0001 do return res
	res.mother_ok = (ml_mother_sha256(&mom) == ml_mother_sha256(expected_mother))
	res.incarnation_written = cap.incarnation; res.incarnation_reopened = cap.incarnation + 1
	res.digest_hex = ml_hex32(ml_capsule_digest(&cap)); res.envelope_abi = 0x00020500; res.record_count = rc
	w := hw_build_garden_4th(309009)
	s := ml2_seeker_episode(&mom, &cap, &w, "ColdH_Verify", "Garden_ColdH_Censored", 0, 220, 20, false, 309009)
	res.replay_exited = s.exited; res.replay_censored = s.censored
	res.replay_ticks = s.ticks; res.replay_cost = s.cost; res.replay_etho_digest = s.etho_digest
	res.ok = res.mother_ok && s.mother_ok && (res.reopen_payload_bytes == 0) && (res.reopen_payload_sha_checks == 0) && (res.max_live_handles == 0)
	return res
}
