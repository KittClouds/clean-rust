package physis_a002

// ============================================================================
// PHYSIS-A002 · Developmental Gel Medium (Standalone Core Types & ABI)
//   "The gel knows neither truth nor error."
//   Standalone under Orraea-Odin/physis-a002/ — preserves 071-physis untouched.
//   Pure integer, zero floats, zero `do`, zero `/` or `%` inside src/*.odin.
// ============================================================================

PH2_MAGIC   :: u32(0x5048_0002) // "PH" v2
PH2_WG_SIZE :: u32(64)
PH2_NUM_ARM :: u32(8)
PH2_NUM_E   :: u32(2)
PH2_NUM_H   :: u32(8)

PH2_TICKS_SHORT :: u32(128)
PH2_TICKS_LONG  :: u32(1024)

// 64-byte cache-line-aligned physics receipt (matches PHYSIS a001 alignment discipline)
Ph2_Receipt_64 :: struct #align(64) {
	metric_a:    u64, // 0..8
	metric_b:    u64, // 8..16
	metric_c:    u64, // 16..24
	metric_d:    u64, // 24..32
	state_epoch: u64, // 32..40
	origin_root: u64, // 40..48
	ops_u32:     u32, // 48..52
	test_id:     u32, // 52..56
	status:      u32, // 56..60
	magic:       u32, // 60..64
}
#assert(size_of(Ph2_Receipt_64) == 64 && align_of(Ph2_Receipt_64) == 64)

// Crucible 2 GPU/CPU Task ABI (32 bytes)
Ph2_Task_32 :: struct {
	arm_id:   u32, // 0..7
	noise_id: u32, // 0..1
	habitat:  u32, // 0..7
	seed:     u32,
	ticks:    u32, // 128 or 1024
	_pad0:    u32,
	_pad1:    u32,
	_pad2:    u32,
}
#assert(size_of(Ph2_Task_32) == 32)

// Crucible 2 GPU/CPU Result ABI (32 bytes)
Ph2_Result_32 :: struct {
	correct_all:  u32,
	correct_post: u32,
	gel_blocks:   u32, // morph/dock attempts blocked by low gel permeability!
	docks_made:   u32,
	morphs_made:  u32,
	mean_perm_q8: u32, // time-averaged mean seam permeability (0..256)
	work_ops:     u32,
	state_digest: u32,
}
#assert(size_of(Ph2_Result_32) == 32)

@(rodata)
PH2_ARM_NAMES := [8]string{
	"C0_A2_BRK0_BASE",
	"C1_A2_NO_WALSH",
	"C2_GEL_THIN_ONLY",
	"C3_GEL_OOBLECK_ONLY",
	"C4_GEL_THIN_PLUS_WV",
	"C5_GEL_OOBLECK_PLUS_WV",
	"C6_B4_FULL_BASE",
	"C7_B4_OOBLECK_PLUS_WV",
}
