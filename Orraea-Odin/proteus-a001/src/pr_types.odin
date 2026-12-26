package proteus_a001

// ============================================================================
// PROTEUS-A001 · The 8-Slab Morphogenic Echo Arena (Shared ABI & Constants)
//   6-level Developmental Ladder (A0..A4 + A5_RANDOM matched-budget control)
//   Pure integer, zero floats, zero `do`, zero `/` or `%`.
// ============================================================================

PR_SLABS         :: u32(8)    // 8 unmarked blank stem-cell slabs!
PR_NUM_A         :: u32(6)    // A0_STATIC, A1_ADAPTIVE, A2_RELATIONAL, A3_MORPHOGENIC, A4_FULL_DEV, A5_RANDOM_DEV
PR_NUM_E         :: u32(2)    // E0 clean, E1 noisy-20%
PR_NUM_H         :: u32(8)    // H0..H7 habitats (including H5 white-noise quiescence gate!)
PR_NUM_CELLS     :: int(PR_NUM_A * PR_NUM_E * PR_NUM_H) // 96 cells
PR_EPISODES_CELL :: u32(4096) // 96 * 4,096 = 393,216 episodes/pass (50.3M ticks!)
PR_TICKS         :: u32(128)
PR_WG_SIZE       :: u32(64)

Pr_Task_32 :: struct {
	arena_id: u32, // 0..5
	noise_id: u32, // 0..1
	habitat:  u32, // 0..7
	seed:     u32,
	ticks:    u32,
	_pad0:    u32,
	_pad1:    u32,
	_pad2:    u32,
}
#assert(size_of(Pr_Task_32) == 32)

Pr_Result_32 :: struct {
	correct_all:   u32,
	correct_post:  u32,
	echo_frozen:   u32, // Echo Arenas promoted to live state
	docks_made:    u32, // Lawful Delta(B|A) > 0 + warper-lab commuting docks
	docks_vetoed:  u32, // Non-commuting warper-lab seam docks rejected!
	morphs_made:   u32, // Internal genome mutations promoted
	work_ops:      u32, // Complete billed op count (including ALL shadow Echo Arena evals!)
	state_digest:  u32,
}
#assert(size_of(Pr_Result_32) == 32)

@(rodata)
PR_ARENA_NAMES := [6]string{
	"A0_STATIC",
	"A1_ADAPTIVE",
	"A2_RELATIONAL_DOCKING",
	"A3_MORPHOGENIC_KNOBS",
	"A4_FULL_DEVELOPMENTAL",
	"A5_RANDOM_DEV_CONTROL",
}
