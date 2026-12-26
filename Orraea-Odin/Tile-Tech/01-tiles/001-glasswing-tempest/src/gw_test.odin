package glasswing_tempest

import "core:mem"
import "core:testing"

@(test)
test_gw_abi_and_indices :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(GW_Mother_Constitutional_State), 64)
	testing.expect_value(t, align_of(GW_Mother_Constitutional_State), 64)
	testing.expect_value(t, size_of(GW_Capsule_64), 64)
	testing.expect_value(t, size_of(GW_Event_32), 32)
	testing.expect_value(t, size_of(Ocellus_Receipt), 64)
	testing.expect_value(t, align_of(Ocellus_Receipt), 64)
	testing.expect_value(t, size_of(GW_BoolTensor3), 4144)
	testing.expect_value(t, size_of(GW_BoolTensor4), 22360)
	testing.expect_value(t, size_of(GW_SupportLut6), 202)
	testing.expect_value(t, size_of(GW_MiniHist), 8)
	testing.expect_value(t, size_of(GW_FallbackScratch), 10120)
	testing.expect_value(t, size_of(GW_TinyScratch), 10120)
	testing.expect(t, size_of(GW_TinyWing) <= 40960, "TinyWing <= 40 KiB")

	p, tr, q, ok := gw_verify_indices()
	testing.expect(t, ok, "Combinatorial index bijection")
	testing.expect_value(t, p, 276)
	testing.expect_value(t, tr, 2024)
	testing.expect_value(t, q, 10626)
}

@(test)
test_gw_ocellus_contract :: proc(t: ^testing.T) {
	// Belnap 4-valued absorbing lattice laws.
	vals := [4]Belnap_Val{.Neither, .True, .False, .Contested}
	for a in vals {
		testing.expect_value(t, belnap_join(a, a), a)
		testing.expect_value(t, belnap_join(a, .Neither), a)
		testing.expect_value(t, belnap_join(a, .Contested), .Contested)
		for b in vals {
			testing.expect_value(t, belnap_join(a, b), belnap_join(b, a))
		}
	}
	testing.expect_value(t, belnap_join(.True, .False), .Contested)

	// Causal firewall, missing split witness, inverted bounds, overflow guard.
	bad_c := Causal_Stamp{source_epoch = 10, available_epoch = 9, origin_root = 1}
	r_c, ok_c := ocellus_make_receipt(.Glasswing_Moment, 1, 2, 0, 1, bad_c, 9, .True, .Confirmed_Distinct, .Iron_Exact, Probe_Action{probe_cost = 1})
	testing.expect(t, !ok_c && r_c.identity == .Refused_Fail_Closed, "Causal firewall")
	testing.expect(t, (r_c.flags & OCELLUS_FLAG_SLIP_QUARANTINED) != 0, "Quarantined flag")

	ok_cs := Causal_Stamp{source_epoch = 5, available_epoch = 5, origin_root = 0x1111}
	r_mw, ok_mw := ocellus_make_receipt(.Glasswing_Moment, 1, 2, 0, 1, ok_cs, 0, .True, .Confirmed_Distinct, .Iron_Exact, Probe_Action{probe_cost = 1})
	testing.expect(t, !ok_mw && r_mw.identity == .Refused_Fail_Closed, "Missing split witness")

	r_inv, ok_inv := ocellus_make_receipt(.Glasswing_Moment, 1, 2, 10, 5, ok_cs, 0, .True, .Unresolved_Identity, .Iron_Exact, Probe_Action{probe_cost = 1})
	testing.expect(t, !ok_inv && r_inv.identity == .Refused_Fail_Closed, "Inverted bounds")

	r_ov, ok_ov := ocellus_compare_pair_epistemic(.Glasswing_Moment, 1, min(i64), min(i64), 2, max(i64), max(i64), ok_cs, 77, Probe_Action{probe_cost = 1})
	testing.expect(t, !ok_ov && r_ov.identity == .Refused_Fail_Closed, "i64 overflow guard")

	// Missing hypothesis / refuted balance prior emits .Contested (never averaged).
	r_sh, ok_sh := gw_ocellus_emit_shortlist(10, 2, 3, false, true, false, ok_cs, 56)
	testing.expect(t, !ok_sh && r_sh.belnap == .Contested && r_sh.identity == .Refused_Fail_Closed, "Refuted balance prior contested")

	// Shelter decoupling: A_i=0, R_i>0 is provisional .Neither, never tombstoned.
	r_d, ok_d := gw_ocellus_emit_shelter(99, false, true, ok_cs, 12)
	testing.expect(t, ok_d && r_d.belnap == .Neither && (r_d.flags & OCELLUS_FLAG_TOMBSTONED) == 0 && (r_d.flags & OCELLUS_FLAG_IS_PROVISIONAL) != 0, "Dormant shelter")
	r_t, ok_t := gw_ocellus_emit_shelter(99, false, false, ok_cs, 12)
	testing.expect(t, ok_t && r_t.belnap == .False && (r_t.flags & OCELLUS_FLAG_TOMBSTONED) != 0, "Destroyed shelter tombstoned")

	// NB2-G1 S_256 gauge-tie permutation invariance + delivery-layer tie policy.
	for perm in u64(0)..<256 {
		ha := (perm * 0x9E37_79B9_7F4A_7C15) | 1
		hb := ((perm + 13) * 0xBF58_476D_1CE4_E5B9) | 2
		ra, oa := gw_ocellus_compare_gauge_pair(ha, 10000, 10000, hb, 10000, 10000, ok_cs, 0, 8)
		rb, ob := gw_ocellus_compare_gauge_pair(hb, 10000, 10000, ha, 10000, 10000, ok_cs, 0, 8)
		testing.expect(t, oa && ob && ocellus_epistemic_equal(ra, rb) && ra.identity == .Confirmed_Tie, "S_256 invariance")
		_, ref := delivery_break_tie(ra, .Refuse_Ambiguous)
		testing.expect(t, !ref, "Refuse ambiguous tie")
		w, ok_w := delivery_break_tie(ra, .Lower_Handle_First)
		testing.expect(t, ok_w && w == (ha if ha <= hb else hb), "Lower handle delivery policy")
	}
}

@(test)
test_gw_leakage_zero_warm_alloc_and_determinism :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig; mem.tracking_allocator_destroy(&track) }

	mother := gw_make_mother()
	sha0 := gw_mother_sha256(&mother)

	// 5,000 + 5,000 complement label-flip leakage tests + 256 warm episodes with 0 allocs.
	tw1 := new(GW_TinyWing)
	tw2 := new(GW_TinyWing)
	defer { free(tw1); free(tw2) }
	c0 := track.total_allocation_count
	b0 := track.total_memory_allocated

	gw_tw_reset(tw1, true, true, true, true)
	r := GW_Rng{x = 4182026}
	a0, b0p: GW_Pool
	gw_pool_init(&a0, &r)
	gw_pool_init(&b0p, &r)
	pr: [2]GW_Program
	gw_program_init(&pr[0], &r, false, 0)
	gw_program_init(&pr[1], &r, false, 0)
	for step in 0..<5000 {
		x := gw_rand_x24(&r)
		c := gw_rng_pick(&r, 2)
		y := gw_program_label(&pr[c], x, &a0, &b0p, 0 if step < 2500 else 4095)
		tw2^ = tw1^
		pa := gw_tw_step(tw1, x, c, y)
		pb := gw_tw_step(tw2, x, c, y ~ 0xF_FFFF)
		testing.expect(t, pa.word == pb.word && pa.agreed == pb.agreed && pa.missing_hyp == pb.missing_hyp, "Zero TinyWing label leakage")
	}

	sink: u64 = 0
	for ep in 0..<256 {
		cap := GW_Capsule_64{
			knob_packed   = 0x0F,
			policy_id     = GW_POLICY_ID,
			incarnation   = u32(ep + 1),
			lineage_tag   = 0x4757_5445_0000_0001,
			ticks_trained = 64,
		}
		ok_b, tot_b, sh, dig := gw_cold_replay_episode(tw1, &cap)
		testing.expect(t, tot_b == 640 * 20 && ok_b >= 0 && sh >= 0, "Warm episode sane")
		sink += dig
	}
	_ = sink

	testing.expect_value(t, track.total_allocation_count - c0, 0)
	testing.expect_value(t, track.total_memory_allocated - b0, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)

	// Determinism across two independent replay calls.
	cap_d := GW_Capsule_64{knob_packed = 0x0F, policy_id = GW_POLICY_ID, incarnation = 7, lineage_tag = 0x4757_5445_0000_0007}
	ok1, _, sh1, d1 := gw_cold_replay_episode(tw1, &cap_d)
	ok2, _, sh2, d2 := gw_cold_replay_episode(tw2, &cap_d)
	testing.expect_value(t, ok1, ok2)
	testing.expect_value(t, sh1, sh2)
	testing.expect_value(t, d1, d2)

	// Mother immutability.
	testing.expect(t, gw_mother_sha256(&mother) == sha0, "Mother immutable")
}
