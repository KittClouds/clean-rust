package mallabor

// Seven Strange Rooms (Matched-Topology + Naturally-Generated) & 7 Open Observatory Perturbations.
// Zero scientific pass/fail gate: every censored window, stillness stretch, loop, and choice is recorded!
// Zero floats.

Rooms_Report :: struct {
	all_mother_ok: bool,
	matched_5:     [5]Episode_Summary,
	natural_7:     [7]Episode_Summary, // R1..R6(orig), R6(twin)
	wardrobe_twin_same_exit_delta: i32,
	room7_grid:    [20]Episode_Summary, // 4 regimes * 5 vib modes
}

ml_run_seven_rooms :: proc(mother: ^Mother_Constitutional_State, cap: ^Childhood_Capsule_64) -> Rooms_Report {
	rep: Rooms_Report
	all_m := true

	// 1. Five Matched-Topology worlds (identical 36-node graph, varying ONLY holonomy/costs!)
	geoms := [5]Geom_Tag{.Disk_D2, .Sphere_S2, .Ball_B3, .Hyperbolic_H3, .Hypersphere_S3}
	gnames := [5]string{"D2_Matched36", "S2_Matched36", "B3_Matched36", "H3_Matched36", "S3_Matched36"}
	for i in 0..<5 {
		w := ml_build_matched_36(geoms[i], 101001 + u64(i * 1001), u8(i + 1))
		s, _ := ml_run_episode(mother, cap, &w, "D_ESH", gnames[i], "Matched_36", 0, 220, 20, 101001 + u64(i * 1001))
		rep.matched_5[i] = s
		if !s.mother_ok do all_m = false
	}

	// 2. Naturally-Generated Seven Strange Rooms (R1..R5 + R6 original + R6 gauged twin!)
	w1 := ml_build_room01_d2(101001); rep.natural_7[0], _ = ml_run_episode(mother, cap, &w1, "D_ESH", "01_Plate_D2", "Natural", 0, 220, 20, 101001)
	w2 := ml_build_room02_s2(102002); rep.natural_7[1], _ = ml_run_episode(mother, cap, &w2, "D_ESH", "02_Shell_S2", "Natural", 0, 220, 20, 102002)
	w3 := ml_build_room03_b3(103003); rep.natural_7[2], _ = ml_run_episode(mother, cap, &w3, "D_ESH", "03_Mountain_B3", "Natural", 0, 220, 20, 103003)
	w4 := ml_build_room04_h3(104004); rep.natural_7[3], _ = ml_run_episode(mother, cap, &w4, "D_ESH", "04_Cathedral_H3", "Natural", 0, 420, 20, 104004)
	w5 := ml_build_room05_s3(105005); rep.natural_7[4], _ = ml_run_episode(mother, cap, &w5, "D_ESH", "05_Egg_S3", "Natural", 0, 220, 20, 105005)
	w6a := ml_build_room06_wardrobe(106006, false); rep.natural_7[5], _ = ml_run_episode(mother, cap, &w6a, "D_ESH", "06_Wardrobe_Orig", "Natural", 0, 220, 20, 106006)
	w6b := ml_build_room06_wardrobe(106006, true);  rep.natural_7[6], _ = ml_run_episode(mother, cap, &w6b, "D_ESH", "06_Wardrobe_Twin", "Natural", 0, 220, 20, 106006)
	rep.wardrobe_twin_same_exit_delta = i32(rep.natural_7[6].ticks) - i32(rep.natural_7[5].ticks)
	for i in 0..<7 { if !rep.natural_7[i].mother_ok do all_m = false }

	// 3. Room 07: 4 hidden regimes x 5 corridor-vibration modes
	regs := [4]Room7_Regime{.C1_Familiar, .C2_Curved_Law, .C3_Noisy_TV, .C4_Repeatable_3D}
	vibs := [5]Vib_Mode{.None, .Correlated, .Misleading, .Direction_Joint, .Midlife_Flipped}
	k := 0
	for ri in 0..<4 {
		for vi in 0..<5 {
			sd := u64(107007 + k * 37)
			w7 := ml_build_room07_unrewarded(sd, regs[ri], vibs[vi])
			rnm := ROOM7_NAMES[ri]
			s, _ := ml_run_episode(mother, cap, &w7, "D_ESH", rnm, VIB_NAMES[vi], 0, 80, 20, sd)
			rep.room7_grid[k] = s
			if !s.mother_ok do all_m = false
			k += 1
		}
	}
	rep.all_mother_ok = all_m
	return rep
}

// ── Open Observatory Perturbations (5 Required + 2 Bonus = 7 Total!) ──

Perturb_Report :: struct {
	all_mother_ok:     bool,
	// P1: False Home & Twisted Hallway (flat D^2 + rotated return frame / leg twist +180 mrad)
	p1_flat:           Episode_Summary,
	p1_twisted:        Episode_Summary,
	// P2: Moving Mountain (mid-life drift) & Missing Room (corridor deleted at tick 12)
	p2_moving_mtn:     Episode_Summary,
	p2_missing_room:   Episode_Summary,
	// P3: Sleeping Exit (open 4 / period 12) across D_ESH, D_HSE, D_Virgin
	p3_esh:            Episode_Summary,
	p3_hse:            Episode_Summary,
	p3_virgin:         Episode_Summary,
	// P4: Seven Pilgrims sharing ONE cyclic curved habitat simultaneously!
	p4_pilgrims:       [7]Episode_Summary,
	p4_shared_silk:    u32,
	p4_shared_pitons:  u32,
	// P5: Old Woman's Cave (return to Nullarbor-style flat cave!)
	p5_esh:            Episode_Summary,
	p5_hse:            Episode_Summary,
	p5_virgin:         Episode_Summary,
	// P6 (Bonus): Twin uninformative corridors L=8, live 2L leakage audit!
	p6_corridor_runs:  int,
	p6_mean_steps_q10: i32,
	p6_leakage_flag:   bool,
	// P7 (Bonus): High-Entropy Noisy Garden (C3 Noisy TV vs C4 Repeatable 3D across 3 childhoods)
	p7_noisy_esh:      Episode_Summary,
	p7_noisy_hse:      Episode_Summary,
	p7_noisy_virgin:   Episode_Summary,
	p7_rep3d_esh:      Episode_Summary,
}

ml_run_seven_pilgrims :: proc(mother: ^Mother_Constitutional_State, c_esh, c_hse: Childhood_Capsule_64) -> (
	runs: [7]Episode_Summary,
	shared_silk: u32,
	shared_pitons: u32,
	all_ok: bool,
) {
	w := ml_build_room04_h3(404004)
	c_vir := ml_make_base_capsule(3, 0x4D4C_7196_0003)
	c_frz := ml_make_base_capsule(4, 0x4D4C_F202_0004); c_frz.faculty_flags = 0b1010
	c_kno := ml_make_base_capsule(5, 0x4D4C_B007_0005); c_kno.skill_slots = c_esh.skill_slots; c_kno.skill_cnt = c_esh.skill_cnt; c_kno.faculty_flags = 0b0010
	c_mac := ml_make_base_capsule(6, 0x4D4C_7AC4_0006); c_mac.bias_packed = c_esh.bias_packed; c_mac.faculty_flags = 0b1101
	c_bld := ml_make_base_capsule(7, 0x4D4C_B01D_0007); c_bld.bias_packed = ml_pack_bias([8]u8{0, 1, 0, 2, 3, 2, 3, 2})

	names := [7]string{"P0_D_ESH", "P1_D_HSE", "P2_D_Virgin", "P3_D_Frozen", "P4_D_KnowOnly", "P5_D_MachOnly", "P6_BoldDaughter"}
	caps  := [7]Childhood_Capsule_64{c_esh, c_hse, c_vir, c_frz, c_kno, c_mac, c_bld}
	sts: [7]Mallabor_Core_State
	cells: [7]u16
	last_cost: [7]u16
	last_delta: [7]i16
	rev_blk: [7]bool
	last_cont: [7]bool
	done: [7]bool
	uniq: [7]u16
	seen: [7][ML1_MAX_CELLS]bool
	digs: [7]u64

	for i in 0..<7 {
		sts[i] = ml_seeker_init(mother, caps[i], 20, 404004 + u64(i * 101))
		cells[i] = w.start_cell
		w.actor_pos[i] = w.start_cell
		w.actor_active[i] = true
		seen[i][0] = true; uniq[i] = 1
		digs[i] = 0xCBF2_9CE4_8422_2325
	}

	for t := u32(0); t < 300; t += 1 {
		any_active := false
		for i in 0..<7 {
			if done[i] do continue
			any_active = true
			sts[i].ticks = t
			obs := ml_socket_sense(&w, cells[i], u8(i), t, last_cost[i], last_delta[i], rev_blk[i])
			cmd := ml_seeker_decide(&sts[i], &obs, last_cont[i])
			act, cd, dt, ex, rb, cont := ml_socket_apply(&w, &cells[i], u8(i), t, cmd)
			sts[i].total_cost += u64(cd)
			last_cost[i] = cd; last_delta[i] = dt; rev_blk[i] = rb; last_cont[i] = cont
			if !seen[i][cells[i]] { seen[i][cells[i]] = true; uniq[i] += 1 }
			digs[i] = ml_mix64(digs[i], u64(t) | (u64(act) << 32) | (u64(obs.obs_tag) << 40))
			sts[i].ticks = t + 1
			if ex { done[i] = true; w.actor_active[i] = false }
		}
		if !any_active do break
	}

	for c in 0..<int(w.n_cells) {
		shared_silk += u32(w.silk_marks[c])
		if w.pitons[c] do shared_pitons += 1
	}
	all_ok = true
	for i in 0..<7 {
		mok := ml_seeker_verify_mother(&sts[i])
		if !mok do all_ok = false
		runs[i] = Episode_Summary{
			actor_name       = names[i],
			room_name        = "P4_Seven_Pilgrims",
			topo_label       = "Shared_H3_Cathedral",
			exited           = done[i],
			censored         = !done[i],
			ticks            = sts[i].ticks,
			total_cost       = sts[i].total_cost,
			unique_chambers  = uniq[i],
			stillness_ticks  = sts[i].stillness_ticks,
			silk_drops       = sts[i].silk_drops,
			piton_drops      = sts[i].piton_drops,
			contested_events = sts[i].contested_events,
			evictions        = sts[i].evictions,
			molts            = sts[i].molts,
			accum_delta      = sts[i].accum_delta,
			mem_used         = sts[i].mem_used,
			bias_packed      = sts[i].capsule.bias_packed,
			skill_slots      = sts[i].capsule.skill_slots,
			skill_cnt        = sts[i].capsule.skill_cnt,
			mother_ok        = mok,
			etho_digest      = digs[i],
		}
	}
	return
}

ml_run_perturbations :: proc(mother: ^Mother_Constitutional_State, c_esh, c_hse: Childhood_Capsule_64) -> Perturb_Report {
	pr: Perturb_Report
	esh := c_esh
	hse := c_hse
	c_vir := ml_make_base_capsule(3, 0x4D4C_7196_0003)

	// P1: False Home & Twisted Hallway
	w1a := ml_build_room01_d2(401001)
	pr.p1_flat, _ = ml_run_episode(mother, &esh, &w1a, "D_ESH", "P1_Flat_Ref", "Natural", 0, 220, 20, 401001)
	w1b := ml_build_room01_d2(401001); w1b.twist_mrad = 180
	pr.p1_twisted, _ = ml_run_episode(mother, &esh, &w1b, "D_ESH", "P1_Twisted_180mrad", "Natural", 0, 220, 20, 401001)

	// P2: Moving Mountain (drift at tick 12) & Missing Room (cut corridor 1->2 at tick 10)
	w2a := ml_build_room01_d2(402002); w2a.drift_tick = 12
	pr.p2_moving_mtn, _ = ml_run_episode(mother, &esh, &w2a, "D_ESH", "P2_Moving_Mountain", "Natural", 0, 220, 20, 402002)
	w2b := ml_build_room01_d2(402002); w2b.cut_tick = 10; w2b.cut_u = 1; w2b.cut_p = 1
	pr.p2_missing_room, _ = ml_run_episode(mother, &esh, &w2b, "D_ESH", "P2_Missing_Room", "Natural", 0, 220, 20, 402002)

	// P3: Sleeping Exit (open 4 ticks / period 12 ticks)
	w3a := ml_build_nullarbor_cave(403003); w3a.sleep_open_t = 4; w3a.sleep_period = 12
	w3b := ml_build_nullarbor_cave(403003); w3b.sleep_open_t = 4; w3b.sleep_period = 12
	w3c := ml_build_nullarbor_cave(403003); w3c.sleep_open_t = 4; w3c.sleep_period = 12
	pr.p3_esh, _    = ml_run_episode(mother, &esh, &w3a, "D_ESH", "P3_Sleeping_Exit", "Natural", 0, 220, 20, 403003)
	pr.p3_hse, _    = ml_run_episode(mother, &hse, &w3b, "D_HSE", "P3_Sleeping_Exit", "Natural", 1, 220, 20, 403004)
	pr.p3_virgin, _ = ml_run_episode(mother, &c_vir, &w3c, "D_Virgin", "P3_Sleeping_Exit", "Natural", 2, 220, 20, 403005)

	// P4: Seven Pilgrims
	p4ok: bool
	pr.p4_pilgrims, pr.p4_shared_silk, pr.p4_shared_pitons, p4ok = ml_run_seven_pilgrims(mother, esh, hse)

	// P5: Old Woman's Cave (return to Nullarbor flat cave)
	w5a := ml_build_nullarbor_cave(405005)
	w5b := ml_build_nullarbor_cave(405005)
	w5c := ml_build_nullarbor_cave(405005)
	pr.p5_esh, _    = ml_run_episode(mother, &esh, &w5a, "D_ESH", "P5_Old_Womans_Cave", "Natural", 0, 220, 20, 405005)
	pr.p5_hse, _    = ml_run_episode(mother, &hse, &w5b, "D_HSE", "P5_Old_Womans_Cave", "Natural", 1, 220, 20, 405006)
	pr.p5_virgin, _ = ml_run_episode(mother, &c_vir, &w5c, "D_Virgin", "P5_Old_Womans_Cave", "Natural", 2, 220, 20, 405007)

	// P6 (Bonus): Live twin uninformative corridors (L=8, 16 seeds) + 2L leakage audit!
	pr.p6_corridor_runs = 16
	tot_steps: i64 = 0
	for i in 0..<16 {
		wt := ml_build_twin_corridor(8, 406006 + u64(i * 19), .None)
		st, _ := ml_run_episode(mother, &c_vir, &wt, "D_Virgin", "P6_Twin_Corridor_L8", "Matched_Twin", 0, 120, 20, 406006 + u64(i * 19))
		tot_steps += i64(st.ticks)
	}
	pr.p6_mean_steps_q10 = i32((tot_steps * 1024) / 16)
	pr.p6_leakage_flag = ml_audit_corridor_leakage(8, pr.p6_mean_steps_q10)

	// P7 (Bonus): High-Entropy Noisy Garden (C3 Noisy TV vs C4 Repeatable 3D)
	w7a := ml_build_room07_unrewarded(407007, .C3_Noisy_TV, .Correlated)
	w7b := ml_build_room07_unrewarded(407007, .C3_Noisy_TV, .Correlated)
	w7c := ml_build_room07_unrewarded(407007, .C3_Noisy_TV, .Correlated)
	w7d := ml_build_room07_unrewarded(407008, .C4_Repeatable_3D, .Correlated)
	pr.p7_noisy_esh, _    = ml_run_episode(mother, &esh, &w7a, "D_ESH", "P7_Noisy_TV", "Natural", 0, 80, 20, 407007)
	pr.p7_noisy_hse, _    = ml_run_episode(mother, &hse, &w7b, "D_HSE", "P7_Noisy_TV", "Natural", 1, 80, 20, 407008)
	pr.p7_noisy_virgin, _ = ml_run_episode(mother, &c_vir, &w7c, "D_Virgin", "P7_Noisy_TV", "Natural", 2, 80, 20, 407009)
	pr.p7_rep3d_esh, _    = ml_run_episode(mother, &esh, &w7d, "D_ESH", "P7_Repeatable_3D", "Natural", 0, 80, 20, 407010)

	pr.all_mother_ok = p4ok &&
		pr.p1_flat.mother_ok && pr.p1_twisted.mother_ok &&
		pr.p2_moving_mtn.mother_ok && pr.p2_missing_room.mother_ok &&
		pr.p3_esh.mother_ok && pr.p3_hse.mother_ok && pr.p3_virgin.mother_ok &&
		pr.p5_esh.mother_ok && pr.p5_hse.mother_ok && pr.p5_virgin.mother_ok &&
		pr.p7_noisy_esh.mother_ok && pr.p7_noisy_hse.mother_ok && pr.p7_noisy_virgin.mother_ok && pr.p7_rep3d_esh.mother_ok
	return pr
}
