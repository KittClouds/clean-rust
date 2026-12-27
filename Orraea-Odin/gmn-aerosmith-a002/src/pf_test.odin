package gmn_aerosmith_a002

import "core:testing"

@(test)
test_arena1_physical_kernels :: proc(t: ^testing.T) {
	ops: u64 = 0
	a1, _ := run_arena1_kernels(&ops)

	// E6 Rear-Anchored GTP-Shield MUST rescue Dyneins (0/2 -> 2/2) under 20-tick catastrophe storm!
	testing.expect(t, a1.tub_base_dyn_ok == 0, "A001 baseline tip-launched Dyneins should die in 20-tick storm")
	testing.expect(t, a1.tub_shield_dyn_ok == 2, "E6 rear-anchored GTP-shield must rescue 2/2 Dyneins")
	testing.expect(t, a1.tub_shield_kin_ok == 4, "E6 GTP-shield must preserve 4/4 Kinesins")
	testing.expect(t, a1.tub_shield_storm_pm == 1000, "E6 GTP-shield storm score must hit 1000 pm")
	testing.expect(t, a1.tub_rule_best_ok, "3-start helical RULE_BEST exact rewind failed")

	// Conserved PHYSIS gel moat: exact 0 ledger error, transmits at gap=2, dies on crater & famine!
	testing.expect(t, a1.gel_max_ledger_err == 0, "PHYSIS gel conservation ledger error must be 0")
	testing.expect(t, a1.gel_gap2_rx >= PF_RX_THRESH, "PHYSIS gel moat at gap=2 must transmit")
	testing.expect(t, a1.gel_crater_rx == 0, "Crater trench must sever PHYSIS gel moat")
	testing.expect(t, a1.gel_famine_rx == 0, "2000-tick famine must silence PHYSIS gel moat")

	// Palindromia 2-bit burst repair succeeds AND honest persistent-lie blindness verified!
	testing.expect(t, a1.palin_2bit_ok, "Palindromia 2-bit burst repair failed")
	testing.expect(t, a1.palin_lie_blind, "Palindromia must be honestly blind to consistent persistent lies")
	testing.expect(t, a1.q8_braid_ok, "Q_8 non-Abelian braid kernel failed")
	testing.expect(t, a1.chiralia_detour_pm == 1000, "Chiralia 12/16 crater detour failed")
	testing.expect(t, a1.ok, "Arena 1 overall gate failed")
}

@(test)
test_full_paradox_forge_determinism_and_controls :: proc(t: ^testing.T) {
	r1 := run_paradox_forge_a002()
	r2 := run_paradox_forge_a002()

	testing.expect(t, r1.all_ok, "Full Paradox Forge report must pass all gates")
	testing.expect(t, r1.origin_root == r2.origin_root, "Dual-run origin_root must be bit-identical")
	testing.expect(t, r1.total_ops == r2.total_ops, "Dual-run total_ops must be bit-identical")

	// Paradox checks
	testing.expect(t, r1.arena2.phoenix_decap_pm > r1.arena2.base_w15_decap_pm + 200, "Headless Phoenix must beat base W15 under CAP decapitation")
	testing.expect(t, r1.arena2.naked_void_all_pm < 220, "Naked 7-island void crash control must fail to chance")
	testing.expect(t, r1.arena2.null_all_ok && r1.arena3.null_all_ok && r1.arena4.null_all_ok, "All R8_NULL anti-cheat traps must stay <= 290 pm")
}
