package phase_warper_tile

import "core:testing"

@(test)
test_pwt_abi_and_gf2_involution :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Warp_Bus_Frame_64), 64)
	testing.expect_value(t, size_of(Mirror_3328), 3328)
	testing.expect_value(t, size_of(GF2_Gauge_56), 56)
	testing.expect_value(t, size_of(Clock_Fiber_32), 32)
	g := pwt_gf2_make_swap_involution(6, 0b101, 0b010011, 7, 1)
	testing.expect_value(t, g.is_invol, u8(1))
	for x in u8(0) ..< 64 {
		testing.expect_value(t, pwt_gf2_apply(&g, pwt_gf2_apply(&g, x)), x)
	}
}

@(test)
test_pwt_sturmian_luz_and_clock_fault :: proc(t: ^testing.T) {
	models := pwt_build_sturmian_models()
	luz := [8]u64{0, 1, 2, 3, 5, 6, 7, 8}
	ok, _, _, _, tmin, tmax, surv := pwt_sturmian_fiber_fit(&models, luz[:], true)
	testing.expect(t, ok && surv == 5 && tmin == 9 && tmax == 10, "Luz ninth-tick [9,10]")
	testing.expect_value(t, pwt_deadline_verdict(8, tmin, tmax), Deadline_Verdict.Refuse)
	testing.expect_value(t, pwt_deadline_verdict(9, tmin, tmax), Deadline_Verdict.Unresolved)
	testing.expect_value(t, pwt_deadline_verdict(10, tmin, tmax), Deadline_Verdict.Admit)
	bad_t := [3]u64{10, 12, 14}; bad_s := [3]i64{10, 9, 11}
	ft := pwt_normalize(&models, bad_t[:], bad_s[:])
	testing.expect_value(t, ft.mode, Clock_Norm_Mode.Clock_Fault)
}

@(test)
test_pwt_pin_drain_and_lease_revocation :: proc(t: ^testing.T) {
	m: Mirror_3328
	pwt_mirror_init(&m, 1, 7, 10, 0x0F)
	for i in 0 ..< 17 { m.poly.folded_ckpt.hot[i].tier0_word = pwt_t0_pack(true, 1, false, true, 10, 0x0F) }
	testing.expect_value(t, pwt_find_unpinned_victim(m.poly.folded_ckpt.hot[:]), -1)
	old_l := Spell_Lease{incarnation = 1, domain_id = 7, warp_gen = 10, req_bit = 1}
	testing.expect_value(t, pwt_lease_validate(&m.gov, old_l), Lease_Status.Valid)
	testing.expect(t, pwt_lease_bump_warp_gen(&m.gov), "bump succeeds")
	testing.expect_value(t, pwt_lease_validate(&m.gov, old_l), Lease_Status.Refused_Dom_Gen)
	m.gov.live_warp_gen = max(u32)
	testing.expect(t, !pwt_lease_bump_warp_gen(&m.gov), "wrap exhaustion fails closed")
	testing.expect_value(t, pwt_lease_validate(&m.gov, Spell_Lease{1, 7, max(u32), 1}), Lease_Status.Refused_Exhausted)
}

@(test)
test_pwt_3way_causal_attribution :: proc(t: ^testing.T) {
	testing.expect_value(t, pwt_classify_attribution(false, true, 100, 100), Causal_Attribution.Frame_Warped)
	testing.expect_value(t, pwt_classify_attribution(false, false, 100, 100), Causal_Attribution.Environment_Shifted)
	testing.expect_value(t, pwt_classify_attribution(false, true, 100, 101), Causal_Attribution.Circuit_Mutated)
}
