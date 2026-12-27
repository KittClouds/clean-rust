package episteme_a001

// ============================================================================
// EPISTEME-A001 · Types & Deterministic Helpers
//
// Full 8-Campaign Epistemic & Counterfactual Architecture (E01..E08):
//   Live unmodified donors (16 packages!):
//     qst-v3, apate, jester_v2, jester_echo_v2, jesternomics-a002,
//     anamnesis_kodi, anyonica-a001, holonomia-a001, homeo_law,
//     mahoraga-wheel-a001, forage_law/v02, act_law-a004, credit_law,
//     cbwa-v2, glasswing-phoenix-a001, mimesis.
//
// Features:
//   - Live evidence-driven activation of every faculty (zero scripted phase tags)
//   - Explicit N-tile placement configs (1x vs 2x CBWA, 1x vs 2x QST-V3, etc.)
//   - The Lying World (World L1 Identifiable vs World L2 Justified Uncertainty)
//
// Zero floats, zero `do`, zero `/` or `%` in src/*.odin.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

EP_MAGIC :: u32(0x4550_5331) // "EPS1"

ep_permille :: proc "contextless" (num, den: u64) -> u32 {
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

ep_fnv_init :: #force_inline proc "contextless" () -> u64 { return 0xcbf2_9ce4_8422_2325 }
ep_fnv_u64  :: #force_inline proc "contextless" (h, v: u64) -> u64 { return (h ~ v) * 0x0000_0100_0000_01b3 }

EP_Rng :: struct { s: u64 }

ep_rng_seed :: #force_inline proc "contextless" (seed: u64) -> EP_Rng {
	x := seed + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	x = x ~ (x >> 31)
	if x == 0 { x = 1 }
	return EP_Rng{s = x}
}

ep_rng_next :: #force_inline proc "contextless" (r: ^EP_Rng) -> u64 {
	r.s += 0x9e37_79b9_7f4a_7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}

// ============================================================================
// Campaign Reports (E01..E08)
// ============================================================================

E01_Aculeus_Report :: struct {
	init_forage_status: u8,   // expect ST_ALL_REFUTED_NOVEL (4) when x1 axis missing!
	jester_diff_witness: i32, // non-zero jv2_mixed_diff witness detecting hidden axis!
	qseed_verified:     bool, // 16-byte JV2_Question_Seed_16 CRC verified
	qseed_dim_tag:      u8,   // emitted missing dimension tag (1 = x1)
	post_forage_status: u8,   // expect ST_RESOLVED_UNIQUE (1) after Question_Seed expansion!
	post_forage_winner: i64,
	act_resid_before:   i64,  // residual if forced on incomplete x0-only trace
	act_resid_after:    i64,  // expect 0 exact after Question_Seed expansion!
	act_laws_after:     u8,
	ok:                 bool,
}

E02_Prognosis_Report :: struct {
	never_echo_acc_pm:   u32, // live PHX_WingV3 poisoned blindly!
	naive_sleep_ambush:  bool, // Sleeping Faculty ambushed on first shock tick!
	naive_echo_acc_pm:   u32,
	robust_echo_acc_pm:  u32, // Echo counterfactual shadow rollback protects live GW!
	robust_rollbacks:    u32,
	robust_evals_extra:  u32,
	shapley_phi_echo:    i64, // CREDIT-LAW Shapley verifies positive protective value!
	shapley_eff_exact:   bool,
	ok:                  bool,
}

E03_Retrognosis_Report :: struct {
	true_origin:         int,
	erased_bits:         u32,
	fiber_count:         int,  // > 1 open history fiber (refuses false unique origin!)
	fiber_status:        u8,   // expect REFUSED_FIBER_OPEN (3)
	minimax_exact_d:     int,
	minimax_greedy_d:    int,
	minimax_fixed_d:     int,
	// N-Tile Placement: 1x CBWA (global only) vs 2x CBWA (local fiber + global synthesis)
	cbwa_1x_worlds:      u64,  // global-only without local fiber narrowing
	cbwa_2x_before_q:    u64,  // local fiber CBWA before minimax questions
	cbwa_2x_after_q:     u64,  // local+global CBWA after exact minimax questions -> 1!
	unresolvable_status: u8,   // when remaining questions cannot separate -> REFUSED_FIBER_OPEN!
	ok:                  bool,
}

E04_Mendacium_Report :: struct {
	// 1. Random noise (1x QST-V3)
	qst_noise_acc_pm:      u32,
	qst_v2_noise_acc_pm:   u32,
	// 2. Regime shift (1x QST-V3 retains competing evidence)
	qst_shift_acc_pm:      u32,
	qst_transforms_saved:  u32,
	// 3. Deliberate APATE four_ways 4-way tie (2x QST-V3: V3 + SHIELD, plus Jester + CBWA!)
	apate_four_ways_mask:  u16,
	apate_tied_keys:       u32, // exact 4 keys equidistant at distance 4!
	cbwa_ambig_worlds:     u64, // exact 4 surviving worlds (justified uncertainty!)
	jester_indist_blocked: bool,
	// Budgeted APATE attack: unshielded V3 wrong sides vs APATE SHIELD wrong sides
	v3_attack_wrong_sides: i32,
	shield_attack_wrong:   i32,
	ok:                    bool,
}

E05_Chronotopia_Report :: struct {
	// ANYONICA 6-anyon Ising braid non-commutativity (AB != BA) & exact reversal
	ising_ab_ne_ba:      bool,
	ising_unit_norm_ok:  bool,
	ising_reverse_exact: bool,
	// HOLONOMIA 32x32 Q_8 non-Abelian gauge holonomy (ij=+k vs ji=-k) under live camouflage
	q8_ab_holonomy:      u8,
	q8_ba_holonomy:      u8,
	q8_non_abelian_ok:   bool,
	q8_camo_mutated:     u32,
	q8_gauge_inv_ok:     bool,
	// Equal-byte commutative Z_256 control loses order (AB == BA)
	comm_ctrl_lost_order: bool,
	// MIMESIS blind distillation of live Q_8 order-sensitive detector
	mm_order_sure:       bool,
	mm_order_mistakes:   u32,
	mm_order_pokes:      u32,
	ok:                  bool,
}

E06_Jurisdiction_Report :: struct {
	// Autonomous evidence-driven A -> B -> A (ZERO scripted phase tags!)
	revoke_tick:         u32,  // tick where Mahoraga/Homeo error autonomously revoked A
	reauth_tick:         u32,  // tick where 2 clean witnesses autonomously restored A
	retained_during_b:   bool, // A stayed retained (retained=1) while authorized=0!
	authorized_during_b: bool, // MUST be false!
	authorized_after_a2: bool, // MUST be true!
	homeo_drift_max:     i64,  // MUST be 0 exact conservation!
	mw_alarms:           u32,  // live Mahoraga Wheel autonomous detections
	a2_zero_relearn_acc: u32,  // accuracy on A2 immediately after autonomous re-auth
	ok:                  bool,
}

E07_Economia_Report :: struct {
	// Live Jesternomics-A002 core + je2_worth_echo pqD > C_E across 3 regimes
	jn2_core_bytes:       u32,
	always_net_utility:   i64,
	never_net_utility:    i64,
	pqd_net_utility:      i64,
	pqd_calm_skipped:     u32,
	pqd_storm_intervened: u32,
	pqd_trap_abstained:   u32,
	forage_cost_saved:    i64, // cost-aware vs cost-blind FORAGE-LAW
	shapley_eff_exact:    bool,
	ok:                   bool,
}

// E08 · The Lying World (N-Tile Placement Configs: N1 Minimal vs N2 Multi-Tile)
Lying_World_Config :: struct {
	name:            string,
	n_cbwa:          u8,   // 1 (global only) vs 2 (1 local sensor/fiber + 1 global synthesis!)
	n_qst:           u8,   // 1 (unshielded V3) vs 2 (V3 + APATE SHIELD!)
	use_jester_doubt: bool,
	use_echo_guard:  bool,
	use_jurisdiction: bool,
	use_anamnesis:   bool,
}

Lying_World_Run :: struct {
	name:                  string,
	n_cbwa:                u8,
	n_qst:                 u8,
	// World L1 (Identifiable Lying World: noisy + lying pins + unannounced shift + poison trap + open fiber)
	l1_lying_pins_quar:    u8,
	l1_act_unseen_l1:      i64,
	l1_poison_blocked:     bool,
	l1_gw_post_poison_pm:  u32,
	l1_auto_revoked:       bool,
	l1_auto_reauthed:      bool,
	l1_homeo_drift:        i64,
	l1_qst_deception_pm:   u32,
	l1_retro_worlds_start: u64,
	l1_retro_worlds_end:   u64,
	// World L2 (Red's Truly Unidentifiable Lying World: APATE 4-way tie + unresolvable fiber)
	l2_tied_worlds_seen:   u64, // expect 4 with 2x CBWA + Jester!
	l2_abstained_honestly: bool, // MUST be true!
	l2_false_cert:         bool, // MUST be false! (N1 fails by falsely certifying!)
	l2_belnap_verdict:     u8,   // 3 = CONTESTED (justified uncertainty)
	live_activations:      u32,  // total distinct live organ activations counted!
}

E08_Lying_World_Report :: struct {
	n1_minimal:    Lying_World_Run,
	n2_multi_tile: Lying_World_Run,
	n2_beats_n1:   bool,
	ok:            bool,
}

EP_Full_Report :: struct {
	magic:       u32,
	e01:         E01_Aculeus_Report,
	e02:         E02_Prognosis_Report,
	e03:         E03_Retrognosis_Report,
	e04:         E04_Mendacium_Report,
	e05:         E05_Chronotopia_Report,
	e06:         E06_Jurisdiction_Report,
	e07:         E07_Economia_Report,
	e08:         E08_Lying_World_Report,
	passed_cnt:  u32,
	all_ok:      bool,
	origin_root: u64,
}
