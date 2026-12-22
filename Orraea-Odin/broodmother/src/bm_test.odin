package broodmother

import "core:mem"
import "core:testing"

@(test)
test_bm_abi_and_mother_immutability :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Reg_Edge_4), 4)
	testing.expect_value(t, align_of(Reg_Edge_4), 4)
	testing.expect_value(t, size_of(Genome_State_64), 64)
	testing.expect_value(t, align_of(Genome_State_64), 64)
	testing.expect_value(t, size_of(Pareto_Entry_32), 32)
	testing.expect_value(t, align_of(Pareto_Entry_32), 32)
	testing.expect(t, size_of(Broodmother_Core_State) <= 32768, "core state <= 32 KiB")

	mother := bm_make_mother()
	sha_pre := bm_mother_sha256(&mother)
	calls: u64 = 0
	g := bm1_competent_adaptive_engineer()
	res := bm1_eval_genome_on_bank(&g, BM1_DEV_SEED_BASE, BM1_DEV_PERM_BASE, BM1_DEV_SEED_CNT, BM1_NO_FAULT, &calls)
	testing.expect_value(t, res.safety_violations, u32(0))
	testing.expect(t, calls == u64(BM1_DEV_SEED_CNT * 3), "exact phase calls")
	sha_post := bm_mother_sha256(&mother)
	testing.expect(t, sha_pre == sha_post, "Mother SHA-256 unchanged")
}

@(test)
test_bm2_nervous_and_bm4_ninth :: proc(t: ^testing.T) {
	oc: u64 = 0
	r2 := bm2_run_all(&oc)
	testing.expect_value(t, r2.static_oracle_score, i32(1710))
	testing.expect_value(t, r2.loom_discovery_calls, u64(223))
	testing.expect_value(t, r2.loom_clean_score, i32(2136))
	testing.expect_value(t, r2.twin_c_clean, i32(2136))
	testing.expect_value(t, r2.twin_y_clean, i32(2136))
	testing.expect_value(t, r2.twin_c_false_c, i32(1886))
	testing.expect_value(t, r2.twin_y_false_c, i32(2136))
	testing.expect_value(t, r2.twin_c_miss_c, i32(1026))
	testing.expect_value(t, r2.twin_y_miss_y, i32(1026))
	testing.expect_value(t, r2.robust_worst_cap6, i32(1636))
	testing.expect_value(t, r2.robust_worst_cap7, i32(1687))
	testing.expect_value(t, r2.robust_worst_cap8, i32(1828))
	testing.expect_value(t, r2.robust_worst_cap9, i32(1879))
	testing.expect_value(t, r2.robust_worst_cap10, i32(1879))
	testing.expect_value(t, r2.robust_worst_cap11, i32(1879))
	testing.expect_value(t, r2.best9_clean, i32(2109))
	testing.expect_value(t, r2.best9_false_c, i32(1899))
	testing.expect_value(t, r2.best9_false_y, i32(1879))
	testing.expect_value(t, r2.best9_miss_c, i32(2049))
	testing.expect_value(t, r2.best9_miss_y, i32(1899))
	testing.expect_value(t, r2.best9_both_missing, i32(999))

	r4 := bm4_run_all()
	testing.expect_value(t, r4.valid_local_score, r4.valid_opt_score)
	testing.expect_value(t, r4.valid_local_calls, u64(256))
	testing.expect(t, r4.viol_local_score < r4.viol_opt_score, "local-only must miss planted distant hinge")
	testing.expect_value(t, r4.viol_sentinel_score, r4.viol_opt_score)
	testing.expect(t, r4.viol_sentinel_calls < 655, "Sentinel recovery < 0.25% of 262,144")
	testing.expect_value(t, r4.viol_caught_partner, 7)
}

@(test)
test_bm3_loom_and_zero_warm_alloc :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer { context.allocator = orig }

	lb := new([65536]i32); defer free(lb)
	sb := new([65536]i32); defer free(sb)
	r3 := bm3_run_all(lb, sb)
	testing.expect_value(t, r3.world_a.opt_long, i32(1795))
	testing.expect_value(t, r3.world_b.opt_long, i32(1995))
	testing.expect_value(t, r3.world_c.opt_long, i32(1905))
	testing.expect_value(t, r3.world_a.rivals[4].opt_hits, 0) // Jester_ShortOnly
	testing.expect_value(t, r3.world_b.rivals[4].opt_hits, 0)
	testing.expect_value(t, r3.world_a.rivals[6].opt_hits, 32) // MultiStride_Inward_Warper
	testing.expect_value(t, r3.world_b.rivals[6].opt_hits, 32)
	testing.expect_value(t, r3.world_c.rivals[6].opt_hits, 32)
	testing.expect(t, r3.world_c.naive_warper_sc < 1905, "Naive warper misses World C (3,3) hinge")
	testing.expect_value(t, r3.world_c.multi_warper_sc, i32(1905))
	testing.expect(t, r3.pareto_cnt >= 3, "Pareto archive holds >= 3 daughters")

	// 256 warm cycles must allocate 0 heap bytes
	g := bm1_competent_adaptive_engineer()
	c0 := track.total_allocation_count
	b0 := track.total_memory_allocated
	sink: i64 = 0
	calls: u64 = 0
	for _ in 0..<256 {
		ph16: [16]u8
		bm_express_phenotype(&g, [3]u8{2, 0, 2}, &ph16)
		th8: [8]u8; for i in 0..<8 do th8[i] = ph16[i]
		sink += i64(bm1_eval_organ_phase(th8, .Joint_Catastrophe, BM1_DEV_SEED_BASE, BM1_DEV_PERM_BASE, &calls).net_score)
		sink += i64(bm2_eval_phase(th8, 1, &calls))
	}
	testing.expect(t, sink != 0, "sink alive")
	testing.expect_value(t, track.total_allocation_count - c0, i64(0))
	testing.expect_value(t, track.total_memory_allocated - b0, i64(0))
	testing.expect_value(t, len(track.bad_free_array), 0)
}
