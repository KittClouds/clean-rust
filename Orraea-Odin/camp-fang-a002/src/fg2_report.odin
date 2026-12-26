package camp_fang_a002

// ============================================================================
// FG2 Summary JSON Emitters & Cold-H 0x00020500 Blueprint Pack (G1..G5 <= 64B).
// ============================================================================

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import bus "../../victy/victy_bus"
import w3  "../../victy/tile_w3_child"

fg2_write_bin :: proc(path: string, recs: []FG2_Episode_Rec_64) -> bool {
	if len(recs) == 0 { return false }
	raw := ([^]u8)(raw_data(recs))[:len(recs) * size_of(FG2_Episode_Rec_64)]
	return os.write_entire_file(path, raw) == nil
}

fg2_write_summaries :: proc(dir: string, g1, g2, g3, g4, g5: []FG2_Episode_Rec_64, fx_sha: string) -> bool {
	// G1 summary
	{
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		fmt.sbprintf(&sb, "{{\n  \"schema\": \"fg2-g1-curl-v1\",\n  \"fixture_sha256\": \"%s\",\n  \"g1b\": {{\n", fx_sha)
		wn := [4]string{"Pure_Minimax", "Skew_Saddle", "Conservative_Ravine", "Noisy_Curl_Trap"}
		rn := [6]string{"Int_GDA", "Int_SignGDA", "Int_ExtraGrad", "Int_OptimisticGDA", "NegMom", "CurlGated_Hybrid"}
		for w in 0 ..< 4 {
			fmt.sbprintf(&sb, "    \"%s\": {{\n", wn[w])
			for ru in 0 ..< 6 {
				n := 0; cv := 0; dv := 0; bu := 0; r2s: i64 = 0
				for r in g1[FG2_G1A_COUNT : FG2_G1A_COUNT + FG2_G1B_COUNT] {
					if int(r.world_or_alg) == w && int(r.policy_or_mode) == ru {
						n += 1; r2s += i64(r.metric_a_q10)
						if r.status_code == 1 { cv += 1 } else if r.status_code == 2 { dv += 1 }
						bu += int(r.metric_c_i32)
					}
				}
				fmt.sbprintf(&sb, "      \"%s\": {{\"n\": %d, \"r2_sum\": %d, \"converged\": %d, \"diverged\": %d, \"blowups\": %d}}%s\n",
					rn[ru], n, r2s, cv, dv, bu, "," if ru < 5 else "")
			}
			fmt.sbprintf(&sb, "    }}%s\n", "," if w < 3 else "")
		}
		fmt.sbprintf(&sb, "  }},\n  \"g1c_witness\": {{\n")
		nn := [4]string{"noise_0", "noise_low", "noise_med", "noise_high"}
		for nl in 0 ..< 4 {
			ok := 0; fp := 0; fn := 0; n := 0
			for r in g1[FG2_G1A_COUNT + FG2_G1B_COUNT:] {
				if int(r.policy_or_mode) == nl {
					n += 1; ok += int(r.status_code); fp += int(r.metric_c_i32); fn += int(r.metric_d_i32)
				}
			}
			fmt.sbprintf(&sb, "    \"%s\": {{\"n\": %d, \"correct\": %d, \"fp_rot\": %d, \"fn_rot\": %d}}%s\n", nn[nl], n, ok, fp, fn, "," if nl < 3 else "")
		}
		fmt.sbprintf(&sb, "  }}\n}}\n")
		if os.write_entire_file(fmt.tprintf("%s/G1-CURL.json", dir), transmute([]u8)strings.to_string(sb)) != nil { return false }
	}
	// G2 summary
	{
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		cn := [4]string{"Forward_4Ph", "Reversed_4Ph", "Shuffled_4Ph", "FastSwitch_Trap"}
		pn := [10]string{"R0_IntSGD", "R1_IntMom", "R2_SignGD", "R3_SignMom", "R4_DyadicRayMom", "R6_ExtraGrad", "R8_WinsorMedianSign", "S0_Naive_1Tick", "S1_Witness_Hyst", "S2_Witness_Hyst_Clamp"}
		fmt.sbprintf(&sb, "{{\n  \"schema\": \"fg2-g2-switch-v1\",\n  \"g2a\": {{\n")
		for c in 0 ..< 4 {
			fmt.sbprintf(&sb, "    \"%s\": {{\n", cn[c])
			for p in 0 ..< 10 {
				n := 0; ls: i64 = 0; sw: i64 = 0; bu: i64 = 0; sol := 0
				for r in g2[:FG2_G2A_COUNT] {
					if int(r.world_or_alg) == c && int(r.policy_or_mode) == p {
						n += 1; ls += i64(r.metric_a_q10); sw += i64(r.metric_c_i32); bu += i64(r.metric_d_i32)
						if r.status_code == 1 { sol += 1 }
					}
				}
				fmt.sbprintf(&sb, "      \"%s\": {{\"n\": %d, \"loss_sum\": %d, \"switches\": %d, \"blowups\": %d, \"solved\": %d}}%s\n", pn[p], n, ls, sw, bu, sol, "," if p < 9 else "")
			}
			fmt.sbprintf(&sb, "    }}%s\n", "," if c < 3 else "")
		}
		fmt.sbprintf(&sb, "  }}\n}}\n")
		if os.write_entire_file(fmt.tprintf("%s/G2-SWITCH.json", dir), transmute([]u8)strings.to_string(sb)) != nil { return false }
	}
	// G3 summary
	{
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		rn := [3]string{"Clean_Z257", "OneBit_Corrupt", "Chaos_Logistic_Z257"}
		fmt.sbprintf(&sb, "{{\n  \"schema\": \"fg2-g3-gf257-v1\",\n  \"g3a\": {{\n")
		for reg in 0 ..< 3 {
			n := 0; ex := 0; ref := 0; ac: i64 = 0; ls: i64 = 0
			for r in g3[:FG2_G3A_COUNT] {
				if int(r.world_or_alg) == reg {
					n += 1; ac += i64(r.metric_a_q10); ls += i64(r.metric_b_q10)
					ex += int(r.metric_d_i32); ref += int(r.metric_e_i32)
				}
			}
			fmt.sbprintf(&sb, "    \"%s\": {{\"n\": %d, \"acc_sum\": %d, \"L_sum\": %d, \"exact_L\": %d, \"refused\": %d}}%s\n", rn[reg], n, ac, ls, ex, ref, "," if reg < 2 else "")
		}
		fmt.sbprintf(&sb, "  }}\n}}\n")
		if os.write_entire_file(fmt.tprintf("%s/G3-GF257.json", dir), transmute([]u8)strings.to_string(sb)) != nil { return false }
	}
	// G4 summary
	{
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		an := [4]string{"GF2_Involution_Pair", "Walsh_Projector_Chain", "SL3_Z_Unimodular_Pair", "Commuting_Equiv_Control"}
		fmt.sbprintf(&sb, "{{\n  \"schema\": \"fg2-g4-noncomm-v1\",\n  \"algebras\": {{\n")
		for a in 0 ..< 4 {
			n := 0; uq := 0; amb := 0; ref := 0; com := 0
			for r in g4 {
				if int(r.world_or_alg) == a {
					n += 1
					if r.status_code == 1 { uq += 1 }
					else if r.status_code == 2 { amb += 1 }
					else { ref += 1 }
					if (r.flags & FG2_FLAG_COMMUTE) != 0 { com += 1 }
				}
			}
			fmt.sbprintf(&sb, "    \"%s\": {{\"n\": %d, \"unique_exact\": %d, \"ambiguous\": %d, \"refused_no_fit\": %d, \"commute_pair\": %d}}%s\n", an[a], n, uq, amb, ref, com, "," if a < 3 else "")
		}
		fmt.sbprintf(&sb, "  }}\n}}\n")
		if os.write_entire_file(fmt.tprintf("%s/G4-NONCOMM.json", dir), transmute([]u8)strings.to_string(sb)) != nil { return false }
	}
	// G5 summary
	{
		sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
		fn := [4]string{"OR_Redundant", "AND_3Way_Ghost", "Poison_Masked_Ghost", "Adversarial_Structural_Mismatch"}
		fmt.sbprintf(&sb, "{{\n  \"schema\": \"fg2-g5-active-v1\",\n  \"families\": {{\n")
		for f in 0 ..< 4 {
			fmt.sbprintf(&sb, "    \"%s\": {{\n", fn[f])
			for s in 0 ..< 6 {
				n := 0; ac: i64 = 0; pr: i64 = 0; si: i64 = 0; orf: i64 = 0
				for r in g5 {
					if int(r.world_or_alg) == f && int(r.policy_or_mode) == s {
						n += 1; ac += i64(r.metric_a_q10); pr += i64(r.ticks_or_probes)
						si += i64(r.metric_d_i32); orf += i64(r.metric_c_i32)
					}
				}
				fmt.sbprintf(&sb, "      \"strat_%d\": {{\"n\": %d, \"acc_sum\": %d, \"probes_sum\": %d, \"silent_inv\": %d, \"ood_ref\": %d}}%s\n", s, n, ac, pr, si, orf, "," if s < 5 else "")
			}
			fmt.sbprintf(&sb, "    }}%s\n", "," if f < 3 else "")
		}
		fmt.sbprintf(&sb, "  }}\n}}\n")
		if os.write_entire_file(fmt.tprintf("%s/G5-ACTIVE.json", dir), transmute([]u8)strings.to_string(sb)) != nil { return false }
	}
	return true
}

// Cold-H 0x00020500 bundle writer for tenaea-r1-blueprint-pack (ALL 5 <= 64 B capsules!)
fg2_cold_write_blueprint :: proc(dir: string, h_tag: u32, write_caps: bool) -> (ok: bool, cap_hex: [64]u8) {
	mm := fg2_make_mother()
	c1 := fg2_build_g1_capsule(); c2 := fg2_build_g2_capsule(); c3 := fg2_build_g3_capsule()
	c4 := fg2_build_g4_capsule(); c5 := fg2_build_g5_capsule()
	cap := bus.Childhood_Capsule_64{
		bias_packed = u32(0x1659), skill_slots = {c1.kind_id, c2.kind_id, c3.kind_id, c5.kind_id},
		skill_cap = 4, skill_cnt = 4, faculty_flags = 0b1111, incarnation = 2 + h_tag,
		policy_id = FG2_POLICY_ID, lineage_tag = 0x544E_5231_0000_0000 | u64(h_tag),
	}
	res := w3.w3_cold_write(dir, &mm, &cap)
	if !res.ok { return false, res.capsule_hex }
	if write_caps {
		names := [5]string{
			"tenaea_g1_curl_cap.bin", "tenaea_g2_sel_cap.bin", "tenaea_g3_gf257_cap.bin",
			"tenaea_g4_opchain_cap.bin", "tenaea_g5_active_cap.bin",
		}
		caps := [5]^FG2_Capsule_64{&c1, &c2, &c3, &c4, &c5}
		for i in 0 ..< 5 {
			raw := ([^]u8)(caps[i])[:64]
			if os.write_entire_file(fmt.tprintf("%s/%s", dir, names[i]), raw) != nil { return false, res.capsule_hex }
		}
	}
	return true, res.capsule_hex
}

fg2_cold_verify_dir :: proc(dir: string) -> (ok: bool, rb, sc: u64, hd: u32, ch, mh: [64]u8) {
	r := w3.w3_cold_load(dir)
	return r.ok, r.reopen_payload_bytes, r.reopen_payload_sha_checks, r.max_live_handles, r.capsule_hex, r.mother_hex
}

fg2_cold_tamper_test :: proc(dir: string) -> bool {
	p := fmt.tprintf("%s/gen_0000.cold_H.bin", dir)
	data, err := os.read_entire_file(p, context.allocator)
	if err != nil || len(data) < 64 { return false }
	defer delete(data)
	orig := data[len(data) / 2]
	data[len(data) / 2] = orig ~ 0xFF
	if os.write_entire_file(p, data) != nil { return false }
	r := w3.w3_cold_load(dir)
	data[len(data) / 2] = orig
	_ = os.write_entire_file(p, data)
	return !r.ok
}

fg2_verify_blueprint_caps :: proc(dir: string) -> bool {
	names := [5]string{
		"tenaea_g1_curl_cap.bin", "tenaea_g2_sel_cap.bin", "tenaea_g3_gf257_cap.bin",
		"tenaea_g4_opchain_cap.bin", "tenaea_g5_active_cap.bin",
	}
	magics := [5]u32{0x3147_4E54, 0x3247_4E54, 0x3347_4E54, 0x3447_4E54, 0x3547_4E54}
	for i in 0 ..< 5 {
		b, e := os.read_entire_file(fmt.tprintf("%s/%s", dir, names[i]), context.allocator)
		if e != nil || len(b) != 64 { if e == nil { delete(b) }; return false }
		c: FG2_Capsule_64
		mem.copy(&c, raw_data(b), 64)
		ok := (c.magic == magics[i] && c.digest_u64 == fg2_fnv_bytes(b[0:56]))
		delete(b)
		if !ok { return false }
	}
	return true
}
