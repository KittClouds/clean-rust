package main

// Read-only Odin ground-truth fixture exporter for frozen-python (Seeker, Uni, Fang, Victy).
// Imports frozen mallabor, mallabor-a002, uni, victy strictly READ-ONLY (zero edits to any frozen root).
// Zero floats. Emits tick-by-tick binary fixtures so Python parity matches credit-idfa-parity-a002 rigor!

import "core:fmt"
import "core:os"
import ml   "../../mallabor/src"
import ml2  "../../mallabor-a002/src"
import ubus "../../uni/uni_bus"
import ubp  "../../uni/backplane"
import uw3  "../../uni/tile_w3_child"
import vbus "../../victy/victy_bus"
import vbp  "../../victy/backplane"
import vw3  "../../victy/tile_w3_child"

FANG_CAPSULE_DIR :: "C:/code land/clean-rust/Orraea-Odin/fang-of-victory/cold-h-capsule"

append_u8  :: proc(b: ^[dynamic]u8, v: u8)  { append(b, v) }
append_u16 :: proc(b: ^[dynamic]u8, v: u16) { append(b, u8(v), u8(v >> 8)) }
append_i16 :: proc(b: ^[dynamic]u8, v: i16) { append_u16(b, u16(v)) }
append_u32 :: proc(b: ^[dynamic]u8, v: u32) {
	append(b, u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24))
}
append_u64 :: proc(b: ^[dynamic]u8, v: u64) {
	for i in 0 ..< 8 { append(b, u8(v >> uint(i * 8))) }
}
append_bytes :: proc(b: ^[dynamic]u8, s: []u8) { for x in s { append(b, x) } }

obs_from_ml :: proc "contextless" (o: ^ml.Socket_Obs) -> ubus.Uni_Obs {
	return ubus.Uni_Obs{
		obs_tag = o.obs_tag, n_ports = o.n_ports, admissible_mask = o.admissible_mask,
		last_step_cost = o.last_step_cost, last_delta_tag = o.last_delta_tag,
		is_exit_here = o.is_exit_here, is_exit_open = o.is_exit_open, is_unrewarded = o.is_unrewarded,
		has_silk_mark = o.has_silk_mark, has_piton = o.has_piton, other_actor_cnt = o.other_actor_cnt,
		corridor_vib = o.corridor_vib, port_costs = o.port_costs, port_silk = o.port_silk,
		port_piton = o.port_piton, port_obs_hint = o.port_obs_hint, env_tick_phase = o.env_tick_phase,
		rev_blocked = o.rev_blocked,
	}
}

ucap_from_ml :: proc "contextless" (c: ml.Childhood_Capsule_64) -> ubus.Childhood_Capsule_64 {
	return ubus.Childhood_Capsule_64{
		bias_packed = c.bias_packed, skill_slots = c.skill_slots, skill_cap = c.skill_cap, skill_cnt = c.skill_cnt,
		faculty_flags = c.faculty_flags, incarnation = c.incarnation, policy_id = c.policy_id, molts = c.molts,
		ticks_trained = c.ticks_trained, etho_events = c.etho_events, lineage_tag = c.lineage_tag,
		childhood_seq = c.childhood_seq, pad_u32 = c.pad_u32, env_history_mask = c.env_history_mask, reserved = c.reserved,
	}
}

umom_from_ml :: proc "contextless" (m: ml.Mother_Constitutional_State) -> ubus.Mother_Constitutional_State {
	return ubus.Mother_Constitutional_State{
		policy_id = m.policy_id, mother_baseline_th = m.mother_baseline_th, constitutional_salt = m.constitutional_salt,
		belay_locked = m.belay_locked, belnap_non_cancel = m.belnap_non_cancel, cold_h_integrity = m.cold_h_integrity,
		mother_immutable = m.mother_immutable, reserved = m.reserved,
	}
}

vcap_from_ml2 :: proc "contextless" (c: ml2.Childhood_Capsule_64) -> vbus.Childhood_Capsule_64 {
	return vbus.Childhood_Capsule_64{
		bias_packed = c.bias_packed, skill_slots = c.skill_slots, skill_cap = c.skill_cap, skill_cnt = c.skill_cnt,
		faculty_flags = c.faculty_flags, incarnation = c.incarnation, policy_id = c.policy_id, molts = c.molts,
		ticks_trained = c.ticks_trained, etho_events = c.etho_events, lineage_tag = c.lineage_tag,
		childhood_seq = c.childhood_seq, pad_u32 = c.pad_u32, env_history_mask = c.env_history_mask, reserved = c.reserved,
	}
}

vmom_from_ml2 :: proc "contextless" (m: ml2.Mother_Constitutional_State) -> vbus.Mother_Constitutional_State {
	return vbus.Mother_Constitutional_State{
		policy_id = m.policy_id, mother_baseline_th = m.mother_baseline_th, constitutional_salt = m.constitutional_salt,
		belay_locked = m.belay_locked, belnap_non_cancel = m.belnap_non_cancel, cold_h_integrity = m.cold_h_integrity,
		mother_immutable = m.mother_immutable, reserved = m.reserved,
	}
}

record_uni_episode :: proc(
	buf: ^[dynamic]u8,
	mm_ml: ^ml.Mother_Constitutional_State,
	mm_u: ^ubus.Mother_Constitutional_State,
	cap_ml: ^ml.Childhood_Capsule_64,
	w_ml: ^ml.Habitat_World,
	w_u: ^ml.Habitat_World,
	actor_id: u8,
	max_ticks: u32,
	mem_cap: u8,
	seed: u64,
) -> (led_out: ubp.Uni_Golden_Ledger, ok: bool) {
	so, oc := ml.ml_run_episode(mm_ml, cap_ml, w_ml, "Orig", "Fix", "Eq", actor_id, max_ticks, mem_cap, seed)

	org := ubp.uni_init(mm_u, ucap_from_ml(cap_ml^), mem_cap, seed, ubus.UNI_MASK_DEFAULT)
	cell := w_u.start_cell
	w_u.actor_pos[actor_id] = cell
	w_u.actor_active[actor_id] = true
	last_cost: u16 = 0; last_delta: i16 = 0; rev_blocked := false; last_contested := false
	dig: u64 = 0xCBF2_9CE4_8422_2325
	exited := false
	ticks: u32 = 0

	tbuf: [dynamic]u8
	defer delete(tbuf)

	for t := u32(0); t < max_ticks; t += 1 {
		obs_ml := ml.ml_socket_sense(w_u, cell, actor_id, t, last_cost, last_delta, rev_blocked)
		obs_u := obs_from_ml(&obs_ml)
		cmd_u := ubp.uni_step(&org, t, &obs_u, last_contested)
		cmd_ml := ml.Socket_Cmd{kind = ml.Socket_Action(cmd_u.kind), port = cmd_u.port}
		act, cd, dt, ex, rb, cont := ml.ml_socket_apply(w_u, &cell, actor_id, t, cmd_ml)
		org.total_cost += u64(cd)
		last_cost = cd; last_delta = dt; rev_blocked = rb; last_contested = cont
		flags := (u16(1) if obs_ml.is_exit_open else 0) | (u16(2) if obs_ml.has_silk_mark > 0 else 0) |
			(u16(4) if obs_ml.has_piton else 0) | (u16(8) if cont else 0) | (u16(16) if obs_ml.other_actor_cnt > 0 else 0)
		dig = ml.ml_mix64(dig, u64(t) | (u64(act) << 32) | (u64(obs_ml.obs_tag) << 40))
		dig = ml.ml_mix64(dig, u64(u16(dt)) | (u64(cd) << 16) | (u64(flags) << 32))

		// Per-tick record: 45 bytes
		append_u32(&tbuf, t)
		append_u16(&tbuf, obs_ml.obs_tag)
		append_u8(&tbuf, u8(cmd_u.kind))
		append_u8(&tbuf, cmd_u.port)
		append_u8(&tbuf, u8(act))
		append_u16(&tbuf, cd)
		append_i16(&tbuf, dt)
		append_u16(&tbuf, flags)
		append_u32(&tbuf, org.t_spine.last_obs_key)
		append_u64(&tbuf, org.t_spine.rng_state)
		append_u32(&tbuf, org.t_child.capsule.bias_packed)
		append_bytes(&tbuf, org.t_child.capsule.skill_slots[:])
		append_u8(&tbuf, org.t_child.capsule.skill_cnt)
		append_u64(&tbuf, dig)

		ticks = t + 1
		if ex { exited = true; break }
	}
	w_u.actor_active[actor_id] = false
	mo := ubp.uni_verify_mother(&org)
	uc := org.t_child.capsule
	ok = mo && so.mother_ok && exited == so.exited && ticks == so.ticks && org.total_cost == so.total_cost &&
		dig == so.etho_digest && uc.bias_packed == oc.bias_packed && uc.skill_slots == oc.skill_slots && uc.skill_cnt == oc.skill_cnt

	// Episode summary header
	append_u8(buf, 1 if exited else 0)
	append_u32(buf, ticks)
	append_u64(buf, org.total_cost)
	append_u64(buf, dig)
	append_u32(buf, uc.bias_packed)
	append_bytes(buf, uc.skill_slots[:])
	append_u8(buf, uc.skill_cnt)
	append_u16(buf, so.unique_chambers)
	append_u16(buf, so.piton_drops)
	append_u16(buf, so.silk_drops)
	append_u16(buf, so.evictions)
	append_u16(buf, so.molts)
	append_u16(buf, so.contested_events)
	for i in 0 ..< 4 { append_u64(buf, org.ledger.calls[i]) }
	for i in 0 ..< 4 { append_u64(buf, org.ledger.cost_billed[i]) }
	append_u64(buf, org.ledger.alerts[2])
	append_bytes(buf, tbuf[:])
	return org.ledger, ok
}

record_victy_episode :: proc(
	buf: ^[dynamic]u8,
	mm2: ^ml2.Mother_Constitutional_State,
	mmu: ^vbus.Mother_Constitutional_State,
	cap2: ^ml2.Childhood_Capsule_64,
	cap_v: vbus.Childhood_Capsule_64,
	wa: ^ml2.H_World,
	wb: ^ml2.H_World,
	actor_id: u8,
	max_ticks: u32,
	mem_cap: u8,
	use_ph: bool,
	seed: u64,
) -> (led_out: vbp.Victy_Golden_Ledger, ok: bool) {
	eo := ml2.ml2_seeker_episode(mm2, cap2, wa, "Fang", "Fix", actor_id, max_ticks, mem_cap, use_ph, seed)

	org := vbp.victy_init(mmu, cap_v, mem_cap, use_ph, seed, vbus.VICTY_MASK_DEFAULT)
	cell := wb.start_cell
	last_cost: u16 = 0; last_delta: i16 = 0; rev_blk := false; last_cont := false
	dig: u64 = 0xCBF2_9CE4_8422_2325
	exited := false
	ticks: u32 = 0

	tbuf: [dynamic]u8
	defer delete(tbuf)

	for t := u32(0); t < max_ticks; t += 1 {
		wb.visits[cell] += 1
		if wb.cut_after_vis > 0 && !wb.did_hub_cut && cell == wb.cut_all_hub && wb.visits[cell] >= wb.cut_after_vis {
			wb.did_hub_cut = true
			for p in 0 ..< int(wb.deg[cell]) {
				wb.edges[cell][p].blocked = true
				to := wb.edges[cell][p].to; rp := int(wb.edges[cell][p].rev_port)
				wb.edges[to][rp].blocked = true
			}
		}
		obs := vbus.Victy_Obs{
			obs_tag = wb.obs_tags[cell], n_ports = wb.deg[cell], last_cost = last_cost, last_delta = last_delta,
			is_exit = (cell == wb.exit_cell), has_silk = wb.silk_marks[cell], has_piton = wb.pitons[cell],
			rev_blocked = rev_blk, use_tags = wb.use_tags, actor_id = actor_id,
		}
		for p in 0 ..< int(wb.deg[cell]) {
			e := wb.edges[cell][p]
			if !e.blocked { obs.adm_mask |= u8(1) << uint(p) }
			obs.port_costs[p] = e.cost_fwd
			obs.port_silk[p] = wb.edge_silk[cell][p]
			obs.port_piton[p] = wb.pitons[e.to]
			obs.port_pit_own[p] = wb.piton_owner[e.to]
			obs.port_obs[p] = wb.obs_tags[e.to]
		}
		cmd := vbp.victy_step(&org, t, &obs, last_cont)
		act_code := u8(cmd.kind); cd: u16 = 1; dt: i16 = 0; rb := false; cont := false
		switch cmd.kind {
		case .Exit:
			exited = true; act_code = 9; cd = 1
		case .Piton_Drop:
			wb.pitons[cell] = true
			if wb.use_tags { wb.piton_owner[cell] = i8(actor_id) }
			act_code = 6; cd = 2
		case .Silk_Mark:
			if wb.silk_marks[cell] < 250 { wb.silk_marks[cell] += 1 }
			act_code = 5; cd = 1
		case .Stillness:
			act_code = 2; cd = 1; rb = true; cont = true
		case .Move:
			bp_i := int(cmd.port)
			e := &wb.edges[cell][bp_i]
			if wb.edge_silk[cell][bp_i] < 250 { wb.edge_silk[cell][bp_i] += 1 }
			cd = e.cost_fwd; dt = e.delta_mrad
			cell = e.to
			act_code = 0
		}
		org.total_cost += u64(cd); last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
		dig = vbus.victy_mix64(dig, u64(t) | (u64(act_code) << 32) | (u64(obs.obs_tag) << 40))
		dig = vbus.victy_mix64(dig, u64(u16(dt)) | (u64(cd) << 16))

		// Per-tick record
		append_u32(&tbuf, t)
		append_u16(&tbuf, obs.obs_tag)
		append_u8(&tbuf, act_code)
		append_u8(&tbuf, cmd.port)
		append_u16(&tbuf, cd)
		append_i16(&tbuf, dt)
		append_u32(&tbuf, org.t_spine.last_obs_key)
		append_u64(&tbuf, org.t_spine.rng_state)
		append_u32(&tbuf, org.t_child.capsule.bias_packed)
		append_bytes(&tbuf, org.t_child.capsule.skill_slots[:])
		append_u8(&tbuf, org.t_child.capsule.skill_cnt)
		append_u32(&tbuf, org.t_spine.local_step_hist)
		append_u8(&tbuf, 1 if org.prev_internal_contra else 0)
		append_u64(&tbuf, dig)

		ticks = t + 1
		if exited { break }
	}
	mo := vbp.victy_verify_mother(&org)
	uc := org.t_child.capsule
	ok = mo && eo.mother_ok && exited == eo.exited && ticks == eo.ticks && org.total_cost == eo.cost &&
		dig == eo.etho_digest && uc.bias_packed == eo.bias_packed && uc.skill_slots == eo.skills && uc.skill_cnt == eo.skill_cnt

	append_u8(buf, 1 if exited else 0)
	append_u32(buf, ticks)
	append_u64(buf, org.total_cost)
	append_u64(buf, dig)
	append_u32(buf, uc.bias_packed)
	append_bytes(buf, uc.skill_slots[:])
	append_u8(buf, uc.skill_cnt)
	append_u16(buf, eo.uniq)
	append_u16(buf, eo.pitons)
	append_u16(buf, eo.silk)
	append_u16(buf, eo.evictions)
	append_u16(buf, eo.molts)
	append_u16(buf, eo.contested)
	for i in 0 ..< 4 { append_u64(buf, org.ledger.calls[i]) }
	for i in 0 ..< 4 { append_u64(buf, org.ledger.cost_billed[i]) }
	append_u64(buf, org.ledger.alerts[2])
	append_bytes(buf, tbuf[:])
	return org.ledger, ok
}

main :: proc() {
	if len(os.args) < 3 { fmt.eprintln("usage: export_fixtures <fixtures_dir> <cold_dir>"); os.exit(1) }
	fx_dir := os.args[1]
	cold_dir := os.args[2]
	_ = os.make_directory_all(fx_dir)
	_ = os.make_directory_all(cold_dir)

	// ── PART 1: Seeker (mallabor/a001) + Uni (uni-tiled-seeker-a001) 38 episodes + ablation + Cold-H ──
	mm_ml := ml.ml_make_mother()
	mm_u := umom_from_ml(mm_ml)
	c_esh := ml.ml_make_base_capsule(1, 0x4D4C_0E54_0001)
	ml.ml_apply_childhood_env(&c_esh, 0); ml.ml_apply_childhood_env(&c_esh, 1); ml.ml_apply_childhood_env(&c_esh, 2)
	c_hse := ml.ml_make_base_capsule(2, 0x4D4C_045E_0002)
	ml.ml_apply_childhood_env(&c_hse, 2); ml.ml_apply_childhood_env(&c_hse, 1); ml.ml_apply_childhood_env(&c_hse, 0)
	c_vir := ml.ml_make_base_capsule(3, 0x4D4C_7196_0003)
	c_frz := ml.ml_make_base_capsule(4, 0x4D4C_F202_0004); c_frz.faculty_flags = 0b1010
	c_kno := ml.ml_make_base_capsule(5, 0x4D4C_B007_0005); c_kno.skill_slots = c_esh.skill_slots; c_kno.skill_cnt = c_esh.skill_cnt; c_kno.faculty_flags = 0b0010
	c_mac := ml.ml_make_base_capsule(6, 0x4D4C_7AC4_0006); c_mac.bias_packed = c_esh.bias_packed; c_mac.skill_cnt = 0; c_mac.faculty_flags = 0b1101

	su: [dynamic]u8; defer delete(su)
	append_bytes(&su, transmute([]u8)string("SUFIX001"))
	append_u32(&su, 38)
	mom_sha := ubus.uni_mother_sha256(&mm_u)
	append_bytes(&su, mom_sha[:])

	su_ok := 0
	geoms := [5]ml.Geom_Tag{.Disk_D2, .Sphere_S2, .Ball_B3, .Hyperbolic_H3, .Hypersphere_S3}
	for i in 0 ..< 5 {
		sd := u64(101001 + i * 1001)
		wa := ml.ml_build_matched_36(geoms[i], sd, u8(i + 1))
		wb := ml.ml_build_matched_36(geoms[i], sd, u8(i + 1))
		_, ok := record_uni_episode(&su, &mm_ml, &mm_u, &c_esh, &wa, &wb, 0, 220, 20, sd)
		if ok { su_ok += 1 }
	}
	nat_mt := [7]u32{220, 220, 220, 420, 220, 220, 220}
	nat_sd := [7]u64{101001, 102002, 103003, 104004, 105005, 106006, 106006}
	for i in 0 ..< 7 {
		wa: ml.Habitat_World; wb: ml.Habitat_World
		switch i {
		case 0: wa = ml.ml_build_room01_d2(nat_sd[i]); wb = ml.ml_build_room01_d2(nat_sd[i])
		case 1: wa = ml.ml_build_room02_s2(nat_sd[i]); wb = ml.ml_build_room02_s2(nat_sd[i])
		case 2: wa = ml.ml_build_room03_b3(nat_sd[i]); wb = ml.ml_build_room03_b3(nat_sd[i])
		case 3: wa = ml.ml_build_room04_h3(nat_sd[i]); wb = ml.ml_build_room04_h3(nat_sd[i])
		case 4: wa = ml.ml_build_room05_s3(nat_sd[i]); wb = ml.ml_build_room05_s3(nat_sd[i])
		case 5: wa = ml.ml_build_room06_wardrobe(nat_sd[i], false); wb = ml.ml_build_room06_wardrobe(nat_sd[i], false)
		case 6: wa = ml.ml_build_room06_wardrobe(nat_sd[i], true);  wb = ml.ml_build_room06_wardrobe(nat_sd[i], true)
		}
		_, ok := record_uni_episode(&su, &mm_ml, &mm_u, &c_esh, &wa, &wb, 0, nat_mt[i], 20, nat_sd[i])
		if ok { su_ok += 1 }
	}
	regs := [4]ml.Room7_Regime{.C1_Familiar, .C2_Curved_Law, .C3_Noisy_TV, .C4_Repeatable_3D}
	vibs := [5]ml.Vib_Mode{.None, .Correlated, .Misleading, .Direction_Joint, .Midlife_Flipped}
	rk := 0
	for ri in 0 ..< 4 {
		for vi in 0 ..< 5 {
			sd := u64(107007 + rk * 37)
			wa := ml.ml_build_room07_unrewarded(sd, regs[ri], vibs[vi])
			wb := ml.ml_build_room07_unrewarded(sd, regs[ri], vibs[vi])
			_, ok := record_uni_episode(&su, &mm_ml, &mm_u, &c_esh, &wa, &wb, 0, 80, 20, sd)
			if ok { su_ok += 1 }
			rk += 1
		}
	}
	caps6 := [6]ml.Childhood_Capsule_64{c_esh, c_hse, c_vir, c_frz, c_kno, c_mac}
	for i in 0 ..< 6 {
		wa := ml.ml_build_garden_4th(208008)
		wb := ml.ml_build_garden_4th(208008)
		_, ok := record_uni_episode(&su, &mm_ml, &mm_u, &caps6[i], &wa, &wb, u8(i), 220, 20, 208008 + u64(i * 17))
		if ok { su_ok += 1 }
	}
	// Uni 8-subset bus ablation
	for sub in 0 ..< 8 {
		mask := ubus.UNI_MASK_W0_SPINE
		if (sub & 1) != 0 { mask |= ubus.UNI_MASK_W3_CHILD }
		if (sub & 2) != 0 { mask |= ubus.UNI_MASK_W1_BROOD }
		if (sub & 4) != 0 { mask |= ubus.UNI_MASK_W2_JESTER }
		w := ml.ml_build_garden_4th(208008)
		org := ubp.uni_init(&mm_u, ucap_from_ml(c_esh), 20, 208008, mask)
		cell := w.start_cell; w.actor_pos[0] = cell; w.actor_active[0] = true
		lc: u16 = 0; ld: i16 = 0; rb := false; cont := false; ex := false; tk: u32 = 0
		dig: u64 = 0xCBF2_9CE4_8422_2325
		for t := u32(0); t < 220; t += 1 {
			o := ml.ml_socket_sense(&w, cell, 0, t, lc, ld, rb)
			ou := obs_from_ml(&o)
			cu := ubp.uni_step(&org, t, &ou, cont)
			act, cd, dt, e_hit, r_b, c_h := ml.ml_socket_apply(&w, &cell, 0, t, ml.Socket_Cmd{kind = ml.Socket_Action(cu.kind), port = cu.port})
			org.total_cost += u64(cd); lc = cd; ld = dt; rb = r_b; cont = c_h
			fl := (u16(1) if o.is_exit_open else 0) | (u16(2) if o.has_silk_mark > 0 else 0) | (u16(4) if o.has_piton else 0) | (u16(8) if c_h else 0) | (u16(16) if o.other_actor_cnt > 0 else 0)
			dig = ml.ml_mix64(dig, u64(t) | (u64(act) << 32) | (u64(o.obs_tag) << 40))
			dig = ml.ml_mix64(dig, u64(u16(dt)) | (u64(cd) << 16) | (u64(fl) << 32))
			tk = t + 1; if e_hit { ex = true; break }
		}
		append_u8(&su, 1 if ex else 0); append_u32(&su, tk); append_u64(&su, org.total_cost); append_u64(&su, dig)
	}
	if os.write_entire_file(fmt.tprintf("%s\\seeker_uni_fixture.bin", fx_dir), su[:]) != nil { os.exit(2) }
	// Also write Odin Uni Cold-H dir for cross-language byte-exact verification
	cu_esh := ucap_from_ml(c_esh)
	u_cold_res := uw3.w3_cold_write(fmt.tprintf("%s\\uni_odin_cold", cold_dir), &mm_u, &cu_esh, 0)
	if !u_cold_res.ok { os.exit(3) }

	// ── PART 2: Fang (mallabor-a002) + Victy (victy-tiled-fang-a001) 30 episodes + ablation + Cold-H ──
	fang_cap := vw3.w3_cold_load(FANG_CAPSULE_DIR)
	if !fang_cap.ok { os.exit(4) }
	mm2 := ml2.ml_make_mother()
	mmu := vmom_from_ml2(mm2)
	c2_esh := ml2.ml2_make_base_cap(1, 0x4D4C_0E54_0001); ml2.ml2_apply_env(&c2_esh, 0); ml2.ml2_apply_env(&c2_esh, 1); ml2.ml2_apply_env(&c2_esh, 2)
	c2_hse := ml2.ml2_make_base_cap(2, 0x4D4C_045E_0002); ml2.ml2_apply_env(&c2_hse, 2); ml2.ml2_apply_env(&c2_hse, 1); ml2.ml2_apply_env(&c2_hse, 0)
	c2_vir := ml2.ml2_make_base_cap(3, 0x4D4C_7196_0003)
	c2_frz := ml2.ml2_make_base_cap(4, 0x4D4C_F202_0004); c2_frz.faculty_flags = 0b1010
	c2_kno := ml2.ml2_make_base_cap(5, 0x4D4C_B007_0005); c2_kno.skill_slots = c2_esh.skill_slots; c2_kno.skill_cnt = c2_esh.skill_cnt; c2_kno.faculty_flags = 0b0010
	c2_mac := ml2.ml2_make_base_cap(6, 0x4D4C_7AC4_0006); c2_mac.bias_packed = c2_esh.bias_packed; c2_mac.faculty_flags = 0b1101
	c2_esh_d := c2_esh; ml2.ml2_apply_env(&c2_esh_d, 0)
	c2_hse_d := c2_hse; ml2.ml2_apply_env(&c2_hse_d, 0)

	fv: [dynamic]u8; defer delete(fv)
	append_bytes(&fv, transmute([]u8)string("FVFIX001"))
	append_u32(&fv, 30)
	f_mom_sha := vbus.victy_mother_sha256(&fang_cap.mother)
	f_cap_sha := vbus.victy_capsule_digest(&fang_cap.capsule)
	append_bytes(&fv, f_mom_sha[:])
	append_bytes(&fv, f_cap_sha[:])

	fv_ok := 0
	caps2_6 := [6]ml2.Childhood_Capsule_64{c2_esh, c2_hse, c2_vir, c2_frz, c2_kno, c2_mac}
	for i in 0 ..< 6 {
		wa := ml2.hw_build_garden_4th(ml2.ML2_A001_GARDEN_SEED); wb := ml2.hw_build_garden_4th(ml2.ML2_A001_GARDEN_SEED)
		_, ok := record_victy_episode(&fv, &mm2, &mmu, &caps2_6[i], vcap_from_ml2(caps2_6[i]), &wa, &wb, u8(i), 220, 20, false, ml2.ML2_A001_GARDEN_SEED + u64(i * 17))
		if ok { fv_ok += 1 }
	}
	for p in 0 ..< 2 {
		c := c2_esh_d if p == 0 else c2_hse_d
		wa := ml2.hw_build_garden_4th(606006); wb := ml2.hw_build_garden_4th(606006)
		_, ok := record_victy_episode(&fv, &mm2, &mmu, &c, vcap_from_ml2(c), &wa, &wb, u8(p), 220, 20, false, 606006)
		if ok { fv_ok += 1 }
	}
	dcaps := [3]ml2.Childhood_Capsule_64{c2_esh_d, c2_hse_d, c2_vir}
	for i in 0 ..< 3 {
		wa := ml2.hw_build_flat_cave(606006); wb := ml2.hw_build_flat_cave(606006)
		_, ok := record_victy_episode(&fv, &mm2, &mmu, &dcaps[i], vcap_from_ml2(dcaps[i]), &wa, &wb, u8(i), 120, 20, false, 606006)
		if ok { fv_ok += 1 }
	}
	fseeds := [4]u64{705501, 705502, 705503, 705504}
	fcaps := [4]ml2.Childhood_Capsule_64{c2_esh, c2_hse, c2_kno, c2_vir}
	for sd in fseeds {
		for ci in 0 ..< 4 {
			wa := ml2.hw_build_garden_4th(sd); wb := ml2.hw_build_garden_4th(sd)
			_, ok := record_victy_episode(&fv, &mm2, &mmu, &fcaps[ci], vcap_from_ml2(fcaps[ci]), &wa, &wb, u8(ci), 220, 20, false, sd + u64(ci + 1))
			if ok { fv_ok += 1 }
		}
	}
	for tg in 0 ..< 2 {
		wa := ml2.hw_build_cathedral_h3(808008, tg == 1); wb := ml2.hw_build_cathedral_h3(808008, tg == 1)
		_, ok := record_victy_episode(&fv, &mm2, &mmu, &c2_esh, vcap_from_ml2(c2_esh), &wa, &wb, 0, 220, 20, true, 808008)
		if ok { fv_ok += 1 }
	}
	wc_a := ml2.hw_build_garden_4th(309009); wc_b := ml2.hw_build_garden_4th(309009)
	_, ok_c := record_victy_episode(&fv, &mm2, &fang_cap.mother, &c2_esh, fang_cap.capsule, &wc_a, &wc_b, 0, 220, 20, false, 309009)
	if ok_c { fv_ok += 1 }

	// Victy 8-subset bus ablation on Garden_4th_World (208008)
	for sub in 0 ..< 8 {
		mask := vbus.VICTY_MASK_W0_SPINE
		if (sub & 1) != 0 { mask |= vbus.VICTY_MASK_W3_CHILD }
		if (sub & 2) != 0 { mask |= vbus.VICTY_MASK_W1_BROOD }
		if (sub & 4) != 0 { mask |= vbus.VICTY_MASK_W2_JESTER }
		w := ml2.hw_build_garden_4th(ml2.ML2_A001_GARDEN_SEED)
		org := vbp.victy_init(&fang_cap.mother, fang_cap.capsule, 20, false, ml2.ML2_A001_GARDEN_SEED, mask)
		cell := w.start_cell; lc: u16 = 0; ld: i16 = 0; rb := false; cont := false; ex := false; tk: u32 = 0
		dig: u64 = 0xCBF2_9CE4_8422_2325
		for t := u32(0); t < 220; t += 1 {
			w.visits[cell] += 1
			obs := vbus.Victy_Obs{obs_tag = w.obs_tags[cell], n_ports = w.deg[cell], last_cost = lc, last_delta = ld, is_exit = (cell == w.exit_cell), has_silk = w.silk_marks[cell], has_piton = w.pitons[cell], rev_blocked = rb, use_tags = w.use_tags, actor_id = 0}
			for p in 0 ..< int(w.deg[cell]) {
				e := w.edges[cell][p]; if !e.blocked { obs.adm_mask |= u8(1) << uint(p) }
				obs.port_costs[p] = e.cost_fwd; obs.port_silk[p] = w.edge_silk[cell][p]; obs.port_piton[p] = w.pitons[e.to]; obs.port_pit_own[p] = w.piton_owner[e.to]; obs.port_obs[p] = w.obs_tags[e.to]
			}
			cmd := vbp.victy_step(&org, t, &obs, cont)
			ac := u8(cmd.kind); cd: u16 = 1; dt: i16 = 0; r_b := false; c_h := false
			switch cmd.kind {
			case .Exit: ex = true; ac = 9; cd = 1
			case .Piton_Drop: w.pitons[cell] = true; ac = 6; cd = 2
			case .Silk_Mark: if w.silk_marks[cell] < 250 { w.silk_marks[cell] += 1 }; ac = 5; cd = 1
			case .Stillness: ac = 2; cd = 1; r_b = true; c_h = true
			case .Move: e := &w.edges[cell][int(cmd.port)]; if w.edge_silk[cell][int(cmd.port)] < 250 { w.edge_silk[cell][int(cmd.port)] += 1 }; cd = e.cost_fwd; dt = e.delta_mrad; cell = e.to; ac = 0
			}
			org.total_cost += u64(cd); lc = cd; ld = dt; rb = r_b; cont = c_h
			dig = vbus.victy_mix64(dig, u64(t) | (u64(ac) << 32) | (u64(obs.obs_tag) << 40))
			dig = vbus.victy_mix64(dig, u64(u16(dt)) | (u64(cd) << 16))
			tk = t + 1; if ex { break }
		}
		append_u8(&fv, 1 if ex else 0); append_u32(&fv, tk); append_u64(&fv, org.total_cost); append_u64(&fv, org.ledger.alerts[2]); append_u64(&fv, dig)
	}
	if os.write_entire_file(fmt.tprintf("%s\\fang_victy_fixture.bin", fx_dir), fv[:]) != nil { os.exit(5) }
	v_cold_res := vw3.w3_cold_write(fmt.tprintf("%s\\victy_odin_cold", cold_dir), &fang_cap.mother, &fang_cap.capsule)
	if !v_cold_res.ok { os.exit(6) }

	fmt.printf("EXPORT_OK su=%d/38 su_bytes=%d fv=%d/30 fv_bytes=%d\n", su_ok, len(su), fv_ok, len(fv))
	if su_ok != 38 || fv_ok != 30 { os.exit(7) }
}
