package cs_ocellus_bridge

import "core:testing"
import abi "../../orraea-eyes/ocellus_abi_v2"
import cs "../src"

@(test)
test_bridge_slots_and_8_epistemic_checks :: proc(t: ^testing.T) {
	// 1. Sibling slot IDs 15..18 preserved cleanly
	testing.expect(t, u8(cs.Ocellus_Kind.Chrono_Echo) == 15)
	testing.expect(t, u8(cs.Ocellus_Kind.Chrono_Veil) == 16)
	testing.expect(t, u8(cs.Ocellus_Kind.Chrono_Chrysalis) == 17)
	testing.expect(t, u8(cs.Ocellus_Kind.Chrono_Continuance) == 18)

	stamp := cs.CS_Causal_Stamp{source_epoch = 10, available_epoch = 12, origin_root = 0x4353_0001}
	act := cs.CS_Probe_Action{probe_cost = 7, is_perturbing = false, consult_region_r = 0xF}

	// 2. Lossless round-trip into frozen ocellus_abi_v2
	r1, ok1 := cs.cs_ocellus_make_receipt(.Chrono_Echo, 1, 2, 100, 200, stamp, 0xCAFE, .True, .Confirmed_Distinct, .Iron_Exact, act)
	testing.expect(t, ok1)
	d1, dok1 := cs_receipt_to_abi_v2(r1)
	testing.expect(t, dok1 && u8(d1.ocellus) == 15 && d1.bound_lo == 100 && d1.bound_hi == 200 && d1.probe_cost == 7)

	// 3. Reject integer outside exact f64 range [-2^53, 2^53]
	r_big, ok_big := cs.cs_ocellus_make_receipt(.Chrono_Veil, 1, 2, (i64(1) << 54), (i64(1) << 54) + 1, stamp, 1, .True, .Confirmed_Distinct, .Iron_Exact, act)
	testing.expect(t, ok_big)
	_, dok_big := cs_receipt_to_abi_v2(r_big)
	testing.expect(t, !dok_big)

	// 4. Causal violation refused fail-closed
	bad_stamp := cs.CS_Causal_Stamp{source_epoch = 99, available_epoch = 12, origin_root = 1}
	r_c, ok_c := cs.cs_ocellus_make_receipt(.Chrono_Chrysalis, 1, 2, 0, 1, bad_stamp, 1, .True, .Confirmed_Distinct, .Iron_Exact, act)
	testing.expect(t, !ok_c && r_c.identity == .Refused_Fail_Closed)

	// 5. Inverted bounds refused fail-closed
	r_i, ok_i := cs.cs_ocellus_make_receipt(.Chrono_Veil, 1, 2, 10, 5, stamp, 1, .True, .Confirmed_Distinct, .Iron_Exact, act)
	testing.expect(t, !ok_i && r_i.identity == .Refused_Fail_Closed)

	// 6. quantum_mind F2 3-liar seam (w = 0b111)
	rows := [3]u64{0b011, 0b110, 0b101}
	rhs  := [3]u8{1, 1, 1}
	sat, dmask, vcert := cs.cs_f2_solve_or_dual(rows[:], rhs[:])
	testing.expect(t, !sat && dmask == 0b111 && vcert)
	r_q, ok_q := cs.cs_ocellus_make_receipt(.Quantum_Mind, 0b111, 3, 0, 0, stamp, dmask, .Contested, .Confirmed_Distinct, .Iron_Exact, act)
	testing.expect(t, ok_q && r_q.belnap == .Contested)
	d_q, dok_q := cs_receipt_to_abi_v2(r_q)
	testing.expect(t, dok_q && d_q.ocellus == abi.Ocellus_Kind.Quantum_Mind && d_q.belnap == abi.Belnap_Val.Contested)

	// 7. .Ambiguous drift/toggle hold vs resolved
	r_amb, ok_amb := cs.cs_ocellus_emit_drift_check(77, true, 0, 12)
	testing.expect(t, ok_amb && r_amb.belnap == .Neither && r_amb.identity == .Unresolved_Identity)

	// 8. .Confirmed_Tie exact zero
	r_tie, ok_tie := cs.cs_ocellus_make_receipt(.Chrono_Chrysalis, 5, 5, 0, 0, stamp, 0, .True, .Confirmed_Tie, .Iron_Exact, act)
	testing.expect(t, ok_tie && r_tie.identity == .Confirmed_Tie && (r_tie.flags & cs.OCELLUS_FLAG_EXACT_ZERO) != 0)

	// 9. S_256 invariance (identical permutation-invariant receipt under relabelled subject pair)
	r_s1, _ := cs.cs_ocellus_make_receipt(.Chrono_Veil, 3, 9, 42, 42, stamp, 0, .True, .Confirmed_Tie, .Iron_Exact, act)
	r_s2, _ := cs.cs_ocellus_make_receipt(.Chrono_Veil, 9, 3, 42, 42, stamp, 0, .True, .Confirmed_Tie, .Iron_Exact, act)
	testing.expect(t, r_s1.bound_lo == r_s2.bound_lo && r_s1.bound_hi == r_s2.bound_hi && r_s1.belnap == r_s2.belnap && r_s1.identity == r_s2.identity)

	// 10. Belnap absorbing Contested join (never averages contradiction into tie!)
	testing.expect(t, cs.cs_belnap_join(.True, .False) == .Contested)
	testing.expect(t, cs.cs_belnap_join(.Contested, .Neither) == .Contested)
}
