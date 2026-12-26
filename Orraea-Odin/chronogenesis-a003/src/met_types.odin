package chronogenesis_a003

// ============================================================================
// CHRONOGENESIS-A003 · METABOLIA: Acquired Developmental Physiology,
// Regulated Metaplasticity, Composable Regulatory Mechanisms & Metabolic Economy
//
// Strictly inherits frozen `hephaestus/src`, `tilewires/src`, `tilewires-a002/src`,
// `heph-fano-mind-a001/src`, `hepar/src`, `holotsugi/src`, `holotsugi-qst/src`.
// Zero edits to `chronogenesis-a001`, `chronogenesis-a002`, or any frozen tree.
// ZERO floats, ZERO `do`, ZERO `/` or `%` in `src/*.odin` and GLSL shader!
// ============================================================================

import hfm "../../heph-fano-mind-a001/src"

MET_NODES     :: hfm.HFM_NODES // 7 organs
MET_MAX_WIRES :: hfm.HFM_MAX_WIRES
MET_TICKS_STD :: u32(256)
MET_WG_SIZE   :: u32(128)
MET_RX_Q_CAP  :: u32(3)

// 13 Experimental Architectures (M0..M12)
Met_Arch :: enum u32 {
	M0_STATIC_PRIORITY = 0,  // Unweakened strong static priority control (S2)
	M1_ORIG_CHRONO     = 1,  // Original CHRONOGENESIS full physiology (fixed target, central inflow)
	M2_ALLOSTASIS_A6   = 2,  // ALLOSTASIS A6 joint operating points (with HEPAR tier-0 alarm restored!)
	M3_ALLOSTASIS_A8   = 3,  // ALLOSTASIS A8 evidence freshness & uncertainty vigilance
	M4_ARTICULUS_A9    = 4,  // ARTICULUS A9 4-arm selection baseline
	M5_ACQ_RATES       = 5,  // Level II: Acquired adaptation rates (eta shift)
	M6_ACQ_ASYMMETRY   = 6,  // Level II: Acquired positive/negative response asymmetry
	M7_ACQ_CURVES      = 7,  // Level II: Acquired piecewise-linear physiological response curves
	M8_ACQ_MEM_POLICY  = 8,  // Level II: Acquired variable-cost memory protection policy
	M9_ACQ_EXP_BUDGET  = 9,  // Level II: Acquired experimentation & counterfactual expenditure
	M10_JOINT_DEV_PHYS = 10, // Level II: Joint developmental physiology (M5+M6+M7+M8+M9)
	M11_METAPLASTICITY = 11, // Level III: Regulated metaplasticity (psi governs phi & investment)
	M12_COMPOSED_MECH  = 12, // Level III+: Acquired 3-stage composed integer regulatory mechanisms!
}

MET_NUM_ARCHS :: 13

// 4 Resource Regimes (R0..R3)
Met_Regime :: enum u32 {
	R0_SCARCE   = 0,
	R1_BALANCED = 1,
	R2_VOLATILE = 2,
	R3_ABUNDANT = 3,
}

MET_NUM_REGIMES :: 4

// 5 HEPAR Allocation & Redistribution Controls (Section 4 Critical Control!)
Met_Hepar_Mode :: enum u32 {
	HEP0_UNIFORM         = 0, // Equal inflow, zero transfers
	HEP1_CENTRAL_INFLOW  = 1, // Centralized inflow routing only (a002 control)
	HEP2_CENTRAL_RESERVE = 2, // Centralized redistribution of stored reserves (matched transfer power!)
	HEP3_LOCAL_REQ       = 3, // Decentralized wire-local neighbor requests/transfers
	HEP4_LOCAL_LEASE     = 4, // Decentralized wire-local acquired-preference leases
}

MET_NUM_HEPAR :: 5

// 9 Developmental Transplant Crucible Interventions (T0..T8)
Met_Tx_Mode :: enum u32 {
	T0_VIRGIN        = 0, // Nothing transplanted (virgin control)
	T1_PHYS_SETTINGS = 1, // Level I current physiological settings (theta) only
	T2_ADAPT_PARAMS  = 2, // Level II adaptation rates & asymmetry (phi_rate + phi_asym)
	T3_RESP_CURVES   = 3, // Level II acquired response curves (phi_curve)
	T4_MEM_POLICY    = 4, // Level II acquired memory protection policy (phi_mem)
	T5_EXP_POLICY    = 5, // Level II acquired experimentation & CF policy (phi_exp)
	T6_COMPLETE_DEV  = 6, // Complete developmental state (phi + psi + M12 prog, NOT stale theta!)
	T7_RANDOM_DEV    = 7, // Matched randomized developmental state (causal control!)
	T8_INCOMPAT_DEV  = 8, // Developmental state from an incompatible ecology!
}

MET_NUM_TX :: 9

// 24 Developmental Habitats (H0..H14 inherited + H15..H23 new developmental ecologies!)
Met_Habitat :: enum u32 {
	H0_STILLWATER       = 0,
	H1_RAINFALL         = 1,
	H2_HEARTBEAT        = 2,
	H3_POLYPHONY        = 3,
	H4_ECLIPSE          = 4,
	H5_ARRHYTHMIA       = 5,
	H6_COALITION        = 6,
	H7_FAMINE_ORIG      = 7,
	H8_FEVER            = 8,
	H9_CHILDHOOD        = 9,
	H10_SHIFTING_RATE   = 10,
	H11_DELAYED_PHYS    = 11,
	H12_ASYM_COST       = 12,
	H13_DORMANT_REL     = 13,
	H14_SHIFT_BOTTLENECK = 14,
	H15_DEV_FAMINE      = 15, // Deep developmental contraction without capability destruction
	H16_ABUNDANCE       = 16, // Early surplus investment -> later demanding payoff
	H17_FALSE_SPRING    = 17, // Temporary improvement amidst harshness (must not over-commit!)
	H18_RETURNING_WINTER = 18, // Harsh -> Benign -> Return to Harsh (accelerated reacquisition!)
	H19_METABOLIC_STORM = 19, // Shifting maintenance costs & corruption bursts
	H20_LONG_CHILDHOOD  = 20, // Long exploratory opening -> demanding adulthood
	H21_SHORT_LIFE      = 21, // Immediate high stakes, zero lifetime hint (avoid slow over-investment!)
	H22_COMPETING_FUTURES = 22, // Grounded competing-action obligation (counterfactual C_F evaluation!)
	H23_STRANGER        = 23, // Unfamiliar held-out multi-axis temporal ecology!
}

MET_NUM_HABITATS :: 24

// sub_mode bit layout:
//   bits 0..2:   HEPAR override mode (0..4) when bit 3 = 1
//   bit  3:      Enable explicit HEPAR mode override
//   bits 4..7:   Transplant intervention T0..T8 (0..8)
//   bits 8..10:  Fixed memory tier override (0..3) when bit 11 = 1
//   bit  11:     Enable fixed memory tier override (disables M8 adaptive memory policy!)
//   bits 12..14: Fixed exp/CF budget override (0..3) when bit 15 = 1
//   bit  15:     Enable fixed exp/CF budget override (disables M9 adaptive budget!)
//   bits 16..23: Explicit corruption flip count k (0 -> habitat default)
//   bits 24..31: Flags: bit24=FREEZE_DEV, bit25=RESET_MID, bit26=TX_AT_ZERO,
//                       bit27=DISABLE_CF, bit28=ABLATE_PROG (randomize M12 prog!)
MET_SUB_HEP_OVR   :: u32(1 << 3)
MET_SUB_MEM_OVR   :: u32(1 << 11)
MET_SUB_EXP_OVR   :: u32(1 << 15)
MET_FLAG_FREEZE   :: u32(1 << 24)
MET_FLAG_RESET    :: u32(1 << 25)
MET_FLAG_TX_ZERO  :: u32(1 << 26)
MET_FLAG_NO_CF    :: u32(1 << 27)
MET_FLAG_ABL_PROG :: u32(1 << 28)

// Input task buffer (binding 0): exact 64 B std430 record!
// Carries empirical donor state words directly for zero-fabrication T0..T8 transplantation!
Met_Task_64 :: struct {
	graph_idx:  u32,
	arch_kind:  u32,
	res_regime: u32,
	habitat:    u32,
	seed_env:   u32, // Separated environment stream (100% learner-invariant!)
	seed_lrn:   u32, // Separated learner/fb/cor/cf stream
	ticks:      u32, // Termination horizon (NEVER read by organism physiology!)
	sub_mode:   u32, // Packed overrides & intervention flags
	// Empirical donor state payload (0 = unset; populated from actual donor GPU runs!)
	tx_theta:   u32, // Packed donor Level I: target_ema(0..7) | theta(8..15) | U+64(16..23) | hurdle(24..31)
	tx_phi_ra:  u32, // Packed donor Level II: rate_k(0..7) | asym_up(8..15) | asym_dn(16..23) | extra(24..31)
	tx_phi_cv:  u32, // Packed donor Level II: curve_d(0..7) | curve_u(8..15) | curve_knee(16..23) | cf_depth(24..31)
	tx_phi_me:  u32, // Packed donor Level II: mem_tier(0..7) | ref_stride(8..15) | exp_bud(16..23) | art_arm(24..31)
	tx_psi:     u32, // Packed donor Level III: meta_rate(0..7) | meta_lock(8..15) | meta_inv(16..23) | valid(24..31)
	tx_prog:    u32, // Packed donor M12 3-stage composed regulatory micro-program (24 bits + valid bit 31)
	rsv0:       u32,
	rsv1:       u32,
}
#assert(size_of(Met_Task_64) == 64)
#assert(offset_of(Met_Task_64, tx_prog) == 52)

// Output buffer (binding 2): exact 64 B std430 record!
// Separates 6 metabolic energy buckets, actual work_ops, code retention vs unquantized L1 error,
// early/mid/late phase accuracy, and empirical learned developmental state readout!
Met_Result_64 :: struct {
	correct_ev:     u32, // Total correct organism responses
	total_ev:       u32, // Total events presented
	missed_ev:      u32, // Missed events
	latency_sum:    u32, // Sum of response latencies on hits
	energy_exec_w:  u32, // Packed C_A (0..15) | C_W (16..31) (exact for <= 65535; scaled >> 4 when ticks > 1024)
	energy_mem_dev: u32, // Packed C_M (0..15) | (C_L + C_X + C_F) (16..31)
	work_ops:       u32, // ACTUAL measured integer compute operations
	comm_bytes:     u32, // Actual wire bytes transmitted (8 B/packet)
	active_starve:  u32, // Packed active_ticks_s (0..15) | starve_ticks_s (16..31)
	qdrop_trans:    u32, // Packed q_drops (0..15) | conserved_transfers (16..31)
	mem_code_l1:    u32, // Packed code_ret_ok (0..11) | code_ret_tot (12..23) | mean_phys_l1_err_u8 (24..31)
	phase_acc_pk:   u32, // Packed early_ok_u8(0..7) | mid_ok_u8(8..15) | late_ok_u8(16..23) | cf_hits_u8(24..31)
	out_theta_pk:   u32, // Empirical final mean Level I: target_ema | theta | U+64 | hurdle
	out_phi_pk:     u32, // Empirical final mean Level II: rate_k(0..3)|asym_up(4..7)|asym_dn(8..11)|curve_d(12..15)|mem_tier(16..19)|exp_bud(20..23)|cf_depth(24..27)|meta_lock(28..31)
	out_prog_pk:    u32, // Representative organ 6 final M12 24-bit composed program | prog_commits_u8 (24..31)
	cons_viol_dig:  u32, // Bit 31 = ANY energy conservation OR provenance violation; bits 0..30 = exact state digest!
}
#assert(size_of(Met_Result_64) == 64)
#assert(offset_of(Met_Result_64, cons_viol_dig) == 60)

MET_ARCH_NAMES := [MET_NUM_ARCHS]string{
	"M0_STATIC_PRIORITY", "M1_ORIG_CHRONO", "M2_ALLOSTASIS_A6", "M3_ALLOSTASIS_A8",
	"M4_ARTICULUS_A9", "M5_ACQ_RATES", "M6_ACQ_ASYMMETRY", "M7_ACQ_CURVES",
	"M8_ACQ_MEM_POLICY", "M9_ACQ_EXP_BUDGET", "M10_JOINT_DEV_PHYS",
	"M11_METAPLASTICITY", "M12_COMPOSED_MECH",
}

MET_REGIME_NAMES := [MET_NUM_REGIMES]string{
	"R0_SCARCE", "R1_BALANCED", "R2_VOLATILE", "R3_ABUNDANT",
}

MET_HEPAR_NAMES := [MET_NUM_HEPAR]string{
	"HEP0_UNIFORM", "HEP1_CENTRAL_INFLOW", "HEP2_CENTRAL_RESERVE",
	"HEP3_LOCAL_REQ", "HEP4_LOCAL_LEASE",
}

MET_TX_NAMES := [MET_NUM_TX]string{
	"T0_VIRGIN", "T1_PHYS_SETTINGS", "T2_ADAPT_PARAMS", "T3_RESP_CURVES",
	"T4_MEM_POLICY", "T5_EXP_POLICY", "T6_COMPLETE_DEV", "T7_RANDOM_DEV", "T8_INCOMPAT_DEV",
}

MET_HAB_NAMES := [MET_NUM_HABITATS]string{
	"H0_STILLWATER", "H1_RAINFALL", "H2_HEARTBEAT", "H3_POLYPHONY", "H4_ECLIPSE",
	"H5_ARRHYTHMIA", "H6_COALITION", "H7_FAMINE_ORIG", "H8_FEVER", "H9_CHILDHOOD",
	"H10_SHIFTING_RATE", "H11_DELAYED_PHYS", "H12_ASYM_COST", "H13_DORMANT_REL", "H14_SHIFT_BOTTLENECK",
	"H15_DEV_FAMINE", "H16_ABUNDANCE", "H17_FALSE_SPRING", "H18_RETURNING_WINTER",
	"H19_METABOLIC_STORM", "H20_LONG_CHILDHOOD", "H21_SHORT_LIFE", "H22_COMPETING_FUTURES", "H23_STRANGER",
}
