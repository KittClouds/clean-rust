package sk_broodmother

import bm "../../../broodmother/src"

Sbm_Outcome :: struct {
	mother:               Sbm_Mother_64,
	receipt:              Sbm_Receipt_64,
	state:                Sbm_State_64,
	snap:                 [8]u64,
	all_ok:               bool,
	donor_abi_ok:         bool,
	mother_immutable_ok:  bool,
	organs_ok:            bool,
	nervous_ok:           bool,
	ninth_ok:             bool,
	loom_ok:              bool,
	refusal_probe_ok:     bool,
	bm1_calls:            u64,
	bm2_oracle_calls:     u64,
	bm2_both_missing:     i32,
	bm3_short_only_hits:  u32,
	bm3_multi_hits_all:   u32,
	bm4_local_missed:     bool,
	bm3_naive_missed:     bool,
	bm1_safety_viols:     u32,
}

sbm_run_tile :: proc() -> (out: Sbm_Outcome) {
	out.donor_abi_ok = size_of(bm.Reg_Edge_4) == 4 &&
		align_of(bm.Reg_Edge_4) == 4 &&
		size_of(bm.Genome_State_64) == 64 &&
		align_of(bm.Genome_State_64) == 64 &&
		size_of(bm.Pareto_Entry_32) == 32 &&
		align_of(bm.Pareto_Entry_32) == 32 &&
		size_of(bm.Broodmother_Core_State) <= 32768

	// 1. Mother immutability + BM-01 organs evaluation.
	mother := bm.bm_make_mother()
	sha_pre := bm.bm_mother_sha256(&mother)
	calls: u64 = 0
	g := bm.bm1_competent_adaptive_engineer()
	r1 := bm.bm1_eval_genome_on_bank(&g, bm.BM1_DEV_SEED_BASE, bm.BM1_DEV_PERM_BASE, bm.BM1_DEV_SEED_CNT, bm.BM1_NO_FAULT, &calls)
	sha_post := bm.bm_mother_sha256(&mother)
	out.bm1_calls = calls
	out.bm1_safety_viols = r1.safety_violations
	out.mother_immutable_ok = sha_pre == sha_post
	out.organs_ok = out.donor_abi_ok &&
		out.mother_immutable_ok &&
		r1.safety_violations == 0 &&
		calls == u64(bm.BM1_DEV_SEED_CNT * 3)

	// 2. BM-02 nervous system + saturating-OR dual-blindness boundary.
	oc: u64 = 0
	r2 := bm.bm2_run_all(&oc)
	out.bm2_oracle_calls = oc
	out.bm2_both_missing = r2.best9_both_missing
	out.nervous_ok = r2.static_oracle_score == 1710 &&
		r2.loom_discovery_calls == 223 &&
		r2.loom_clean_score == 2136 &&
		r2.twin_c_false_c == 1886 &&
		r2.twin_y_false_c == 2136 &&
		r2.twin_c_miss_c == 1026 &&
		r2.twin_y_miss_y == 1026 &&
		r2.robust_worst_cap8 == 1828 &&
		r2.robust_worst_cap9 == 1879 &&
		r2.best9_clean == 2109 &&
		r2.best9_both_missing == 999

	// 3. BM-04 ninth hinge + distant violation sentinel recovery.
	r4 := bm.bm4_run_all()
	out.bm4_local_missed = r4.viol_local_score < r4.viol_opt_score
	out.ninth_ok = r4.valid_local_score == r4.valid_opt_score &&
		r4.valid_local_calls == 256 &&
		out.bm4_local_missed &&
		r4.viol_sentinel_score == r4.viol_opt_score &&
		r4.viol_sentinel_calls < 655 &&
		r4.viol_caught_partner == 7

	// 4. BM-03 exact 4^8 = 65,536 Loom census across Worlds A, B, C + Pareto brood.
	lb := new([65536]i32); defer free(lb)
	sb := new([65536]i32); defer free(sb)
	r3 := bm.bm3_run_all(lb, sb)
	out.bm3_short_only_hits = u32(r3.world_a.rivals[4].opt_hits + r3.world_b.rivals[4].opt_hits)
	out.bm3_multi_hits_all = u32(r3.world_a.rivals[6].opt_hits + r3.world_b.rivals[6].opt_hits + r3.world_c.rivals[6].opt_hits)
	out.bm3_naive_missed = r3.world_c.naive_warper_sc < 1905
	out.loom_ok = r3.world_a.opt_long == 1795 &&
		r3.world_b.opt_long == 1995 &&
		r3.world_c.opt_long == 1905 &&
		out.bm3_short_only_hits == 0 &&
		out.bm3_multi_hits_all == 96 &&
		out.bm3_naive_missed &&
		r3.world_c.multi_warper_sc == 1905 &&
		r3.pareto_cnt >= 3

	refusals := u8(0)
	if out.mother_immutable_ok { refusals += 1 }
	if out.bm4_local_missed { refusals += 1 }
	if out.bm3_naive_missed { refusals += 1 }
	if r2.best9_both_missing == 999 { refusals += 1 }
	out.refusal_probe_ok = refusals == 4

	out.all_ok = out.organs_ok && out.nervous_ok && out.ninth_ok && out.loom_ok && out.refusal_probe_ok

	flags := u32(0)
	if out.organs_ok { flags |= SBM_FLAG_ORGANS_OK }
	if out.nervous_ok { flags |= SBM_FLAG_NERVOUS_OK }
	if out.ninth_ok { flags |= SBM_FLAG_NINTH_OK }
	if out.loom_ok { flags |= SBM_FLAG_LOOM_OK }
	if out.mother_immutable_ok { flags |= SBM_FLAG_MOTHER_OK }
	if out.refusal_probe_ok { flags |= SBM_FLAG_REFUSAL_OK }

	m_lo := u32(sha_pre[0]) | (u32(sha_pre[1]) << 8) | (u32(sha_pre[2]) << 16) | (u32(sha_pre[3]) << 24)
	out.mother = sbm_make_mother(flags, u32(size_of(bm.Broodmother_Core_State)), u32(bm.BM1_DEV_SEED_CNT), u32(r4.global_space), u32(r3.pareto_cnt))
	out.receipt = Sbm_Receipt_64{
		magic_ver           = SBM_MAGIC,
		belnap              = SBM_BELNAP_TRUE if out.all_ok else SBM_BELNAP_FALSE,
		all_ok              = 1 if out.all_ok else 0,
		ocellus_slots_added = 0,
		refusals_verified   = refusals,
		bm1_safety_viols    = r1.safety_violations,
		bm2_static_oracle   = r2.static_oracle_score,
		bm2_loom_clean      = r2.loom_clean_score,
		bm2_robust_cap8     = r2.robust_worst_cap8,
		bm2_best9_clean     = r2.best9_clean,
		bm3_world_a_opt     = r3.world_a.opt_long,
		bm3_world_b_opt     = r3.world_b.opt_long,
		bm3_world_c_opt     = r3.world_c.opt_long,
		bm3_world_c_naive   = r3.world_c.naive_warper_sc,
		bm4_caught_partner  = u32(r4.viol_caught_partner),
		bm4_sentinel_calls  = u32(r4.viol_sentinel_calls),
		bm2_loom_calls      = u32(r2.loom_discovery_calls),
		mother_sha_lo_u32   = m_lo,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = sbm_crc32_bytes(raw_r[:60])

	out.state = Sbm_State_64{
		step_clk            = calls + r2.loom_discovery_calls + r4.viol_sentinel_calls,
		flags               = flags,
		ocellus_slots_added = 0,
		all_ok              = 1 if out.all_ok else 0,
		checks_passed       = 4,
		refusals_seen       = u32(refusals),
		last_digest_lo      = u64(u32(r3.world_a.opt_long)) | (u64(u32(r3.world_c.opt_long)) << 32),
		last_digest_hi      = u64(m_lo) ~ (u64(out.receipt.checksum_crc32) << 16),
		rng_state           = 0x5342_4D5F_3230_3236,
	}
	out.snap = [8]u64{
		u64(m_lo),
		r2.loom_discovery_calls,
		u64(u32(r2.robust_worst_cap8)),
		u64(u32(r3.world_a.opt_long)),
		u64(u32(r3.world_b.opt_long)),
		u64(u32(r3.world_c.opt_long)),
		r4.viol_sentinel_calls,
		u64(out.receipt.checksum_crc32),
	}
	return out
}
