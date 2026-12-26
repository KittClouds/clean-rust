package heph_spaghetti_fano_a006

SF6_WG_SIZE       :: u32(128)
SF6_EPISODES_CELL :: u32(4096)
SF6_TICKS         :: u32(128)

SF6_NUM_C :: 4 // C0_R2_S1, C1_R1_S2, C2_EXTRAP_SYMP_S12, C3_EXTRAP_TWIN_S12C
SF6_NUM_G :: 4 // G0_OUROBOROS_Y, G1_SEM_CHORD_RING, G2_STAR_TWIN_HUB, G3_FANO_BI28
SF6_NUM_P :: 2 // P0_STD_WIRES, P1_COUPLED_PAIRS
SF6_NUM_E :: 2 // E0_CLEAN, E1_NOISY_20PCT
SF6_NUM_H :: 8 // H0..H7
SF6_NUM_CELLS :: SF6_NUM_C * SF6_NUM_G * SF6_NUM_P * SF6_NUM_E * SF6_NUM_H // 512

Sf6_Task_32 :: struct #align(4) {
	cfg_id:   u32,
	geom_id:  u32,
	pair_id:  u32,
	noise_id: u32,
	habitat:  u32,
	seed:     u32,
	ticks:    u32,
	pad0:     u32,
}
#assert(size_of(Sf6_Task_32) == 32)

Sf6_Result_32 :: struct #align(4) {
	correct_all:  u32,
	correct_post: u32,
	switches:     u32,
	wv_vetoes:    u32,
	work_ops:     u32,
	msg_hops:     u32,
	pair_syncs:   u32,
	state_digest: u32,
}
#assert(size_of(Sf6_Result_32) == 32)
