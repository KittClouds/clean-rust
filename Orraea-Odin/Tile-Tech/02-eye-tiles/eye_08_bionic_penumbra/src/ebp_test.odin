package eye_bionic_penumbra

import "core:math"
import "core:testing"
import abi "../../../orraea-eyes/ocellus_abi_v2"
import cw "../../../orraea-eyes/copy_wheel_ocellus/src"

@(test)
ebp_test_tile_full_silver_penumbra :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Ebp_Mother_64), 64)
	testing.expect_value(t, size_of(Ebp_Receipt_64), 64)
	testing.expect_value(t, size_of(Ebp_State_64), 64)
	testing.expect_value(t, size_of(abi.Ocellus_Receipt), 64)

	m, r, st, snap, d := ebp_run_tile()
	testing.expect(t, d.all_ok)
	testing.expect_value(t, m.ocellus_slots_added, u32(0))
	testing.expect_value(t, m.ocellus_kind, u8(8))
	testing.expect_value(t, m.abi_version, u32(0x0002_0500))
	testing.expect_value(t, r.belnap, EBP_BELNAP_TRUE)
	testing.expect_value(t, r.ocellus_kind, u8(abi.Ocellus_Kind.Bionic_Penumbra))
	testing.expect(t, d.crt_ok && d.crt7_ok)
	testing.expect(t, d.block2_ok)
	testing.expect(t, d.prony4_locked)
	testing.expect(t, d.homing_ok)
	testing.expect(t, d.minimax_ok)
	testing.expect_value(t, d.minimax_f0, i64(36))
	testing.expect(t, d.minimax_f1 < d.minimax_f0)
	testing.expect(t, d.minimax_f2 <= d.minimax_f1)
	testing.expect(t, d.inf_pos_refused && d.inf_neg_refused)
	testing.expect_value(t, st.step_clk, u64(40))
	testing.expect(t, snap[0] != 0)
}

@(test)
ebp_test_abi_v2_refusals_and_cbwa_gate :: proc(t: ^testing.T) {
	cg := cw.evaluate_cbwa_counter_gate()
	testing.expect(t, cg.acquiring_sandbox_allowed && cg.acquiring_commit_blocked)
	testing.expect(t, cg.locked_commit_allowed && cg.locked_secret_blocked && cg.locked_exceeded_blocked)

	causal := abi.Causal_Stamp{source_epoch = 4, available_epoch = 4, origin_root = 0xAA}
	action := abi.Probe_Action{probe_cost = 9, is_perturbing = false, consult_region_r = 0x0F}

	r_ok, ok := cw.emit_copy_wheel_receipt(1, 2, .Playbook_Locked_Rational, 6, 4, causal, action)
	testing.expect(t, ok && r_ok.ocellus == .Bionic_Penumbra && r_ok.belnap == .True)

	r_f, ok_f := cw.emit_copy_wheel_receipt(1, 2, .Playbook_Feint_Detected, 3, 0, causal, action)
	testing.expect(t, ok_f && r_f.belnap == .Contested)

	r_s, ok_s := cw.emit_copy_wheel_receipt(1, 2, .Stochastic_Or_High_Rank, 8, 0, causal, action)
	testing.expect(t, !ok_s && r_s.identity == .Refused_Fail_Closed)

	rp_inf, ok_p := cw.emit_copy_wheel_pair_tie_check(1, math.inf_f64(1), 2, 1.0, causal, 0, action)
	rn_inf, ok_n := cw.emit_copy_wheel_pair_tie_check(1, math.inf_f64(-1), 2, 1.0, causal, 0, action)
	testing.expect(t, !ok_p && rp_inf.identity == .Refused_Fail_Closed)
	testing.expect(t, !ok_n && rn_inf.identity == .Refused_Fail_Closed)
}
