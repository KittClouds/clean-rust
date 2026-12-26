package crossbar

import "core:testing"

@(test)
test_cb_reciprocal_exhaustive_65537 :: proc(t: ^testing.T) {
	errs := 0
	max_steps: u32 = 0
	for s := u64(65536); s <= 131072; s += 1 {
		r, st := cb_inv_q30_exact(s)
		exact := ((u64(1) << 30) + (s >> 1)) / s
		if r != exact { errs += 1 }
		if st > max_steps { max_steps = st }
	}
	testing.expect_value(t, errs, 0)
	testing.expect(t, max_steps <= 2, "residual correction max steps <= 2")
}

@(test)
test_cb_angular_admit_zero_and_boundary :: proc(t: ^testing.T) {
	// Zero vector safely rejected
	testing.expect(t, !cb_angular_admit(0, 0, 100, 1, 2), "zero x rejected")
	testing.expect(t, !cb_angular_admit(10, 100, 0, 1, 2), "zero p rejected")
	// Exact threshold equality: d=1, X=4, P=1, tau=1/2 -> 4*1 >= 1*4*1 (TRUE!)
	testing.expect(t, cb_angular_admit(1, 4, 1, 1, 2), "exact equality admitted")
	// Negative dot rejected even if d^2 is huge!
	testing.expect(t, !cb_angular_admit(-100, 100, 100, 1, 2), "negative dot rejected")
	// Certified Top-k strict separation
	lo := [?]i64{100, 90, 50, 20}
	hi := [?]i64{110, 95, 89, 40}
	k2 := [?]int{0, 1}
	testing.expect(t, cb_topk_certified(lo[:], hi[:], k2[:]), "strict Top-2 certified")
	hi_tie := [?]i64{110, 95, 90, 40}
	testing.expect(t, !cb_topk_certified(lo[:], hi_tie[:], k2[:]), "tie refuses strict Top-2")
}

@(test)
test_cb_router_and_ecology :: proc(t: ^testing.T) {
	st := cb_run_router_stream(11, .PROTECTED, 0)
	testing.expect_value(t, st.hits, u32(512))
	testing.expect_value(t, st.ood_fp, u32(0))
	testing.expect_value(t, st.id_abstain, u32(0))
	testing.expect_value(t, st.shortlist_miss, u32(0))
	um, bm, ud, bd, fp := cb_run_ecology_fixture()
	testing.expect(t, bm < um && bd == 0 && ud == 8 && fp == 1024, "family-local ecology balanced")
}

@(test)
test_cb_mix_shared_rcp :: proc(t: ^testing.T) {
	ws := [?]u64{40000, 50000} // sum = 90000 in [65536, 131072]
	vs := [?]i64{100, 200}
	out, ns := cb_mix_experts_q30(ws[:], vs[:])
	testing.expect(t, !ns && out >= 155 && out <= 156, "shared Q30 mix exact")
	_, ns0 := cb_mix_experts_q30(nil, nil)
	testing.expect(t, ns0, "empty mix returns null sink")
}
