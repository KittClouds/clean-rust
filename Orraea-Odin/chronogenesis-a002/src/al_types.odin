package chronogenesis_a002

// ============================================================================
// CHRONOGENESIS-A002 · ALLOSTASIS: The Acquisition of Physiological Law
//
// Strictly inherits frozen `hephaestus/src`, `tilewires/src`, `tilewires-a002/src`,
// `heph-fano-mind-a001/src`, `hepar/src`, `holotsugi/src`, `holotsugi-qst/src`.
// Zero edits to `chronogenesis-a001` or any frozen donor tree.
// Zero floats, zero `do`, zero `/` or `%` in `src/*.odin` and GLSL shader!
// ============================================================================

import hfm "../../heph-fano-mind-a001/src"

AL_NODES     :: hfm.HFM_NODES // 7 organs
AL_MAX_WIRES :: hfm.HFM_MAX_WIRES
AL_TICKS_STD :: u32(256)
AL_WG_SIZE   :: u32(128)
AL_RX_Q_CAP  :: u32(3) // Natural finite per-node RX queue (queue overflow causes natural fever!)

// 11 Regulatory Architectures: A0..A9 + unweakened S2 Static Priority control!
Arch_Kind :: enum u32 {
	A0_FIXED_PHYS       = 0,  // Original fixed physiology (V=0, H=0, M=0)
	A1_ORIG_VH          = 1,  // Original a001 VITALIS + HEPAR (fixed thresholds/centralized)
	A2_ORIG_FULL        = 2,  // Original a001 Full Physiology (fixed target_ema -> a001 VxM baseline)
	A3_PLASTIC_HOMEO    = 3,  // Plastic HOMEOSTASIS operating point (acquires target_ema_i!)
	A4_PLASTIC_VITALIS  = 4,  // Plastic VITALIS expenditure thresholds (acquires e_hurdle_i & u_gain_i!)
	A5_PLASTIC_HEPAR    = 5,  // Plastic decentralized HEPAR allocation preferences (local exchange!)
	A6_JOINT_ALLOSTASIS = 6,  // Joint adaptive operating points (A3 + A4 + A5 together!)
	A7_ASYM_PLASTICITY  = 7,  // Asymmetric regulatory plasticity (fast retreat, cautious expansion)
	A8_FRESHNESS_UNCERT = 8,  // Evidence freshness decay & uncertainty-guided regulation
	A9_ARTICULUS_EXP    = 9,  // Acquired physiological experimentation (ARTICULUS single-expressed trial)
	A10_STATIC_PRIORITY = 10, // Unweakened strong static priority control (S2)
}

AL_NUM_ARCHS :: 11

// ARTICULUS II-III learning rule modes (packed in Task.sub_mode bits 0..3)
Articulus_Mode :: enum u32 {
	ART_NONE          = 0,
	ART_SYMMETRIC     = 1, // Symmetric +3 / -3 updates on expressed config
	ART_ASYMMETRIC    = 2, // Asymmetric fast-retreat / slow-advance (+2 / -4)
	ART_CONF_SYM      = 3, // Transformed confidence scaling with symmetric updates
	ART_MATCHED_PEN   = 4, // Matched-magnitude penalties (+4 / -4)
	ART_UNCERT_DRIVEN = 5, // Uncertainty-driven bounded experimentation
}

// HEPAR allocation modes (packed in Task.sub_mode bits 4..7)
Hepar_Mode :: enum u32 {
	HEPAR_UNIFORM     = 0, // Equal inflow, no transfers
	HEPAR_CENTRALIZED = 1, // Centralized conserved pool (explicitly designated global control!)
	HEPAR_LOCAL_REQ   = 2, // Decentralized neighbor-to-neighbor request/transfer (zero global state!)
	HEPAR_LOCAL_LEASE = 3, // Decentralized acquired-preference leases (zero global state!)
}

// 6 Local Memory Materials (storing TRUE ACQUIRED physiological state!)
Al_Material :: enum u32 {
	T0_ORDINARY_REG   = 0, // 8-bit payload / 1 B storage  / 1 decode op
	T1_REDUNDANT_TMR  = 1, // 8-bit payload / 4 B storage  / 6 decode ops (matched 4 B ctrl)
	T2_HOLOTSUGI_4B   = 2, // 8-bit payload / 4 B storage  / 256 decode ops (exact holotsugi-qst d=12)
	T3_HOLOTSUGI_8B   = 3, // 8-bit payload / 8 B storage  / 256 decode ops (exact holotsugi 8x8 d=24)
	T4_REVERSIBLE_4B  = 4, // 8-bit payload / 4 B storage  / 12 decode ops (Feistel check)
	T5_DIST_PROTECTED = 5, // 16-bit payload / 16 B storage / 260 decode ops (dual protected)
}

AL_NUM_MATERIALS :: 6

// 15 Developmental Habitats: 10 original (artificial hacks removed!) + 5 new allostatic habitats!
Al_Habitat :: enum u32 {
	H0_STILLWATER       = 0,  // Stable predictable demand
	H1_RAINFALL         = 1,  // Random asynchronous events
	H2_HEARTBEAT        = 2,  // Periodic demand (randomized period/phase)
	H3_POLYPHONY        = 3,  // Multiple overlapping timescales
	H4_ECLIPSE          = 4,  // Long dormancy + uniform bit corruption + rare bursts
	H5_ARRHYTHMIA       = 5,  // Unannounced randomized tempo shift
	H6_COALITION        = 6,  // NATURAL distributed 3-operand (node 0, 2, 3 -> node 6) cooperation!
	H7_FAMINE           = 7,  // Randomized resource scarcity & recovery
	H8_FEVER            = 8,  // NATURAL congestion / queue-overflow storm (ZERO arbitrary n_active rejection!)
	H9_CHILDHOOD        = 9,  // Divergent childhoods -> identical common test (+ controlled transplant!)
	H10_SHIFTING_RATE   = 10, // Changing optimal activity level (low -> high -> low!)
	H11_DELAYED_PHYS    = 11, // Long delayed physiological consequences (d_fb = 6..12 ticks!)
	H12_ASYM_COST       = 12, // Asymmetric per-organ activation costs (2..8 energy!)
	H13_DORMANT_REL     = 13, // Rare valuable dormant relationship testing acquired-habit retention!
	H14_SHIFT_BOTTLENECK = 14, // Shifting communication bottleneck & queue congestion!
}

AL_NUM_HABITATS :: 15

// Flags & sub_mode packing:
//   sub_mode bits 0..3:   Articulus_Mode (0..5)
//   sub_mode bits 4..7:   Hepar_Mode (0..3)
//   sub_mode bits 8..10:  Faculty override mask (bit8=V, bit9=H, bit10=M) when bit11=1!
//   sub_mode bit  11:     Enable explicit 8-way faculty mask override
//   sub_mode bits 16..23: Corruption flip count k (default 2)
//   sub_mode bits 24..31: Intervention flags:
//                         bit24=FREEZE_PLASTIC, bit25=RESET_MID, bit26=CHILD_SPARSE,
//                         bit27=CHILD_DENSE, bit28=TRANSPLANT_DENSE_TO_SPARSE, bit29=EXTRA_CORRUPT
AL_SUB_FAC_OVERRIDE  :: u32(1 << 11)
AL_FLAG_FREEZE       :: u32(1 << 24)
AL_FLAG_RESET_MID    :: u32(1 << 25)
AL_FLAG_CHILD_SPARSE :: u32(1 << 26)
AL_FLAG_CHILD_DENSE  :: u32(1 << 27)
AL_FLAG_TRANSPLANT   :: u32(1 << 28)
AL_FLAG_EXTRA_CORR   :: u32(1 << 29)

// Input task buffer (binding 0): exact 32 B std430 record.
Al_Task_32 :: struct {
	graph_idx: u32,
	arch_kind: u32,
	mat_kind:  u32,
	habitat:   u32,
	seed_env:  u32, // Separated environment stream (100% invariant to learner!)
	seed_lrn:  u32, // Separated learner/fb/cor/int base seed
	ticks:     u32, // 256 (screen), 1024, 4096, or 16384
	sub_mode:  u32, // Packed Articulus, Hepar, Faculty override, Corruption k, Intervention flags
}
#assert(size_of(Al_Task_32) == 32)
#assert(offset_of(Al_Task_32, sub_mode) == 28)

// Output buffer (binding 2): exact 64 B std430 record!
// Explicitly separates simulated `energy_spent` from measured `work_ops`!
Al_Result_64 :: struct {
	correct_ev:    u32, // Correct organism responses
	total_ev:      u32, // Total events presented
	missed_ev:     u32, // Missed events
	latency_sum:   u32, // Sum of response latencies on hits
	energy_spent:  u32, // Simulated physiological energy expenditure (conserved!)
	work_ops:      u32, // ACTUAL measured computational operations (ALU + decode + reg + alloc!)
	comm_bytes:    u32, // Actual transmitted communication bytes (8 B/packet)
	active_ticks:  u32, // Total organ-active ticks (duty cycle)
	starve_ticks:  u32, // Starved organ-ticks (demand > 0, E < cost_act)
	q_drops:       u32, // Natural RX queue-overflow packet drops (natural fever metric!)
	transfers_ok:  u32, // Conserved neighbor-to-neighbor energy transfers executed
	habit_ret_ok:  u32, // Exact acquired-habit restorations matching pre-dormancy habit!
	habit_ret_tot: u32, // Total post-dormancy awakenings tested
	target_end_pk: u32, // Packed final acquired mean target_ema(0..7) | theta(8..15) | early_acc_u8(16..23) | late_acc_u8(24..31)
	shift_pk:      u32, // Packed late_duty_u8(0..7) | coal_hits_u8(8..15) | art_pref_cnt(16..23) | post_dorm_hits(24..31)
	cons_viol_dig: u32, // Bit 31 = ANY energy conservation violation; bits 0..30 = exact state digest!
}
#assert(size_of(Al_Result_64) == 64)
#assert(offset_of(Al_Result_64, cons_viol_dig) == 60)

ARCH_NAMES := [AL_NUM_ARCHS]string{
	"A0_FIXED_PHYS", "A1_ORIG_VH", "A2_ORIG_FULL", "A3_PLASTIC_HOMEO",
	"A4_PLASTIC_VITALIS", "A5_PLASTIC_HEPAR", "A6_JOINT_ALLOSTASIS",
	"A7_ASYM_PLASTICITY", "A8_FRESHNESS_UNCERT", "A9_ARTICULUS_EXP",
	"A10_STATIC_PRIORITY",
}

AL_MAT_NAMES := [AL_NUM_MATERIALS]string{
	"T0_ORDINARY_REG", "T1_REDUNDANT_TMR", "T2_HOLOTSUGI_4B",
	"T3_HOLOTSUGI_8B", "T4_REVERSIBLE_4B", "T5_DIST_PROTECTED",
}

AL_HAB_NAMES := [AL_NUM_HABITATS]string{
	"H0_STILLWATER", "H1_RAINFALL", "H2_HEARTBEAT", "H3_POLYPHONY", "H4_ECLIPSE",
	"H5_ARRHYTHMIA", "H6_COALITION", "H7_FAMINE", "H8_FEVER", "H9_CHILDHOOD",
	"H10_SHIFTING_RATE", "H11_DELAYED_PHYS", "H12_ASYM_COST", "H13_DORMANT_REL", "H14_SHIFT_BOTTLENECK",
}

ART_NAMES := [6]string{
	"ART_NONE", "ART_SYMMETRIC", "ART_ASYMMETRIC", "ART_CONF_SYM", "ART_MATCHED_PEN", "ART_UNCERT_DRIVEN",
}

HEPAR_MODE_NAMES := [4]string{
	"HEPAR_UNIFORM", "HEPAR_CENTRALIZED", "HEPAR_LOCAL_REQ", "HEPAR_LOCAL_LEASE",
}

al_mat_storage_bytes :: proc "contextless" (m: Al_Material) -> u32 {
	switch m {
	case .T0_ORDINARY_REG:   return 1
	case .T1_REDUNDANT_TMR:  return 4
	case .T2_HOLOTSUGI_4B:   return 4
	case .T3_HOLOTSUGI_8B:   return 8
	case .T4_REVERSIBLE_4B:  return 4
	case .T5_DIST_PROTECTED: return 16
	}
	return 1
}

al_mat_payload_bits :: proc "contextless" (m: Al_Material) -> u32 {
	return 16 if m == .T5_DIST_PROTECTED else 8
}
