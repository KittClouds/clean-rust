package chronogenesis

// ============================================================================
// CHRONOGENESIS-A001 · Shared std430 ABI, 12 Schedulers, 6 Materials, 10 Habitats
//
// Preflight Resolution:
//   - Canonical "HARPER" resolved to `HEPAR` (`Orraea-Odin/hepar/`, Tile #024):
//     structural necessity, economic residency (Pin/Shelf/Recycle), zero-div
//     `hepar_pow2_neg_q16` adaptive allocation. Zero invented substitute.
//   - Strictly inherits frozen `hephaestus/src`, `tilewires/src`, `tilewires-a002/src`,
//     and `heph-fano-mind-a001/src` (all 11 geometries, zero edits).
//   - Zero floats, zero `do`, zero `/` or `%` in `src/*.odin`.
//   - Zero habitat IDs, future schedules, or hidden clean targets passed to
//     adaptive physiology (enforced structurally by procedure signature!).
// ============================================================================

import hfm "../../heph-fano-mind-a001/src"

CG_NODES     :: hfm.HFM_NODES // 7 organs
CG_MAX_WIRES :: hfm.HFM_MAX_WIRES
CG_TICKS_STD :: u32(256)
CG_WG_SIZE   :: u32(128)

// 12 Scheduling Mechanisms (S4..S11 = complete 2^3 VITALIS x HEPAR x HOMEOSTASIS factorial)
Sched_Kind :: enum u32 {
	S0_CONTINUOUS        = 0,  // Continuous execution (always active while energy permits)
	S1_FIXED_PERIODIC    = 1,  // Fixed periodic scheduling (static period-4 phase, 25% duty)
	S2_PRIORITY_STATIC   = 2,  // Conventional static demand-priority scheduling
	S3_RANDOM_MATCHED    = 3,  // Random matched-budget (~25% duty) activation via rng_lrn
	S4_PHYS_FIXED        = 4,  // (V=0, H=0, M=0) Fixed local physiological regulation
	S5_VITALIS           = 5,  // (V=1, H=0, M=0) VITALIS adaptive utility/surprise/reserve
	S6_HEPAR             = 6,  // (V=0, H=1, M=0) HEPAR ("HARPER") residency & allocation
	S7_HOMEOSTASIS       = 7,  // (V=0, H=0, M=1) HOMEOSTASIS dual-axis deadband-slew corridor
	S8_VITALIS_HEPAR     = 8,  // (V=1, H=1, M=0) VITALIS + HEPAR bidirectional coupling
	S9_VITALIS_HOMEO     = 9,  // (V=1, H=0, M=1) VITALIS + HOMEOSTASIS bidirectional coupling
	S10_HEPAR_HOMEO      = 10, // (V=0, H=1, M=1) HEPAR + HOMEOSTASIS bidirectional coupling
	S11_FULL_PHYSIOLOGY  = 11, // (V=1, H=1, M=1) Fully coupled adaptive physiology
}

CG_NUM_SCHEDS :: 12

// 6 Local Memory Materials (T1, T2, T4 strictly equal-byte 4 B/organ!)
Material_Kind :: enum u32 {
	T0_ORDINARY_REG   = 0, // 1 B/organ, 0 dorm cost (raw u8)
	T1_REDUNDANT_TMR  = 1, // 4 B/organ, 1 dorm cost (3x TMR + 1 B parity; matched to T2/T4)
	T2_HOLOTSUGI_4B   = 2, // 4 B/organ, 1 dorm cost (exact holotsugi-qst 8x4 KIN 13-law u32)
	T3_HOLOTSUGI_8B   = 3, // 8 B/organ, 1 dorm cost (exact holotsugi 8x8 T-law u64)
	T4_REVERSIBLE_4B  = 4, // 4 B/organ, 1 dorm cost (Feistel reversible + check; matched to T1/T2)
	T5_DIST_PROTECTED = 5, // 16 B/organ, 2 dorm cost (8 B Holotsugi + 8 B neighbor parity mirror)
}

CG_NUM_MATERIALS :: 6

// 10 Developmental Habitats (NEVER passed into adaptive physiology!)
Cg_Habitat :: enum u32 {
	H0_STILLWATER = 0, // Stable predictable demand
	H1_RAINFALL   = 1, // Random asynchronous events
	H2_HEARTBEAT  = 2, // Periodic demand (randomized period & phase)
	H3_POLYPHONY  = 3, // Multiple overlapping timescales
	H4_ECLIPSE    = 4, // Long dormancy + memory corruption + rare important bursts
	H5_ARRHYTHMIA = 5, // Unannounced randomized temporal & rule structure shift
	H6_COALITION  = 6, // Tasks requiring temporary multi-organ synchronous cooperation
	H7_FAMINE     = 7, // Randomized resource scarcity and recovery
	H8_FEVER      = 8, // Excessive spurious triggers & communication storm overload
	H9_CHILDHOOD  = 9, // Divergent developmental histories -> common held-out test environment
}

CG_NUM_HABITATS :: 10

// Intervention / Discriminating-Experiment Flags (packed in Task.flags)
CG_FLAG_FREEZE_PLASTIC :: u32(1 << 0) // D8: freeze acquired physiology after warmup
CG_FLAG_RESET_MID      :: u32(1 << 1) // D8: wipe acquired physiology at midpoint
CG_FLAG_CHILD_ECLIPSE  :: u32(1 << 2) // D2/H9: raise first half in Eclipse (dormancy)
CG_FLAG_CHILD_FEVER    :: u32(1 << 3) // D2/H9: raise first half in Fever (storm)
CG_FLAG_EXTRA_CORRUPT  :: u32(1 << 4) // D3: heavy multi-bit dormancy corruption sweep
CG_FLAG_SWAP_STATE     :: u32(1 << 5) // D8: invert acquired thresholds/utility at midpoint

// Input task buffer (binding 0): exact 32 B std430 record per episode.
Cg_Task_32 :: struct {
	graph_idx:  u32,
	sched_kind: u32,
	mat_kind:   u32,
	habitat:    u32,
	seed_env:   u32, // Separated environment stream
	seed_lrn:   u32, // Separated learner/corruption/intervention base seed
	ticks:      u32, // 256 (screening) or 1024 / 4096 / 16384 (long developmental lifetimes!)
	flags:      u32, // Intervention flags + corruption severity bits(8..15)
}
#assert(size_of(Cg_Task_32) == 32)
#assert(offset_of(Cg_Task_32, flags) == 28)

// Output buffer (binding 2): exact 64 B std430 record per episode!
// Captures EVERY required physiological, economic, active-graph & developmental metric!
Cg_Result_64 :: struct {
	correct_ev:    u32, // Correct organism responses on active task events
	total_ev:      u32, // Total active task events presented
	missed_ev:     u32, // Active events where readout failed to emit any response
	latency_sum:   u32, // Sum of response latencies (ticks from event onset to first hit)
	energy_spent:  u32, // Exact actual executed computational + comm + maint energy
	comm_bytes:    u32, // Actual transmitted communication bytes (8 B/packet)
	active_ticks:  u32, // Total organ-active ticks (out of 7 * ticks -> duty cycle!)
	starve_ticks:  u32, // Organ-ticks with demand > 0 but energy < COST_ACT
	burst_count:   u32, // Number of active bursts (0->1 transitions across organs)
	ibi_sum:       u32, // Sum of interburst idle intervals (ticks)
	coal_ticks:    u32, // Ticks where a temporary coalition (>=3 active organs) formed on demand
	coal_hits:     u32, // Correct responses achieved during coalition ticks
	dorm_ret_ok:   u32, // Dormant memory reads matching ground truth after dormancy/corruption
	dorm_ret_tot:  u32, // Total post-dormancy awakenings evaluated
	early_late_pk: u32, // Packed: early_acc_u8 | late_acc_u8<<8 | early_duty_u8<<16 | late_duty_u8<<24
	cons_viol_dig: u32, // Top bit (31) = any conservation violation! Low 31 bits = exact state digest!
}
#assert(size_of(Cg_Result_64) == 64)
#assert(offset_of(Cg_Result_64, cons_viol_dig) == 60)

SCHED_NAMES := [CG_NUM_SCHEDS]string{
	"S0_CONTINUOUS", "S1_FIXED_PERIODIC", "S2_PRIORITY_STATIC", "S3_RANDOM_MATCHED",
	"S4_PHYS_FIXED", "S5_VITALIS", "S6_HEPAR", "S7_HOMEOSTASIS",
	"S8_VITALIS_HEPAR", "S9_VITALIS_HOMEO", "S10_HEPAR_HOMEO", "S11_FULL_PHYSIOLOGY",
}

MATERIAL_NAMES := [CG_NUM_MATERIALS]string{
	"T0_ORDINARY_REG", "T1_REDUNDANT_TMR", "T2_HOLOTSUGI_4B",
	"T3_HOLOTSUGI_8B", "T4_REVERSIBLE_4B", "T5_DIST_PROTECTED",
}

CG_HABITAT_NAMES := [CG_NUM_HABITATS]string{
	"H0_STILLWATER", "H1_RAINFALL", "H2_HEARTBEAT", "H3_POLYPHONY", "H4_ECLIPSE",
	"H5_ARRHYTHMIA", "H6_COALITION", "H7_FAMINE", "H8_FEVER", "H9_CHILDHOOD",
}

cg_material_bytes_per_organ :: proc "contextless" (m: Material_Kind) -> u32 {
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
