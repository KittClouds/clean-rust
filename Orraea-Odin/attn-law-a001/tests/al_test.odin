package attn_law_test

import "core:testing"
import al "../src"

@(test)
test_abi_chain_and_tamper :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(al.Law_Atom_8), 8)
	testing.expect_value(t, size_of(al.Attn_Law_Receipt_64), 64)
	testing.expect_value(t, align_of(al.Attn_Law_Receipt_64), 64)
	testing.expect_value(t, size_of(al.Attn_Law_Cryo_State_64), 64)
	testing.expect_value(t, align_of(al.Attn_Law_Cryo_State_64), 64)

	led := al.Ledger{root = al.AL_CHAIN_SEED}
	recs: [3]al.Attn_Law_Receipt_64
	recs[0] = {result_u64 = 11, organ = .SILENCE_CAP, status = al.ST_GOVERNED_EXACT}
	al.seal_receipt(&led, &recs[0])
	recs[1] = {result_u64 = 22, organ = .SCONV_INDUCTION, status = al.ST_GOVERNED_EXACT}
	al.seal_receipt(&led, &recs[1])
	recs[2] = {result_u64 = 33, organ = .CRYO_STREAM, status = al.ST_GOVERNED_EXACT}
	al.seal_receipt(&led, &recs[2])

	ok, root := al.verify_receipt_chain(al.AL_CHAIN_SEED, recs[:])
	testing.expect(t, ok && root == led.root)

	// Flip 1 bit -> chain verification MUST fail!
	recs[1].result_u64 ~= 1
	ok_bad, _ := al.verify_receipt_chain(al.AL_CHAIN_SEED, recs[:])
	testing.expect(t, !ok_bad)
}

@(test)
test_at3_t1_silence_and_self_derived_cap :: proc(t: ^testing.T) {
	r := al.run_at3_t1()
	testing.expect(t, r.dense_monopolist_killed)
	testing.expect(t, r.self_derived_inhib_match)
	testing.expect(t, r.dense_inhib_fp_killed)
	testing.expect_value(t, r.dense_inhib_fp_silent, i64(0))
	testing.expect_value(t, r.sym_silent_credit, i64(0))
	testing.expect_value(t, r.asym_silent_credit, i64(480))
	testing.expect_value(t, r.asym_excit_credit, i64(3600))
	testing.expect_value(t, r.asym_abs_adv, r.asym_net_adv) // exact 1.00x cancellation!
}

@(test)
test_at3_t2_induction_and_nested_brackets :: proc(t: ^testing.T) {
	r := al.run_at3_t2()
	testing.expect_value(t, r.unigram_pred, i32(12))
	testing.expect_value(t, r.unigram_pos, i32(6))
	testing.expect_value(t, r.unigram_pair_sum, i32(8))
	testing.expect_value(t, r.bigram_pred, i32(11))
	testing.expect_value(t, r.no_match_pred, i32(-1))
	testing.expect_value(t, r.br_flat_hits, 3)
	testing.expect_value(t, r.br_both_hits, 6)
	testing.expect_value(t, r.depth6_both_hits, 7)
	testing.expect(t, r.unbal_flagged)
}

@(test)
test_at3_t3_contested_and_pure_noise :: proc(t: ^testing.T) {
	r := al.run_at3_t3()
	testing.expect_value(t, r.noisy_status, al.ST_CONTESTED_SPLIT)
	testing.expect_value(t, r.noisy_axis, al.SPLIT_TEMPORAL)
	testing.expect_value(t, r.noisy_mask, u64(0b011))
	testing.expect_value(t, r.multi_status, al.ST_CONTESTED_MULTI)
	testing.expect_value(t, r.multi_axis, al.SPLIT_QUARTER_4)
	testing.expect_value(t, r.multi_mask, u64(0b111))
	testing.expect_value(t, r.oblique_status, al.ST_CONTESTED_UNALIGNED)
	testing.expect_value(t, r.oblique_axis, al.SPLIT_UNALIGNED)
	testing.expect(t, r.oblique_conserved_100)
	// Pure noise must NOT trigger global governance OR false CONTESTED!
	testing.expect_value(t, r.noise_status, al.ST_NO_GOVERNOR)
	testing.expect_value(t, r.noise_64_false_gov, 0)
	testing.expect_value(t, r.noise_64_false_contest, 0)
	testing.expect_value(t, r.drift_total, 0)
}

@(test)
test_at3_t4_t5_and_cbwa_seal :: proc(t: ^testing.T) {
	rep := al.run_full_pass3()
	testing.expect_value(t, rep.t4.eq7_mismatches, 0)
	testing.expect_value(t, rep.t4.targets_in_shortlist, 6)
	testing.expect_value(t, rep.t4.norm_lglg_64_hits_384, 384)
	testing.expect_value(t, rep.t4.overflow_guard_status, al.ST_REFUSED_OVERFLOW)
	testing.expect(t, rep.t4.cryo_hits_300 > rep.t4.stateless_hits_300)
	testing.expect_value(t, rep.t4.cryo_glitch_surv_12, 12)
	testing.expect_value(t, rep.t4.cryo_64_drift, 0)
	testing.expect(t, rep.t4.cbwa_ok && rep.t4.cbwa_bytes == 512)
	testing.expect_value(t, rep.t5.drop_weak_err, i64(4))
	testing.expect_value(t, rep.t5.drop_strong_err, i64(200))
	testing.expect(t, rep.t5.belnap_noninterf && rep.t5.belnap_veto_refuse)

	ok, root := al.verify_receipt_chain(al.AL_CHAIN_SEED, rep.receipts[:])
	testing.expect(t, ok && root == rep.final_root)
}
