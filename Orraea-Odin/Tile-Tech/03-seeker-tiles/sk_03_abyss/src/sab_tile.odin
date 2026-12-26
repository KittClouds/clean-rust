package sk_abyss

import ab "../../../abyss/src"
import ab2 "../../../abyss-a002/src"

Sab_Outcome :: struct {
	mother:              Sab_Mother_64,
	receipt:             Sab_Receipt_64,
	state:               Sab_State_64,
	snap:                [8]u64,
	all_ok:              bool,
	donor_abi_ok:        bool,
	first_stone_ok:      bool,
	philosopher_ok:      bool,
	lightning_ok:        bool,
	shape_blind_ok:      bool,
	crown_ok:            bool,
	interr_ok:           bool,
	sleep_arch_ok:       bool,
	refusal_probe_ok:    bool,
	ab1_exact_6_of_6:    bool,
	ab1_raw_sort_wrong:  bool,
	ab2_b1_blind_old:    bool,
	ab2_b1_caught_i4:    bool,
	ab2_iso_marg_hist:   u64,
	ab2_naive_cliff:     u32,
	ab2_sleep_shadowed:  u32,
	ab2_paley5_erasure:  u32,
	ab2_lin6_err1_ok:    u32,
}

sab_run_tile :: proc() -> (out: Sab_Outcome) {
	out.donor_abi_ok = size_of(ab.Format_Discovery_32) == 32 &&
		size_of(ab.Conjecture_Q_32) == 32 &&
		size_of(ab.Lightning_Conjecture_16) == 16 &&
		size_of(ab.Abyss_Core_State) <= 32768 &&
		size_of(ab2.Knock_Code_64) == 64 &&
		size_of(ab2.Hollow_Decoder_Tbl) == 1024 &&
		size_of(ab2.Interrogator_Plan_32) == 32 &&
		size_of(ab2.Sleeping_Neuron_Diag_32) == 32 &&
		size_of(ab2.Inheritance_Capsule_128) == 128 &&
		size_of(ab2.Abyss_A002_Core) <= 32768

	// 1. Real abyss (ab): First Stone, Philosopher, Lightning, Shape-Blind.
	r1 := ab.ab1_run_all()
	out.ab1_exact_6_of_6 = r1.exact_6_of_6
	out.ab1_raw_sort_wrong = r1.raw_u16_sort_wrong
	out.first_stone_ok = r1.exact_6_of_6 &&
		r1.bf16_gt_fp16_bias &&
		r1.container_trap_ok &&
		r1.order_key_ok &&
		r1.raw_u16_sort_wrong &&
		r1.neg_zero_canon_ok &&
		r1.holdout_exact_cnt == 36

	r2 := ab.ab2_run_all()
	out.ab2_b1_blind_old = r2.b1_old_w2w1_dist == 0
	out.ab2_b1_caught_i4 = r2.b1_homog_i4_dist > 0
	out.philosopher_ok = r2.m_tiny_e115 > 0 &&
		out.ab2_b1_blind_old &&
		out.ab2_b1_caught_i4 &&
		r2.all_4_tiers_exact &&
		r2.w4_monotone_ok

	r3 := ab.ab3_run_all()
	out.lightning_ok = r3.all_ok &&
		r3.pow2_lora.verdict == .Verified &&
		r3.nonpow2_lora.verdict == .Verified &&
		r3.annihilator.verdict == .Degenerate_Annihilator &&
		r3.distractor.verdict == .Vacuous_Untouched &&
		r3.savings_pct_x10 >= 750

	r4 := ab.ab4_run_all()
	out.shape_blind_ok = r4.exact_ok && r4.paired_ok_cnt == 16

	// 2. Real abyss-a002 (ab2): Hollow Crown, Interrogator, Sleeping Neurons, Archaeology.
	cr := ab2.ab2_run_crown_all()
	out.ab2_paley5_erasure = u32(cr.paley5.erasure_ok)
	out.ab2_lin6_err1_ok = u32(cr.lin6.err1.ok)
	out.crown_ok = cr.all_ok &&
		cr.luz4.hollow == 0 &&
		cr.luz4.err2.silent_wrong == 216 &&
		cr.paley5.hollow == 177 &&
		cr.paley5.err1.ok == 60 &&
		cr.paley5.erasure_ok == 60 &&
		cr.lin6.hollow == 612 &&
		cr.lin6.err1.ok == 108 &&
		cr.lin6.err2.unknown == 540 &&
		cr.plotkin_m_bound == 6 &&
		cr.model_b_16_2.uniform_plus1_ok &&
		cr.model_b_16_2.signed_caught &&
		cr.model_b_16_2.isolated_ok &&
		cr.curv_asym_ok

	ir := ab2.ab2_run_interrogator()
	out.ab2_naive_cliff = u32(ir.rows[1].cliff_hits)
	out.interr_ok = ir.all_ok &&
		ir.rows[4].rounds == 5 &&
		ir.rows[4].w_touch == 12 &&
		ir.rows[1].cliff_hits == 2

	sl := ab2.ab2_run_sleeping()
	out.ab2_sleep_shadowed = u32(sl.shadowed_cnt)
	ar := ab2.ab2_run_arch_and_inherit(&ir)
	out.ab2_iso_marg_hist = ar.iso_marg_hist_dist
	out.sleep_arch_ok = sl.all_ok &&
		ar.all_ok &&
		ar.iso_marg_hist_dist == 0 &&
		ar.iso_marg_homog_m_dist > 0

	refusals := u8(0)
	if r1.raw_u16_sort_wrong { refusals += 1 }
	if r2.b1_homog_i4_dist > 0 { refusals += 1 }
	if r3.annihilator.verdict == .Degenerate_Annihilator { refusals += 1 }
	if cr.model_b_16_2.signed_caught { refusals += 1 }
	if ir.rows[1].cliff_hits == 2 { refusals += 1 }
	if ar.iso_marg_homog_m_dist > 0 { refusals += 1 }
	out.refusal_probe_ok = refusals == 6

	out.all_ok = out.donor_abi_ok && out.first_stone_ok && out.philosopher_ok &&
		out.lightning_ok && out.shape_blind_ok && out.crown_ok &&
		out.interr_ok && out.sleep_arch_ok && out.refusal_probe_ok

	flags := u32(0)
	if out.first_stone_ok { flags |= SAB_FLAG_FIRST_STONE_OK }
	if out.philosopher_ok { flags |= SAB_FLAG_PHILOSOPHER_OK }
	if out.lightning_ok { flags |= SAB_FLAG_LIGHTNING_OK }
	if out.shape_blind_ok { flags |= SAB_FLAG_SHAPE_BLIND_OK }
	if out.crown_ok { flags |= SAB_FLAG_CROWN_OK }
	if out.interr_ok { flags |= SAB_FLAG_INTERR_OK }
	if out.sleep_arch_ok { flags |= SAB_FLAG_SLEEP_ARCH_OK }
	if out.refusal_probe_ok { flags |= SAB_FLAG_REFUSAL_OK }

	out.mother = sab_make_mother(flags, u32(size_of(ab.Abyss_Core_State)), u32(size_of(ab2.Abyss_A002_Core)), u32(cr.plotkin_m_bound), u32(r1.holdout_exact_cnt))
	out.receipt = Sab_Receipt_64{
		magic_ver           = SAB_MAGIC,
		belnap              = SAB_BELNAP_TRUE if out.all_ok else SAB_BELNAP_FALSE,
		all_ok              = 1 if out.all_ok else 0,
		ocellus_slots_added = 0,
		refusals_verified   = refusals,
		ab1_holdout_exact   = u32(r1.holdout_exact_cnt),
		ab3_savings_pct_x10 = u32(r3.savings_pct_x10),
		ab4_paired_ok_cnt   = u32(r4.paired_ok_cnt),
		ab2_paley5_hollow   = u32(cr.paley5.hollow),
		ab2_paley5_err1_ok  = u32(cr.paley5.err1.ok),
		ab2_lin6_hollow     = u32(cr.lin6.hollow),
		ab2_lin6_err2_unk   = u32(cr.lin6.err2.unknown),
		ab2_luz4_silent2    = u32(cr.luz4.err2.silent_wrong),
		ab2_interr_rounds   = u32(ir.rows[4].rounds),
		ab2_interr_wtouch   = u32(ir.rows[4].w_touch),
		ab2_sleep_cert_dead = u16(sl.cert_dead_cnt),
		ab2_iso_marg_homog  = u64(ar.iso_marg_homog_m_dist),
		ab2_sleep_awakened  = u16(sl.awakened_cnt),
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = sab_crc32_bytes(raw_r[:60])

	out.state = Sab_State_64{
		step_clk            = u64(r1.holdout_exact_cnt) + u64(cr.paley5.hollow) + u64(cr.lin6.hollow),
		flags               = flags,
		ocellus_slots_added = 0,
		all_ok              = 1 if out.all_ok else 0,
		checks_passed       = 7,
		refusals_seen       = u32(refusals),
		last_digest_lo      = u64(cr.paley5.hollow) | (u64(cr.lin6.hollow) << 32),
		last_digest_hi      = u64(ar.iso_marg_homog_m_dist) ~ (u64(out.receipt.checksum_crc32) << 16),
		rng_state           = 0x5341_425F_3230_3236,
	}
	out.snap = [8]u64{
		u64(r1.holdout_exact_cnt),
		u64(r3.savings_pct_x10),
		u64(cr.paley5.hollow),
		u64(cr.lin6.hollow),
		u64(cr.luz4.err2.silent_wrong),
		u64(ir.rows[4].w_touch),
		u64(ar.iso_marg_homog_m_dist),
		u64(out.receipt.checksum_crc32),
	}
	return out
}
