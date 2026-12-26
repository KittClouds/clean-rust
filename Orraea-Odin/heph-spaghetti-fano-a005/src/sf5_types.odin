package heph_spaghetti_fano_a005

SF5_WG_SIZE       :: u32(128)
SF5_EPISODES_CELL :: u32(4096)
SF5_TICKS         :: u32(128)

SF5_NUM_R :: 6 // R0..R5 heterogeneous n-tile rosters
SF5_NUM_S :: 4 // S0_FLAT_V4, S1_NEST_LIQ_THERM, S2_STACK_ECHO_SYMP, S3_FULL_MATRYOSHKA
SF5_NUM_E :: 2 // E0_CLEAN, E1_NOISY_20PCT
SF5_NUM_H :: 8 // H0..H7
SF5_NUM_CELLS :: SF5_NUM_R * SF5_NUM_S * SF5_NUM_E * SF5_NUM_H // 384

Sf5_Task_32 :: struct #align(4) {
	roster_id: u32,
	stack_id:  u32,
	noise_id:  u32,
	habitat:   u32,
	seed:      u32,
	ticks:     u32,
	pad0:      u32,
	pad1:      u32,
}
#assert(size_of(Sf5_Task_32) == 32)

Sf5_Result_32 :: struct #align(4) {
	correct_all:  u32,
	correct_post: u32,
	switches:     u32,
	wv_vetoes:    u32,
	work_ops:     u32,
	msg_hops:     u32,
	lease_hits:   u32,
	state_digest: u32,
}
#assert(size_of(Sf5_Result_32) == 32)

SF5_ROSTER_NAMES := [SF5_NUM_R]string{
	"R0_A004_CHAMP",
	"R1_DUAL_GW_TWIN",
	"R2_SYMP_SWAP",
	"R3_DOUBLE_SYMP",
	"R4_TRIPLE_GW_FURN",
	"R5_DUAL_PAL_SYNTH",
}

SF5_STACK_NAMES := [SF5_NUM_S]string{
	"S0_FLAT_V4",
	"S1_NEST_LIQ_THERM",
	"S2_STACK_ECHO_SYMP",
	"S3_FULL_MATRYOSHKA",
}
