package heph_spaghetti_fano_a004

SF4_WG_SIZE       :: u32(128)
SF4_EPISODES_CELL :: u32(4096)
SF4_TICKS         :: u32(128)

SF4_NUM_O :: 4 // O0_RAW_A001, O1_WV_HEAD_SNAKE, O2_MEM_HEAD_SNAKE, O3_TWIN_HEAD_Y
SF4_NUM_G :: 2 // G0_SEM_CHORD_RING, G1_OUROBOROS_Y
SF4_NUM_F :: 4 // F0_BASE, F1_COLD_LIQ, F2_RAW_WV_VETO, F3_ALL_V4
SF4_NUM_E :: 2 // E0_CLEAN, E1_NOISY_20PCT
SF4_NUM_H :: 8 // H0..H7
SF4_NUM_CELLS :: SF4_NUM_O * SF4_NUM_G * SF4_NUM_F * SF4_NUM_E * SF4_NUM_H // 512

Sf4_Task_32 :: struct #align(4) {
	order_id: u32,
	geom_id:  u32,
	fix_id:   u32,
	noise_id: u32,
	habitat:  u32,
	seed:     u32,
	ticks:    u32,
	pad0:     u32,
}
#assert(size_of(Sf4_Task_32) == 32)

Sf4_Result_32 :: struct #align(4) {
	correct_all:  u32,
	correct_post: u32,
	switches:     u32,
	wv_vetoes:    u32,
	work_ops:     u32,
	msg_hops:     u32,
	branch_saves: u32,
	state_digest: u32,
}
#assert(size_of(Sf4_Result_32) == 32)

SF4_ORDER_NAMES := [SF4_NUM_O]string{
	"O0_RAW_A001",
	"O1_WV_HEAD_SNAKE",
	"O2_MEM_HEAD_SNAKE",
	"O3_TWIN_HEAD_Y",
}

SF4_GEOM_NAMES := [SF4_NUM_G]string{
	"G0_SEM_CHORD_RING",
	"G1_OUROBOROS_Y",
}

SF4_FIX_NAMES := [SF4_NUM_F]string{
	"F0_BASE",
	"F1_COLD_LIQ",
	"F2_RAW_WV_VETO",
	"F3_ALL_V4",
}

SF4_NOISE_NAMES := [SF4_NUM_E]string{
	"E0_CLEAN",
	"E1_NOISY_20PCT",
}

SF4_HAB_NAMES := [SF4_NUM_H]string{
	"H0_BASE",
	"H1_PER",
	"H2_SWIT",
	"H3_CTX",
	"H4_OOD",
	"H5_NOIS",
	"H6_LAG",
	"H7_PAR",
}
