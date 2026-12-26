package heph_mahoraga_a003

// ============================================================================
// HEPH-MAHORAGA-A003 (Tile #106) · Four Theoretical Laws 2^4 GPU Crucible
//
// Crosses:
//   - 2^4 = 16 Law Combinations (bits 0..3):
//       bit 0 (L1): Two-Speed Lazy Walshveil vs Naive Serial C4
//       bit 1 (L2): Prequential Proposer Airlock vs Direct Commit
//       bit 2 (L3): Event-Triggered Variable-Lag Shadow Forking {0,1,2,4} vs Binary {0,4}
//       bit 3 (L4): Obstruction-Driven Quotient Refinement {ctx3, x>=8, t&1} vs Fixed ctx3
//   - 2 Cores: 0 = CW15+Morphogen, 1 = CW+Nemesis64+Morphogen
//   - 2 Noise: 0 = Clean, 1 = 20% Stuck-Zero
//   - 8 Habitats: H0..H5 (a002 suite) + H6_VARIABLE_LAG_SHIFT + H7_HIDDEN_PARITY_SPLIT
//   = 512 cells x 4,096 episodes = 2,097,152 episodes (268.4M ticks) on RTX 3080!
//
// Preserves all 6 a002 scientific repairs (0 shock leakage, genuine 64-prog 2-step
// Nemesis bytecode over 8 held-out targets, unified aligned window scoring,
// reversible fusion, 100% complete op billing).
// Zero floats, zero `do`, zero `/` or `%` in `src/*.odin`.
// ============================================================================

MH3_WG_SIZE       :: u32(128)
MH3_TICKS         :: u32(128)
MH3_EPISODES_CELL :: u32(4096)

MH3_NUM_LAWS  :: 16 // 2^4 law mask (L1, L2, L3, L4)
MH3_NUM_CORES :: 2  // 0=CW15+MORPH, 1=CW+NEM64+MORPH
MH3_NUM_NOISE :: 2  // 0=CLEAN, 1=NOISY_20PCT
MH3_NUM_HABS  :: 8  // H0..H7

MH3_NUM_CELLS :: MH3_NUM_LAWS * MH3_NUM_CORES * MH3_NUM_NOISE * MH3_NUM_HABS // 512

Mh3_Task_32 :: struct {
	law_mask: u32, // bit0=L1, bit1=L2, bit2=L3, bit3=L4
	core_id:  u32, // 0=CW15, 1=CW+NEM64
	noise_id: u32, // 0=clean, 1=20% stuck-zero
	habitat:  u32, // 0..7
	seed:     u32,
	ticks:    u32,
	pad0:     u32,
	pad1:     u32,
}

Mh3_Result_32 :: struct {
	correct_all:      u32,
	correct_post:     u32,
	switches:         u32,
	airlock_rejects:  u32, // L2 provisional proposals rejected before polluting bank
	work_ops:         u32, // 100% complete billed op count
	splits_fusions:   u32, // low 16 = splits, high 16 = fusions
	fork_events:      u32, // L3 event-triggered shadow lag forks
	state_digest:     u32,
}

#assert(size_of(Mh3_Task_32) == 32)
#assert(size_of(Mh3_Result_32) == 32)
