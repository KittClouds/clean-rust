package orthogonia_a001

// Shared 32-byte Vulkan / CPU ABI for Branch O3 (Matched-Hop Transport Isolation)
// and Branch O4-B (Self-Rotating OPHIDIAN Creature).
// Pure integer, zero floats, zero `do`, zero `/` or `%`.

O3_NUM_T         :: u32(8)
O3_NUM_E         :: u32(2)
O3_NUM_H         :: u32(8)
O3_NUM_CELLS     :: int(O3_NUM_T * O3_NUM_E * O3_NUM_H) // 128 cells
O3_EPISODES_CELL :: u32(4096)                           // 524,288 episodes/pass (67.1M ticks!)
O3_TICKS         :: u32(128)
O3_WG_SIZE       :: u32(64)

O3_Task_32 :: struct {
	cfg_id:   u32,
	noise_id: u32,
	habitat:  u32,
	seed:     u32,
	ticks:    u32,
	_pad0:    u32,
	_pad1:    u32,
	_pad2:    u32,
}
#assert(size_of(O3_Task_32) == 32)

O3_Result_32 :: struct {
	correct_all:  u32,
	correct_post: u32,
	switches:     u32,
	rotations:    u32, // self-rotations triggered by T7_SELF_ROTATING_OPHIDIAN!
	work_ops:     u32,
	msg_hops:     u32,
	perp_syncs:   u32,
	state_digest: u32,
}
#assert(size_of(O3_Result_32) == 32)

@(rodata)
O3_CFG_NAMES := [8]string{
	"T0_RING_ONLY_1792",
	"T1_CHORD_DEG_MATCHED_1792",
	"T2_RANDOM_DEG_MATCHED_1792",
	"T3_MERGED_OUROBOROS_1920",
	"T4_PERP_TUB_LAW_X_AXON_META_1920",
	"T5_SWAPPED_AXON_LAW_X_TUB_META_1920",
	"T6_PERP_BINOCULAR_K10XK11_1792",
	"T7_SELF_ROTATING_OPHIDIAN_1920",
}
