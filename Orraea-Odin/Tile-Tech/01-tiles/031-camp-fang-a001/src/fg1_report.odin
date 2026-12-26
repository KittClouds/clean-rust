package camp_fang_a001

// ============================================================================
// Reporting, Binary/JSON Writers & Cold-H 0x00020500 Verification (FG1-G4).
// Writes Victy AND Tenaea-R1 seed-pack <= 64 B capsules via frozen w3_cold_*.
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import bus "../../victy/victy_bus"
import w3  "../../victy/tile_w3_child"
import ml  "../../mallabor/src"

fg1_write_bin :: proc(path: string, recs: []FG1_Episode_Rec_64) -> bool {
	if len(recs) == 0 { return false }
	raw := ([^]u8)(raw_data(recs))[:len(recs) * size_of(FG1_Episode_Rec_64)]
	return os.write_entire_file(path, raw) == nil
}

fg1_write_summaries :: proc(dir: string, f0, f1, f2, f3, f4: []FG1_Episode_Rec_64, fx_sha: string) -> bool {
	// F0 summary JSON (includes explicit k5/k7 zero-sensitivity counts!)
	{
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		w_names := [4]string{"Good_K_Garden", "Poisoned_K_Trap", "True_Tyrant", "X8_G2_PlasticFloor"}
		fmt.sbprintf(&sb, "{{\n  \"schema\": \"fg1-f0-mirror-v1\",\n  \"episodes\": %d,\n  \"worlds\": {{\n", len(f0))
		k5_chk := 0; k5_ok := 0; k7_ok := 0
		for r in f0 {
			if r.seed_id < 64 && r.world_or_arch == 0 && r.policy_or_stage == 3 {
				k5_chk += 1
				if (r.flags & FG1_FLAG_K5_ZERO) != 0 { k5_ok += 1 }
				if (r.flags & FG1_FLAG_K7_ZERO) != 0 { k7_ok += 1 }
			}
		}
		for w in 0 ..< 4 {
			fmt.sbprintf(&sb, "    \"%s\": {{\n", w_names[w])
			for c in 0 ..< 4 {
				ex := 0; cs: i64 = 0; tk: i64 = 0; al: i64 = 0; cc: i64 = 0; n := 0
				for r in f0 {
					if int(r.world_or_arch) == w && int(r.policy_or_stage) == c {
						n += 1; ex += int(r.status_code)
						cs += i64(r.evals_or_cost); tk += i64(r.ticks_or_steps)
						al += i64(r.metric_c_i32); cc += i64(r.metric_d_i32)
					}
				}
				fmt.sbprintf(&sb, "      \"cfg_%d\": {{\"n\": %d, \"exits\": %d, \"cost_sum\": %d, \"ticks_sum\": %d, \"alerts\": %d, \"contested\": %d}}%s\n",
					c, n, ex, cs, tk, al, cc, "," if c < 3 else "")
			}
			fmt.sbprintf(&sb, "    }}%s\n", "," if w < 3 else "")
		}
		fmt.sbprintf(&sb, "  }},\n  \"k5_zero_ok\": %d,\n  \"k7_zero_ok\": %d,\n  \"k5_k7_checked\": %d\n}}\n", k5_ok, k7_ok, k5_chk)
		if os.write_entire_file(fmt.tprintf("%s/F0-MIRROR.json", dir), transmute([]u8)strings.to_string(sb)) != nil { return false }
	}

	// F1 summary JSON
	{
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		fmt.sbprintf(&sb, "{{\n  \"schema\": \"fg1-f1-terrarium-v1\",\n  \"fixture_sha256\": \"%s\",\n  \"part_1a_episodes\": %d,\n  \"part_1a_rule_counts\": [", fx_sha, FG1_F1A_COUNT)
		rc1: [8]int; idem_cnt := 0; zero_rc: [8]int
		for r in f1[:FG1_F1A_COUNT] {
			rc1[r.stolen_rule_id] += 1
			zero_rc[r.aux_tag] += 1
			if (r.flags & FG1_FLAG_IDEMPOTENT) != 0 { idem_cnt += 1 }
		}
		for i in 0 ..< 8 { fmt.sbprintf(&sb, "%d%s", rc1[i], "," if i < 7 else "") }
		fmt.sbprintf(&sb, "],\n  \"part_1a_zero_state_counts\": [")
		for i in 0 ..< 8 { fmt.sbprintf(&sb, "%d%s", zero_rc[i], "," if i < 7 else "") }
		fmt.sbprintf(&sb, "],\n  \"part_1a_idempotent_v2_v3\": %d,\n  \"part_1b_worlds\": {{\n", idem_cnt)
		wn := [5]string{"TP_Binding_Q12", "RGCN_4Rel_Q12", "QK_Attn_Q12", "Ravine_Diag_Z2", "Noisy_Nonconvex_Trap"}
		rn := [6]string{"R0_IntSGD", "R1_IntMom", "R2_SignGD", "R3_SignMom_s2", "R4_DyadicRayMom", "R5_SecondDiffDirect"}
		for w in 0 ..< 5 {
			fmt.sbprintf(&sb, "    \"%s\": {{\n", wn[w])
			for ru in 0 ..< 6 {
				ls: i64 = 0; aux: i64 = 0; ev: i64 = 0; sol := 0; div := 0; bl := 0; n := 0
				for r in f1[FG1_F1A_COUNT:] {
					if int(r.world_or_arch) == w && int(r.aux_tag) == ru {
						n += 1; ls += i64(r.metric_a_q10); aux += i64(r.metric_b_q10); ev += i64(r.evals_or_cost)
						if r.status_code == 1 { sol += 1 }
						else if r.status_code == 2 { div += 1 }
						bl += int(r.metric_c_i32)
					}
				}
				fmt.sbprintf(&sb, "      \"%s\": {{\"n\": %d, \"loss_sum\": %d, \"aux_sum\": %d, \"evals_sum\": %d, \"solved\": %d, \"diverged\": %d, \"blowups\": %d}}%s\n",
					rn[ru], n, ls, aux, ev, sol, div, bl, "," if ru < 5 else "")
			}
			fmt.sbprintf(&sb, "    }}%s\n", "," if w < 4 else "")
		}
		fmt.sbprintf(&sb, "  }}\n}}\n")
		if os.write_entire_file(fmt.tprintf("%s/F1-TERRARIUM.json", dir), transmute([]u8)strings.to_string(sb)) != nil { return false }
	}

	// F2 summary JSON
	{
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		tn := [6]string{"Single_CW", "Single_Dark", "Single_QM_P4", "Parallel_MajVote", "OneWay_Chain", "Parallel_3Fang_Seam"}
		fmt.sbprintf(&sb, "{{\n  \"schema\": \"fg1-f2-seams-v1\",\n  \"part_2a\": {{\n")
		for p in 3 ..< 7 {
			fmt.sbprintf(&sb, "    \"P_%d\": {{\n", p)
			for tp in 0 ..< 6 {
				ac: i64 = 0; lp_eq := 0; lp_h := 0; n := 0
				for r in f2[:FG1_F2A_COUNT] {
					if int(r.world_or_arch) == p && int(r.policy_or_stage) == tp {
						n += 1; ac += i64(r.metric_a_q10)
						if r.metric_c_i32 == i32(p) { lp_eq += 1 }
						if r.metric_c_i32 == 2 { lp_h += 1 }
					}
				}
				fmt.sbprintf(&sb, "      \"%s\": {{\"n\": %d, \"acc_sum\": %d, \"period_lock_exact\": %d, \"alias_p2\": %d}}%s\n",
					tn[tp], n, ac, lp_eq, lp_h, "," if tp < 5 else "")
			}
			fmt.sbprintf(&sb, "    }}%s\n", "," if p < 6 else "")
		}
		fmt.sbprintf(&sb, "  }},\n  \"part_2b\": {{\n")
		rg := [2]string{"Invertible_Gauge", "NonInvertible_Lossy_1Bit"}
		md := [4]string{"A_Unaware_SameClock", "B_Frozen_Eye", "C_Aware_Decoupled", "D_Aware_GaugeBridge"}
		for rgi in 0 ..< 2 {
			fmt.sbprintf(&sb, "    \"%s\": {{\n", rg[rgi])
			for mi in 0 ..< 4 {
				ac: i64 = 0; col: i64 = 0; ge: i64 = 0; n := 0
				for r in f2[FG1_F2A_COUNT:] {
					if int(r.world_or_arch) == rgi && int(r.policy_or_stage) == mi {
						n += 1; ac += i64(r.metric_a_q10); col += i64(r.metric_c_i32); ge += i64(r.metric_b_q10)
					}
				}
				fmt.sbprintf(&sb, "      \"%s\": {{\"n\": %d, \"acc_sum\": %d, \"collisions\": %d, \"gauge_err\": %d}}%s\n",
					md[mi], n, ac, col, ge, "," if mi < 3 else "")
			}
			fmt.sbprintf(&sb, "    }}%s\n", "," if rgi < 1 else "")
		}
		fmt.sbprintf(&sb, "  }}\n}}\n")
		if os.write_entire_file(fmt.tprintf("%s/F2-SEAMS.json", dir), transmute([]u8)strings.to_string(sb)) != nil { return false }
	}

	// F3 summary JSON
	{
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		pn := [8]string{"LFSR_L3", "LFSR_L4", "LFSR_L5", "LFSR_L6", "Duel_V1_V2", "Asym_W16_vs_Full", "ToM2_vs_ToM1", "Meta_Theft"}
		fmt.sbprintf(&sb, "{{\n  \"schema\": \"fg1-f3-copywheel-v1\",\n  \"pairs\": {{\n")
		for pr in 0 ..< 8 {
			fmt.sbprintf(&sb, "    \"%s\": {{\n", pn[pr])
			for hi in 0 ..< 2 {
				ac: i64 = 0; rr: i64 = 0; mc: i64 = 0; ref := 0; n := 0
				for r in f3 {
					if int(r.world_or_arch) == pr && int(r.policy_or_stage) == hi {
						n += 1; ac += i64(r.metric_a_q10); rr += i64(r.metric_b_q10); mc += i64(r.metric_c_i32)
						if (r.flags & FG1_FLAG_REFUSED) != 0 { ref += 1 }
					}
				}
				fmt.sbprintf(&sb, "      \"h_%d\": {{\"n\": %d, \"metric_a_sum\": %d, \"metric_b_sum\": %d, \"metric_c_sum\": %d, \"refused\": %d}}%s\n",
					hi, n, ac, rr, mc, ref, "," if hi < 1 else "")
			}
			fmt.sbprintf(&sb, "    }}%s\n", "," if pr < 7 else "")
		}
		fmt.sbprintf(&sb, "  }}\n}}\n")
		if os.write_entire_file(fmt.tprintf("%s/F3-COPYWHEEL.json", dir), transmute([]u8)strings.to_string(sb)) != nil { return false }
	}

	// F4 summary JSON
	{
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		fn := [4]string{"OR_Redundant_Mask", "AND_3Way_Ghost", "Poison_SignFlip", "Adversarial_Structural_Mismatch"}
		fmt.sbprintf(&sb, "{{\n  \"schema\": \"fg1-f4-faculty-v1\",\n  \"families\": {{\n")
		for fa in 0 ..< 4 {
			fmt.sbprintf(&sb, "    \"%s\": {{\n", fn[fa])
			for cf in 0 ..< 8 {
				ac: i64 = 0; l1: i64 = 0; ref := 0; tr := 0; inv := 0; n := 0
				for r in f4 {
					if int(r.world_or_arch) == fa && int(r.policy_or_stage) == cf {
						n += 1; ac += i64(r.metric_a_q10); l1 += i64(r.metric_b_q10)
						if (r.flags & FG1_FLAG_REFUSED) != 0 { ref += 1 }
						if r.status_code == 1 { tr += 1 }
						else if r.status_code == 2 { inv += 1 }
					}
				}
				fmt.sbprintf(&sb, "      \"cfg_%d\": {{\"n\": %d, \"acc_sum\": %d, \"l1_sum\": %d, \"refused\": %d, \"transfer_ok\": %d, \"failed_inv\": %d}}%s\n",
					cf, n, ac, l1, ref, tr, inv, "," if cf < 7 else "")
			}
			fmt.sbprintf(&sb, "    }}%s\n", "," if fa < 3 else "")
		}
		fmt.sbprintf(&sb, "  }}\n}}\n")
		if os.write_entire_file(fmt.tprintf("%s/F4-FACULTY.json", dir), transmute([]u8)strings.to_string(sb)) != nil { return false }
	}
	return true
}

// Cold-H 0x00020500 roundtrip + tamper check via frozen victy/tile_w3_child
fg1_cold_write_bundle :: proc(dir: string, h_tag: u32, opt_cap: ^FG1_Tenaea_Opt_Capsule_64, fac_cap: ^FG1_Interaction_Capsule_64, is_seed_pack: bool) -> (ok: bool, cap_hex: [64]u8) {
	mm := fg1_mother_from_ml(ml.ml_make_mother())
	cap := bus.Childhood_Capsule_64{
		bias_packed = u32(0x1659), skill_slots = {opt_cap.rule_id, fac_cap.family_hint, 0, 0},
		skill_cap = 2, skill_cnt = 2, faculty_flags = 0b1111, incarnation = 1 + h_tag,
		policy_id = FG1_POLICY_ID, lineage_tag = opt_cap.lineage_tag if is_seed_pack else (0x4631_0000_0000 | u64(h_tag)),
	}
	res := w3.w3_cold_write(dir, &mm, &cap)
	if !res.ok { return false, res.capsule_hex }
	if is_seed_pack {
		// Also seal exact <= 64 B binary candidate capsules right alongside Cold-H envelope
		raw_opt := ([^]u8)(opt_cap)[:64]
		raw_fac := ([^]u8)(fac_cap)[:64]
		if os.write_entire_file(fmt.tprintf("%s/tenaea_r1_opt_capsule.bin", dir), raw_opt) != nil { return false, res.capsule_hex }
		if os.write_entire_file(fmt.tprintf("%s/tenaea_r1_faculty_capsule.bin", dir), raw_fac) != nil { return false, res.capsule_hex }
	}
	return true, res.capsule_hex
}

fg1_cold_verify_dir :: proc(dir: string) -> (ok: bool, reopen_b: u64, sha_chk: u64, handles: u32, cap_hex: [64]u8, mother_hex: [64]u8) {
	res := w3.w3_cold_load(dir)
	return res.ok, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, res.capsule_hex, res.mother_hex
}

fg1_cold_tamper_test :: proc(dir: string) -> bool {
	p := fmt.tprintf("%s/gen_0000.cold_H.bin", dir)
	data, err := os.read_entire_file(p, context.allocator)
	if err != nil || len(data) < 64 { return false }
	defer delete(data)
	orig := data[len(data) / 2]
	data[len(data) / 2] = orig ~ 0xFF
	if os.write_entire_file(p, data) != nil { return false }
	res := w3.w3_cold_load(dir)
	data[len(data) / 2] = orig
	_ = os.write_entire_file(p, data)
	return !res.ok
}

// Helper to verify exported capsule size + FNV integrity on disk
fg1_verify_seed_capsules_disk :: proc(dir: string) -> bool {
	po := fmt.tprintf("%s/tenaea_r1_opt_capsule.bin", dir)
	pf := fmt.tprintf("%s/tenaea_r1_faculty_capsule.bin", dir)
	bo, eo := os.read_entire_file(po, context.allocator)
	bf, ef := os.read_entire_file(pf, context.allocator)
	if eo != nil || ef != nil || len(bo) != 64 || len(bf) != 64 {
		if eo == nil { delete(bo) }
		if ef == nil { delete(bf) }
		return false
	}
	defer delete(bo); defer delete(bf)
	oc: FG1_Tenaea_Opt_Capsule_64; fc: FG1_Interaction_Capsule_64
	mem.copy(&oc, raw_data(bo), 64)
	mem.copy(&fc, raw_data(bf), 64)
	ok_o := (oc.magic == 0x314F_4E54 && oc.digest_u64 == fg1_fnv_bytes(bo[0:48]))
	ok_f := (fc.magic == 0x3146_4E54 && fc.digest_u64 == fg1_fnv_bytes(bf[0:56]))
	return ok_o && ok_f
}
