package eye_bionic_chronos

import "core:math"
import "core:testing"
import abi "../../../orraea-eyes/ocellus_abi_v2"
import cr "../../../orraea-eyes/bionic_chronos_ocellus/src"

@(test)
ebc_test_tile_full_and_rstdp :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Ebc_Mother_64), 64)
	testing.expect_value(t, size_of(Ebc_Receipt_64), 64)
	testing.expect_value(t, size_of(Ebc_State_64), 64)
	testing.expect_value(t, size_of(abi.Ocellus_Receipt), 64)

	m, r, st, snap, d := ebc_run_tile()
	testing.expect(t, d.all_ok)
	testing.expect_value(t, m.ocellus_slots_added, u32(0))
	testing.expect_value(t, m.ocellus_kind, u8(7))
	testing.expect_value(t, m.abi_version, u32(0x0002_0500))
	testing.expect_value(t, r.belnap, EBC_BELNAP_TRUE)
	testing.expect_value(t, r.ocellus_kind, u8(abi.Ocellus_Kind.Bionic_Chronos))
	testing.expect_value(t, d.j2d_tau_x_q8, i32(512))
	testing.expect_value(t, d.j2d_tau_y_q8, i32(256))
	testing.expect(t, d.rstdp_hits >= 18)
	testing.expect(t, d.rstdp_final_w != d.rstdp_init_w)
	testing.expect(t, d.rstdp_rew_w00 > d.rstdp_init_w[0][0])
	testing.expect(t, d.rstdp_pun_w00 < d.rstdp_init_w[0][0])
	testing.expect_value(t, d.multi_locked_mask, u8(0b010))
	testing.expect_value(t, d.looming_ttc, i32(40))
	testing.expect_value(t, st.step_clk, u64(10000))
	testing.expect_value(t, snap[5], u64(0b010))
}

@(test)
ebc_test_abi_v2_refusals_and_belnap :: proc(t: ^testing.T) {
	causal := abi.Causal_Stamp{source_epoch = 7, available_epoch = 7, origin_root = 0xBC}
	action := abi.Probe_Action{probe_cost = 4, is_perturbing = false, consult_region_r = 0x03}

	m_true := cr.Chronos_Motion_32{tau_q8 = 512, ttc_ticks = -1, belnap = cr.BELNAP_TRUE, motion_kind = cr.MOTION_LATERAL, epoch_digest = 99}
	rt, okt := cr.emit_chronos_receipt(1, 2, &m_true, causal, action)
	testing.expect(t, okt && rt.ocellus == .Bionic_Chronos && rt.belnap == .True)

	m_unk := cr.Chronos_Motion_32{belnap = cr.BELNAP_UNKNOWN, motion_kind = cr.MOTION_STASIS}
	ru, oku := cr.emit_chronos_receipt(1, 2, &m_unk, causal, action)
	testing.expect(t, oku && ru.belnap == .Neither)

	m_fal := cr.Chronos_Motion_32{belnap = cr.BELNAP_FALSE, motion_kind = cr.MOTION_NOISE_REFUSED, epoch_digest = 7}
	rf, okf := cr.emit_chronos_receipt(1, 2, &m_fal, causal, action)
	testing.expect(t, okf && rf.belnap == .False)

	m_con := cr.Chronos_Motion_32{belnap = cr.BELNAP_CONTESTED, motion_kind = cr.MOTION_LOOMING, ttc_ticks = 25, epoch_digest = 8}
	rc, okc := cr.emit_chronos_receipt(1, 2, &m_con, causal, action)
	testing.expect(t, okc && rc.belnap == .Contested)

	// Causal epoch violation refused
	stale := abi.Causal_Stamp{source_epoch = 10, available_epoch = 7, origin_root = 0xBC}
	rs, oks := cr.emit_chronos_receipt(1, 2, &m_true, stale, action)
	testing.expect(t, !oks && rs.identity == .Refused_Fail_Closed)

	// +/-Inf refused at ABI v2 pair tie check boundary
	_, oki_p := cr.emit_chronos_pair_tie_check(1, math.inf_f64(1), 2, 1.0, causal, 0, action)
	_, oki_n := cr.emit_chronos_pair_tie_check(1, math.inf_f64(-1), 2, 1.0, causal, 0, action)
	testing.expect(t, !oki_p && !oki_n)
}
