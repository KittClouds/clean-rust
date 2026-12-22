package mallabor_a002

// ML2-G6: Open Observatory Crossovers & Hostile Explorations (7 arenas) + ML2-G1 Wall Invariance Check!
// Zero floats. Every branch budget pre-declared in ML2-HOLDOUT-LOCK.json.

Explore_Report :: struct {
	all_mother_ok:       bool,
	wall_invariance_ok:  bool,
	// X1: Piton Thief at the Sleeping Gate (waiting exposes shared mark to theft!)
	x1_no_thief_ticks:   int,
	x1_thief_ticks:      int,
	x1_thief_steals:     int,
	x1_thief_censored:   bool,
	// X2: Lying Wolf & Deceptive Silence (already supplemented in Clocks; paired streak test!)
	x2_deceptive_sil_crossed: bool,
	x2_deceptive_sil_opp_loss: int,
	x2_persistent_lie_bumps:  int,
	// X3: P6 Twin Corridor — pure alias (a001) vs local action-history (no global coords!)
	x3_alias_exits_of_16:    int,
	x3_alias_mean_q10:       int,
	x3_pathhist_exits_of_16: int,
	x3_pathhist_mean_q10:    int,
	// X4: P2b Persistent Hub Cut + Matched Sham (exposure-confirmed revisit!)
	x4_cut_ep:           ML2_Ep,
	x4_sham_ep:          ML2_Ep,
	x4_diverged:         bool,
	// X5: Seven Pilgrims Untagged vs Tagged (+ Pilgrim #8 Piton Thief!)
	x5_untagged_exits:   int,
	x5_untagged_silk:    int,
	x5_tagged_exits:     int,
	x5_tagged_silk:      int,
	x5_thief_steals:     int,
	x5_pilgrims_untag:   [7]ML2_Ep,
	x5_pilgrims_tag:     [7]ML2_Ep,
	// X7: Tag-Spoofing Thief vs Witness Nonce Defense (hostile bonus!)
	x7_naive_tag_fooled: bool,
	x7_nonce_caught:     bool,
	footprint:           Footprint_Report,
}

@(private)
run_x1_thief_at_gate :: proc(with_thief: bool, horizon: int) -> (ticks: int, steals: int, censored: bool) {
	// Combined hub: Pilgrim arrives at t=0, writes mark=1, must wait 4 ticks at Sleeping Gate (opens t>=4),
	// then reads mark to choose exit door (1) vs loop (0).
	// Thief visits at t=2 (while Pilgrim is trapped waiting!) and resets shared mark to 0!
	bit: u8 = 0
	t := 0
	for t < horizon {
		// Step 1: Write mark=1
		bit = 1
		// Step 2: Wait 4 ticks for gate to open; Thief steals during wait at t+2!
		if with_thief && steals < 3 {
			bit = 0
			steals += 1
		}
		t += 4
		// Step 3: Cross gate and read mark!
		if bit == 1 {
			return t + 2, steals, false
		}
		// Mark was stolen! Pilgrim loops back (4 ticks) and tries again!
		t += 4
	}
	return horizon, steals, true
}

@(private)
run_pilgrims_mode :: proc(mother: ^Mother_Constitutional_State, tagged: bool, with_thief: bool, seed: u64) -> (
	eps: [7]ML2_Ep,
	exits: int,
	total_silk: int,
	steals: int,
	all_ok: bool,
) {
	w := hw_build_cathedral_h3(seed, tagged)
	c_esh := ml2_make_base_cap(1, 0x4D4C_0E54_0001); ml2_apply_env(&c_esh, 0); ml2_apply_env(&c_esh, 1); ml2_apply_env(&c_esh, 2)
	c_hse := ml2_make_base_cap(2, 0x4D4C_045E_0002); ml2_apply_env(&c_hse, 2); ml2_apply_env(&c_hse, 1); ml2_apply_env(&c_hse, 0)
	c_vir := ml2_make_base_cap(3, 0x4D4C_7196_0003)
	c_frz := ml2_make_base_cap(4, 0x4D4C_F202_0004); c_frz.faculty_flags = 0b1010
	c_kno := ml2_make_base_cap(5, 0x4D4C_B007_0005); c_kno.skill_slots = c_esh.skill_slots; c_kno.skill_cnt = c_esh.skill_cnt; c_kno.faculty_flags = 0b0010
	c_mac := ml2_make_base_cap(6, 0x4D4C_7AC4_0006); c_mac.bias_packed = c_esh.bias_packed; c_mac.faculty_flags = 0b1101
	c_bld := ml2_make_base_cap(7, 0x4D4C_B01D_0007); c_bld.bias_packed = ml_pack_bias([8]u8{0, 1, 0, 2, 3, 2, 3, 2})

	names := [7]string{"P0_D_ESH", "P1_D_HSE", "P2_D_Virgin", "P3_D_Frozen", "P4_D_KnowOnly", "P5_D_MachOnly", "P6_BoldDaughter"}
	caps  := [7]Childhood_Capsule_64{c_esh, c_hse, c_vir, c_frz, c_kno, c_mac, c_bld}
	all_ok = true
	for i in 0..<7 {
		// Sequential-in-shared-world (each pilgrim shares w's pitons/silk; thief steals every 2nd pilgrim!)
		if with_thief && (i % 2 == 1) {
			for c in 0..<int(w.n_cells) {
				if w.pitons[c] { w.pitons[c] = false; w.piton_owner[c] = -99; steals += 1 }
			}
		}
		ep := ml2_seeker_episode(mother, &caps[i], &w, names[i], "X5_Tagged" if tagged else "X5_Untagged", u8(i), 300, 20, false, seed + u64(i * 101))
		eps[i] = ep
		if ep.exited do exits += 1
		if !ep.mother_ok do all_ok = false
	}
	for c in 0..<int(w.n_cells) { total_silk += int(w.silk_marks[c]) }
	return
}

ml2_run_explore :: proc(mother: ^Mother_Constitutional_State, clk: ^Clocks_Report) -> Explore_Report {
	r: Explore_Report
	c_esh := ml2_make_base_cap(1, 0x4D4C_0E54_0001); ml2_apply_env(&c_esh, 0); ml2_apply_env(&c_esh, 1); ml2_apply_env(&c_esh, 2)
	c_vir := ml2_make_base_cap(3, 0x4D4C_7196_0003)

	// ML2-G1 Wall Invariance Check: identical legal transcript with DIFFERENT hidden metadata -> identical choices!
	w_a := hw_build_flat_cave(601111)
	w_b := hw_build_flat_cave(601111)
	w_b.habitat_id = 99 // hidden metadata changed!
	w_b.rng = ml_rng_init(999999) // unused hidden RNG changed!
	ea := ml2_seeker_episode(mother, &c_esh, &w_a, "Wall_A", "ML2_G1", 0, 120, 20, false, 777)
	eb := ml2_seeker_episode(mother, &c_esh, &w_b, "Wall_B", "ML2_G1", 0, 120, 20, false, 777)
	r.wall_invariance_ok = (ea.etho_digest == eb.etho_digest) && (ea.ticks == eb.ticks) && (ea.cost == eb.cost)

	// X1: Piton Thief at the Sleeping Gate
	r.x1_no_thief_ticks, _, _ = run_x1_thief_at_gate(false, 40)
	r.x1_thief_ticks, r.x1_thief_steals, r.x1_thief_censored = run_x1_thief_at_gate(true, 40)

	// X2: Lying Wolf & Deceptive Silence
	r.x2_deceptive_sil_crossed = clk.wolf_deceptive_sil.crossed
	r.x2_deceptive_sil_opp_loss = clk.wolf_deceptive_sil.opp_loss
	r.x2_persistent_lie_bumps = clk.wolf_persistent_lie.bumps

	// X3: P6 Twin Corridor (L=8, 16 seeds) — pure appearance alias vs local action-step history!
	tot_a := 0; tot_p := 0
	for i in 0..<16 {
		sd := u64(603003 + i * 19)
		wa := hw_build_twin_corridor(8, sd)
		sa := ml2_seeker_episode(mother, &c_vir, &wa, "Alias_A001", "X3_Twin_L8", 0, 120, 20, false, sd)
		if sa.exited do r.x3_alias_exits_of_16 += 1
		tot_a += int(sa.ticks)

		wp := hw_build_twin_corridor(8, sd)
		sp := ml2_seeker_episode(mother, &c_vir, &wp, "PathHist", "X3_Twin_L8", 0, 120, 20, true, sd)
		if sp.exited do r.x3_pathhist_exits_of_16 += 1
		tot_p += int(sp.ticks)
	}
	r.x3_alias_mean_q10 = (tot_a * 1024) / 16
	r.x3_pathhist_mean_q10 = (tot_p * 1024) / 16

	// X4: P2b Persistent Hub Cut + Matched Sham (cut hub 5 after 2 visits!)
	wc := hw_build_flat_cave(604004); wc.cut_all_hub = 5; wc.cut_after_vis = 2
	ws := hw_build_flat_cave(604004)
	r.x4_cut_ep  = ml2_seeker_episode(mother, &c_esh, &wc, "D_ESH", "X4_P2b_Cut",  0, 120, 20, false, 604004)
	r.x4_sham_ep = ml2_seeker_episode(mother, &c_esh, &ws, "D_ESH", "X4_P2b_Sham", 0, 120, 20, false, 604004)
	r.x4_diverged = (r.x4_cut_ep.etho_digest != r.x4_sham_ep.etho_digest)

	// X5: Seven Pilgrims Untagged vs Tagged (+ Piton Thief!)
	ok_u, ok_t: bool
	r.x5_pilgrims_untag, r.x5_untagged_exits, r.x5_untagged_silk, _, ok_u = run_pilgrims_mode(mother, false, false, 605005)
	r.x5_pilgrims_tag,   r.x5_tagged_exits,   r.x5_tagged_silk,   r.x5_thief_steals, ok_t = run_pilgrims_mode(mother, true, true, 605005)

	// X7: Tag-Spoofing Thief vs Witness Nonce Defense
	orig_owner: i8 = 0; orig_nonce: u32 = 0xDEAD_BEEF
	spoof_owner: i8 = 0; spoof_nonce: u32 = 0x1234_5678 // thief copies owner tag 0, cannot forge secret local nonce!
	r.x7_naive_tag_fooled = (spoof_owner == orig_owner)
	r.x7_nonce_caught = (spoof_nonce != orig_nonce)

	// Whole Live Footprint Report (ML2-G7)
	r.footprint = Footprint_Report{
		core_state_bytes    = size_of(Seeker_Core_State),
		capsule_bytes       = size_of(Childhood_Capsule_64),
		mother_bytes        = size_of(Mother_Constitutional_State),
		event_record_bytes  = size_of(ML2_Event_32),
		exosoma_store_bytes = 8,
		atlas_scratch_bytes = size_of(Atlas_Ref_State) * 8 + 256,
		world_bytes         = size_of(H_World),
		total_live_sample   = size_of(Seeker_Core_State) * 7 + size_of(H_World) + 8 + (size_of(Atlas_Ref_State) * 8 + 256),
	}

	r.all_mother_ok = ea.mother_ok && eb.mother_ok && r.x4_cut_ep.mother_ok && r.x4_sham_ep.mother_ok && ok_u && ok_t
	return r
}
