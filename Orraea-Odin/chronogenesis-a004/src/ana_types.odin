package chronogenesis_a004

// ============================================================================
// CHRONOGENESIS-A004 · ANAMORPHOSIS: Selective Developmental Inheritance
//
// Pure integer only: ZERO floats, ZERO `do`, ZERO `/` or `%` in `src/*.odin`
// and GLSL shader! Strictly inherits frozen donors read-only.
// ============================================================================

ANA_NUM_OBJS    :: 4   // 4 unlabeled memory objects with emergent economics
ANA_NUM_ACTIONS :: 5   // 0=P0_UNPROT, 1=P2_COMPACT, 2=P3_MULTIPAL, 3=P4_HOLOTSUGI, 4=P6_CHANGE_AWARE
ANA_NUM_CTXS    :: 8   // Local admissible context key (energy_low | fault_burst | legit_change)
ANA_TICKS_STD   :: u32(512)
ANA_WG_SIZE     :: u32(128)

// 16 Experimental Architectures (A0..A15)
Ana_Arch :: enum u32 {
	A0_UNPROTECTED       = 0,  // Unprotected memory & reacquisition (P0/P8)
	A1_FIXED_CHEAP       = 1,  // Fixed cheap compact redundancy (P2)
	A2_FIXED_STRONG      = 2,  // Fixed strong protection (P4 Holotsugi)
	A3_FIXED_MULTI_PAL   = 3,  // Fixed Multi-PAL reversible 3-bank (P3)
	A4_FIXED_TSUGI       = 4,  // Fixed Tsugi-inspired change-aware (P6)
	A5_RANDOM_ALLOC      = 5,  // Randomized protection allocation
	A6_METABOLIA_MEM     = 6,  // Inherited A003 M8 scarcity shed/upgrade heuristic
	A7_ACQ_OBJ_VALUE     = 7,  // Acquired per-object preservation value Q_{i,a}
	A8_ACQ_RECONSTRUCT   = 8,  // Acquired reconstructibility estimator (R_hat vs P_hat)
	A9_ACQ_CONTEXTUAL    = 9,  // Acquired context-sensitive V(m_i | s_t, H_t)
	A10_ACQ_EXP_POLICY   = 10, // Acquired preservation experimentation budget
	A11_JOINT_DEV_INH    = 11, // Joint developmental inheritance (theta + phi + pi)
	A12_METAPLASTIC_INH  = 12, // Regulated metaplastic inheritance (psi gates pi & phi)
	A13_COMPOSABLE_MEM   = 13, // Genuine 3-stage composable memory policy mechanism (256^3)
	A14_METACURIOSITY    = 14, // Bounded metacuriosity over preservation policy
	A15_HINDSIGHT_ORACLE = 15, // PRIVILEGED diagnostic upper reference ONLY (inadmissible!)
}

ANA_NUM_ARCHS :: 16

// 20 Habitats (H0..H19) — scientific labels for experimenter only, NEVER leaked to organism!
Ana_Habitat :: enum u32 {
	H0_STABLE_GARDEN      = 0,
	H1_SAND               = 1,
	H2_CRYSTAL            = 2,
	H3_PALIMPSEST         = 3,
	H4_FALSE_SPRING       = 4,
	H5_RETURNING_WINTER   = 5,
	H6_STRANGER           = 6,
	H7_AMNESIA            = 7,
	H8_SLOW_EROSION       = 8,
	H9_TWIN_STRIKE        = 9,
	H10_FALSE_MAJORITY    = 10,
	H11_INTERRUPTED_BIRTH = 11,
	H12_RARE_REVELATION   = 12,
	H13_EMPTY_ARCHIVE     = 13,
	H14_METABOLIC_FAMINE  = 14,
	H15_ABUNDANCE         = 15,
	H16_INHERITED_ERROR   = 16,
	H17_CHANGING_RENT     = 17,
	H18_LONG_CHILDHOOD    = 18,
	H19_UNKNOWN_TOMORROW  = 19,
}

ANA_NUM_HABS :: 20

// 4 Resource Regimes (R0..R3)
Ana_Regime :: enum u32 {
	R0_SCARCE   = 0,
	R1_BALANCED = 1,
	R2_VOLATILE = 2,
	R3_ABUNDANT = 3,
}

ANA_NUM_REGIMES :: 4

// 14 Transplant Interventions (T0..T13)
Ana_Tx :: enum u32 {
	T0_NONE                = 0,
	T1_ORDINARY_KNOWLEDGE  = 1,
	T2_MEM_VALUE_EST       = 2,
	T3_RECON_EST           = 3,
	T4_PRES_POLICY         = 4,
	T5_RESTORE_POLICY      = 5,
	T6_DEV_ADAPT_MECH      = 6,
	T7_METACURIOSITY_STATE = 7,
	T8_COMPLETE_DEV_INH    = 8,
	T9_RANDOM_DEV          = 9,
	T10_INCOMPAT_DEV       = 10,
	T11_FROZEN_POLICY      = 11,
	T12_DECISION_REPLAY    = 12,
	T13_BYTE_MATCHED_ORD   = 13,
}

ANA_NUM_TX :: 14

// sub_mode bit layout:
//   bits 0..3:   Transplant intervention T0..T13
//   bit  4:      Fixed-exploration control (for G10 vs A14_METACURIOSITY)
//   bit  5:      Freeze composed M13 program (for G9 vs A13_COMPOSABLE_MEM)
//   bit  6:      Freeze preservation policy pi (T11)
//   bit  7:      Ablate Obj 3 transfer mask (diagnostic)
//   bits 8..11:  Explicit fixed exploration rate override (when bit 4 = 1)
//   bits 16..23: Donor ecology / topology hint for metadata ONLY (never read by learner!)
ANA_FLAG_FIX_EXP    :: u32(1 << 4)
ANA_FLAG_FROZEN_PRG :: u32(1 << 5)
ANA_FLAG_FREEZE_PI  :: u32(1 << 6)

// Input task buffer (binding 0): exact 64 B std430 record!
Ana_Task_64 :: struct {
	graph_idx:  u32, // 0..4 representative geometries (modulates communication/regeneration cost)
	arch_kind:  u32, // 0..15 (A0..A15)
	res_regime: u32, // 0..3
	habitat:    u32, // 0..19 (H0..H19) — NEVER read by learner!
	seed_env:   u32, // Separated environmental stream (100% invariant to learner!)
	seed_lrn:   u32, // Separated learner/exploration stream
	ticks:      u32, // Episode length (NEVER read by organism policy!)
	sub_mode:   u32, // Transplant / ablation / control flags
	// Empirical donor state words (0 = unset; populated from actual donor GPU runs!)
	tx_theta:   u32, // Ordinary operational values (Obj 0..3 bytes)
	tx_q_val:   u32, // Packed memory value estimates (4 objs summary Q)
	tx_recon:   u32, // Packed R_hat(0..15) | P_hat(16..31) per-object bands
	tx_policy:  u32, // Packed preferred action per object + restore preference + ctx offsets
	tx_meta:    u32, // Packed meta_lock | exp_bud | reconsider_interval | curiosity_gain
	tx_prog:    u32, // Packed A13 24-bit composed memory policy program | valid bit 31
	rsv0:       u32,
	rsv1:       u32,
}
#assert(size_of(Ana_Task_64) == 64)
#assert(offset_of(Ana_Task_64, tx_prog) == 52)

// Output buffer (binding 2): exact 64 B std430 record!
// Strictly separates C_M = C_S + C_R + C_V + C_H + C_Q (zero double counting!)
Ana_Result_64 :: struct {
	correct_q:     u32, // Correct object queries served
	total_q:       u32, // Total object queries presented
	absence_loss:  u32, // Functional loss during absence / stale reads
	regret_sum:    u32, // Cumulative regret vs admissible step optimum
	sub_sr:        u32, // Scaled: C_S (0..15) | C_R (16..31)
	sub_vh:        u32, // Scaled: C_V (0..15) | C_H (16..31)
	sub_q_ax:      u32, // Scaled: C_Q (0..15) | (C_A + C_X + C_W) (16..31)
	work_ops:      u32, // ACTUAL measured integer compute operations
	byte_ret_pk:   u32, // byte_exact_ok (0..15) | byte_exact_tot (16..31)
	obj_prot_pk:   u32, // Protection rate % (0..100) for Obj0(0..7)|Obj1(8..15)|Obj2(16..23)|Obj3(24..31)
	legit_false_pk: u32, // legit_kept_ok (0..11) | legit_tot (12..23) | false_resurrect (24..31)
	rare_obj2_pk:  u32, // obj2_hit (0..11) | obj2_tot (12..23) | obj3_hit_u8 (24..31)
	out_recon_pk:  u32, // Empirical final R_hat bands (0..15) | P_hat bands (16..31)
	out_policy_pk: u32, // Empirical final pref_act Obj0..3 (0..15) | exp_bud (16..19) | meta_lock (20..23) | osc_u8 (24..31)
	out_prog_pk:   u32, // Final A13 24-bit composed program | prog_commits_u8 (24..31)
	cons_viol_dig: u32, // Bit 31 = ANY energy conservation or isolation violation; bits 0..30 = digest
}
#assert(size_of(Ana_Result_64) == 64)
#assert(offset_of(Ana_Result_64, cons_viol_dig) == 60)

ANA_ARCH_NAMES := [ANA_NUM_ARCHS]string{
	"A0_UNPROTECTED", "A1_FIXED_CHEAP", "A2_FIXED_STRONG", "A3_FIXED_MULTI_PAL",
	"A4_FIXED_TSUGI", "A5_RANDOM_ALLOC", "A6_METABOLIA_MEM", "A7_ACQ_OBJ_VALUE",
	"A8_ACQ_RECONSTRUCT", "A9_ACQ_CONTEXTUAL", "A10_ACQ_EXP_POLICY", "A11_JOINT_DEV_INH",
	"A12_METAPLASTIC_INH", "A13_COMPOSABLE_MEM", "A14_METACURIOSITY", "A15_HINDSIGHT_ORACLE",
}

ANA_HAB_NAMES := [ANA_NUM_HABS]string{
	"H0_STABLE_GARDEN", "H1_SAND", "H2_CRYSTAL", "H3_PALIMPSEST", "H4_FALSE_SPRING",
	"H5_RETURNING_WINTER", "H6_STRANGER", "H7_AMNESIA", "H8_SLOW_EROSION", "H9_TWIN_STRIKE",
	"H10_FALSE_MAJORITY", "H11_INTERRUPTED_BIRTH", "H12_RARE_REVELATION", "H13_EMPTY_ARCHIVE",
	"H14_METABOLIC_FAMINE", "H15_ABUNDANCE", "H16_INHERITED_ERROR", "H17_CHANGING_RENT",
	"H18_LONG_CHILDHOOD", "H19_UNKNOWN_TOMORROW",
}

ANA_REGIME_NAMES := [ANA_NUM_REGIMES]string{
	"R0_SCARCE", "R1_BALANCED", "R2_VOLATILE", "R3_ABUNDANT",
}

ANA_TX_NAMES := [ANA_NUM_TX]string{
	"T0_NONE", "T1_ORDINARY_KNOWLEDGE", "T2_MEM_VALUE_EST", "T3_RECON_EST",
	"T4_PRES_POLICY", "T5_RESTORE_POLICY", "T6_DEV_ADAPT_MECH", "T7_METACURIOSITY_STATE",
	"T8_COMPLETE_DEV_INH", "T9_RANDOM_DEV", "T10_INCOMPAT_DEV", "T11_FROZEN_POLICY",
	"T12_DECISION_REPLAY", "T13_BYTE_MATCHED_ORD",
}

ANA_GEOM_NAMES := [5]string{
	"G_CHAIN_7", "G_RING_BIDIR_7", "G_SERPENT_7", "FANO_CYCLIC_21", "G_BUS_K7",
}
