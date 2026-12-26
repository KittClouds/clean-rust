package heph_spaghetti_fano_a003

// ============================================================================
// HEPH-SPAGHETTI-FANO-A003 · Snake Order of Operations + 4 Surgical Fixes
//
// Tests 6 explicit Snake Orders (Head 0 -> Spine -> Tail 6, Gauss-Seidel
// same-tick downstream propagation + 1-tick recurrent feedback):
//   O0_RAW_A001        : [GW, CS, PW, SP, PR, WV, PAL]
//   O1_PAL_HEAD        : [PAL, CS, SP, PW, GW, PR, WV]
//   O2_WV_HEAD_MEM_TAIL: [WV, CS, SP, PW, PAL, PR, GW]  <-- Snake Hypothesis!
//   O3_MEM_HEAD_WV_TAIL: [GW, PR, PAL, PW, SP, CS, WV]  <-- Exact Reverse Control!
//   O4_LAG_FIRST_SNAKE : [CS, WV, SP, PAL, PW, GW, PR]
//   O5_TWIN_CHORD_OPT  : [WV, CS, PAL, SP, PW, GW, PR]
//
// Crossed with:
//   - 2 Geometries: G0_DUAL_CHORDAL_RING (12 wires) & G1_FEEDBACK_CHAIN (8 wires)
//   - 4 Surgical Fix Stacks: F0_BASE, F1_BRANCH_LIQ, F2_WV_BROADCAST, F3_ALL_SURGICAL
//   - 2 Noise (E0_CLEAN, E1_NOISY_20PCT) x 8 Habitats (H0..H7)
//   = 768 cells x 4,096 episodes = 3,145,728 episodes (402.7M ticks) on RTX 3080!
//
// Zero floats, zero `do`, zero `/` or `%` in `src/*.odin`.
// ============================================================================

SF3_WG_SIZE       :: u32(128)
SF3_TICKS         :: u32(128)
SF3_EPISODES_CELL :: u32(4096)

SF3_NUM_O :: 6 // Snake Orders O0..O5
SF3_NUM_G :: 2 // Geometries G0..G1
SF3_NUM_F :: 4 // Surgical Fix Stacks F0..F3
SF3_NUM_E :: 2 // Noise E0..E1
SF3_NUM_H :: 8 // Habitats H0..H7

SF3_NUM_CELLS :: SF3_NUM_O * SF3_NUM_G * SF3_NUM_F * SF3_NUM_E * SF3_NUM_H // 768

Sf3_Task_32 :: struct {
	order_id: u32, // 0..5
	geom_id:  u32, // 0..1
	fix_id:   u32, // 0..3
	noise_id: u32, // 0..1
	habitat:  u32, // 0..7
	seed:     u32,
	ticks:    u32,
	pad0:     u32,
}

Sf3_Result_32 :: struct {
	correct_all:  u32,
	correct_post: u32,
	switches:     u32,
	wv_vetoes:    u32,
	work_ops:     u32,
	msg_hops:     u32,
	branch_saves: u32,
	state_digest: u32,
}

#assert(size_of(Sf3_Task_32) == 32)
#assert(size_of(Sf3_Result_32) == 32)
