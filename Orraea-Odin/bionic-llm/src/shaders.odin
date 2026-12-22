package bionic_llm

import vk "vendor:vulkan"

// Embedded SPIR-V compute shaders (zero external shader files at runtime).
SPV_RMSNORM        :: #load("../shaders/rmsnorm.spv")
SPV_RMSNORM_Q8_1   :: #load("../shaders/rmsnorm_q8_1.spv")
SPV_ROPE_KV_APPEND :: #load("../shaders/rope_kv_append.spv")
SPV_SWIGLU         :: #load("../shaders/swiglu.spv")
SPV_ELEM_ADD       :: #load("../shaders/elem_add.spv")
SPV_EMBED_LOOKUP   :: #load("../shaders/embed_lookup.spv")
SPV_QUANTIZE_Q8_1  :: #load("../shaders/quantize_q8_1.spv")
SPV_MATVEC_F32     :: #load("../shaders/matvec_f32.spv")
SPV_MATVEC_F16     :: #load("../shaders/matvec_f16.spv")
SPV_MATVEC_Q8_0    :: #load("../shaders/matvec_q8_0.spv")
SPV_MATVEC_Q4_0    :: #load("../shaders/matvec_q4_0.spv")
SPV_MATVEC_Q4_K    :: #load("../shaders/matvec_q4_k.spv")
SPV_MATVEC_Q6_K    :: #load("../shaders/matvec_q6_k.spv")
SPV_FLASH_DECODE   :: #load("../shaders/flash_decode_gqa.spv")
SPV_ARGMAX         :: #load("../shaders/argmax.spv")

// Push constant structs matching shaders/*.comp byte-for-byte.
PC_RMSNorm :: struct {
	x_addr:   u64,
	w_addr:   u64,
	out_addr: u64,
	n:        u32,
	num_vecs: u32,
	eps:      f32,
	_pad:     u32,
}
#assert(size_of(PC_RMSNorm) == 40)

PC_RoPE_KV :: struct {
	q_addr:       u64,
	k_addr:       u64,
	v_addr:       u64,
	k_cache_addr: u64,
	v_cache_addr: u64,
	n_heads:      u32,
	n_kv_heads:   u32,
	head_dim:     u32,
	rope_dim:     u32,
	pos:          u32,
	mode:         u32,
	freq_base:    f32,
	freq_scale:   f32,
}
#assert(size_of(PC_RoPE_KV) == 72)

PC_SwiGLU :: struct {
	gate_addr: u64,
	up_addr:   u64,
	out_addr:  u64,
	n:         u32,
	_pad:      u32,
}
#assert(size_of(PC_SwiGLU) == 32)

PC_Elem_Add :: struct {
	out_addr: u64,
	a_addr:   u64,
	n:        u32,
	_pad:     u32,
}
#assert(size_of(PC_Elem_Add) == 24)

PC_Embed :: struct {
	table_addr: u64,
	out_addr:   u64,
	token_addr: u64,
	token_id:   u32,
	dim:        u32,
	qtype:      u32,
	_pad:       u32,
}
#assert(size_of(PC_Embed) == 40)

PC_Quant_Q8_1 :: struct {
	x_addr:   u64,
	out_addr: u64,
	n:        u32,
	_pad:     u32,
}
#assert(size_of(PC_Quant_Q8_1) == 24)

PC_RMSNorm_Q8_1 :: struct {
	x_addr:       u64,
	w_addr:       u64,
	out_f32_addr: u64,
	out_q8_addr:  u64,
	n:            u32,
	eps:          f32,
}
#assert(size_of(PC_RMSNorm_Q8_1) == 40)

PC_MatVec :: struct {
	w_addr:   u64,
	x_addr:   u64,
	out_addr: u64,
	cols:     u32,
	rows:     u32,
	add_out:  u32,
	_pad:     u32,
}
#assert(size_of(PC_MatVec) == 40)

PC_Flash_Decode :: struct {
	q_addr:       u64,
	k_cache_addr: u64,
	v_cache_addr: u64,
	out_addr:     u64,
	n_heads:      u32,
	n_kv_heads:   u32,
	head_dim:     u32,
	seq_len:      u32,
	scale:        f32,
	_pad:         u32,
}
#assert(size_of(PC_Flash_Decode) == 56)

PC_Argmax :: struct {
	logits_addr:  u64,
	out_idx_addr: u64,
	n:            u32,
	_pad:         u32,
}
#assert(size_of(PC_Argmax) == 24)

Shader_Kind :: enum u8 {
	RMSNorm,
	RMSNorm_Q8_1,
	RoPE_KV,
	SwiGLU,
	Elem_Add,
	Embed,
	Quant_Q8_1,
	MatVec_F32,
	MatVec_F16,
	MatVec_Q8_0,
	MatVec_Q4_0,
	MatVec_Q4_K,
	MatVec_Q6_K,
	Flash_Decode,
	Argmax,
	Count,
}

Pipeline_Set :: struct {
	layout:    vk.PipelineLayout,
	pipelines: [Shader_Kind]vk.Pipeline,
}

pipelines_init :: proc(ctx: ^Vk_Context) -> (ps: Pipeline_Set, err: Llm_Error) {
	// Single shared push-constant-only layout (128 B guaranteed minimum across Vulkan 1.3).
	pc_range := vk.PushConstantRange{
		stageFlags = {.COMPUTE},
		offset     = 0,
		size       = 128,
	}
	pl_ci := vk.PipelineLayoutCreateInfo{
		sType                  = .PIPELINE_LAYOUT_CREATE_INFO,
		pushConstantRangeCount = 1,
		pPushConstantRanges    = &pc_range,
	}
	if vk.CreatePipelineLayout(ctx.device, &pl_ci, nil, &ps.layout) != .SUCCESS {
		return {}, .Vulkan_Pipeline
	}

	spvs := #partial [Shader_Kind][]u8{
		.RMSNorm      = SPV_RMSNORM,
		.RMSNorm_Q8_1 = SPV_RMSNORM_Q8_1,
		.RoPE_KV      = SPV_ROPE_KV_APPEND,
		.SwiGLU       = SPV_SWIGLU,
		.Elem_Add     = SPV_ELEM_ADD,
		.Embed        = SPV_EMBED_LOOKUP,
		.Quant_Q8_1   = SPV_QUANTIZE_Q8_1,
		.MatVec_F32   = SPV_MATVEC_F32,
		.MatVec_F16   = SPV_MATVEC_F16,
		.MatVec_Q8_0  = SPV_MATVEC_Q8_0,
		.MatVec_Q4_0  = SPV_MATVEC_Q4_0,
		.MatVec_Q4_K  = SPV_MATVEC_Q4_K,
		.MatVec_Q6_K  = SPV_MATVEC_Q6_K,
		.Flash_Decode = SPV_FLASH_DECODE,
		.Argmax       = SPV_ARGMAX,
	}

	for kind in Shader_Kind {
		if kind == .Count do continue
		code := spvs[kind]
		if len(code) == 0 || (len(code) % 4) != 0 {
			pipelines_destroy(ctx, &ps)
			return {}, .Vulkan_Pipeline
		}
		sm_ci := vk.ShaderModuleCreateInfo{
			sType    = .SHADER_MODULE_CREATE_INFO,
			codeSize = len(code),
			pCode    = cast([^]u32)raw_data(code),
		}
		sm: vk.ShaderModule
		if vk.CreateShaderModule(ctx.device, &sm_ci, nil, &sm) != .SUCCESS {
			pipelines_destroy(ctx, &ps)
			return {}, .Vulkan_Pipeline
		}
		cp_ci := vk.ComputePipelineCreateInfo{
			sType = .COMPUTE_PIPELINE_CREATE_INFO,
			stage = vk.PipelineShaderStageCreateInfo{
				sType  = .PIPELINE_SHADER_STAGE_CREATE_INFO,
				stage  = {.COMPUTE},
				module = sm,
				pName  = "main",
			},
			layout = ps.layout,
		}
		res := vk.CreateComputePipelines(ctx.device, 0, 1, &cp_ci, nil, &ps.pipelines[kind])
		vk.DestroyShaderModule(ctx.device, sm, nil)
		if res != .SUCCESS {
			pipelines_destroy(ctx, &ps)
			return {}, .Vulkan_Pipeline
		}
	}
	return ps, .None
}

pipelines_destroy :: proc(ctx: ^Vk_Context, ps: ^Pipeline_Set) {
	if ctx.device == nil do return
	for kind in Shader_Kind {
		if kind == .Count do continue
		if ps.pipelines[kind] != 0 {
			vk.DestroyPipeline(ctx.device, ps.pipelines[kind], nil)
		}
	}
	if ps.layout != 0 do vk.DestroyPipelineLayout(ctx.device, ps.layout, nil)
	ps^ = {}
}
