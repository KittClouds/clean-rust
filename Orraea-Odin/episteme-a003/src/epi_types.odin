package episteme_a003

// ============================================================================
// EPISTEME-A003 · The Unannounced World & N-Tile Distributed Ecology
//
// Successor to frozen `seven-law-minds-a002` (kept 100% unmodified).
// Zero floats, zero `do`, zero `/` or `%` in episteme-a003 source files.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

EPI_MAGIC  :: u32(0x4550_4933) // "EPI3"
EPI_POOL_N :: 64
EPI_TEST_N :: 64

Cbwa_Place_Flag :: enum u8 {
	CBWA_PERCEPT = 0, // CBWA instance at Sensor / Origin Provenance boundary
	CBWA_COURT   = 1, // CBWA instance at Mimesis Full-Relation Mx^y=c Jurisdiction Court
	CBWA_CREDIT  = 2, // CBWA instance at Counterfactual / Empty-Court Credit Ledger
}
Cbwa_Places :: bit_set[Cbwa_Place_Flag; u8]

Organism_N_Config :: struct {
	id:                  u8,
	name:                string,
	active_tiles_n:      u32,         // exact count of distinct live donor tiles activated in this config
	cbwa_places:         Cbwa_Places, // explicit "1 CBWA here, 1 CBWA there" placement topology
	use_unannounced_qst: bool,        // live QST-V3 changepoint detector (vs scripted transition)
	use_jester_v2:       bool,        // unannounced mixed hypothesis discovery
	use_jester_echo_v2:  bool,        // conditional law lease & Jester's Empty Court abstention
	use_jesternomics_v2: bool,        // dynamic shock-driven probe budgeting
	use_apate_holo:      bool,        // strategic Apate liar & Holonomia zero-privilege localization
	use_anamnesis:       bool,        // live Anamnesis-Kodi origin/history reconstruction (vs no history tags)
	use_anyonica:        bool,        // non-Abelian experience-order verification (AB != BA)
	use_forage_quar:     bool,
	use_act_shelter:     bool,
	use_gw_vault:        bool,
	use_credit_repair:   bool,
}

// FULL M x ^ y = c bipartite relation handoff (6 vars: b0..b2 = bits 0..2, y0..y2 = bits 3..5)
// plus explicit jurisdiction J (`jurisdiction_id`), inferred history (`hist_id`), and parity check!
Full_Relation_Handoff :: struct {
	n_vars:          u8,        // 6 = 3 inputs (b0..b2) + 3 outputs (y0..y2)
	n_rel_a:         u8,
	rows_a:          [8]u64,    // (x_mask) | (1 << (3 + out_wire))
	rhs_a:           [8]u8,
	jur_a:           [8]u32,
	n_rel_b:         u8,
	rows_b:          [8]u64,
	rhs_b:           [8]u8,
	jur_b:           [8]u32,
	// Same-jurisdiction conflict vs Stratification (disjoint inferred histories from Anamnesis-Kodi)
	n_rel_mix:       u8,
	rows_mix:        [8]u64,
	rhs_mix:         [8]u8,
	jur_mix:         [8]u32,    // SAME jurisdiction (contradiction!) vs DIFFERENT inferred histories
	inferred_hist:   [8]u32,
	extracted_ok:    bool,
}

Organism_Run_Report :: struct {
	name:                   string,
	active_tiles_n:         u32,
	cbwa_count:             u8,
	cbwa_percept:           bool,
	cbwa_court:             bool,
	cbwa_credit:            bool,

	// 1. Live Sensor & Deception Defense (FORAGE + APATE + HOLONOMIA + JESTERNOMICS)
	qst_detected_shift_tick: u32,
	qst_shift_lag:           u32, // ticks after true unannounced transition (0 if scripted/missed)
	forage_a1_spent:         i64,
	jesternomics_dyn_budget: u32,
	apate_liars_caught:      u32,
	poison_leaked_to_act:    u32,
	holo_zero_priv_found:    bool,

	// 2. Live Symbolic & Continual Acquisition (ACT-LAW + GLASSWING + JESTER-V2)
	act_a1_unseen_l1:        i64,
	act_b_unseen_l1:         i64,
	act_a2_woken:            u32,
	act_a2_unseen_l1:        i64,
	gw_a1_acc_pm:            u32,
	gw_b_acc_pm:             u32,
	gw_a2_resurr_pm:         u32,

	// 3. Jester's Empty Court (ALL candidate hypotheses & laws contradicted!)
	empty_court_false_locks: u32, // MUST BE 0 when all laws are wrong
	empty_court_abstained:   bool,
	echo_lease_renewals:     u32,
	echo_lease_denials:      u32,

	// 4. Full Mx ^ y = c Court + CBWA-V2 Multi-Placement + Anamnesis History + Anyonica Order
	cbwa_percept_worlds:     u64, // >0 if CBWA-at-Percept bound indistinguishable nuisance sources cleanly
	cbwa_court_a_models:     u64, // SAT under full 6-var Mx^y=c in Regime A -> 8 valid (x,y) pairs!
	cbwa_court_same_j_sat:   bool, // Same jurisdiction mixing even & odd parity coset at fixed x? Or y0^y1^y2=0 & =1 -> FALSE!
	cbwa_court_strat_models: u64, // Disjoint inferred jurisdictions/histories -> BOTH cosets valid (SAT > 0)!
	cbwa_credit_worlds_ok:   bool,
	anamnesis_inferred_ok:   bool,
	anyonica_order_diff:     bool, // |A->B| != |B->A| non-Abelian experience symmetry broken cleanly

	// 5. Privileged-Scaffold-Free CREDIT-LAW Repair & Real-World Post-Repair Verify
	credit_corr_l1:          i64,
	credit_repaired_l1:      i64,
	post_verify_real_world:  bool,
	shapley_phi_act:         i64,
	shapley_phi_forage:      i64,
	shapley_phi_gw:          i64,
	shapley_phi_mm:          i64,

	handoff:                 Full_Relation_Handoff,
	origin_root:             u64,
	ops:                     u64,
	overall_pass:            bool,
}

Epi_Suite_Report :: struct {
	magic:              u32,
	configs:            [7]Organism_Run_Report,
	n_configs:          u32,
	full_beats_baseline: bool,
	empty_court_proven: bool,
	mx_y_c_stratified:  bool,
	zero_priv_credit_ok: bool,
	multi_cbwa_gain_ok: bool,
	total_ops:          u64,
}

epi_permille :: proc "contextless" (num, den: u64) -> u32 {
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

epi_abs_i32 :: #force_inline proc "contextless" (v: i32) -> i32 { return -v if v < 0 else v }
epi_fnv_init :: #force_inline proc "contextless" () -> u64 { return 0xcbf2_9ce4_8422_2325 }
epi_fnv_u64  :: #force_inline proc "contextless" (h, v: u64) -> u64 { return (h ~ v) * 0x0000_0100_0000_01b3 }

Epi_Rng :: struct { s: u64 }

epi_rng_seed :: #force_inline proc "contextless" (seed: u64) -> Epi_Rng {
	x := seed + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	x = x ~ (x >> 31)
	if x == 0 { x = 1 }
	return Epi_Rng{s = x}
}

epi_rng_next :: #force_inline proc "contextless" (r: ^Epi_Rng) -> u64 {
	r.s += 0x9e37_79b9_7f4a_7c15
	z := r.s
	z = (z ~ (z >> 30)) * 0xbf58_476d_1ce4_e5b9
	z = (z ~ (z >> 27)) * 0x94d0_49bb_1331_11eb
	return z ~ (z >> 31)
}
