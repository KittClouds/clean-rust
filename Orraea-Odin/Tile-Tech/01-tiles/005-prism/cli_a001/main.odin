package main

// PRISM a001 CLI Runner (Tag: Tempest)
// Modes:
//   --out-dir <dir>                        : Full P0..P6 + live read-only adapters
//   --cold-dir <dir> --cold-write          : Child-process Cold-H 0x00020500 write
//   --cold-dir <dir> --cold-verify         : Child-process Cold-H 0x00020500 verify
//   --cold-dir <dir> --cold-corrupt-verify : Child-process tamper refusal check

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import pr "../src"
import gw "../../glasswing-tempest/src"
import cs "../../chronospindle/src"

make_cold_fixtures :: proc(mother: ^pr.PRISM_Mother_Constitutional_State) -> (cap: pr.PRISM_Capsule_64, rec: pr.Ocellus_Receipt, prof: pr.PRISM_Profile_Receipt_64) {
	mh := pr.pr_mother_sha256(mother)
	tag := pr.pr_get_u64(mh[:], 0)
	cap = pr.PRISM_Capsule_64{
		policy_id         = pr.PRISM_POLICY_ID,
		incarnation       = 1,
		chambers_verified = 7,
		profiles_emitted  = 13,
		lineage_tag       = tag,
		digest_lo         = pr.pr_get_u64(mh[:], 8),
		digest_hi         = pr.pr_get_u64(mh[:], 16),
		p4_distinct       = 148,
		p6_triangle_runs  = 1000,
		live_mutations    = 0,
		sweep_count       = 1,
	}
	stamp := pr.PR_Causal_Stamp{source_epoch = 10, available_epoch = 10, origin_root = 0x5052_0001}
	act := pr.PR_Probe_Action{probe_cost = 1, consult_region_r = 0x3F}
	rec, _ = pr.pr_ocellus_make_receipt(.Prism_Thermo, 0b111000, 0b101000, 1, 1, stamp, 0, .True, .Confirmed_Tie, .Iron_Exact, act, pr.OCELLUS_FLAG_IS_DERIVED)
	prof = pr.PRISM_Profile_Receipt_64{
		magic_ver        = pr.PRISM_MAGIC,
		chamber_id       = pr.PRISM_CH_P6,
		specimen_kind    = pr.PRISM_SK_COLD_H_BANK,
		dim_n            = 6,
		belnap_status    = 1,
		pop_total        = 63,
		finite_reachable = 63,
		vol_b_low        = 52,
		vol_b_high       = 41,
		total_rep_cost   = 170,
		total_dev_cost   = 192,
		total_real_cost  = 32,
		irrev_tax_max    = 1,
		horizon_align    = 108,
		dev_pressure     = 15,
		custody_digest   = tag,
	}
	return cap, rec, prof
}

main :: proc() {
	out_dir := ""
	cold_dir := ""
	cold_write := false
	cold_verify := false
	cold_corrupt := false
	for i := 1; i < len(os.args); i += 1 {
		a := os.args[i]
		if a == "--out-dir" && i + 1 < len(os.args) {
			i += 1; out_dir = os.args[i]
		} else if a == "--cold-dir" && i + 1 < len(os.args) {
			i += 1; cold_dir = os.args[i]
		} else if a == "--cold-write" {
			cold_write = true
		} else if a == "--cold-verify" {
			cold_verify = true
		} else if a == "--cold-corrupt-verify" {
			cold_corrupt = true
		}
	}

	mother := pr.pr_make_mother()
	mh := pr.pr_mother_sha256(&mother)
	mh_hex := pr.pr_hex32(mh)

	if cold_write || cold_verify || cold_corrupt {
		if cold_dir == "" { fmt.eprintln("ERR: --cold-dir required"); os.exit(2) }
		cap, rec, prof := make_cold_fixtures(&mother)
		if cold_write {
			r := pr.pr_cold_write(cold_dir, &mother, &cap, &rec, &prof)
			if !r.ok { fmt.eprintln("COLD_WRITE_FAIL"); os.exit(1) }
			fmt.printf("COLD_WRITE_OK abi=0x%08x records=%d inc=%d digest=%s\n", r.envelope_abi, r.record_count, r.incarnation_written, string(r.digest_hex[:]))
			return
		}
		if cold_verify {
			r := pr.pr_cold_verify(cold_dir, &mother, &rec, &prof)
			if !r.ok { fmt.eprintln("COLD_VERIFY_FAIL"); os.exit(1) }
			fmt.printf("COLD_VERIFY_OK abi=0x%08x records=%d inc=%d->%d reopen_bytes=%d reopen_sha=%d live_h=%d digest=%s\n",
				r.envelope_abi, r.record_count, r.incarnation_written, r.incarnation_reopened,
				r.reopen_payload_bytes, r.reopen_payload_sha_checks, r.max_live_handles, string(r.digest_hex[:]))
			return
		}
		if cold_corrupt {
			r := pr.pr_cold_verify(cold_dir, &mother, &rec, &prof)
			if r.ok { fmt.eprintln("COLD_CORRUPT_FAIL_ACCEPTED"); os.exit(1) }
			fmt.println("COLD_CORRUPT_REFUSED_OK")
			return
		}
	}

	if out_dir == "" { fmt.eprintln("ERR: --out-dir or cold-h flags required"); os.exit(2) }
	_ = os.make_directory_all(out_dir)

	t0 := time.now()
	core := new(pr.PRISM_Observatory_Core)
	defer free(core)
	pr.pr_core_reset(core, mh)

	tw := new(gw.GW_TinyWing)
	defer free(tw)
	gw.gw_tw_reset(tw, true, true, true, true)
	tile := new(cs.Chronospindle_Tile)
	defer free(tile)
	csm := cs.cs_make_mother()
	cs.cs_tile_reset(tile, &csm, cs.cs_mother_sha256(&csm))

	p02  := pr.pr_run_p0_p2(core)
	p3   := pr.pr_run_p3(core)
	p4   := pr.pr_run_p4(core)
	p56  := pr.pr_run_p5_p6(core)
	live := pr.pr_run_live_adapters(core, tw, tile)
	elapsed_ms := i64(time.duration_milliseconds(time.since(t0)))
	all_ok := p02.all_ok && p3.all_ok && p4.all_ok && p56.all_ok && live.all_ok

	// 1. PRISM-A001-VOLUMES.csv
	vb := strings.builder_make()
	defer strings.builder_destroy(&vb)
	fmt.sbprint(&vb, "dim_n,budget_b,pop_total,v_fixed,v_lens_c1,v_frame,v_frame_charged\n")
	for di in 0..<3 {
		d := &p02.dims[di]
		for b in 1..=d.dim_n {
			fmt.sbprintf(&vb, "%d,%d,%d,%d,%d,%d,%d\n",
				d.dim_n, b, d.pop_total, d.vol_fixed[b], d.vol_lens_c1[b], d.vol_frame[b], d.vol_frame_ch[b])
		}
	}
	if os.write_entire_file(fmt.tprintf("%s\\PRISM-A001-VOLUMES.csv", out_dir), transmute([]u8)strings.to_string(vb)) != nil { os.exit(1) }

	// 2. PRISM-A001-THERMO-ATLAS.csv
	tb := strings.builder_make()
	defer strings.builder_destroy(&tb)
	fmt.sbprint(&tb, "stage_idx,regime_id,mode_flags,irrev_tax_step,irrev_tax_cum,irrev_tax_sum,dev_debt,hysteresis_l1,dev_pressure,vol_at_half_n,total_cost,atlas_crc\n")
	for i in 0..<int(core.n_thermo) {
		st := core.thermo_steps[i]
		fmt.sbprintf(&tb, "%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
			st.stage_idx, st.regime_id, st.mode_flags, st.irrev_tax_step, st.irrev_tax_cum, st.irrev_tax_sum,
			st.dev_debt, st.hysteresis_l1, st.dev_pressure, st.vol_at_half_n, st.total_cost, st.atlas_crc)
	}
	if os.write_entire_file(fmt.tprintf("%s\\PRISM-A001-THERMO-ATLAS.csv", out_dir), transmute([]u8)strings.to_string(tb)) != nil { os.exit(1) }

	// 3. PRISM-A001-RESULTS.csv (summary gate rows)
	rb := strings.builder_make()
	defer strings.builder_destroy(&rb)
	fmt.sbprint(&rb, "gate,chamber,metric,value_a,value_b,target_ok,note\n")
	fmt.sbprintf(&rb, "PR-G1,P0_P2,conservation_and_crossover,%d,%d,%v,n6_n8_n12_exact\n", p02.rnd_ok, p02.rnd_tot, p02.all_ok)
	fmt.sbprintf(&rb, "PR-G2,P3,n6_d_opt_and_rand,%d,%d,%v,exact_i128_rat\n", i64(p3.n6.d_opt.num), i64(p3.n6.a_rand.num), p3.all_ok)
	fmt.sbprintf(&rb, "PR-G2,P3,n8_a_rand_num_den,%d,%d,%v,exact_i128_rat\n", i64(p3.n8.a_rand.num), i64(p3.n8.a_rand.den), p3.all_ok)
	fmt.sbprintf(&rb, "PR-G3,P4,mealy_148_nonfir_108,%d,%d,%v,256_raw_to_148_distinct\n", p4.distinct_cnt, p4.non_fir_verified, p4.all_ok)
	fmt.sbprintf(&rb, "PR-G4,P5_P6,nonclosure_order_and_hyst,%d,%d,%v,order4_hyst32\n", p56.comp_order, p56.hyst_l1, p56.all_ok)
	fmt.sbprintf(&rb, "PR-G4,P6,triangle_ineq_1000_paths,%d,%d,%v,0_violations\n", p56.tri_paths - p56.tri_violations, p56.tri_paths, p56.tri_violations == 0)
	fmt.sbprintf(&rb, "PR-G5,LIVE,gw_cs_non_mutation_and_bank,%d,%d,%v,0_mutations_tax1_vs_4\n", int(live.live_mutations), live.live_ch_tax, live.all_ok)
	if os.write_entire_file(fmt.tprintf("%s\\PRISM-A001-RESULTS.csv", out_dir), transmute([]u8)strings.to_string(rb)) != nil { os.exit(1) }

	// 4. GATE-RECEIPT.json (deterministic, zero wall-clock fields!)
	gb := strings.builder_make()
	defer strings.builder_destroy(&gb)
	fmt.sbprint(&gb, "{\n")
	fmt.sbprint(&gb, "  \"schema\": \"prism-a001-gate-receipt-v1\",\n")
	fmt.sbprint(&gb, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	fmt.sbprint(&gb, "  \"run\": \"prism-a001\",\n")
	fmt.sbprint(&gb, "  \"tag\": \"Tempest\",\n")
	fmt.sbprint(&gb, "  \"authority\": \"proposed\",\n")
	fmt.sbprint(&gb, "  \"scientific_qualification\": \"HOLD\",\n")
	fmt.sbprint(&gb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	fmt.sbprintf(&gb, "  \"mother_sha256\": \"%s\",\n", string(mh_hex[:]))
	fmt.sbprintf(&gb, "  \"core_bytes\": %d,\n", size_of(pr.PRISM_Observatory_Core))
	fmt.sbprintf(&gb, "  \"core_budget_bytes\": 32768,\n")
	fmt.sbprintf(&gb, "  \"profile_receipt_bytes\": %d,\n", size_of(pr.PRISM_Profile_Receipt_64))
	fmt.sbprintf(&gb, "  \"thermo_step_bytes\": %d,\n", size_of(pr.PRISM_Thermo_Step_32))
	fmt.sbprintf(&gb, "  \"p02_n6_totals\": [%d, %d, %d],\n", p02.dims[0].tot_fixed, p02.dims[0].tot_lens_c1, p02.dims[0].tot_frame)
	fmt.sbprintf(&gb, "  \"p02_n8_totals\": [%d, %d, %d],\n", p02.dims[1].tot_fixed, p02.dims[1].tot_lens_c1, p02.dims[1].tot_frame)
	fmt.sbprintf(&gb, "  \"p02_n12_totals\": [%d, %d, %d],\n", p02.dims[2].tot_fixed, p02.dims[2].tot_lens_c1, p02.dims[2].tot_frame)
	fmt.sbprintf(&gb, "  \"p02_all_ok\": %v,\n", p02.all_ok)
	fmt.sbprintf(&gb, "  \"p3_n6_r_mean\": \"%d/%d\",\n", i64(p3.n6.r_mean.num), i64(p3.n6.r_mean.den))
	fmt.sbprintf(&gb, "  \"p3_n6_d_opt\": \"%d/%d\",\n", i64(p3.n6.d_opt.num), i64(p3.n6.d_opt.den))
	fmt.sbprintf(&gb, "  \"p3_n6_a_seq\": \"%d/%d\",\n", i64(p3.n6.a_seq.num), i64(p3.n6.a_seq.den))
	fmt.sbprintf(&gb, "  \"p3_n6_a_rand\": \"%d/%d\",\n", i64(p3.n6.a_rand.num), i64(p3.n6.a_rand.den))
	fmt.sbprintf(&gb, "  \"p3_n8_d_opt\": \"%d/%d\",\n", i64(p3.n8.d_opt.num), i64(p3.n8.d_opt.den))
	fmt.sbprintf(&gb, "  \"p3_n8_a_seq\": \"%d/%d\",\n", i64(p3.n8.a_seq.num), i64(p3.n8.a_seq.den))
	fmt.sbprintf(&gb, "  \"p3_n8_a_rand\": \"%d/%d\",\n", i64(p3.n8.a_rand.num), i64(p3.n8.a_rand.den))
	fmt.sbprintf(&gb, "  \"p3_all_ok\": %v,\n", p3.all_ok)
	fmt.sbprintf(&gb, "  \"p4_raw\": %d,\n", p4.raw_machines)
	fmt.sbprintf(&gb, "  \"p4_distinct\": %d,\n", p4.distinct_cnt)
	fmt.sbprintf(&gb, "  \"p4_tiers\": [%d, %d, %d, %d],\n", p4.tier0_comb, p4.tier1a_transient, p4.tier1b_echo_fir, p4.tier2_iir_hinge)
	fmt.sbprintf(&gb, "  \"p4_non_fir_verified\": %d,\n", p4.non_fir_verified)
	fmt.sbprintf(&gb, "  \"p4_all_ok\": %v,\n", p4.all_ok)
	fmt.sbprintf(&gb, "  \"p6_comp_order\": %d,\n", p56.comp_order)
	fmt.sbprintf(&gb, "  \"p6_ip_t_step\": [%d, %d, %d],\n", p56.ip_t_step[0], p56.ip_t_step[1], p56.ip_t_step[2])
	fmt.sbprintf(&gb, "  \"p6_ip_t_cum\": [%d, %d, %d],\n", p56.ip_t_cum[0], p56.ip_t_cum[1], p56.ip_t_cum[2])
	fmt.sbprintf(&gb, "  \"p6_ch_t_step\": [%d, %d, %d],\n", p56.ch_t_step[0], p56.ch_t_step[1], p56.ch_t_step[2])
	fmt.sbprintf(&gb, "  \"p6_ch_v3\": [%d, %d, %d],\n", p56.ch_v3[0], p56.ch_v3[1], p56.ch_v3[2])
	fmt.sbprintf(&gb, "  \"p6_ch_total\": [%d, %d, %d],\n", p56.ch_total[0], p56.ch_total[1], p56.ch_total[2])
	fmt.sbprintf(&gb, "  \"p6_ren_t01_t02\": [%d, %d],\n", p56.ren_t01, p56.ren_t02)
	fmt.sbprintf(&gb, "  \"p6_hyst_diffs\": %d,\n", p56.hyst_diffs)
	fmt.sbprintf(&gb, "  \"p6_hyst_l1\": %d,\n", p56.hyst_l1)
	fmt.sbprintf(&gb, "  \"p6_tri_paths\": %d,\n", p56.tri_paths)
	fmt.sbprintf(&gb, "  \"p6_tri_violations\": %d,\n", p56.tri_violations)
	fmt.sbprintf(&gb, "  \"p56_all_ok\": %v,\n", p56.all_ok)
	fmt.sbprintf(&gb, "  \"live_mutations\": %d,\n", live.live_mutations)
	fmt.sbprintf(&gb, "  \"live_gw_sha_match\": %v,\n", live.gw_sha_match)
	fmt.sbprintf(&gb, "  \"live_cs_sha_match\": %v,\n", live.cs_sha_match)
	fmt.sbprintf(&gb, "  \"live_ip_tax\": %d,\n", live.live_ip_tax)
	fmt.sbprintf(&gb, "  \"live_ch_tax\": %d,\n", live.live_ch_tax)
	fmt.sbprintf(&gb, "  \"live_ip_total\": %d,\n", live.live_ip_total)
	fmt.sbprintf(&gb, "  \"live_ch_total\": %d,\n", live.live_ch_total)
	fmt.sbprintf(&gb, "  \"live_all_ok\": %v,\n", live.all_ok)
	fmt.sbprintf(&gb, "  \"all_gates_ok\": %v\n", all_ok)
	fmt.sbprint(&gb, "}\n")
	if os.write_entire_file(fmt.tprintf("%s\\GATE-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(gb)) != nil { os.exit(1) }

	// 5. OCELLUS.json
	ob := strings.builder_make()
	defer strings.builder_destroy(&ob)
	fmt.sbprintf(&ob, "{{\n  \"schema\": \"prism-a001-ocellus-v1\",\n  \"slots\": [19, 20, 21, 22],\n  \"receipt_bytes\": %d,\n  \"epistemic_checks\": 9\n}}\n", size_of(pr.Ocellus_Receipt))
	if os.write_entire_file(fmt.tprintf("%s\\PRISM-A001-OCELLUS.json", out_dir), transmute([]u8)strings.to_string(ob)) != nil { os.exit(1) }

	// 6. ETHOGRAM.json
	eh: u64 = 0x5052_E740_0000_0001
	for i in 0..<int(core.n_profiles) { eh = pr.pr_mix64(eh, core.profiles[i].custody_digest) }
	for i in 0..<int(core.n_thermo) { eh = pr.pr_mix64(eh, u64(core.thermo_steps[i].atlas_crc)) }
	eb := strings.builder_make()
	defer strings.builder_destroy(&eb)
	fmt.sbprintf(&eb, "{{\n  \"schema\": \"prism-a001-ethogram-v1\",\n  \"profiles\": %d,\n  \"thermo_steps\": %d,\n  \"ethogram_digest\": \"0x%016x\",\n  \"zero_floats\": true,\n  \"read_only_observer\": true\n}}\n",
		core.n_profiles, core.n_thermo, eh)
	if os.write_entire_file(fmt.tprintf("%s\\PRISM-A001-ETHOGRAM.json", out_dir), transmute([]u8)strings.to_string(eb)) != nil { os.exit(1) }

	// 7. TIMING-SIDECAR.json (excluded from dual-pass determinism diff)
	tm := strings.builder_make()
	defer strings.builder_destroy(&tm)
	fmt.sbprintf(&tm, "{{\n  \"schema\": \"prism-a001-timing-v1\",\n  \"elapsed_ms\": %d\n}}\n", elapsed_ms)
	if os.write_entire_file(fmt.tprintf("%s\\PRISM-A001-TIMING-SIDECAR.json", out_dir), transmute([]u8)strings.to_string(tm)) != nil { os.exit(1) }

	fmt.printf("PRISM_RUN_OK all_gates_ok=%v core_bytes=%d elapsed_ms=%d\n", all_ok, size_of(pr.PRISM_Observatory_Core), elapsed_ms)
}
