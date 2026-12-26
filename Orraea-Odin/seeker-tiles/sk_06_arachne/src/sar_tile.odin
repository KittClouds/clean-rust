package sk_arachne

import ar "../../../arachne/src"

Sar_Run_Out :: struct {
	mother:                 Sar_Mother_64,
	receipt:                Sar_Receipt_64,
	state:                  Sar_State_64,
	snap:                   [8]u64,
	mv_well_floor_w3:       u16,
	mv_dual_clock_relaxed:  u16,
	mv_event_only_stuck:    u16,
	sr_asc1_all_ok:         bool,
	refusal_probe_ok:       bool,
	checks_ok:              bool,
}

sar_run_tile :: proc() -> (out: Sar_Run_Out) {
	wf := ar.run_ar1_g2_wavefront()
	mv := ar.run_ar1_g3_movement()
	sr := ar.run_ar1_g4_g5_silk_rim()

	// Fail-closed refusal probes on Phys_Silk admission + Non-Oblivion pinned edge dissolve
	portal := ar.Rim_Portal_16{local_slot = 1, flags = 1, min_retreat_out = 4, cold_tile_digest = 0x5341_5231}
	ref_piton := ar.admit_phys_silk(5, 1, 2, 1, 1, 1, 1, true, 10, true, &portal) == .Refuse_Strands_Last_Piton
	ref_anchor := ar.admit_phys_silk(6, 1, 2, 1, 1, 1, 2, false, 10, true, &portal) == .Refuse_Unstable_Anchor
	ref_stealth := ar.admit_phys_silk(6, 1, 2, 1, 1, 1, 2, true, 10, false, &portal) == .Refuse_Stealth_Leak
	pinned := ar.Plastic_Edge_32{base_weight = 4, active_weight = 2, pin_count = 1}
	ref_dissolve := !ar.silk_dissolve(&pinned)
	out.refusal_probe_ok = ref_piton && ref_anchor && ref_stealth && ref_dissolve

	wf_ok := wf.kind_violations == 0 && wf.c_phys_mutations == 0 && wf.bwd_retreat_pops == 0 && wf.witness_rt6_lex_failed && wf.witness_rt6_p4_passed && wf.rand_1000_graphs == 1000 && wf.pareto4_false_exclusions == 0
	mv_ok := mv.hub_ht_deg24 == 4 && mv.toxic_naive_chose_hub && mv.toxic_arachne_detoured && mv.civ_deg_only_detoured && mv.civ_arachne_took_hub && mv.betrayal_reset_clean_ok && mv.well_floor_w3 == 1 && mv.grid128_mismatches == 0 && mv.grid128_mean_touch_x100 < 1000
	asc1_ok := sr.asc1_clipped_unresolved && sr.asc1_unfolded_nontrivial && sr.asc1_inchart_trivial
	sr_ok := sr.rt5_1piton_refused && sr.rt5_2piton_expendable && sr.rt6_1piton_sustainable && sr.unstable_anchor_refused && sr.loud_stealth_refused && sr.obligation_pins_recorded == 2 && asc1_ok

	flags: u32 = 0
	checks_passed: u32 = 0
	if wf_ok { flags |= SAR_FLAG_WAVEFRONT_OK; checks_passed += 1 }
	if mv_ok { flags |= SAR_FLAG_MOVEMENT_OK; checks_passed += 1 }
	if sr_ok { flags |= SAR_FLAG_SILK_RIM_OK; checks_passed += 1 }
	if out.refusal_probe_ok { flags |= SAR_FLAG_REFUSAL_OK; checks_passed += 1 }
	all_ok := wf_ok && mv_ok && sr_ok && out.refusal_probe_ok

	out.checks_ok = all_ok
	out.mv_well_floor_w3 = mv.well_floor_w3
	out.mv_dual_clock_relaxed = mv.asc4_dual_clock_relaxed
	out.mv_event_only_stuck = mv.asc4_event_only_stuck
	out.sr_asc1_all_ok = asc1_ok

	out.mother = sar_make_mother(flags)
	out.receipt = Sar_Receipt_64{
		magic_ver           = SAR_MAGIC,
		belnap              = SAR_BELNAP_TRUE if all_ok else SAR_BELNAP_FALSE,
		ocellus_slots_added = 0,
		refusals_verified   = 4 if out.refusal_probe_ok else 0,
		all_ok              = 1 if all_ok else 0,
		wf_kind_violations  = wf.kind_violations,
		wf_c_phys_mutations = wf.c_phys_mutations,
		wf_rand_graphs      = wf.rand_1000_graphs,
		wf_lex_false_excl   = wf.lex_false_exclusions,
		wf_p4_false_excl    = wf.pareto4_false_exclusions,
		mv_hub_ht_deg24     = mv.hub_ht_deg24,
		mv_grid128_mm       = mv.grid128_mismatches,
		mv_grid128_touch100 = mv.grid128_mean_touch_x100,
		mv_asc2_repaired    = mv.asc2_repaired,
		mv_asc2_unresolved  = mv.asc2_nav_unresolved,
		sr_obligation_pins  = sr.obligation_pins_recorded,
		sr_refusals_ok      = 4 if out.refusal_probe_ok else 0,
		wf_bwd_pops         = wf.bwd_retreat_pops,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = sar_crc32_bytes(raw_r[:60])

	out.state = Sar_State_64{
		step_clk       = 3,
		flags          = flags,
		checks_passed  = checks_passed,
		refusals_seen  = 4 if out.refusal_probe_ok else 0,
		all_ok         = 1 if all_ok else 0,
		last_digest_lo = u64(wf.rand_1000_graphs) ~ (u64(wf.lex_false_exclusions) << 32),
		last_digest_hi = u64(mv.grid128_mean_touch_x100) ~ (u64(mv.asc2_repaired) << 16) ~ (u64(sr.obligation_pins_recorded) << 32),
		rng_state      = out.mother.seed_root,
	}
	out.snap = [8]u64{
		u64(wf.rand_1000_graphs),
		u64(wf.lex_false_exclusions),
		u64(wf.pareto4_false_exclusions),
		u64(mv.grid128_mismatches),
		u64(mv.grid128_mean_touch_x100),
		u64(mv.asc2_repaired),
		u64(sr.obligation_pins_recorded),
		u64(out.receipt.checksum_crc32),
	}
	return out
}
