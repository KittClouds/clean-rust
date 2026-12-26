package pal_mem_stack_a001

PMS_WG_SIZE       :: u32(128)
PMS_EPISODES_CELL :: u32(4096)

PMS_NUM_S :: 4 // S0_LIQUITSUGI_A002, S1_QUANTSUGI_A002, S2_HOLO_TRIPLE, S3_PLAIN_MEM
PMS_NUM_P :: 4 // P0_NO_PAL, P1_PAL_T1_GUARD, P2_PAL_T2_REWIND, P3_MULTI_PAL_96B
PMS_NUM_A :: 4 // A0_CLEAN_DRIFT, A1_SCATTER_2BIT, A2_BURST_8BIT, A3_SILENT_BYPASS_12B
PMS_NUM_CELLS :: PMS_NUM_S * PMS_NUM_P * PMS_NUM_A // 64

Pms_Task_32 :: struct #align(4) {
	sub_id:    u32,
	pal_id:    u32,
	attack_id: u32,
	seed:      u32,
	pad0:      u32,
	pad1:      u32,
	pad2:      u32,
	pad3:      u32,
}
#assert(size_of(Pms_Task_32) == 32)

Pms_Result_32 :: struct #align(4) {
	exact_ok:     u32,
	caught:       u32,
	silent_wrong: u32,
	false_melt:   u32,
	work_ops:     u32,
	bytes_oh:     u32,
	pad0:         u32,
	state_digest: u32,
}
#assert(size_of(Pms_Result_32) == 32)
