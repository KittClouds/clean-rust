package glasswing_tempest_a002

import "core:mem"
import "core:testing"

@(test)
test_v5_abi_and_sizes :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(GW_Mother_Constitutional_State), 64)
	testing.expect_value(t, align_of(GW_Mother_Constitutional_State), 64)
	testing.expect_value(t, size_of(GW_Capsule_64), 64)
	testing.expect_value(t, size_of(GW_Event_32), 32)
	testing.expect_value(t, size_of(Ocellus_Receipt), 64)
	testing.expect_value(t, align_of(Ocellus_Receipt), 64)
	testing.expect_value(t, size_of(GW_Cusum_Gate), 16)
	testing.expect_value(t, size_of(GW_Two_Speed_Cusum), 32)
	testing.expect_value(t, size_of(GW_BoolTensor3), 4144)
	testing.expect_value(t, size_of(GW_T3Bank10_I8), 20240)
	testing.expect_value(t, size_of(GW_BoolTensor4), 22360)
	testing.expect_value(t, size_of(GW_SupportLut6), 202)
	testing.expect(t, size_of(GW_TinyWingV5) <= 53248, "TinyWingV5 <= 52 KiB")
}

@(test)
test_v5_cusum_zero_fa_1p5m :: proc(t: ^testing.T) {
	lanes := [3][2]i32{{512, 6400}, {1024, 4096}, {384, 7168}}
	p0s := [3]int{1, 3, 5}
	for li in 0..<3 {
		fa := 0
		for pi in 0..<3 {
			for s in 0..<100 {
				r := GW_Rng{x = u32(10000 + pi * 1000 + s) * 2654435761}
				g: GW_Cusum_Gate
				gw_cusum_init(&g, lanes[li][0], lanes[li][1], i32(p0s[pi] * 20 * 256 / 100))
				for tick in 0..<5000 {
					e := v5_binomial20(&r, p0s[pi])
					if gw_cusum_step(&g, e, 64, tick) { fa += 1; break }
				}
			}
		}
		testing.expect_value(t, fa, 0)
	}
}

@(test)
test_v5_ocellus_contract_9 :: proc(t: ^testing.T) {
	cs_ok := Causal_Stamp{source_epoch = 5, available_epoch = 5, origin_root = 0x1111}
	cs_bad := Causal_Stamp{source_epoch = 10, available_epoch = 9, origin_root = 1}

	r_c, ok_c := gw_ocellus_emit_discovery(1, 0, 100, cs_bad, 1, 1, 1, true)
	testing.expect(t, !ok_c && r_c.identity == .Refused_Fail_Closed, "Causal firewall")
	r_mw, ok_mw := ocellus_make_receipt(.Glasswing_Moment, 2, 0, 0, 100, cs_ok, 0, .True, .Confirmed_Distinct, .Iron_Exact, Probe_Action{probe_cost = 1})
	testing.expect(t, !ok_mw && r_mw.identity == .Refused_Fail_Closed, "Missing witness refused")
	r_sh, ok_sh := gw_ocellus_emit_shortlist(3, 0, 1, false, true, true, cs_ok, 56)
	testing.expect(t, !ok_sh && r_sh.belnap == .Contested, "Contested shortlist")
	r_d, ok_d := gw_ocellus_emit_shelter(4, false, true, cs_ok, 12)
	testing.expect(t, ok_d && r_d.belnap == .Neither && (r_d.flags & OCELLUS_FLAG_TOMBSTONED) == 0, "Dormant shelter")
	r_cu, ok_cu := gw_ocellus_emit_cusum_settling(5, 6400, 6400, cs_ok, 16, true)
	testing.expect(t, ok_cu && r_cu.belnap == .Neither && r_cu.identity == .Unresolved_Identity && (r_cu.flags & OCELLUS_FLAG_IS_PROVISIONAL) != 0, "CUSUM settling provisional")
	r_lt, ok_lt := gw_ocellus_emit_lut6_escalated(6, 32, 0xABCD, cs_ok, 202, true)
	testing.expect(t, ok_lt && r_lt.belnap == .True && r_lt.identity == .Confirmed_Distinct, "LUT6 escalation witness")
}

@(test)
test_v5_leakage_zero_warm_alloc_and_mother :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig; mem.tracking_allocator_destroy(&track) }

	mother := gw_make_mother()
	sha0 := gw_mother_sha256(&mother)

	tw1 := new(GW_TinyWingV5)
	tw2 := new(GW_TinyWingV5)
	defer { free(tw1); free(tw2) }
	c0 := track.total_allocation_count
	b0 := track.total_memory_allocated

	gw_tw5_reset(tw1, true, true, true, true, true, true, true)
	r := GW_Rng{x = 4182026}
	a0, b0p: GW_Pool
	gw_pool_init(&a0, &r)
	gw_pool_init(&b0p, &r)
	pr: [2]GW_Program
	gw_program_init(&pr[0], &r, false, 0)
	gw_program_init(&pr[1], &r, false, 0)
	for step in 0..<5000 {
		x := v5_rand_x24(&r); c := gw_rng_pick(&r, 2)
		y := gw_program_label(&pr[c], x, &a0, &b0p, 0 if step < 2500 else 4095)
		tw2^ = tw1^
		pa := gw_tw5_step(tw1, x, c, y)
		pb := gw_tw5_step(tw2, x, c, y ~ 0xF_FFFF)
		testing.expect(t, pa.word == pb.word && pa.agreed == pb.agreed && pa.missing_hyp == pb.missing_hyp, "Zero TinyWingV5 label leakage")
	}

	sink: u64 = 0
	for _ in 0..<256 {
		gw_tw5_reset(tw1, true, true, true, true, true, true, true)
		for _ in 0..<64 {
			x := v5_rand_x24(&r); c := gw_rng_pick(&r, 2)
			y := gw_program_label(&pr[c], x, &a0, &b0p, 0)
			pr_out := gw_tw5_step(tw1, x, c, y)
			sink += u64(pr_out.word)
		}
	}
	_ = sink
	testing.expect_value(t, track.total_allocation_count - c0, 0)
	testing.expect_value(t, track.total_memory_allocated - b0, 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect(t, gw_mother_sha256(&mother) == sha0, "Mother immutable")
}
