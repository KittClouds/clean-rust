package mallabor_a003

// ============================================================================
// MALLABOR-a003 Blocks B0, B1, B2, B3 (983,040 of 1,099,776 episodes).
// Pure integer, 1T == 16T bit-exact.
// ============================================================================

import bus  "../../uni/uni_bus"
import ubp  "../../uni/backplane"
import vbus "../../victy/victy_bus"
import vbp  "../../victy/backplane"
import ml   "../../mallabor/src"
import ml2  "../../mallabor-a002/src"

ML3_B0_Ctx :: struct {
	mm_ml : ml.Mother_Constitutional_State,
	mm_u  : bus.Mother_Constitutional_State,
	mm_2  : ml2.Mother_Constitutional_State,
	mm_v  : vbus.Mother_Constitutional_State,
	c_ml  : ml.Childhood_Capsule_64,
	c_2   : ml2.Childhood_Capsule_64,
}

ml3_make_b0_ctx :: proc() -> ML3_B0_Ctx {
	mm_ml := ml.ml_make_mother()
	mm_2 := ml2.ml_make_mother()
	c_ml := ml.ml_make_base_capsule(1, 0x4D4C_0E54_0001)
	ml.ml_apply_childhood_env(&c_ml, 0)
	ml.ml_apply_childhood_env(&c_ml, 1)
	ml.ml_apply_childhood_env(&c_ml, 2)
	c_2 := ml2.ml2_make_base_cap(1, 0x4D4C_0E54_0001)
	ml2.ml2_apply_env(&c_2, 0)
	ml2.ml2_apply_env(&c_2, 1)
	ml2.ml2_apply_env(&c_2, 2)
	return ML3_B0_Ctx{
		mm_ml = mm_ml,
		mm_u  = ml3_mother_from_ml(mm_ml),
		mm_2  = mm_2,
		mm_v  = ml3_mother_from_ml2(mm_2),
		c_ml  = c_ml,
		c_2   = c_2,
	}
}

@(private)
ml3_b0_range :: proc(out: []ML3_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^ML3_B0_Ctx)(ctx_ptr)
	// Slot layout: ((spider * ML3_B0_SEEDS) + seed_id) * 8 + mask_bits
	for idx in lo ..< hi {
		mask_bits := u8(idx & 7)
		tmp := idx >> 3
		seed_id := u32(tmp % ML3_B0_SEEDS)
		spider := u8(tmp / ML3_B0_SEEDS)

		jrng := ml3_rng_init(ML3_SALT_B0 ~ u64(seed_id))
		ep_seed := ml3_rng_next(&jrng)
		world_seed := u64(208008) + u64(seed_id)

		// Map 3-bit mask {W1=bit0, W2=bit1, W3=bit2} with W0 always ON
		w1_on := (mask_bits & 1) != 0
		w2_on := (mask_bits & 2) != 0
		w3_on := (mask_bits & 4) != 0

		rec: ML3_Episode_Rec_64
		rec.block_id = 0
		rec.spider_or_pol = spider
		rec.mask_bits = mask_bits
		rec.order_or_cap = 20
		rec.seed_id = seed_id

		switch spider {
		case 0: // Frozen original Seeker (monolithic, equivalent faculty mask)
			rec.world_id = u8(ML3_World_Id.Habitat_Garden)
			cm := ctx.c_ml
			if !w3_on {
				cm.bias_packed = ctx.mm_ml.mother_baseline_th
				cm.skill_slots = {0, 0, 0, 0}
				cm.skill_cnt = 0
				cm.faculty_flags = 0
			} else if !w1_on {
				cm.bias_packed = ctx.mm_ml.mother_baseline_th
			}
			w := ml.ml_build_garden_4th(world_seed)
			so, oc := ml.ml_run_episode(&ctx.mm_ml, &cm, &w, "Seeker", "B0", "Eq", 0, 220, 20, ep_seed)
			rec.exited = 1 if so.exited else 0
			if so.mother_ok { rec.flags |= ML3_FLAG_MOTHER_OK }
			rec.knob_packed = oc.bias_packed
			rec.ticks = so.ticks
			rec.total_cost = u32(so.total_cost & 0xFFFF_FFFF)
			rec.bells_raw = so.contested_events
			rec.etho_digest = so.etho_digest
			rec.final_state_h = ml3_mix64(u64(oc.bias_packed), u64(oc.skill_cnt) | (u64(oc.skill_slots[0]) << 8) | (u64(oc.skill_slots[1]) << 16))

		case 1: // Frozen Uni (Omega 4-tile backplane)
			rec.world_id = u8(ML3_World_Id.Habitat_Garden)
			am := bus.UNI_MASK_W0_SPINE
			if w1_on { am |= bus.UNI_MASK_W1_BROOD }
			if w2_on { am |= bus.UNI_MASK_W2_JESTER }
			if w3_on { am |= bus.UNI_MASK_W3_CHILD }
			cu := ml3_cap_from_ml(ctx.c_ml)
			w := ml.ml_build_garden_4th(world_seed)
			org := ubp.uni_init(&ctx.mm_u, cu, 20, ep_seed, am)
			m_anchor := ml3_mother_as_words(&org.mother)
			m_ok := true
			cell := w.start_cell
			w.actor_pos[0] = cell
			w.actor_active[0] = true
			last_cost: u16 = 0
			last_delta: i16 = 0
			rev_blocked := false
			last_contested := false
			dig: u64 = 0xCBF2_9CE4_8422_2325
			exited := false
			ticks: u32 = 0
			for t := u32(0); t < 220; t += 1 {
				mp := ml3_mother_as_words(&org.mother)
				if !ml3_mother_words_eq(&mp, &m_anchor) { m_ok = false }
				om := ml.ml_socket_sense(&w, cell, 0, t, last_cost, last_delta, rev_blocked)
				ou := ml3_obs_from_ml(&om)
				cmd_u := ubp.uni_step(&org, t, &ou, last_contested)
				cmd_m := ml.Socket_Cmd{kind = ml.Socket_Action(cmd_u.kind), port = cmd_u.port}
				act, cd, dt, ex, rb, cont := ml.ml_socket_apply(&w, &cell, 0, t, cmd_m)
				org.total_cost += u64(cd)
				last_cost = cd; last_delta = dt; rev_blocked = rb; last_contested = cont
				fl := (u16(1) if om.is_exit_open else 0) | (u16(2) if om.has_silk_mark > 0 else 0) |
				      (u16(4) if om.has_piton else 0) | (u16(8) if cont else 0) | (u16(16) if om.other_actor_cnt > 0 else 0)
				dig = ml.ml_mix64(dig, u64(t) | (u64(act) << 32) | (u64(om.obs_tag) << 40))
				dig = ml.ml_mix64(dig, u64(u16(dt)) | (u64(cd) << 16) | (u64(fl) << 32))
				mq := ml3_mother_as_words(&org.mother)
				if !ml3_mother_words_eq(&mq, &m_anchor) { m_ok = false }
				ticks = t + 1
				if ex { exited = true; break }
			}
			w.actor_active[0] = false
			if m_ok && ubp.uni_verify_mother(&org) { rec.flags |= ML3_FLAG_MOTHER_OK }
			rec.exited = 1 if exited else 0
			rec.knob_packed = org.t_child.capsule.bias_packed
			rec.ticks = ticks
			rec.total_cost = u32(org.total_cost & 0xFFFF_FFFF)
			rec.bells_raw = org.t_spine.contested_events
			rec.bells_alarm = ml3_sat_u16(u32(org.ledger.alerts[2]))
			rec.etho_digest = dig
			rec.final_state_h = ml3_mix64(u64(org.t_child.capsule.bias_packed), u64(org.t_child.capsule.skill_cnt) | (u64(org.t_child.capsule.skill_slots[0]) << 8) | (u64(org.t_child.capsule.skill_slots[1]) << 16))

		case 2: // Frozen original Fang (ml2 monolithic)
			rec.world_id = u8(ML3_World_Id.H_World_Garden)
			c2 := ctx.c_2
			if !w3_on {
				c2.bias_packed = ctx.mm_2.mother_baseline_th
				c2.skill_slots = {0, 0, 0, 0}
				c2.skill_cnt = 0
				c2.faculty_flags = 0
			} else if !w1_on {
				c2.bias_packed = ctx.mm_2.mother_baseline_th
			}
			w := ml2.hw_build_garden_4th(world_seed)
			eo := ml2.ml2_seeker_episode(&ctx.mm_2, &c2, &w, "Fang", "B0", 0, 220, 20, false, ep_seed)
			rec.exited = 1 if eo.exited else 0
			if eo.mother_ok { rec.flags |= ML3_FLAG_MOTHER_OK }
			rec.knob_packed = eo.bias_packed
			rec.ticks = eo.ticks
			rec.total_cost = u32(eo.cost & 0xFFFF_FFFF)
			rec.bells_raw = eo.contested
			rec.etho_digest = eo.etho_digest
			rec.final_state_h = ml3_mix64(u64(eo.bias_packed), u64(eo.skill_cnt) | (u64(eo.skills[0]) << 8) | (u64(eo.skills[1]) << 16))

		case 3: // Frozen Victy (Omega 4-tile backplane over H_World + CONTRAD_ECHO)
			rec.world_id = u8(ML3_World_Id.H_World_Garden)
			am := vbus.VICTY_MASK_W0_SPINE
			if w1_on { am |= vbus.VICTY_MASK_W1_BROOD }
			if w2_on { am |= vbus.VICTY_MASK_W2_JESTER }
			if w3_on { am |= vbus.VICTY_MASK_W3_CHILD }
			cv := ml3_cap_from_ml2(ctx.c_2)
			w := ml2.hw_build_garden_4th(world_seed)
			org := vbp.victy_init(&ctx.mm_v, cv, 20, false, ep_seed, am)
			m_anchor := ml3_mother_as_words((^bus.Mother_Constitutional_State)(&org.mother))
			m_ok := true
			cell := w.start_cell
			last_cost: u16 = 0; last_delta: i16 = 0; rev_blk := false; last_cont := false
			dig: u64 = 0xCBF2_9CE4_8422_2325
			exited := false
			ticks: u32 = 0
			for t := u32(0); t < 220; t += 1 {
				mp := ml3_mother_as_words((^bus.Mother_Constitutional_State)(&org.mother))
				if !ml3_mother_words_eq(&mp, &m_anchor) { m_ok = false }
				w.visits[cell] += 1
				obs := vbus.Victy_Obs{
					obs_tag = w.obs_tags[cell], n_ports = w.deg[cell], last_cost = last_cost, last_delta = last_delta,
					is_exit = (cell == w.exit_cell), has_silk = w.silk_marks[cell], has_piton = w.pitons[cell],
					rev_blocked = rev_blk, use_tags = w.use_tags, actor_id = 0,
				}
				for p in 0 ..< int(w.deg[cell]) {
					e := w.edges[cell][p]
					if !e.blocked { obs.adm_mask |= u8(1) << uint(p) }
					obs.port_costs[p] = e.cost_fwd
					obs.port_silk[p] = w.edge_silk[cell][p]
					obs.port_piton[p] = w.pitons[e.to]
					obs.port_pit_own[p] = w.piton_owner[e.to]
					obs.port_obs[p] = w.obs_tags[e.to]
				}
				cmd := vbp.victy_step(&org, t, &obs, last_cont)
				act_code := u8(cmd.kind); cd: u16 = 1; dt: i16 = 0; rb := false; cont := false
				switch cmd.kind {
				case .Exit:
					exited = true; act_code = 9; cd = 1
				case .Piton_Drop:
					w.pitons[cell] = true
					if w.use_tags { w.piton_owner[cell] = 0 }
					act_code = 6; cd = 2
				case .Silk_Mark:
					if w.silk_marks[cell] < 250 { w.silk_marks[cell] += 1 }
					act_code = 5; cd = 1
				case .Stillness:
					act_code = 2; cd = 1; rb = true; cont = true
				case .Move:
					bp_i := int(cmd.port)
					e := &w.edges[cell][bp_i]
					if w.edge_silk[cell][bp_i] < 250 { w.edge_silk[cell][bp_i] += 1 }
					cd = e.cost_fwd; dt = e.delta_mrad
					cell = e.to
					act_code = 0
				}
				org.total_cost += u64(cd); last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
				dig = vbus.victy_mix64(dig, u64(t) | (u64(act_code) << 32) | (u64(obs.obs_tag) << 40))
				dig = vbus.victy_mix64(dig, u64(u16(dt)) | (u64(cd) << 16))
				mq := ml3_mother_as_words((^bus.Mother_Constitutional_State)(&org.mother))
				if !ml3_mother_words_eq(&mq, &m_anchor) { m_ok = false }
				ticks = t + 1
				if exited { break }
			}
			if m_ok && vbp.victy_verify_mother(&org) { rec.flags |= ML3_FLAG_MOTHER_OK }
			rec.exited = 1 if exited else 0
			rec.knob_packed = org.t_child.capsule.bias_packed
			rec.ticks = ticks
			rec.total_cost = u32(org.total_cost & 0xFFFF_FFFF)
			rec.bells_raw = org.t_spine.contested_events
			rec.bells_alarm = ml3_sat_u16(u32(org.ledger.alerts[2]))
			rec.etho_digest = dig
			rec.final_state_h = ml3_mix64(u64(org.t_child.capsule.bias_packed), u64(org.t_child.capsule.skill_cnt) | (u64(org.t_child.capsule.skill_slots[0]) << 8) | (u64(org.t_child.capsule.skill_slots[1]) << 16))
		}
		out[idx] = rec
	}
}

ml3_run_block_b0 :: proc(out: []ML3_Episode_Rec_64, n_threads: int) {
	ctx := ml3_make_b0_ctx()
	ml3_run_parallel(out, n_threads, &ctx, ml3_b0_range)
}

// ── Block B1: Full Factorial Unlived Childhood (393,216 eps) ────────────────
// 4 Gardens x 1,024 seeds x 16 {K,P,R,C} masks x 6 orders (ESH..HSE)

ML3_B1_Ctx :: struct {
	mm_u : bus.Mother_Constitutional_State,
}

@(private)
ml3_b1_range :: proc(out: []ML3_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^ML3_B1_Ctx)(ctx_ptr)
	worlds := [4]ML3_World_Id{.Good_K_Garden, .Poisoned_K_Trap, .Neutral_Garden, .HighChurn_Garden}
	// Layout: (((wi * 1024 + seed_id) * 6 + perm) * 16 + mask_bits)
	for idx in lo ..< hi {
		mask_bits := u8(idx & 15)
		t1 := idx >> 4
		perm := u8(t1 % 6)
		t2 := t1 / 6
		seed_id := u32(t2 % ML3_B1_SEEDS)
		wi := t2 / ML3_B1_SEEDS
		wid := worlds[wi]

		jrng := ml3_rng_init(ML3_SALT_B1 ~ u64(seed_id) ~ (u64(wi) << 32))
		ep_seed := ml3_rng_next(&jrng)
		world_seed := u64(310000) + u64(seed_id)

		cap := ml3_make_childhood_cap(perm, mask_bits, 0x4D4C_B100_0000 | (u64(perm) << 8) | u64(mask_bits))
		// R (bit2) = W1 regulatory active; C (bit3) = W2 Jester active; W0 & W3 stay active (W3 carries K/P bits!)
		am := bus.UNI_MASK_W0_SPINE | bus.UNI_MASK_W3_CHILD
		r_on := (mask_bits & 4) != 0
		c_on := (mask_bits & 8) != 0
		if r_on { am |= bus.UNI_MASK_W1_BROOD }
		if c_on { am |= bus.UNI_MASK_W2_JESTER }

		w := ml3_build_world_by_id(wid, world_seed)
		cfg := ML3_Omega_Cfg{
			max_ticks     = 220,
			mem_cap       = 20,
			auth_mask     = am,
			use_w1_edges  = r_on,
			enable_echo   = true,
			policy_mode   = -1,
			true_world_id = wid,
		}
		st := ml3_run_omega_episode(&ctx.mm_u, cap, &w, 0, ep_seed, cfg)
		rec := ML3_Episode_Rec_64{
			block_id      = 1,
			world_id      = u8(wid),
			spider_or_pol = 1,
			mask_bits     = mask_bits,
			order_or_cap  = perm,
			exited        = st.exited,
			flags         = ML3_FLAG_MOTHER_OK if st.mother_ok else 0,
			seed_id       = seed_id,
			knob_packed   = cap.bias_packed,
			ticks         = st.ticks,
			total_cost    = st.total_cost,
			bells_raw     = ml3_sat_u16(st.bells_raw),
			bells_bus     = ml3_sat_u16(st.bells_bus),
			bells_recv    = ml3_sat_u16(st.bells_recv),
			bells_alarm   = ml3_sat_u16(st.bells_alarm),
			bells_dedup   = ml3_sat_u16(st.bells_dedup),
			aux_a         = i32(st.uniq_chambers),
			aux_b         = i32(st.env_contested),
			etho_digest   = st.etho_digest,
			final_state_h = st.final_state_h,
		}
		out[idx] = rec
	}
}

ml3_run_block_b1 :: proc(out: []ML3_Episode_Rec_64, n_threads: int) {
	mm_ml := ml.ml_make_mother()
	ctx := ML3_B1_Ctx{mm_u = ml3_mother_from_ml(mm_ml)}
	ml3_run_parallel(out, n_threads, &ctx, ml3_b1_range)
}

// ── Block B2: Exhaustive 4^8 = 65,536 Knob Phase Map (524,288 eps) ──────────

ML3_B2_Ctx :: struct {
	mm_u : bus.Mother_Constitutional_State,
}

@(private)
ml3_b2_range :: proc(out: []ML3_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^ML3_B2_Ctx)(ctx_ptr)
	worlds := [2]ML3_World_Id{.Good_K_Garden, .Poisoned_K_Trap}
	held_seeds := [4]u64{901001, 901002, 901003, 901004}
	// Layout: ((wi * 65536 + knob) * 4 + seed_id)
	for idx in lo ..< hi {
		seed_id := u32(idx & 3)
		t1 := idx >> 2
		knob := u32(t1 & 0xFFFF)
		wi := t1 >> 16
		wid := worlds[wi]

		jrng := ml3_rng_init(ML3_SALT_B2 ~ u64(seed_id) ~ (u64(wi) << 32))
		ep_seed := ml3_rng_next(&jrng)
		world_seed := held_seeds[seed_id]

		cap := bus.Childhood_Capsule_64{
			bias_packed   = knob,
			skill_slots   = {u8(bus.Uni_Skill_Id.Loop_Closure), u8(bus.Uni_Skill_Id.Spine_Compress), 0, 0},
			skill_cap     = 2,
			skill_cnt     = 2,
			faculty_flags = 0b1111,
			incarnation   = 1,
			policy_id     = ML3_POLICY_ID,
			lineage_tag   = 0x4D4C_B200_0000 | u64(knob),
		}
		w := ml3_build_world_by_id(wid, world_seed)
		cfg := ML3_Omega_Cfg{
			max_ticks     = 180,
			mem_cap       = 20,
			auth_mask     = bus.UNI_MASK_DEFAULT,
			use_w1_edges  = true,
			enable_echo   = true,
			policy_mode   = -1,
			true_world_id = wid,
		}
		st := ml3_run_omega_episode(&ctx.mm_u, cap, &w, 0, ep_seed, cfg)
		out[idx] = ML3_Episode_Rec_64{
			block_id      = 2,
			world_id      = u8(wid),
			spider_or_pol = 1,
			mask_bits     = 0x0F,
			order_or_cap  = 20,
			exited        = st.exited,
			flags         = ML3_FLAG_MOTHER_OK if st.mother_ok else 0,
			seed_id       = seed_id,
			knob_packed   = knob,
			ticks         = st.ticks,
			total_cost    = st.total_cost,
			bells_raw     = ml3_sat_u16(st.bells_raw),
			bells_bus     = ml3_sat_u16(st.bells_bus),
			bells_recv    = ml3_sat_u16(st.bells_recv),
			bells_alarm   = ml3_sat_u16(st.bells_alarm),
			bells_dedup   = ml3_sat_u16(st.bells_dedup),
			aux_a         = i32(st.uniq_chambers),
			aux_b         = i32(st.stillness_ticks),
			etho_digest   = st.etho_digest,
			final_state_h = st.final_state_h,
		}
	}
}

ml3_run_block_b2 :: proc(out: []ML3_Episode_Rec_64, n_threads: int) {
	mm_ml := ml.ml_make_mother()
	ctx := ML3_B2_Ctx{mm_u = ml3_mother_from_ml(mm_ml)}
	ml3_run_parallel(out, n_threads, &ctx, ml3_b2_range)
}

// ── Block B3: CASSANDRA Bell Autopsy (32,768 eps) ───────────────────────────

ML3_B3_Ctx :: struct {
	mm_u : bus.Mother_Constitutional_State,
}

@(private)
ml3_b3_range :: proc(out: []ML3_Episode_Rec_64, lo, hi: int, ctx_ptr: rawptr) {
	ctx := (^ML3_B3_Ctx)(ctx_ptr)
	worlds := [4]ML3_World_Id{.Good_K_Garden, .Poisoned_K_Trap, .False_Prophet, .Silenced_Court}
	// Layout: ((wi * 1024 + seed_id) * 8 + mask_bits)
	for idx in lo ..< hi {
		mask_bits := u8(idx & 7)
		t1 := idx >> 3
		seed_id := u32(t1 % ML3_B3_SEEDS)
		wi := t1 / ML3_B3_SEEDS
		wid := worlds[wi]

		jrng := ml3_rng_init(ML3_SALT_B3 ~ u64(seed_id) ~ (u64(wi) << 32))
		ep_seed := ml3_rng_next(&jrng)
		world_seed := u64(420000) + u64(seed_id)

		cap := ml3_make_childhood_cap(0, 0x0F, 0x4D4C_B300_0000 | u64(mask_bits))
		am := bus.UNI_MASK_W0_SPINE
		w1_on := (mask_bits & 1) != 0
		w2_on := (mask_bits & 2) != 0
		w3_on := (mask_bits & 4) != 0
		if w1_on { am |= bus.UNI_MASK_W1_BROOD }
		if w2_on { am |= bus.UNI_MASK_W2_JESTER }
		if w3_on { am |= bus.UNI_MASK_W3_CHILD }

		w := ml3_build_world_by_id(wid, world_seed)
		cfg := ML3_Omega_Cfg{
			max_ticks     = 220,
			mem_cap       = 20,
			auth_mask     = am,
			use_w1_edges  = w1_on,
			enable_echo   = true,
			silence_bus   = (wid == .Silenced_Court),
			policy_mode   = -1,
			true_world_id = wid,
		}
		st := ml3_run_omega_episode(&ctx.mm_u, cap, &w, 0, ep_seed, cfg)
		aux_a := i32((st.repeat_actions & 0xFFFF) | ((st.first_alarm_tick & 0xFFFF) << 16))
		aux_b := i32((st.uniq_chambers & 0xFFFF) | ((st.env_contested & 0xFFFF) << 16))
		out[idx] = ML3_Episode_Rec_64{
			block_id      = 3,
			world_id      = u8(wid),
			spider_or_pol = 1,
			mask_bits     = mask_bits,
			order_or_cap  = 20,
			exited        = st.exited,
			flags         = ML3_FLAG_MOTHER_OK if st.mother_ok else 0,
			seed_id       = seed_id,
			knob_packed   = cap.bias_packed,
			ticks         = st.ticks,
			total_cost    = st.total_cost,
			bells_raw     = ml3_sat_u16(st.bells_raw),
			bells_bus     = ml3_sat_u16(st.bells_bus),
			bells_recv    = ml3_sat_u16(st.bells_recv),
			bells_alarm   = ml3_sat_u16(st.bells_alarm),
			bells_dedup   = ml3_sat_u16(st.bells_dedup),
			aux_a         = aux_a,
			aux_b         = aux_b,
			etho_digest   = st.etho_digest,
			final_state_h = st.final_state_h,
		}
	}
}

ml3_run_block_b3 :: proc(out: []ML3_Episode_Rec_64, n_threads: int) {
	mm_ml := ml.ml_make_mother()
	ctx := ML3_B3_Ctx{mm_u = ml3_mother_from_ml(mm_ml)}
	ml3_run_parallel(out, n_threads, &ctx, ml3_b3_range)
}
