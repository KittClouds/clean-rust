package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import bus "../victy_bus"
import bp  "../backplane"
import w3  "../tile_w3_child"
// Frozen mallabor-a002 imported strictly READ-ONLY as the Fang_of_Victory equivalence oracle!
import ml2 "../../mallabor-a002/src"

FANG_CAPSULE_DIR :: "C:/code land/clean-rust/Orraea-Odin/fang-of-victory/cold-h-capsule"
EXP_MOTHER_HEX   :: "e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8"
EXP_CAPSULE_HEX  :: "c09e55a550b36ca6a2792b0af1eda0909c23fed1f4ced63fa47dc3fd55be58a5"

cap_from_ml2 :: #force_inline proc "contextless" (c: ml2.Childhood_Capsule_64) -> bus.Childhood_Capsule_64 {
	return bus.Childhood_Capsule_64{
		bias_packed = c.bias_packed, skill_slots = c.skill_slots, skill_cap = c.skill_cap, skill_cnt = c.skill_cnt,
		faculty_flags = c.faculty_flags, incarnation = c.incarnation, policy_id = c.policy_id, molts = c.molts,
		ticks_trained = c.ticks_trained, etho_events = c.etho_events, lineage_tag = c.lineage_tag,
		childhood_seq = c.childhood_seq, pad_u32 = c.pad_u32, env_history_mask = c.env_history_mask, reserved = c.reserved,
	}
}
mother_from_ml2 :: #force_inline proc "contextless" (m: ml2.Mother_Constitutional_State) -> bus.Mother_Constitutional_State {
	return bus.Mother_Constitutional_State{
		policy_id = m.policy_id, mother_baseline_th = m.mother_baseline_th, constitutional_salt = m.constitutional_salt,
		belay_locked = m.belay_locked, belnap_non_cancel = m.belnap_non_cancel, cold_h_integrity = m.cold_h_integrity,
		mother_immutable = m.mother_immutable, reserved = m.reserved,
	}
}

run_victy_episode :: proc(
	mother: ^bus.Mother_Constitutional_State,
	cap: bus.Childhood_Capsule_64,
	w: ^ml2.H_World,
	actor_id: u8,
	max_ticks: u32,
	mem_cap: u8,
	use_path_hist: bool,
	seed: u64,
	auth_mask: u16 = bus.VICTY_MASK_DEFAULT,
) -> (exited: bool, ticks: u32, cost: u64, dig: u64, mother_ok: bool, out_cap: bus.Childhood_Capsule_64, led: bp.Victy_Golden_Ledger) {
	org := bp.victy_init(mother, cap, mem_cap, use_path_hist, seed, auth_mask)
	cell := w.start_cell
	last_cost: u16 = 0; last_delta: i16 = 0; rev_blk := false; last_cont := false
	dig = 0xCBF2_9CE4_8422_2325

	for t := u32(0); t < max_ticks; t += 1 {
		w.visits[cell] += 1
		if w.cut_after_vis > 0 && !w.did_hub_cut && cell == w.cut_all_hub && w.visits[cell] >= w.cut_after_vis {
			w.did_hub_cut = true
			for p in 0 ..< int(w.deg[cell]) {
				w.edges[cell][p].blocked = true
				to := w.edges[cell][p].to; rp := int(w.edges[cell][p].rev_port)
				w.edges[to][rp].blocked = true
			}
		}
		obs := bus.Victy_Obs{
			obs_tag = w.obs_tags[cell], n_ports = w.deg[cell], last_cost = last_cost, last_delta = last_delta,
			is_exit = (cell == w.exit_cell), has_silk = w.silk_marks[cell], has_piton = w.pitons[cell],
			rev_blocked = rev_blk, use_tags = w.use_tags, actor_id = actor_id,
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
		cmd := bp.victy_step(&org, t, &obs, last_cont)
		act_code := u8(cmd.kind); cd: u16 = 1; dt: i16 = 0; rb := false; cont := false
		switch cmd.kind {
		case .Exit:
			exited = true; act_code = 9; cd = 1
		case .Piton_Drop:
			w.pitons[cell] = true
			if w.use_tags { w.piton_owner[cell] = i8(actor_id) }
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
		dig = bus.victy_mix64(dig, u64(t) | (u64(act_code) << 32) | (u64(obs.obs_tag) << 40))
		dig = bus.victy_mix64(dig, u64(u16(dt)) | (u64(cd) << 16))
		ticks = t + 1
		if exited { break }
	}
	mother_ok = bp.victy_verify_mother(&org)
	return exited, ticks, org.total_cost, dig, mother_ok, org.t_child.capsule, org.ledger
}

check_ml2_pair :: proc(
	mm2: ^ml2.Mother_Constitutional_State,
	mmu: ^bus.Mother_Constitutional_State,
	cap2: ^ml2.Childhood_Capsule_64,
	wa, wb: ^ml2.H_World,
	actor_id: u8,
	max_ticks: u32,
	use_ph: bool,
	seed: u64,
) -> (ok: bool, m_ok: bool, led: bp.Victy_Golden_Ledger, u_cost: u64, u_ex: bool, u_tk: u32) {
	eo := ml2.ml2_seeker_episode(mm2, cap2, wa, "Fang", "Eq", actor_id, max_ticks, 20, use_ph, seed)
	ex, tk, tc, dg, mo, uc, l := run_victy_episode(mmu, cap_from_ml2(cap2^), wb, actor_id, max_ticks, 20, use_ph, seed)
	ok = (ex == eo.exited && tk == eo.ticks && tc == eo.cost && dg == eo.etho_digest &&
		uc.bias_packed == eo.bias_packed && uc.skill_slots == eo.skills && uc.skill_cnt == eo.skill_cnt)
	return ok, (eo.mother_ok && mo), l, tc, ex, tk
}

main :: proc() {
	args := os.args
	if len(args) >= 3 && args[1] == "--cold-verify-dir" {
		lr := w3.w3_cold_load(args[2])
		if !lr.ok { os.exit(4) }
		fmt.printf("COLD_LOAD_OK abi=0x%08x mother=%s capsule=%s\n", lr.envelope_abi, string(lr.mother_hex[:16]), string(lr.capsule_hex[:16]))
		os.exit(0)
	}
	out_dir := args[1] if len(args) >= 2 else "."
	cold_out := args[2] if len(args) >= 3 else ""
	_ = os.make_directory_all(out_dir)

	// 1. Awaken Victy READ-ONLY directly from frozen fang-of-victory/cold-h-capsule/!
	fang_cap := w3.w3_cold_load(FANG_CAPSULE_DIR)
	if !fang_cap.ok { fmt.eprintln("FANG CAPSULE LOAD FAILED"); os.exit(2) }
	fang_m_ok := string(fang_cap.mother_hex[:]) == EXP_MOTHER_HEX
	fang_c_ok := string(fang_cap.capsule_hex[:]) == EXP_CAPSULE_HEX
	if !fang_m_ok || !fang_c_ok {
		fmt.eprintf("FANG CAPSULE HASH MISMATCH m=%s c=%s\n", string(fang_cap.mother_hex[:]), string(fang_cap.capsule_hex[:]))
		os.exit(3)
	}
	if len(cold_out) > 0 {
		wr := w3.w3_cold_write(cold_out, &fang_cap.mother, &fang_cap.capsule)
		if !wr.ok { os.exit(6) }
		fmt.printf("VICTY_COLD_ROUNDTRIP_OK abi=0x%08x capsule=%s\n", wr.envelope_abi, string(wr.capsule_hex[:16]))
	}

	// Build exact MALLABOR-a002 descendants for 30-episode equivalence suite
	mm2 := ml2.ml_make_mother()
	mmu := mother_from_ml2(mm2)
	c_esh := ml2.ml2_make_base_cap(1, 0x4D4C_0E54_0001); ml2.ml2_apply_env(&c_esh, 0); ml2.ml2_apply_env(&c_esh, 1); ml2.ml2_apply_env(&c_esh, 2)
	c_hse := ml2.ml2_make_base_cap(2, 0x4D4C_045E_0002); ml2.ml2_apply_env(&c_hse, 2); ml2.ml2_apply_env(&c_hse, 1); ml2.ml2_apply_env(&c_hse, 0)
	c_vir := ml2.ml2_make_base_cap(3, 0x4D4C_7196_0003)
	c_frz := ml2.ml2_make_base_cap(4, 0x4D4C_F202_0004); c_frz.faculty_flags = 0b1010
	c_kno := ml2.ml2_make_base_cap(5, 0x4D4C_B007_0005); c_kno.skill_slots = c_esh.skill_slots; c_kno.skill_cnt = c_esh.skill_cnt; c_kno.faculty_flags = 0b0010
	c_mac := ml2.ml2_make_base_cap(6, 0x4D4C_7AC4_0006); c_mac.bias_packed = c_esh.bias_packed; c_mac.faculty_flags = 0b1101
	c_esh_d := c_esh; ml2.ml2_apply_env(&c_esh_d, 0)
	c_hse_d := c_hse; ml2.ml2_apply_env(&c_hse_d, 0)

	t0 := time.tick_now()
	eq_ok := 0; eq_tot := 0; all_m := true
	led_tot: bp.Victy_Golden_Ledger
	acc :: proc(dst: ^bp.Victy_Golden_Ledger, src: bp.Victy_Golden_Ledger) {
		for i in 0 ..< 5 { dst.cost_billed[i] += src.cost_billed[i]; dst.calls[i] += src.calls[i]; dst.alerts[i] += src.alerts[i] }
	}
	// A. 6 Garden 208008 replay
	caps6 := [6]ml2.Childhood_Capsule_64{c_esh, c_hse, c_vir, c_frz, c_kno, c_mac}
	for i in 0 ..< 6 {
		wa := ml2.hw_build_garden_4th(ml2.ML2_A001_GARDEN_SEED); wb := ml2.hw_build_garden_4th(ml2.ML2_A001_GARDEN_SEED)
		ok, mo, l, _, _, _ := check_ml2_pair(&mm2, &mmu, &caps6[i], &wa, &wb, u8(i), 220, false, ml2.ML2_A001_GARDEN_SEED + u64(i * 17))
		if ok { eq_ok += 1 }; if !mo { all_m = false }; eq_tot += 1; acc(&led_tot, l)
	}
	// B. 2 recency controls + 3 delayed flat cave
	for p in 0 ..< 2 {
		c := c_esh_d if p == 0 else c_hse_d
		wa := ml2.hw_build_garden_4th(606006); wb := ml2.hw_build_garden_4th(606006)
		ok, mo, l, _, _, _ := check_ml2_pair(&mm2, &mmu, &c, &wa, &wb, u8(p), 220, false, 606006)
		if ok { eq_ok += 1 }; if !mo { all_m = false }; eq_tot += 1; acc(&led_tot, l)
	}
	dcaps := [3]ml2.Childhood_Capsule_64{c_esh_d, c_hse_d, c_vir}
	for i in 0 ..< 3 {
		wa := ml2.hw_build_flat_cave(606006); wb := ml2.hw_build_flat_cave(606006)
		ok, mo, l, _, _, _ := check_ml2_pair(&mm2, &mmu, &dcaps[i], &wa, &wb, u8(i), 120, false, 606006)
		if ok { eq_ok += 1 }; if !mo { all_m = false }; eq_tot += 1; acc(&led_tot, l)
	}
	// C. 16 fresh Garden seeds (705501..705504 x 4)
	fseeds := [4]u64{705501, 705502, 705503, 705504}
	fcaps := [4]ml2.Childhood_Capsule_64{c_esh, c_hse, c_kno, c_vir}
	for sd in fseeds {
		for ci in 0 ..< 4 {
			wa := ml2.hw_build_garden_4th(sd); wb := ml2.hw_build_garden_4th(sd)
			ok, mo, l, _, _, _ := check_ml2_pair(&mm2, &mmu, &fcaps[ci], &wa, &wb, u8(ci), 220, false, sd + u64(ci + 1))
			if ok { eq_ok += 1 }; if !mo { all_m = false }; eq_tot += 1; acc(&led_tot, l)
		}
	}
	// D. 2 X3 path-history Cathedral H3 (untagged & tagged!)
	for tg in 0 ..< 2 {
		wa := ml2.hw_build_cathedral_h3(808008, tg == 1); wb := ml2.hw_build_cathedral_h3(808008, tg == 1)
		ok, mo, l, _, _, _ := check_ml2_pair(&mm2, &mmu, &c_esh, &wa, &wb, 0, 220, true, 808008)
		if ok { eq_ok += 1 }; if !mo { all_m = false }; eq_tot += 1; acc(&led_tot, l)
	}
	// E. 1 Censored Cold-H wake directly from Fang_of_Victory capsule (seed 309009)
	wc_a := ml2.hw_build_garden_4th(309009); wc_b := ml2.hw_build_garden_4th(309009)
	eo_c := ml2.ml2_seeker_episode(&mm2, &c_esh, &wc_a, "Fang", "ColdH", 0, 220, 20, false, 309009)
	v_ex, v_tk, v_tc, v_dg, v_mo, v_oc, v_l := run_victy_episode(&fang_cap.mother, fang_cap.capsule, &wc_b, 0, 220, 20, false, 309009)
	if v_ex == eo_c.exited && v_tk == eo_c.ticks && v_tc == eo_c.cost && v_dg == eo_c.etho_digest && v_oc.bias_packed == eo_c.bias_packed { eq_ok += 1 }
	if !v_mo { all_m = false }
	eq_tot += 1; acc(&led_tot, v_l)
	eq_ns := time.duration_nanoseconds(time.tick_since(t0))

	// 2. Physical 8-subset bus ablation on Garden_4th_World (208008) using Fang's live woken capsule!
	t1 := time.tick_now()
	abl_costs: [8]u64; abl_ticks: [8]u32; abl_exited: [8]bool; abl_alerts: [8]u64
	for sub in 0 ..< 8 {
		mask := bus.VICTY_MASK_W0_SPINE
		if (sub & 1) != 0 { mask |= bus.VICTY_MASK_W3_CHILD }
		if (sub & 2) != 0 { mask |= bus.VICTY_MASK_W1_BROOD }
		if (sub & 4) != 0 { mask |= bus.VICTY_MASK_W2_JESTER }
		w := ml2.hw_build_garden_4th(ml2.ML2_A001_GARDEN_SEED)
		ex, tk, tc, _, mo, _, l := run_victy_episode(&fang_cap.mother, fang_cap.capsule, &w, 0, 220, 20, false, ml2.ML2_A001_GARDEN_SEED, mask)
		if !mo { all_m = false }
		abl_costs[sub] = tc; abl_ticks[sub] = tk; abl_exited[sub] = ex; abl_alerts[sub] = l.alerts[2]
	}
	mobius_w3_w1 := i64(abl_costs[3]) - i64(abl_costs[1]) - i64(abl_costs[2]) + i64(abl_costs[0])
	abl_ns := time.duration_nanoseconds(time.tick_since(t1))

	sb: strings.Builder; strings.builder_init(&sb)
	fmt.sbprintf(&sb, "{{\n")
	fmt.sbprintf(&sb, "  \"schema\": \"victy-tiled-fang-a001-receipt-v1\",\n")
	fmt.sbprintf(&sb, "  \"campaign\": \"victy-tiled-fang-a001\",\n")
	fmt.sbprintf(&sb, "  \"authority\": \"proposed\",\n")
	fmt.sbprintf(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprintf(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&sb, "  \"zero_float\": true,\n  \"zero_sigma_imports\": true,\n  \"zero_sibling_tile_imports\": true,\n  \"ocellus_slots_used\": 0,\n")
	fmt.sbprintf(&sb, "  \"woken_from_fang_capsule\": {{\"abi\": \"0x%08x\", \"mother_sha256\": \"%s\", \"capsule_sha256\": \"%s\", \"reopen_bytes\": %d, \"sha_checks\": %d, \"handles\": %d, \"mother_ok\": %v}},\n",
		fang_cap.envelope_abi, string(fang_cap.mother_hex[:]), string(fang_cap.capsule_hex[:]),
		fang_cap.reopen_payload_bytes, fang_cap.reopen_payload_sha_checks, fang_cap.max_live_handles, all_m)
	fmt.sbprintf(&sb, "  \"equivalence_vs_frozen_mallabor_a002\": {{\"matched\": %d, \"total\": %d, \"exact_1to1\": %v}},\n", eq_ok, eq_tot, eq_ok == eq_tot)
	fmt.sbprintf(&sb, "  \"golden_ledger_30eps\": {{\"calls_w0_w3\": [%d,%d,%d,%d], \"cost_billed_w0_w3\": [%d,%d,%d,%d], \"jester_echo_alerts\": %d}},\n",
		led_tot.calls[0], led_tot.calls[1], led_tot.calls[2], led_tot.calls[3],
		led_tot.cost_billed[0], led_tot.cost_billed[1], led_tot.cost_billed[2], led_tot.cost_billed[3], led_tot.alerts[2])
	fmt.sbprintf(&sb, "  \"bus_ablation_8subsets_garden\": {{\n")
	fmt.sbprintf(&sb, "    \"costs\": [%d,%d,%d,%d,%d,%d,%d,%d],\n", abl_costs[0], abl_costs[1], abl_costs[2], abl_costs[3], abl_costs[4], abl_costs[5], abl_costs[6], abl_costs[7])
	fmt.sbprintf(&sb, "    \"ticks\": [%d,%d,%d,%d,%d,%d,%d,%d],\n", abl_ticks[0], abl_ticks[1], abl_ticks[2], abl_ticks[3], abl_ticks[4], abl_ticks[5], abl_ticks[6], abl_ticks[7])
	fmt.sbprintf(&sb, "    \"exited\": [%v,%v,%v,%v,%v,%v,%v,%v],\n", abl_exited[0], abl_exited[1], abl_exited[2], abl_exited[3], abl_exited[4], abl_exited[5], abl_exited[6], abl_exited[7])
	fmt.sbprintf(&sb, "    \"alerts_w2\": [%d,%d,%d,%d,%d,%d,%d,%d],\n", abl_alerts[0], abl_alerts[1], abl_alerts[2], abl_alerts[3], abl_alerts[4], abl_alerts[5], abl_alerts[6], abl_alerts[7])
	fmt.sbprintf(&sb, "    \"mobius_I_w3_w1\": %d\n", mobius_w3_w1)
	fmt.sbprintf(&sb, "  }}\n")
	fmt.sbprintf(&sb, "}}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\VICTY-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bb: strings.Builder; strings.builder_init(&bb)
	fmt.sbprintf(&bb, "suite,elapsed_ns\n")
	fmt.sbprintf(&bb, "equiv_30eps_fang_vs_victy,%d\n", eq_ns)
	fmt.sbprintf(&bb, "ablation_8subsets_garden,%d\n", abl_ns)
	_ = os.write_entire_file(fmt.tprintf("%s\\VICTY-A001-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bb))

	fmt.printf("VICTY_A001_DONE eq=%d/%d mother_ok=%v jester_alerts=%d mobius_w3_w1=%d\n", eq_ok, eq_tot, all_m, led_tot.alerts[2], mobius_w3_w1)
	if eq_ok != eq_tot || !all_m { os.exit(5) }
}
