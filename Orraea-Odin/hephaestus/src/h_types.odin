package hephaestus

// ============================================================================
// HEPHAESTUS-a001 · Shared Integer-Native Compute Types & std430 ABI Contracts
// Zero floats in computational kernels & ABI structs (timing fields in host reporting only).
// Zero `do` keyword. Strictly matches GLSL 460 std430 byte-for-byte!
// ============================================================================

Backend_Mode :: enum u8 {
	CPU_ONLY      = 0,
	GPU_ONLY      = 1,
	AUTO_MEASURED = 2,
	PARITY_AUDIT  = 3,
}

Kernel_Id :: enum u8 {
	ARITH_U64_TEST      = 0,
	ARITH_LIMB_TEST     = 1,
	SYNAPSE_BP_MAC      = 2,
	HOLO_FWHT_SIM       = 3,
	PALINDROMIA_REV     = 4,
	NTT_BUTTERFLY       = 5,
	BOOL_ANF_DERIV      = 6,
	ATTENTION_INT_SCORE = 7,
	LST_PHASE_STEP      = 8,
	LEGION_POP_STEP     = 9,
	FUSED_REACTION      = 10,
}

Heph_Error :: enum u8 {
	None             = 0,
	Vulkan_Load      = 1,
	Vulkan_Instance  = 2,
	Vulkan_Device    = 3,
	Vulkan_Feature   = 4,
	Vulkan_Alloc     = 5,
	Vulkan_Shader    = 6,
	Vulkan_Pipeline  = 7,
	Vulkan_Submit    = 8,
	Budget_Exceeded  = 9,
	Invalid_Input    = 10,
	Device_Lost      = 11,
}

// H01 Device Capability Atlas
Gpu_Caps_Atlas :: struct {
	device_name:          [256]u8,
	device_name_len:      int,
	vendor_id:            u32,
	device_id:            u32,
	api_version:          u32,
	driver_version:       u32,
	is_discrete:          bool,
	compute_qf:           u32,
	transfer_qf:          u32,
	has_async_transfer:   bool,
	subgroup_size:        u32,
	min_subgroup_size:    u32,
	max_subgroup_size:    u32,
	subgroup_ops_mask:    u32,
	max_storage_range:    u64,
	max_push_const:       u32,
	max_wg_invocations:   u32,
	max_wg_size_x:        u32,
	max_shared_mem_bytes: u32,
	timestamp_period_ns:  f32,
	timestamps_supported: bool,
	device_local_bytes:   u64,
	host_visible_bytes:   u64,
	heap_budget_bytes:    u64,
	has_memory_budget:    bool,
	has_int8:             bool,
	has_int16:            bool,
	has_int64:            bool,
	has_storage_8bit:     bool,
	has_storage_16bit:    bool,
	has_bda:              bool,
	has_sync2:            bool,
	has_dp4a:             bool,
	has_scalar_layout:    bool,
	has_shared_int64_atom:bool,
	validation_enabled:   bool,
}

// H04 Explicit std430-verified ABI structs (verified identically in GLSL & Odin!)

// 32 B persistent instance for H06 LEGION (1,048,576 instances = 32 MiB VRAM!)
Legion_Inst_32 :: struct {
	bel:        u32,
	truth:      u32,
	seed:       u32,
	streak_lo:  u32, // packed 4-bit streaks for addrs 0..7 (low 32)
	visc_phase: u32, // bits 0..7 visc, 8..15 phase, 16..31 next_shift
	err_cnt:    u32,
	fa_cnt:     u32,
	tick:       u32,
}
#assert(size_of(Legion_Inst_32) == 32)
#assert(offset_of(Legion_Inst_32, bel) == 0)
#assert(offset_of(Legion_Inst_32, truth) == 4)
#assert(offset_of(Legion_Inst_32, seed) == 8)
#assert(offset_of(Legion_Inst_32, streak_lo) == 12)
#assert(offset_of(Legion_Inst_32, visc_phase) == 16)
#assert(offset_of(Legion_Inst_32, err_cnt) == 20)
#assert(offset_of(Legion_Inst_32, fa_cnt) == 24)
#assert(offset_of(Legion_Inst_32, tick) == 28)

// 16 B std430 test record for H03 METALLUM wide integer parity
Arith_Out_16 :: struct {
	lo:    u32,
	hi:    u32,
	aux0:  u32,
	aux1:  u32,
}
#assert(size_of(Arith_Out_16) == 16)
#assert(offset_of(Arith_Out_16, aux1) == 12)

// 16 B std430 cell state for H05 C PALINDROMIA FEISTEL2X2 (4 planes of 32-bit cell rows)
Pal_State_16 :: struct {
	p0: u32,
	p1: u32,
	p2: u32,
	p3: u32,
}
#assert(size_of(Pal_State_16) == 16)

// 16 B std430 state for H05 G LST batched phase transition
Lst_Fast_16 :: struct {
	lut_lo:    u32,
	known_lo:  u32,
	conf_pack: u32, // packed counters / monitor
	meta:      u32, // phase | flags | out_bit
}
#assert(size_of(Lst_Fast_16) == 16)

// H11 PANTHEON BRIDGE — Laboratory-facing typed contract
Dispatch_Request :: struct {
	kernel:             Kernel_Id,
	population_size:    u32,
	horizon_ticks:      u32,
	seed_base:          u64,
	backend_mode:       Backend_Mode,
	mem_budget_bytes:   u64,
	checkpoint_cadence: u32,
}

Dispatch_Receipt :: struct {
	kernel:             Kernel_Id,
	requested_episodes: u64,
	completed_episodes: u64,
	actual_ticks:       u64,
	mismatches:         u64,
	backend_used:       Backend_Mode,
	fallback_reason:    string,
	reason_code:        string,
	err:                Heph_Error,
	device_ms:          f64,
	e2e_ms:             f64,
}
