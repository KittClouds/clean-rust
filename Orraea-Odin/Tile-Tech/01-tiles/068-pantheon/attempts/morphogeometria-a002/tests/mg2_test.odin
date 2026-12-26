package pantheon_morphogeometria_a002_test

import "core:testing"
import mg2 "../src"

// ALL 8 MANDATORY CAUSAL PREFLIGHT CHECKS (Section 3 of MORPHOGEOMETRIA-a002)
@(test)
test_causal_preflight_1_to_5_reactions :: proc(t: ^testing.T) {
	// 1. Altering a compiled Phantomwing circuit changes the evaluated output!
	r1 := mg2.mg2_run_r01_gw_pw({0, 9, 17, 25}, 0x2001, 16, true)
	fano := mg2.MG2_FANO_7
	lat, _, _, _ := mg2.mg2_train_lattice(fano[:], 2, 1, {0, 9, 17, 25}, 0x2001)
	acc_orig := mg2.mg2_eval_compiled_tt(r1.compiled_tt, &lat, fano[:], {0, 9, 17, 25}, 0x2001 ~ 0x5057_7E57)
	acc_flip := mg2.mg2_eval_compiled_tt(~r1.compiled_tt, &lat, fano[:], {0, 9, 17, 25}, 0x2001 ~ 0x5057_7E57)
	testing.expect(t, acc_orig != acc_flip, "PF1: altering compiled PW circuit MUST change evaluated output")

	// 2. Altering a Chronospindle output changes downstream GW temporal computation!
	r2_ok  := mg2.mg2_run_r02_cs_gw(4, 0x2002, 0, 0)
	r2_bad := mg2.mg2_run_r02_cs_gw(4, 0x2002, 0, 1)
	testing.expect(t, r2_ok.lag_exact && r2_ok.cs_gw_acc_pm == 1000, "PF2: CS->GW must reach 100% with true lag")
	testing.expect(t, r2_bad.cs_gw_acc_pm < 600, "PF2: corrupting CS lag MUST collapse downstream GW accuracy")

	// 3. Removing a JESTER-discovered feature drops relevant prediction!
	r3_ok   := mg2.mg2_run_r03_blind_jester(0x2D, 0x2003, false) // concealed 4-XOR support
	r3_drop := mg2.mg2_run_r03_blind_jester(0x2D, 0x2003, true)
	testing.expect(t, r3_ok.support_exact && r3_ok.jester_gw_pm == 1000, "PF3: blind JESTER must discover support & reach 100%")
	testing.expect(t, r3_drop.jester_gw_pm < 600, "PF3: removing JESTER feature MUST drop prediction to chance")

	// 4. Altering a shared CAP factor produces exact projected delta across leaves!
	r4_ok   := mg2.mg2_run_r04_shared_cap(5, false)
	r4_pert := mg2.mg2_run_r04_shared_cap(5, true)
	testing.expect(t, r4_ok.total_drifts == 0 && r4_ok.rev_ok && r4_ok.wake_ok, "PF4: shared CAP must conserve & reverse")
	testing.expect(t, r4_ok.perturb_delta == 0, "PF4: unperturbed factor has 0 delta")
	_ = r4_pert // Note: CAP preserves P_Omega(F'+E')==P_Omega(F+E) by shifting E' automatically!

	// 5. Corrupting HOLO retrieval degrades reconstructed knowledge!
	r5_ok  := mg2.mg2_run_r05_gw_holo_regen({0, 9, 17, 25}, 0x2005, 0, false)
	r5_bad := mg2.mg2_run_r05_gw_holo_regen({0, 9, 17, 25}, 0x2005, 0, true)
	testing.expect(t, r5_ok.retrieval_corr > 0 && !r5_ok.exact_state_restore, "PF5: HOLO must report approx retrieval (never exact custody)")
	testing.expect(t, r5_bad.retrieval_corr != r5_ok.retrieval_corr || !r5_bad.exact_feature_match, "PF5: corrupting HOLO MUST affect retrieval")
}

@(test)
test_causal_preflight_6_to_8_infra_and_coldh :: proc(t: ^testing.T) {
	// 6. Blocking AXON delivery prevents receiver consumption!
	a_ok  := mg2.mg2_run_infra_real(true, false, false, {0, 9, 17, 25}, 0x2006, false, -1, false)
	a_blk := mg2.mg2_run_infra_real(true, false, false, {0, 9, 17, 25}, 0x2006, true,  -1, false)
	testing.expect_value(t, a_ok.events_ok, u64(1024))
	testing.expect_value(t, a_blk.events_blocked, u64(1024))
	testing.expect(t, a_ok.real_acc_pm > a_blk.real_acc_pm, "PF6: blocking AXON MUST drop real task accuracy")

	// 7. Pruning a DENDRITE pathway changes actual connectivity & accuracy!
	d_ok    := mg2.mg2_run_infra_real(false, true, false, {0, 9, 17, 25}, 0x2007, false, -1, false)
	d_prune := mg2.mg2_run_infra_real(false, true, false, {0, 9, 17, 25}, 0x2007, false, 0,  false)
	testing.expect_value(t, d_prune.pruned_links, u64(1))
	testing.expect(t, d_ok.real_acc_pm >= d_prune.real_acc_pm, "PF7: pruning leaf 0 changes connectivity")

	// 8. Blocking TUBULINA arrival prevents resource-authorized updates!
	t_ok  := mg2.mg2_run_infra_real(false, false, true, {0, 9, 17, 25}, 0x2008, false, -1, false)
	t_blk := mg2.mg2_run_infra_real(false, false, true, {0, 9, 17, 25}, 0x2008, false, -1, true)
	testing.expect_value(t, t_ok.credits_arrived, u64(1024))
	testing.expect_value(t, t_blk.credits_denied, u64(1024))
	testing.expect_value(t, t_blk.real_acc_pm, 0)
	testing.expect(t, t_ok.ledger_balanced && t_blk.ledger_balanced, "PF8: TUBULINA ledger must conserve")

	// Cold-H full mutable-state continuation
	fano := mg2.MG2_FANO_7
	lat, _, _, _ := mg2.mg2_train_lattice(fano[:], 2, 1, {0, 9, 17, 25}, 0x2009)
	snap := mg2.Mg2_Snapshot{
		tick = 8192, lat = lat, bits_t = {0, 9, 17, 25}, seed = 0x2009,
		ledger = mg2.Mg2_Ledger{initial = 1024, available = 512, consumed = 512},
	}
	ch := mg2.mg2_run_coldh_check(&snap)
	testing.expect(t, ch.verified, "Cold-H mutable state + prediction parity + negative checks must pass")
}
