package thinking_eye_a001

TE_WG_SIZE       :: u32(128)
TE_EPISODES_CELL :: u32(4096)
TE_TICKS         :: u32(128)

TE_NUM_W :: 3 // W0_SOVEREIGN, W1_LEAN_CW15, W2_CLEAN_SYNTH
TE_NUM_B :: 4 // B0_NONE, B1_SYMPHONIA, B2_JESTER_ECHO, B3_PRISMATIC
TE_NUM_M :: 4 // M0_BANK, M1_LIQUITSUGI, M2_HOLO_ASSOC, M3_PAL_REWIND
TE_NUM_E :: 2 // E0_CLEAN, E1_NOISY_20PCT
TE_NUM_H :: 8 // H0..H7
TE_NUM_CELLS :: TE_NUM_W * TE_NUM_B * TE_NUM_M * TE_NUM_E * TE_NUM_H // 768

Te_Task_32 :: struct #align(4) {
	wheel_id: u32,
	brain_id: u32,
	mem_id:   u32,
	noise_id: u32,
	habitat:  u32,
	seed:     u32,
	ticks:    u32,
	pad0:     u32,
}
#assert(size_of(Te_Task_32) == 32)

Te_Result_32 :: struct #align(4) {
	correct_all:  u32,
	correct_post: u32,
	switches:     u32,
	wv_vetoes:    u32,
	work_ops:     u32,
	brain_fires:  u32,
	mem_saves:    u32,
	state_digest: u32,
}
#assert(size_of(Te_Result_32) == 32)

Iris_Policy_Report :: struct {
	name:           string,
	exact_65:       u32,
	exact_absent:   u32,
	exact_64:       u32,
	col2_caught:    u32,
	col3_silent_fp: u32,
	mean_reads:     u32,
	mean_corners:   u32,
}
