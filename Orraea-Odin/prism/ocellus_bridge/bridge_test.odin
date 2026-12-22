package prism_ocellus_bridge

import "core:testing"
import abi "../../orraea-eyes/ocellus_abi_v2"
import pr "../src"

@(test)
test_prism_bridge_slots_19_22_and_epistemic_checks :: proc(t: ^testing.T) {
	// 1. Sibling slot IDs 19..22 preserved cleanly
	testing.expect(t, u8(pr.Ocellus_Kind.Prism_Volume) == 19)
	testing.expect(t, u8(pr.Ocellus_Kind.Prism_Regret) == 20)
	testing.expect(t, u8(pr.Ocellus_Kind.Prism_Horizon) == 21)
	testing.expect(t, u8(pr.Ocellus_Kind.Prism_Thermo) == 22)

	stamp := pr.PR_Causal_Stamp{source_epoch = 4, available_epoch = 6, origin_root = 0x5052_0001}
	act := pr.PR_Probe_Action{probe_cost = 1, consult_region_r = 0x3F}

	// 2. Round-trip Prism_Volume (19) into frozen ocellus_abi_v2
	rv, okv := pr.pr_ocellus_make_receipt(.Prism_Volume, 8, 255, 191, 191, stamp, 0xABCD, .True, .Confirmed_Distinct, .Iron_Exact, act)
	testing.expect(t, okv)
	dv, dokv := pr_receipt_to_abi_v2(rv)
	testing.expect(t, dokv && u8(dv.ocellus) == 19 && dv.bound_lo == 191 && dv.bound_hi == 191)

	// 3. Reject integer outside exact f64 range
	rb, _ := pr.pr_ocellus_make_receipt(.Prism_Regret, 1, 2, (i64(1) << 54), (i64(1) << 54) + 1, stamp, 1, .True, .Confirmed_Distinct, .Iron_Exact, act)
	_, dokb := pr_receipt_to_abi_v2(rb)
	testing.expect(t, !dokb)

	// 4. Causal violation fail-closed
	bad := pr.PR_Causal_Stamp{source_epoch = 10, available_epoch = 6, origin_root = 1}
	rc, okc := pr.pr_ocellus_make_receipt(.Prism_Horizon, 1, 2, 4, 148, bad, 1, .True, .Confirmed_Distinct, .Iron_Exact, act)
	testing.expect(t, !okc && rc.identity == .Refused_Fail_Closed)

	// 5. Inverted bounds fail-closed
	ri, oki := pr.pr_ocellus_make_receipt(.Prism_Thermo, 1, 2, 5, 2, stamp, 1, .True, .Confirmed_Distinct, .Iron_Exact, act)
	testing.expect(t, !oki && ri.identity == .Refused_Fail_Closed)

	// 6. .Contested on Conservation breach (absorbing Belnap join!)
	rcn, okcn := pr.pr_ocellus_make_receipt(.Prism_Volume, 6, 63, 0, 1, stamp, 0xBAD, .Contested, .Confirmed_Distinct, .Iron_Exact, act)
	testing.expect(t, okcn && rcn.belnap == .Contested)
	dcn, dokcn := pr_receipt_to_abi_v2(rcn)
	testing.expect(t, dokcn && dcn.belnap == abi.Belnap_Val.Contested)
	testing.expect(t, pr.pr_belnap_join(.True, .False) == .Contested)

	// 7. .Confirmed_Tie on Hysteresis twins (identical present competence on a_now = 0b000111!)
	rt, okt := pr.pr_ocellus_make_receipt(.Prism_Thermo, 0b111000, 0b101000, 1, 1, stamp, 0, .True, .Confirmed_Tie, .Iron_Exact, act)
	testing.expect(t, okt && rt.identity == .Confirmed_Tie && rt.bound_lo == 1 && rt.bound_hi == 1)

	// 8. S_256 invariance on relabelled Hysteresis twin pair
	rt2, _ := pr.pr_ocellus_make_receipt(.Prism_Thermo, 0b101000, 0b111000, 1, 1, stamp, 0, .True, .Confirmed_Tie, .Iron_Exact, act)
	testing.expect(t, rt.bound_lo == rt2.bound_lo && rt.bound_hi == rt2.bound_hi && rt.belnap == rt2.belnap && rt.identity == rt2.identity)

	// 9. Exact zero flag when Regret Gamma == 0 (Policy Escape)
	rz, okz := pr.pr_ocellus_make_receipt(.Prism_Regret, 6, 3, 0, 0, stamp, 0, .True, .Confirmed_Tie, .Iron_Exact, act)
	testing.expect(t, okz && (rz.flags & pr.OCELLUS_FLAG_EXACT_ZERO) != 0)
}
