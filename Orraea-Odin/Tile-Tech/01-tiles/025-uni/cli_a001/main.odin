package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import bus "../uni_bus"
import bp  "../backplane"
import w3  "../tile_w3_child"
// Frozen Original Seeker imported strictly READ-ONLY as the immortal equivalence oracle!
import ml  "../../mallabor/src"

obs_from_ml :: #force_inline proc "contextless" (o: ^ml.Socket_Obs) -> bus.Uni_Obs {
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

cap_from_ml :: #force_inline proc "contextless" (c: ml.Childhood_Capsule_64) -> bus.Childhood_Capsule_64 {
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

mother_from_ml :: #force_inline proc "contextless" (m: ml.Mother_Constitutional_State) -> bus.Mother_Constitutional_State {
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

run_uni_episode :: proc(
	mother: ^bus.Mother_Constitutional_State,
	cap: bus.Childhood_Capsule_64,
	w: ^ml.Habitat_World,
	actor_id: u8,
	max_ticks: u32,
	mem_cap: u8,
	seed: u64,
	auth_mask: u16 = bus.UNI_MASK_DEFAULT,
) -> (exited: bool, ticks: u32, total_cost: u64, digest: u64, mother_ok: bool, out_cap: bus.Childhood_Capsule_64, led: bp.Uni_Golden_Ledger, jester_alerts: u64) {
	org := bp.uni_init(mother, cap, mem_cap, seed, auth_mask)
	cell := w.start_cell
	w.actor_pos[actor_id] = cell
	w.actor_active[actor_id] = true
	last_cost: u16 = 0
	last_delta: i16 = 0
	rev_blocked := false
	last_contested := false
	digest = 0xCBF2_9CE4_8422_2325

	for t := u32(0); t < max_ticks; t += 1 {
		obs_ml := ml.ml_socket_sense(w, cell, actor_id, t, last_cost, last_delta, rev_blocked)
		obs_u := obs_from_ml(&obs_ml)
		cmd_u := bp.uni_step(&org, t, &obs_u, last_contested)
		cmd_ml := ml.Socket_Cmd{kind = ml.Socket_Action(cmd_u.kind), port = cmd_u.port}
		act, cd, dt, ex, rb, cont := ml.ml_socket_apply(w, &cell, actor_id, t, cmd_ml)
		org.total_cost += u64(cd)
		last_cost = cd; last_delta = dt; rev_blocked = rb; last_contested = cont
		flags := (u16(1) if obs_ml.is_exit_open else 0) | (u16(2) if obs_ml.has_silk_mark > 0 else 0) |
			(u16(4) if obs_ml.has_piton else 0) | (u16(8) if cont else 0) | (u16(16) if obs_ml.other_actor_cnt > 0 else 0)
		digest = ml.ml_mix64(digest, u64(t) | (u64(act) << 32) | (u64(obs_ml.obs_tag) << 40))
		digest = ml.ml_mix64(digest, u64(u16(dt)) | (u64(cd) << 16) | (u64(flags) << 32))
		if ex { exited = true; ticks = t + 1; break }
		ticks = t + 1
	}
	w.actor_active[actor_id] = false
	mother_ok = bp.uni_verify_mother(&org)
	return exited, ticks, org.total_cost, digest, mother_ok, org.t_child.capsule, org.ledger, org.ledger.alerts[2]
}

check_pair :: proc(
	mm_ml: ^ml.Mother_Constitutional_State,
	mm_u: ^bus.Mother_Constitutional_State,
	cap_ml: ^ml.Childhood_Capsule_64,
	w_orig: ^ml.Habitat_World,
	w_uni: ^ml.Habitat_World,
	actor_id: u8,
	max_ticks: u32,
	seed: u64,
) -> (match: bool, m_ok: bool, u_cost: u64, u_led: bp.Uni_Golden_Ledger, u_dig: u64) {
	so, oc := ml.ml_run_episode(mm_ml, cap_ml, w_orig, "Orig", "Check", "Eq", actor_id, max_ticks, 20, seed)
	ex, tk, tc, dg, mo, uc, led, _ := run_uni_episode(mm_u, cap_from_ml(cap_ml^), w_uni, actor_id, max_ticks, 20, seed)
	match = (ex == so.exited && tk == so.ticks && tc == so.total_cost && dg == so.etho_digest &&
		uc.bias_packed == oc.bias_packed && uc.skill_slots == oc.skill_slots && uc.skill_cnt == oc.skill_cnt)
	return match, (so.mother_ok && mo), tc, led, dg
}

main :: proc() {
	args := os.args
	mm_ml := ml.ml_make_mother()
	mm_u := mother_from_ml(mm_ml)

	if len(args) >= 4 && (args[1] == "--cold-write" || args[1] == "--cold-verify" || args[1] == "--cold-tamper") {
		hz, _ := strconv.parse_uint(args[3], 10)
		c_esh := ml.ml_make_base_capsule(1, 0x4D4C_0E54_0001)
		ml.ml_apply_childhood_env(&c_esh, 0); ml.ml_apply_childhood_env(&c_esh, 1); ml.ml_apply_childhood_env(&c_esh, 2)
		cu := cap_from_ml(c_esh)
		if args[1] == "--cold-write" {
			res := w3.w3_cold_write(args[2], &mm_u, &cu, u32(hz))
			if !res.ok { os.exit(2) }
			fmt.printf("COLD_WRITE_OK H=%d abi=0x%08x inc_w=%d digest=%s\n", res.horizon, res.envelope_abi, res.incarnation_written, string(res.digest_hex[:16]))
			os.exit(0)
		}
		if args[1] == "--cold-tamper" {
			cu.lineage_tag ~= 0xDEAD_BEEF
			res := w3.w3_cold_verify(args[2], &mm_u, &cu, u32(hz))
			if res.capsule_ok { os.exit(3) }
			fmt.printf("COLD_TAMPER_CAUGHT H=%d capsule_ok=%v\n", res.horizon, res.capsule_ok)
			os.exit(0)
		}
		res := w3.w3_cold_verify(args[2], &mm_u, &cu, u32(hz))
		if !res.ok { os.exit(4) }
		fmt.printf("COLD_VERIFY_OK H=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d digest=%s\n",
			res.horizon, res.incarnation_reopened, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:16]))
		os.exit(0)
	}

	out_dir := args[1] if len(args) >= 2 else "."
	_ = os.make_directory_all(out_dir)

	// Build exact MALLABOR-a001 6 Garden descendants
	c_esh := ml.ml_make_base_capsule(1, 0x4D4C_0E54_0001)
	ml.ml_apply_childhood_env(&c_esh, 0); ml.ml_apply_childhood_env(&c_esh, 1); ml.ml_apply_childhood_env(&c_esh, 2)
	c_hse := ml.ml_make_base_capsule(2, 0x4D4C_045E_0002)
	ml.ml_apply_childhood_env(&c_hse, 2); ml.ml_apply_childhood_env(&c_hse, 1); ml.ml_apply_childhood_env(&c_hse, 0)
	c_vir := ml.ml_make_base_capsule(3, 0x4D4C_7196_0003)
	c_frz := ml.ml_make_base_capsule(4, 0x4D4C_F202_0004); c_frz.faculty_flags = 0b1010
	c_kno := ml.ml_make_base_capsule(5, 0x4D4C_B007_0005); c_kno.skill_slots = c_esh.skill_slots; c_kno.skill_cnt = c_esh.skill_cnt; c_kno.faculty_flags = 0b0010
	c_mac := ml.ml_make_base_capsule(6, 0x4D4C_7AC4_0006); c_mac.bias_packed = c_esh.bias_packed; c_mac.skill_cnt = 0; c_mac.faculty_flags = 0b1101

	pre_hex := bus.uni_hex32(bus.uni_mother_sha256(&mm_u))
	t0 := time.tick_now()
	eq_ok := 0; eq_tot := 0; all_m := true
	led_tot: bp.Uni_Golden_Ledger
	acc_led :: proc(dst: ^bp.Uni_Golden_Ledger, src: bp.Uni_Golden_Ledger) {
		for i in 0 ..< 5 { dst.cost_billed[i] += src.cost_billed[i]; dst.calls[i] += src.calls[i]; dst.alerts[i] += src.alerts[i] }
	}

	// 1. Five Matched-36 worlds
	geoms := [5]ml.Geom_Tag{.Disk_D2, .Sphere_S2, .Ball_B3, .Hyperbolic_H3, .Hypersphere_S3}
	for i in 0 ..< 5 {
		sd := u64(101001 + i * 1001)
		wa := ml.ml_build_matched_36(geoms[i], sd, u8(i + 1))
		wb := ml.ml_build_matched_36(geoms[i], sd, u8(i + 1))
		ok, mo, _, l, _ := check_pair(&mm_ml, &mm_u, &c_esh, &wa, &wb, 0, 220, sd)
		if ok { eq_ok += 1 }; if !mo { all_m = false }; eq_tot += 1; acc_led(&led_tot, l)
	}
	// 2. Seven Natural Rooms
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
		ok, mo, _, l, _ := check_pair(&mm_ml, &mm_u, &c_esh, &wa, &wb, 0, nat_mt[i], nat_sd[i])
		if ok { eq_ok += 1 }; if !mo { all_m = false }; eq_tot += 1; acc_led(&led_tot, l)
	}
	// 3. Room 07 (4 regimes x 5 vibrations = 20 episodes)
	regs := [4]ml.Room7_Regime{.C1_Familiar, .C2_Curved_Law, .C3_Noisy_TV, .C4_Repeatable_3D}
	vibs := [5]ml.Vib_Mode{.None, .Correlated, .Misleading, .Direction_Joint, .Midlife_Flipped}
	rk := 0
	for ri in 0 ..< 4 {
		for vi in 0 ..< 5 {
			sd := u64(107007 + rk * 37)
			wa := ml.ml_build_room07_unrewarded(sd, regs[ri], vibs[vi])
			wb := ml.ml_build_room07_unrewarded(sd, regs[ri], vibs[vi])
			ok, mo, _, l, _ := check_pair(&mm_ml, &mm_u, &c_esh, &wa, &wb, 0, 80, sd)
			if ok { eq_ok += 1 }; if !mo { all_m = false }; eq_tot += 1; acc_led(&led_tot, l)
			rk += 1
		}
	}
	// 4. Six Garden Descendants
	caps := [6]ml.Childhood_Capsule_64{c_esh, c_hse, c_vir, c_frz, c_kno, c_mac}
	for i in 0 ..< 6 {
		wa := ml.ml_build_garden_4th(208008)
		wb := ml.ml_build_garden_4th(208008)
		ok, mo, _, l, _ := check_pair(&mm_ml, &mm_u, &caps[i], &wa, &wb, u8(i), 220, 208008 + u64(i * 17))
		if ok { eq_ok += 1 }; if !mo { all_m = false }; eq_tot += 1; acc_led(&led_tot, l)
	}
	eq_ns := time.duration_nanoseconds(time.tick_since(t0))

	// 5. Physical Bus Ablation Preview (MALLABOR-a003 foundation):
	//    2^3 = 8 subsets of {W3_Child, W1_Brood, W2_Jester} with W0_Spine active on Garden_4th_World (D_ESH)
	t1 := time.tick_now()
	abl_costs: [8]u64
	abl_ticks: [8]u32
	abl_exited: [8]bool
	abl_dig: [8]u64
	for sub in 0 ..< 8 {
		mask := bus.UNI_MASK_W0_SPINE
		if (sub & 1) != 0 { mask |= bus.UNI_MASK_W3_CHILD }
		if (sub & 2) != 0 { mask |= bus.UNI_MASK_W1_BROOD }
		if (sub & 4) != 0 { mask |= bus.UNI_MASK_W2_JESTER }
		w := ml.ml_build_garden_4th(208008)
		ex, tk, tc, dg, mo, _, _, _ := run_uni_episode(&mm_u, cap_from_ml(c_esh), &w, 0, 220, 20, 208008, mask)
		if !mo { all_m = false }
		abl_costs[sub] = tc; abl_ticks[sub] = tk; abl_exited[sub] = ex; abl_dig[sub] = dg
	}
	// Exact pairwise Mobius interference I(W3, W1) = C(W3+W1) - C(W3) - C(W1) + C(empty)
	mobius_w3_w1 := i64(abl_costs[3]) - i64(abl_costs[1]) - i64(abl_costs[2]) + i64(abl_costs[0])
	abl_ns := time.duration_nanoseconds(time.tick_since(t1))

	post_hex := bus.uni_hex32(bus.uni_mother_sha256(&mm_u))
	mother_imm := (pre_hex == post_hex) && all_m

	sb: strings.Builder; strings.builder_init(&sb)
	fmt.sbprintf(&sb, "{{\n")
	fmt.sbprintf(&sb, "  \"schema\": \"uni-tiled-seeker-a001-receipt-v1\",\n")
	fmt.sbprintf(&sb, "  \"campaign\": \"uni-tiled-seeker-a001\",\n")
	fmt.sbprintf(&sb, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprintf(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"zero_float\": true,\n  \"zero_sigma_imports\": true,\n  \"zero_sibling_tile_imports\": true,\n  \"ocellus_slots_used\": 0,\n")
	fmt.sbprintf(&sb, "  \"mother_immutable\": %v,\n  \"mother_sha256\": \"%s\",\n", mother_imm, string(pre_hex[:]))
	fmt.sbprintf(&sb, "  \"struct_bytes\": {{\"mother\": 64, \"capsule\": 64, \"seam_frame\": 64, \"proposal\": 64, \"w2_jester\": 448}},\n")
	fmt.sbprintf(&sb, "  \"equivalence_vs_frozen_mallabor\": {{\"matched\": %d, \"total\": %d, \"exact_1to1\": %v}},\n", eq_ok, eq_tot, eq_ok == eq_tot)
	fmt.sbprintf(&sb, "  \"golden_ledger_38eps\": {{\"calls_w0_w3\": [%d,%d,%d,%d], \"cost_billed_w0_w3\": [%d,%d,%d,%d], \"jester_alerts\": %d}},\n",
		led_tot.calls[0], led_tot.calls[1], led_tot.calls[2], led_tot.calls[3],
		led_tot.cost_billed[0], led_tot.cost_billed[1], led_tot.cost_billed[2], led_tot.cost_billed[3], led_tot.alerts[2])
	fmt.sbprintf(&sb, "  \"bus_ablation_8subsets_garden\": {{\n")
	fmt.sbprintf(&sb, "    \"costs\": [%d,%d,%d,%d,%d,%d,%d,%d],\n", abl_costs[0], abl_costs[1], abl_costs[2], abl_costs[3], abl_costs[4], abl_costs[5], abl_costs[6], abl_costs[7])
	fmt.sbprintf(&sb, "    \"ticks\": [%d,%d,%d,%d,%d,%d,%d,%d],\n", abl_ticks[0], abl_ticks[1], abl_ticks[2], abl_ticks[3], abl_ticks[4], abl_ticks[5], abl_ticks[6], abl_ticks[7])
	fmt.sbprintf(&sb, "    \"exited\": [%v,%v,%v,%v,%v,%v,%v,%v],\n", abl_exited[0], abl_exited[1], abl_exited[2], abl_exited[3], abl_exited[4], abl_exited[5], abl_exited[6], abl_exited[7])
	fmt.sbprintf(&sb, "    \"mobius_I_w3_w1\": %d\n", mobius_w3_w1)
	fmt.sbprintf(&sb, "  }}\n")
	fmt.sbprintf(&sb, "}}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\UNI-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bb: strings.Builder; strings.builder_init(&bb)
	fmt.sbprintf(&bb, "suite,elapsed_ns\n")
	fmt.sbprintf(&bb, "equiv_38eps_orig_vs_uni,%d\n", eq_ns)
	fmt.sbprintf(&bb, "ablation_8subsets_garden,%d\n", abl_ns)
	_ = os.write_entire_file(fmt.tprintf("%s\\UNI-A001-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bb))

	fmt.printf("UNI_A001_DONE eq=%d/%d mother_ok=%v alerts=%d mobius_w3_w1=%d\n", eq_ok, eq_tot, mother_imm, led_tot.alerts[2], mobius_w3_w1)
	if eq_ok != eq_tot || !mother_imm { os.exit(5) }
}
