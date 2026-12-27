package ten_tile_drive_a001

// ============================================================================
// TRACK T4A (BODY SIDE) · LIVE CBWA-V2 PERES-MERMIN GF(2) #SAT & PROVENANCE
//   Imports live unmodified top-level `cbwa-v2/src` (shared cleanly with
//   glasswing-phoenix-a001 and phantomwing-a003).
//   Paired with standalone live `eye_10_quantum_mind` executable (`eye_cli`)
//   because `orraea-eyes/wave2_bedrock/` vendors duplicate package names for
//   `cbwa_v2`, `mnemosyne_bc01`, `dragonfly_spanner`, and `kitsune_trace`.
// ============================================================================

import cbwa "../../cbwa-v2/src"

T4_Cbwa_Report :: struct {
	cbwa_pm5_models:     u64,  // 5 consistent Peres-Mermin rows/cols -> exact 2^(9-5) = 16
	cbwa_pm6_models:     u64,  // all 6 Peres-Mermin equations -> exact 0 (contextual UNSAT!)
	cbwa_pm6_xor_sat:    bool, // must be false!
	cbwa_unbound_worlds: u64,  // 2 independent root vars -> 4
	cbwa_bound_worlds:   u64,  // same 2 vars bound to shared origin_id -> 2 (no double count!)
	cbwa_nuis_projected: u64,  // +2 nuisance vars existentially projected -> still 2!
	all_ok:              bool,
	receipt:             Ttd_Receipt_64,
}

run_t4_cbwa :: proc() -> (rep: T4_Cbwa_Report) {
	// Independent live CBWA-V2 Peres-Mermin 9-variable Magic Square GF(2) #SAT:
	//   Row 0: (0,1,2) = 0 -> 0x007 | Row 1: (3,4,5) = 0 -> 0x038 | Row 2: (6,7,8) = 0 -> 0x1C0
	//   Col 0: (0,3,6) = 0 -> 0x049 | Col 1: (1,4,7) = 0 -> 0x092 | Col 2: (2,5,8) = 1 -> 0x124
	cs_pm := cbwa.cond_state_init(9)
	defer cbwa.cond_state_destroy(&cs_pm)

	cbwa.cond_add_xor(&cs_pm, 0x007, false)
	cbwa.cond_add_xor(&cs_pm, 0x038, false)
	cbwa.cond_add_xor(&cs_pm, 0x1C0, false)
	cbwa.cond_add_xor(&cs_pm, 0x049, false)
	cbwa.cond_add_xor(&cs_pm, 0x092, false)

	c5, err5 := cbwa.count_models_with(&cs_pm)
	if err5 == .None { rep.cbwa_pm5_models = u64(c5) }

	// Add the 6th contextual equation (Col 2 XOR = 1)
	cbwa.cond_add_xor(&cs_pm, 0x124, true)
	fixed := [9]i8{-1, -1, -1, -1, -1, -1, -1, -1, -1}
	sat6, _ := cbwa.xor_gaussian_sat(cs_pm.xor_eqs[:], fixed[:])
	rep.cbwa_pm6_xor_sat = sat6
	c6, err6 := cbwa.count_models_with(&cs_pm)
	if err6 == .None { rep.cbwa_pm6_models = u64(c6) }

	// Shared-Origin Deduplication & Nuisance Existential Projection
	cs_u := cbwa.cond_state_init(2)
	defer cbwa.cond_state_destroy(&cs_u)
	cu, erru := cbwa.count_models_with(&cs_u)
	if erru == .None { rep.cbwa_unbound_worlds = u64(cu) }

	cs_b2 := cbwa.cond_state_init(2)
	defer cbwa.cond_state_destroy(&cs_b2)
	_ = cbwa.cond_bind_shared_origin(&cs_b2, 0, 0xBEEF_0001)
	_ = cbwa.cond_bind_shared_origin(&cs_b2, 1, 0xBEEF_0001)
	cb2, errb2 := cbwa.count_models_with(&cs_b2)
	if errb2 == .None { rep.cbwa_bound_worlds = u64(cb2) }

	cs_b := cbwa.cond_state_init(4)
	defer cbwa.cond_state_destroy(&cs_b)
	_ = cbwa.cond_bind_shared_origin(&cs_b, 0, 0xBEEF_0001)
	_ = cbwa.cond_bind_shared_origin(&cs_b, 1, 0xBEEF_0001)
	_ = cbwa.cond_mark_nuisance(&cs_b, 2)
	_ = cbwa.cond_mark_nuisance(&cs_b, 3)
	pb := cbwa.projected_world_count(&cs_b, cbwa.f_true())
	if pb.exact { rep.cbwa_nuis_projected = u64(pb.lower) }

	rep.all_ok =
		rep.cbwa_pm5_models == 16 &&
		rep.cbwa_pm6_models == 0 &&
		!rep.cbwa_pm6_xor_sat &&
		rep.cbwa_unbound_worlds == 4 &&
		rep.cbwa_bound_worlds == 2 &&
		rep.cbwa_nuis_projected == 2

	dig := u64(0x7404_CBF2_9CE4_8422)
	dig = ttd_fnv_mix(dig, rep.cbwa_pm5_models | (rep.cbwa_pm6_models << 16) | (rep.cbwa_bound_worlds << 32) | (rep.cbwa_nuis_projected << 48))

	rep.receipt = Ttd_Receipt_64{
		metric_a    = rep.cbwa_pm5_models | (rep.cbwa_pm6_models << 32),
		metric_b    = rep.cbwa_unbound_worlds | (rep.cbwa_bound_worlds << 16) | (rep.cbwa_nuis_projected << 32),
		metric_c    = u64(1 if !rep.cbwa_pm6_xor_sat else 0),
		metric_d    = 0,
		state_epoch = 9, // 9 live donors linked in this binary
		origin_root = dig,
		ops_u32     = 9,
		track_id    = 4,
		status      = 1 if rep.all_ok else 0,
		magic       = TTD_MAGIC,
	}
	return
}
