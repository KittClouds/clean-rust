package eye_bionic_metasurface

import "core:math"
import "core:testing"
import abi "../../../orraea-eyes/ocellus_abi_v2"
import bm "../../../orraea-eyes/bionic_metasurface_ocellus/src"

@(test)
ebm_test_tile_simd4_spells_fwht_paley :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Ebm_Mother_64), 64)
	testing.expect_value(t, size_of(Ebm_Receipt_64), 64)
	testing.expect_value(t, size_of(Ebm_State_64), 64)
	testing.expect_value(t, size_of(abi.Ocellus_Receipt), 64)

	m, r, st, snap, d := ebm_run_tile()
	testing.expect(t, d.all_ok)
	testing.expect_value(t, m.ocellus_slots_added, u32(0))
	testing.expect_value(t, m.ocellus_kind, u8(9))
	testing.expect_value(t, m.abi_version, u32(0x0002_0500))
	testing.expect_value(t, r.belnap, EBM_BELNAP_TRUE)
	testing.expect_value(t, r.ocellus_kind, u8(abi.Ocellus_Kind.Bionic_Metasurface))
	testing.expect(t, d.aperture_rows > 0 && d.simd4_rows_ok == d.aperture_rows)
	testing.expect_value(t, d.simd4_dot0, d.fog_dot0)
	testing.expect_value(t, d.simd4_dot0, d.dead_dot0)
	testing.expect(t, d.spells_fog_ok)
	testing.expect_value(t, d.spell_w53_sig, d.spell_w53_fog)
	testing.expect_value(t, d.spell_lap_sig, d.spell_lap_fog)
	testing.expect_value(t, d.spell_haar_sig, d.spell_haar_fog)
	testing.expect_value(t, d.fwht_orders_ok, u8(3))
	testing.expect_value(t, d.paley_mask, u8(0x0F))
	testing.expect_value(t, d.zi_pairs_ok, u8(12))
	testing.expect(t, d.zoom_ok)
	testing.expect_value(t, st.step_clk, u64(64))
	testing.expect(t, snap[0] != 0)
}

@(test)
ebm_test_abi_v2_belnap_and_refusals :: proc(t: ^testing.T) {
	ap := bm.Compiled_Aperture{status = .Compiled, n_channels = 16, n_rows = 2}
	ap.rows[0] = bm.Ternary_Row{pos_mask = 0x05, neg_mask = 0x0A}
	causal := abi.Causal_Stamp{source_epoch = 2, available_epoch = 2, origin_root = 0x99}
	action := abi.Probe_Action{probe_cost = 7, is_perturbing = false, consult_region_r = 0x0F}

	r_lock, ok_l := bm.emit_metasurface_receipt(1, 2, &ap, .Chirality_Locked, causal, action)
	testing.expect(t, ok_l && r_lock.ocellus == .Bionic_Metasurface && r_lock.belnap == .True)

	r_unb, ok_u := bm.emit_metasurface_receipt(1, 2, &ap, .Unbaptized_Contingent, causal, action)
	testing.expect(t, ok_u && r_unb.belnap == .Neither)

	r_mir, ok_m := bm.emit_metasurface_receipt(1, 2, &ap, .Quarantined_Mirage, causal, action)
	testing.expect(t, ok_m && r_mir.belnap == .Contested)

	ap_bad := bm.Compiled_Aperture{status = .Aperture_Infeasible_Dead_Blindspot}
	r_bad, ok_b := bm.emit_metasurface_receipt(1, 2, &ap_bad, .Chirality_Locked, causal, action)
	testing.expect(t, !ok_b && r_bad.identity == .Refused_Fail_Closed)

	_, ok_in := bm.emit_metasurface_pair_tie_check(1, math.inf_f64(-1), 2, 1.0, causal, 0, action)
	_, ok_ip := bm.emit_metasurface_pair_tie_check(1, math.inf_f64(1), 2, 1.0, causal, 0, action)
	testing.expect(t, !ok_in && !ok_ip)
}
