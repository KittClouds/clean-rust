package mallabor_a004

// ============================================================================
// Exact Integer Summaries + Cold-H (0x00020500) Helper + ML4-G2 Pre-Run Sanity.
// Pure integer, zero FP math, zero bare loops.
// ============================================================================

import "core:fmt"
import "core:os"
import "core:strings"
import w3  "../../uni/tile_w3_child"
import ml  "../../mallabor/src"

ml4_write_bin :: proc(path: string, recs: []ML4_Episode_Rec_64) -> (ok: bool, sha_hex: [64]u8) {
	raw := ([^]u8)(raw_data(recs))[:len(recs) * size_of(ML4_Episode_Rec_64)]
	if os.write_entire_file(path, raw) != nil { return false, sha_hex }
	return true, ml4_hex32(ml4_sha256_bytes(raw))
}

ml4_check_mother :: proc(recs: []ML4_Episode_Rec_64) -> (ok_c, bad_c: u64) {
	for r in recs {
		if (r.flags & ML4_FLAG_MOTHER_OK) != 0 { ok_c += 1 } else { bad_c += 1 }
	}
	return ok_c, bad_c
}

// ML4-G2 Pre-Run Sanity Checks (stops harness bugs cold!)
ml4_sanity_true_tyrant :: proc() -> (ok: bool, p1_off_ex, p1_on_ex, p2_off_ex, p2_on_ex: int, p1_off_c, p1_on_c, p2_off_c, p2_on_c: u64) {
	mm_u := ml4_mother_from_ml(ml.ml_make_mother())
	cap := ml4_make_childhood_cap(0, 0x0F, 0x4D4C_4300_5A41)
	for s in 0 ..< 256 {
		jrng := ml4_rng_init(ML4_SALT_M3 ~ 0x9999 ~ u64(s))
		es := ml4_rng_next(&jrng)
		// Phase 1 (t < 50): W3 OFF should beat W3 ON!
		w1_off := ml4_build_tyrant_phase1(u64(540000 + s), .True_Tyrant)
		w1_on  := ml4_build_tyrant_phase1(u64(540000 + s), .True_Tyrant)
		so_off := ml4_run_omega_episode(&mm_u, cap, &w1_off, es, ML4_Omega_Cfg{max_ticks = 50, mem_cap = 20, auth_mask = 0x0F, use_w1_edges = true, enable_echo = true, policy_mode = -1, true_world_id = .True_Tyrant, start_cell_ovr = -1, start_w3_off = true})
		so_on  := ml4_run_omega_episode(&mm_u, cap, &w1_on,  es, ML4_Omega_Cfg{max_ticks = 50, mem_cap = 20, auth_mask = 0x0F, use_w1_edges = true, enable_echo = true, policy_mode = -1, true_world_id = .True_Tyrant, start_cell_ovr = -1, start_w3_off = false})
		p1_off_ex += int(so_off.exited); p1_on_ex += int(so_on.exited)
		p1_off_c += u64(so_off.total_cost); p1_on_c += u64(so_on.total_cost)

		// Phase 2 (starting from trapped hub cell 3 after flip!): W3 ON should beat W3 OFF!
		w2_off := ml4_build_tyrant_phase1(u64(540000 + s), .True_Tyrant); ml4_apply_true_tyrant_phase2(&w2_off)
		w2_on  := ml4_build_tyrant_phase1(u64(540000 + s), .True_Tyrant); ml4_apply_true_tyrant_phase2(&w2_on)
		s2_off := ml4_run_omega_episode(&mm_u, cap, &w2_off, es, ML4_Omega_Cfg{max_ticks = 50, mem_cap = 20, auth_mask = 0x0F, use_w1_edges = true, enable_echo = true, policy_mode = -1, true_world_id = .True_Tyrant, start_cell_ovr = 3, start_w3_off = true})
		s2_on  := ml4_run_omega_episode(&mm_u, cap, &w2_on,  es, ML4_Omega_Cfg{max_ticks = 50, mem_cap = 20, auth_mask = 0x0F, use_w1_edges = true, enable_echo = true, policy_mode = -1, true_world_id = .True_Tyrant, start_cell_ovr = 3, start_w3_off = false})
		p2_off_ex += int(s2_off.exited); p2_on_ex += int(s2_on.exited)
		p2_off_c += u64(s2_off.total_cost); p2_on_c += u64(s2_on.total_cost)
	}
	ok = (p1_off_ex > p1_on_ex) && (p1_off_c < p1_on_c) && (p2_on_ex >= p2_off_ex) && (p2_on_c * 10 < p2_off_c * 8)
	return
}

ml4_cold_write_cmd :: proc(dir: string, hz: u32) -> (ok: bool, msg: string) {
	mm := ml4_mother_from_ml(ml.ml_make_mother())
	cap := ml4_make_childhood_cap(0, 0x0F, 0x4D4C_0E54_0001)
	res := w3.w3_cold_write(dir, &mm, &cap, hz)
	if !res.ok { return false, "COLD_WRITE_FAIL" }
	return true, fmt.tprintf("COLD_WRITE_OK H=%d abi=0x%08x inc_w=%d digest=%s", res.horizon, res.envelope_abi, res.incarnation_written, string(res.digest_hex[:]))
}

ml4_cold_verify_cmd :: proc(dir: string, hz: u32) -> (ok: bool, msg: string) {
	mm := ml4_mother_from_ml(ml.ml_make_mother())
	cap := ml4_make_childhood_cap(0, 0x0F, 0x4D4C_0E54_0001)
	res := w3.w3_cold_verify(dir, &mm, &cap, hz)
	if !res.ok { return false, "COLD_VERIFY_FAIL" }
	return true, fmt.tprintf("COLD_VERIFY_OK H=%d abi=0x%08x inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d digest=%s",
		res.horizon, res.envelope_abi, res.incarnation_reopened, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:]))
}

ml4_cold_tamper_cmd :: proc(dir: string, hz: u32) -> (caught: bool, msg: string) {
	mm := ml4_mother_from_ml(ml.ml_make_mother())
	cap := ml4_make_childhood_cap(0, 0x0F, 0x4D4C_0E54_0001)
	cap.lineage_tag ~= 0xDEAD_BEEF
	res := w3.w3_cold_verify(dir, &mm, &cap, hz)
	if res.capsule_ok { return false, "COLD_TAMPER_MISSED" }
	return true, fmt.tprintf("COLD_TAMPER_CAUGHT H=%d capsule_ok=false", res.horizon)
}

ml4_write_m1_summary :: proc(path: string, recs: []ML4_Episode_Rec_64) {
	sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"ml4-m1-museum-v1\",\n  \"chambers\": {{\n")
	for ch in 0 ..< ML4_M1_CHAMBERS {
		bo := ch * 65536
		dig_diffs: [8]u32
		ex_diffs: [8]u32
		for q in 0 ..< 65536 {
			for ki in 0 ..< 8 {
				sh := uint(2 * ki)
				if ((q >> sh) & 3) != 0 { continue }
				r0 := recs[bo + q]
				for v in 1 ..< 4 {
					rv := recs[bo + (q | (v << sh))]
					if rv.etho_digest != r0.etho_digest { dig_diffs[ki] += 1 }
					if rv.exited != r0.exited { ex_diffs[ki] += 1 }
				}
			}
		}
		fmt.sbprintf(&sb, "    \"%s\": {{\"dig_diffs\": [", ML4_M1_NAMES[ch])
		for ki in 0 ..< 8 { fmt.sbprintf(&sb, "%d%s", dig_diffs[ki], "," if ki < 7 else "") }
		fmt.sbprintf(&sb, "], \"ex_diffs\": [")
		for ki in 0 ..< 8 { fmt.sbprintf(&sb, "%d%s", ex_diffs[ki], "," if ki < 7 else "") }
		fmt.sbprintf(&sb, "]}}%s\n", "," if ch + 1 < ML4_M1_CHAMBERS else "")
	}
	fmt.sbprintf(&sb, "  }}\n}}\n")
	_ = os.write_entire_file(path, transmute([]u8)strings.to_string(sb))
}

ml4_write_m2_summary :: proc(path: string, recs: []ML4_Episode_Rec_64) -> (p0_drift: int, min_p16_ex: int) {
	p0_drift = 0
	min_p16_ex = 1_000_000
	sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"ml4-m2-cathedral-commons-v1\",\n  \"regimes\": {{\n")
	for sid in 0 ..< ML4_M2_SEEDS {
		r_solo := recs[(sid * ML4_M2_REGIMES + 0) * 7]
		for reg_i in 1 ..< ML4_M2_REGIMES {
			r_reg := recs[(sid * ML4_M2_REGIMES + reg_i) * 7]
			if r_solo.exited != r_reg.exited || r_solo.ticks != r_reg.ticks || r_solo.total_cost != r_reg.total_cost || r_solo.etho_digest != r_reg.etho_digest {
				p0_drift += 1
			}
		}
	}
	for reg_i in 0 ..< ML4_M2_REGIMES {
		p0_ex: u64; p16_ex: u64; cs: u64; gini_s: i64; d_solo: i64; th_f: u64; ch_f: u64; hc_f: u64
		for sid in 0 ..< ML4_M2_SEEDS {
			base := (sid * ML4_M2_REGIMES + reg_i) * 7
			gini_s += i64(recs[base].aux_a)
			for p in 0 ..< 7 {
				r := recs[base + p]
				if p == 0 { p0_ex += u64(r.exited) } else { p16_ex += u64(r.exited) }
				cs += u64(r.total_cost); d_solo += i64(r.aux_b)
				if (r.flags & ML4_FLAG_THIEF_HIT) != 0      { th_f += 1 }
				if (r.flags & ML4_FLAG_CHOKE_ISOLATED) != 0 { ch_f += 1 }
				if (r.flags & ML4_FLAG_HUB_CUT_FIRED) != 0  { hc_f += 1 }
			}
		}
		if int(p16_ex) < min_p16_ex { min_p16_ex = int(p16_ex) }
		fmt.sbprintf(&sb, "    \"%s\": {{\"p0_exits\": %d, \"p1_6_exits\": %d, \"total_exits\": %d, \"cost_sum\": %d, \"mean_gini_permille\": %d, \"sum_delta_vs_solo\": %d, \"thief_hits\": %d, \"choke_isolated_cnt\": %d, \"hub_cut_fired_cnt\": %d}}%s\n",
			ML4_M2_NAMES[reg_i], p0_ex, p16_ex, p0_ex + p16_ex, cs, gini_s / i64(ML4_M2_SEEDS), d_solo, th_f, ch_f, hc_f, "," if reg_i + 1 < ML4_M2_REGIMES else "")
	}
	fmt.sbprintf(&sb, "  }},\n  \"p0_seed_drift_cnt\": %d\n}}\n", p0_drift)
	_ = os.write_entire_file(path, transmute([]u8)strings.to_string(sb))
	return p0_drift, min_p16_ex
}

ml4_write_m3_summary :: proc(json_path, csv_path: string, recs: []ML4_Episode_Rec_64) {
	sb: strings.Builder; strings.builder_init(&sb); defer strings.builder_destroy(&sb)
	cb: strings.Builder; strings.builder_init(&cb); defer strings.builder_destroy(&cb)
	fmt.sbprintf(&sb, "{{\n  \"schema\": \"ml4-m3-isonomia-v1\",\n  \"worlds\": {{\n")
	fmt.sbprintf(&cb, "world,policy,episodes,exits,cost_sum,mean_cost_x100,ticks_sum,bells_alarm,bells_dedup,probes_run,suspensions,restores,appeals_cnt\n")
	for wi in 0 ..< ML4_M3_WORLDS {
		fmt.sbprintf(&sb, "    \"%s\": [\n", ML4_M3_WORLD_NAMES[wi])
		for p in 0 ..< ML4_M3_POLS {
			ex: u64; cs: u64; tk: u64; ba: u64; bd: u64; prb: u64; sus: u64; rst: u64; app: u64
			for s in 0 ..< ML4_M3_SEEDS {
				r := recs[(wi * ML4_M3_SEEDS + s) * ML4_M3_POLS + p]
				ex += u64(r.exited); cs += u64(r.total_cost); tk += u64(r.ticks)
				ba += u64(r.bells_alarm); bd += u64(r.bells_dedup); prb += u64(r.probes_run)
				sus += u64(r.suspensions); rst += u64(r.restores); app += u64(r.aux_b)
			}
			mc := (cs * 100) / u64(ML4_M3_SEEDS)
			fmt.sbprintf(&sb, "      {{\"policy\": \"%s\", \"exits\": %d, \"cost_sum\": %d, \"mean_cost_x100\": %d, \"probes\": %d, \"susp\": %d, \"rest\": %d, \"appeals\": %d}}%s\n",
				ML4_POLICY_NAMES[p], ex, cs, mc, prb, sus, rst, app, "," if p + 1 < ML4_M3_POLS else "")
			fmt.sbprintf(&cb, "%s,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
				ML4_M3_WORLD_NAMES[wi], ML4_POLICY_NAMES[p], ML4_M3_SEEDS, ex, cs, mc, tk, ba, bd, prb, sus, rst, app)
		}
		fmt.sbprintf(&sb, "    ]%s\n", "," if wi + 1 < ML4_M3_WORLDS else "")
	}
	fmt.sbprintf(&sb, "  }}\n}}\n")
	_ = os.write_entire_file(json_path, transmute([]u8)strings.to_string(sb))
	_ = os.write_entire_file(csv_path, transmute([]u8)strings.to_string(cb))
}
