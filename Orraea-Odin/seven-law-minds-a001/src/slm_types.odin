package seven_law_minds_a001

// ============================================================================
// SEVEN-LAW-MINDS-A001 · Core Types & Deterministic Helpers
//
// Live unmodified 7-organ crucible:
//   1. FORAGE-LAW       (`forage_law/v02/src`)
//   2. CREDIT-LAW       (`credit_law/src`)
//   3. ACT-LAW          (`act_law-a004/src`)
//   4. CBWA-V2          (`cbwa-v2/src`)
//   5. QUANTUM MIND EYE (`eye-tiles/eye_10_quantum_mind/src`, companion eye_cli)
//   6. GLASSWING        (`glasswing-phoenix-a001/src`)
//   7. MIMESIS          (`mimesis/src`)
//
// Zero floats, zero `do`, zero `/` or `%` in src/*.odin.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

SLM_MAGIC :: u32(0x374C_4D31) // "7LM1"

slm_permille :: proc "contextless" (num, den: u64) -> u32 {
	if den == 0 || num == 0 { return 0 }
	scaled := num * 1000
	if scaled >= den * 1000 { return 1000 }
	lo: u64 = 0
	hi: u64 = 1000
	for lo < hi {
		mid := (lo + hi + 1) >> 1
		if mid * den <= scaled { lo = mid } else { hi = mid - 1 }
	}
	return u32(lo)
}

slm_fnv_init :: #force_inline proc "contextless" () -> u64 { return 0xcbf2_9ce4_8422_2325 }
slm_fnv_u64  :: #force_inline proc "contextless" (h, v: u64) -> u64 { return (h ~ v) * 0x0000_0100_0000_01b3 }

SLM_Rng :: struct { s: u64 }

slm_rng_seed :: #force_inline proc "contextless" (seed: u64) -> SLM_Rng {
	x := seed + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	x = x ~ (x >> 31)
	if x == 0 { x = 1 }
	return SLM_Rng{s = x}
}

slm_rng_next :: #force_inline proc "contextless" (r: ^SLM_Rng) -> u64 {
	r.s += 0x9e37_79b9_7f4a_7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

R01_Forage_Act_Report :: struct {
	forage_status:      u8,
	forage_winner:      i64,
	forage_spent:       i64,
	forage_cost:        i64,
	forage_quarantined: u8,
	act_clean_status:   u8,
	act_clean_laws:     u8,
	act_clean_resid:    i64,
	act_raw_status:     u8,
	act_raw_resid:      i64,
	ok:                 bool,
}

R02_Act_Mimesis_Report :: struct {
	// Forward: ACT-LAW composed ecology -> Mimesis blind extraction
	act_laws:           u8,
	act_resid:          i64,
	fwd_mm_sure:        bool,
	fwd_mm_mistakes:    u32,
	fwd_mm_pokes:       u32,
	fwd_mm_face:        u64,
	// Reverse: Mimesis clones hidden piecewise table -> ACT-LAW transmute_table
	rev_mm_sure:        bool,
	rev_transmute_ok:   bool,
	rev_transmute_laws: u8,
	rev_transmute_res:  i64,
	ok:                 bool,
}

R03_Gw_Act_Report :: struct {
	// Side-by-side A->B->A regime switch: Glasswing Vault vs ACT-LAW Shelter/Wake
	gw_a1_pm:           u32,
	gw_b_pm:            u32,
	gw_vault_on_res_pm: u32,
	gw_vault_off_res_pm: u32,
	gw_vault_hits:      u32,
	act_a1_laws:        u8,
	act_b_sheltered:    u8,
	act_b_born:         u32,
	act_a2_woken:       u32,
	act_a2_resid:       i64,
	// Can ACT-LAW transmute_table symbolically compress a converged Glasswing XOR table?
	gw_transmute_ok:    bool,
	gw_transmute_st:    u8,
	ok:                 bool,
}

R04_Credit_Shapley_Report :: struct {
	phi_act:            i64,
	phi_mm:             i64,
	phi_gw:             i64,
	phi_dummy:          i64,
	grand_coalition_v:  i64,
	efficiency_exact:   bool,
	ok:                 bool,
}

R05_Credit_Repair_Forage_Report :: struct {
	// Compound 2-fault graph repair + strict reversible pipeline target-prop + Forage re-verification
	graph_fault_code:   u8,
	graph_status:       u8,
	graph_base_l1:      i64,
	graph_repaired_l1:  i64,
	rev_tp_status:      u8,
	rev_tp_stage_idx:   u8,
	rev_tp_repaired_err: i64,
	forage_verify_st:   u8,
	forage_verify_win:  i64,
	ok:                 bool,
}

R06_Cbwa_Qmind_Bridge_Report :: struct {
	pm5_models:         u64,
	pm6_models:         u64,
	pm6_xor_sat:        bool,
	unbound_worlds:     u64,
	bound_worlds:       u64,
	nuis_projected:     u64,
	// Live bridge: Mimesis ODD_EVEN GF(2) parity laws checked in CBWA-V2 #SAT!
	mm_odd_even_sure:   bool,
	cbwa_valid_models:  u64,
	cbwa_contra_models: u64,
	ok:                 bool,
}

R07_Forensic_Audit_Report :: struct {
	gw_noisy_acc_pm:    u32,
	mm_sure:            bool,
	mm_mistakes:        u32,
	mm_pokes:           u32,
	mm_face:            u64,
	phi_clean_mm:       i64,
	phi_gw_live:        i64,
	phi_sabotaged:      i64,
	efficiency_exact:   bool,
	ok:                 bool,
}

R08_Full_Loop_Report :: struct {
	forage_st:          u8,
	forage_quar:        u8,
	act_laws:           u8,
	act_resid:          i64,
	act_woken:          u32,
	gw_acc_pm:          u32,
	mm_sure:            bool,
	mm_mistakes:        u32,
	credit_repaired_l1: i64,
	credit_shapley_ok:  bool,
	cbwa_consistent_m:  u64,
	cbwa_adversarial_m: u64,
	provenance_root:    u64,
	ok:                 bool,
}

R09_Ablations_Report :: struct {
	// Ablation A: Forage quarantine ON vs OFF -> ACT-LAW residual
	abl_forage_on_res:  i64,
	abl_forage_off_res: i64,
	// Ablation B: CBWA shared-origin binding ON vs OFF -> world-count inflation
	abl_cbwa_bound:     u64,
	abl_cbwa_unbound:   u64,
	// Ablation C: Credit compound repair ON vs OFF -> graph holdout L1
	abl_credit_base:    i64,
	abl_credit_repaired: i64,
	ok:                 bool,
}

R10_Five_Walls_Report :: struct {
	// Wall 1: Pure white noise -> ACT-LAW OK_REFUSED_NOISE, Mimesis !SURE
	w1_act_status:      u8,
	w1_mm_sure:         bool,
	// Wall 2: Over-jammed probe domain (>=50% quarantined) -> FORAGE-LAW ST_DOMAIN_OVERJAMMED (5)
	w2_forage_status:   u8,
	// Wall 3: Non-invertible STAGE_CLAMP -> strict CREDIT-LAW REFUSED_NON_INVERT (4) vs selective rescue (OK_REPAIRED=1)
	w3_strict_status:   u8,
	w3_selective_st:    u8,
	// Wall 4: Contradictory Peres-Mermin 6-eq system -> CBWA 0 models & UNSAT
	w4_cbwa_models:     u64,
	w4_cbwa_sat:        bool,
	// Wall 5: Nonlinear non-piecewise-linear table (6-wire bent) -> ACT-LAW transmute_table honestly refuses!
	w5_transmute_ok:    bool,
	w5_transmute_st:    u8,
	ok:                 bool,
}

SLM_Full_Report :: struct {
	magic:       u32,
	r01:         R01_Forage_Act_Report,
	r02:         R02_Act_Mimesis_Report,
	r03:         R03_Gw_Act_Report,
	r04:         R04_Credit_Shapley_Report,
	r05:         R05_Credit_Repair_Forage_Report,
	r06:         R06_Cbwa_Qmind_Bridge_Report,
	r07:         R07_Forensic_Audit_Report,
	r08:         R08_Full_Loop_Report,
	r09:         R09_Ablations_Report,
	r10:         R10_Five_Walls_Report,
	reactions_ok: u32,
	origin_root: u64,
	all_ok:      bool,
}
