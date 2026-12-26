package phantomwing

import "core:mem"
import "core:testing"
import gw "../../glasswing-tempest-a002/src"
import cs "../../chronospindle/src"
import pr "../../prism/src"

@(test)
test_pw_label_isolation_fuzz_5000 :: proc(t: ^testing.T) {
	// Flip unobserved bits 5,000 times: shadow compiler & disagreement selector must be BIT-IDENTICAL!
	rng := pw_rng_seed(20261222)
	tbl: PW_Cand_Table
	for _ in 0 ..< 5000 {
		a, b, c, d, e := PW_PINS[0], PW_PINS[1], PW_PINS[2], PW_PINS[3], PW_PINS[4]
		law := ((a | b) ~ (c & d)) & e
		mask := pw_rng_u32(&rng)
		if mask == PW_FULL_MASK { mask &= ~u32(1) }
		hidden_noise := pw_rng_u32(&rng) & ~mask
		y1 := law & mask
		y2 := (law & mask) | hidden_noise // Poison ONLY unobserved bits!

		act1 := pw_compile_beam(y1, mask, PW_BEAM_WIDTH, false, 0, &tbl)
		act2 := pw_compile_beam(y2, mask, PW_BEAM_WIDTH, false, 0, &tbl)
		testing.expect(t, act1.tt == act2.tt, "beam leaked unobserved bits")

		p1, c1 := pw_compile_shadow_proposal(&act1, y1, mask, 1, &tbl)
		p2, c2 := pw_compile_shadow_proposal(&act2, y2, mask, 1, &tbl)
		testing.expect(t, c1.tt == c2.tt && p1.proposal_digest64 == p2.proposal_digest64, "shadow compiler leaked unobserved bits")
	}
}

@(test)
test_pw_zero_warm_allocs_1000 :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	context.allocator = mem.tracking_allocator(&track)

	tbl: PW_Cand_Table
	mask: u32 = 0x00FF_FFFF
	a, b, c, d, e := PW_PINS[0], PW_PINS[1], PW_PINS[2], PW_PINS[3], PW_PINS[4]
	law := ((a | b) ~ (c & d)) & e
	y := law & mask

	// Warmup
	act := pw_compile_beam(y, mask, PW_BEAM_WIDTH, false, 0, &tbl)
	prop, _ := pw_compile_shadow_proposal(&act, y, mask, 0, &tbl)
	rng := pw_rng_seed(77)
	_, _ = pw_arbitrate_witness(&prop, y, mask, law, pw_target_disagree_bit(act.tt, prop.challenger_tt, ~mask), PW_WIT_INDEPENDENT, true, true, &rng)

	base_allocs := track.total_allocation_count
	for i in 0 ..< 1000 {
		act = pw_compile_beam(y, mask, PW_BEAM_WIDTH, false, 0, &tbl)
		prop, _ = pw_compile_shadow_proposal(&act, y, mask, u32(i), &tbl)
		q := pw_target_disagree_bit(act.tt, prop.challenger_tt, ~mask)
		_, _ = pw_arbitrate_witness(&prop, y, mask, law, q, PW_WIT_INDEPENDENT, true, true, &rng)
	}
	testing.expect_value(t, track.total_allocation_count - base_allocs, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

@(test)
test_pw_retraction_and_shared_source_guard :: proc(t: ^testing.T) {
	core: PW_Core_State
	tbl: PW_Cand_Table
	a, b, c, d, e := PW_PINS[0], PW_PINS[1], PW_PINS[2], PW_PINS[3], PW_PINS[4]
	law := ((a | b) ~ (c & d)) & e
	mask: u32 = 0xf9bf_739f
	y := law & mask
	act := pw_compile_beam(y, mask, PW_BEAM_WIDTH, false, 0, &tbl)
	core.active_tt = act.tt
	prop, _ := pw_compile_shadow_proposal(&act, y, mask, 1, &tbl)
	testing.expect(t, prop.challenger_tt != prop.active_tt, "expected rival proposal")
	rng := pw_rng_seed(999)

	// Shared-source deception must ABSTAIN and NEVER falsely promote!
	ch_s, rec_s := pw_arbitrate_witness(&prop, y, mask, law, ~mask, PW_WIT_SHARED_SOURCE, true, true, &rng)
	testing.expect_value(t, ch_s, act.tt)
	testing.expect_value(t, rec_s.promoted, u8(0))
	testing.expect_value(t, rec_s.abstained, u8(1))
	testing.expect_value(t, prop.auth_status, PW_AUTH_UNVERIFIED_UNCERTAIN)

	// Promote via independent witness, then retract under 2 contradicting observations!
	ch_ok, rec_ok := pw_arbitrate_witness(&prop, y, mask, law, ~mask, PW_WIT_INDEPENDENT, true, true, &rng)
	testing.expect_value(t, rec_ok.promoted, u8(1))
	core.active_tt = ch_ok
	_, ret1 := pw_apply_delayed_evidence(&prop, &core, ~mask, act.tt & ~mask, PW_WIT_INDEPENDENT)
	testing.expect_value(t, ret1, false)
	testing.expect_value(t, prop.belnap, PW_BELNAP_CONTESTED)
	rolled, ret2 := pw_apply_delayed_evidence(&prop, &core, ~mask, act.tt & ~mask, PW_WIT_INDEPENDENT)
	testing.expect_value(t, ret2, true)
	testing.expect_value(t, rolled, act.tt)
	testing.expect_value(t, prop.auth_status, PW_AUTH_RETRACTED)
}

@(test)
test_pw_predecessors_and_spectral_parity :: proc(t: ^testing.T) {
	// Zero-mutation check against live Glasswing V5, Chronospindle, and PRISM cores.
	tw5 := new(gw.GW_TinyWingV5); defer free(tw5)
	tile := new(cs.Chronospindle_Tile); defer free(tile)
	po := new(pr.PRISM_Observatory_Core); defer free(po)
	rep := pw_verify_predecessors_readonly(tw5, tile, po)
	testing.expect(t, rep.all_ok, "predecessor read-only check failed")
	testing.expect_value(t, rep.pw_slots_allocated, u32(0))

	// Exact spectral parity for n = 4, 6, 8
	pm := new(PW_Parity_Masks); defer free(pm)
	for n in ([3]int{4, 6, 8}) {
		_, tot, mis := pw_spectral_verify_n(n, u64(3600000 + n), 64, pm)
		testing.expect(t, tot > 0 && mis == 0, "spectral parity mismatch")
	}
}
