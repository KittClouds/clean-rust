package bionic_audio

import vk "vendor:vulkan"

// Embedded SPIR-V compute shaders (zero runtime shader files or external DLLs).
SPV_RVQ_SUM      :: #load("../shaders/rvq_sum_embed.spv")
SPV_CONV1D       :: #load("../shaders/causal_conv1d.spv")
SPV_RING_UPDATE  :: #load("../shaders/ring_update.spv")
SPV_CONVT1D      :: #load("../shaders/causal_conv_transpose1d.spv")
SPV_SNAKE_PCM    :: #load("../shaders/snake_beta_pcm.spv")
SPV_LAYERNORM    :: #load("../shaders/layernorm.spv")
SPV_GELU         :: #load("../shaders/gelu.spv")
SPV_RMSNORM      :: #load("../shaders/rmsnorm.spv")
SPV_RMSNORM_Q8_1 :: #load("../shaders/rmsnorm_q8_1.spv")
SPV_QUANT_Q8_1   :: #load("../shaders/quantize_q8_1.spv")
SPV_LINEAR_Q8_0  :: #load("../shaders/linear_q8_0.spv")
SPV_LINEAR_F32   :: #load("../shaders/linear_f32.spv")
SPV_LINEAR_F16   :: #load("../shaders/linear_f16.spv")
SPV_ROPE_RING    :: #load("../shaders/rope_kv_ring.spv")
SPV_SLIDING_ATTN :: #load("../shaders/sliding_attn.spv")
SPV_SWIGLU       :: #load("../shaders/swiglu.spv")
SPV_ELEM_ADD     :: #load("../shaders/elem_add.spv")

PC_RVQ_Sum :: struct {
	codes_addr:   u64,
	tables_addr:  u64,
	sem_out_addr: u64,
	aco_out_addr: u64,
	t_frames:     u32,
	dim:          u32,
	n_sem:        u32,
	n_aco:        u32,
}
#assert(size_of(PC_RVQ_Sum) == 48)

PC_Conv1D :: struct {
	x_addr:    u64,
	ring_addr: u64,
	w_addr:    u64,
	b_addr:    u64,
	out_addr:  u64,
	t_frames:  u32,
	in_ch:     u32,
	out_ch:    u32,
	k_size:    u32,
	dilation:  u32,
	mode:      u32,
	w_dtype:   u32,
	_pad:      u32,
}
#assert(size_of(PC_Conv1D) == 72)

PC_Ring_Update :: struct {
	ring_addr: u64,
	x_addr:    u64,
	dst_addr:  u64,
	left_ctx:  u32,
	t_frames:  u32,
	channels:  u32,
	phase:     u32,
	_pad:      u32,
}
#assert(size_of(PC_Ring_Update) == 48)

PC_ConvT1D :: struct {
	x_addr:     u64,
	carry_addr: u64,
	w_addr:     u64,
	b_addr:     u64,
	out_addr:   u64,
	tail_addr:  u64,
	t_frames:   u32,
	in_ch:      u32,
	out_ch:     u32,
	k_size:     u32,
	stride:     u32,
	w_dtype:    u32,
}
#assert(size_of(PC_ConvT1D) == 72)

PC_Snake_PCM :: struct {
	x_addr:     u64,
	a_addr:     u64,
	inv_b_addr: u64,
	out_addr:   u64,
	pcm_addr:   u64,
	n_elems:    u32,
	channels:   u32,
	mode:       u32,
	_pad:       u32,
}
#assert(size_of(PC_Snake_PCM) == 56)

PC_LayerNorm :: struct {
	x_addr:   u64,
	w_addr:   u64,
	b_addr:   u64,
	out_addr: u64,
	n:        u32,
	num_vecs: u32,
	eps:      f32,
	_pad:     u32,
}
#assert(size_of(PC_LayerNorm) == 48)

PC_Gelu :: struct {
	x_addr:   u64,
	out_addr: u64,
	n:        u32,
	_pad:     u32,
}
#assert(size_of(PC_Gelu) == 24)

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
	num_vecs:     u32,
	eps:          f32,
	_pad:         u32,
}
#assert(size_of(PC_RMSNorm_Q8_1) == 48)

PC_Linear :: struct {
	w_addr:     u64,
	x_addr:     u64,
	bias_addr:  u64,
	scale_addr: u64,
	out_addr:   u64,
	cols:       u32,
	rows:       u32,
	t_frames:   u32,
	add_out:    u32,
	_pad:       u32,
}
#assert(size_of(PC_Linear) == 64)

PC_RoPE_Ring :: struct {
	q_addr:      u64,
	k_addr:      u64,
	v_addr:      u64,
	k_ring_addr: u64,
	v_ring_addr: u64,
	t_frames:    u32,
	n_heads:     u32,
	n_kv_heads:  u32,
	head_dim:    u32,
	pos0:        u32,
	ring:        u32,
	freq_base:   f32,
	_pad:        u32,
}
#assert(size_of(PC_RoPE_Ring) == 72)

PC_Sliding_Attn :: struct {
	q_addr:      u64,
	k_ring_addr: u64,
	v_ring_addr: u64,
	out_addr:    u64,
	t_frames:    u32,
	n_heads:     u32,
	n_kv_heads:  u32,
	head_dim:    u32,
	pos0:        u32,
	window:      u32,
	ring:        u32,
	scale:       f32,
}
#assert(size_of(PC_Sliding_Attn) == 64)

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

Shader_Kind :: enum u8 {
	RVQ_Sum,
	Conv1D,
	Ring_Update,
	ConvT1D,
	Snake_PCM,
	LayerNorm,
	Gelu,
	RMSNorm,
	RMSNorm_Q8_1,
	Quant_Q8_1,
	Linear_Q8_0,
	Linear_F32,
	Linear_F16,
	RoPE_Ring,
	Sliding_Attn,
	SwiGLU,
	Elem_Add,
	Count,
}

Pipeline_Set :: struct {
	layout:    vk.PipelineLayout,
	pipelines: [Shader_Kind]vk.Pipeline,
}

pipelines_init :: proc(ctx: ^Vk_Context) -> (ps: Pipeline_Set, err: Audio_Error) {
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
		.RVQ_Sum      = SPV_RVQ_SUM,
		.Conv1D       = SPV_CONV1D,
		.Ring_Update  = SPV_RING_UPDATE,
		.ConvT1D      = SPV_CONVT1D,
		.Snake_PCM    = SPV_SNAKE_PCM,
		.LayerNorm    = SPV_LAYERNORM,
		.Gelu         = SPV_GELU,
		.RMSNorm      = SPV_RMSNORM,
		.RMSNorm_Q8_1 = SPV_RMSNORM_Q8_1,
		.Quant_Q8_1   = SPV_QUANT_Q8_1,
		.Linear_Q8_0  = SPV_LINEAR_Q8_0,
		.Linear_F32   = SPV_LINEAR_F32,
		.Linear_F16   = SPV_LINEAR_F16,
		.RoPE_Ring    = SPV_ROPE_RING,
		.Sliding_Attn = SPV_SLIDING_ATTN,
		.SwiGLU       = SPV_SWIGLU,
		.Elem_Add     = SPV_ELEM_ADD,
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
	if ctx == nil || ctx.device == nil do return
	for kind in Shader_Kind {
		if kind == .Count do continue
		if ps.pipelines[kind] != 0 do vk.DestroyPipeline(ctx.device, ps.pipelines[kind], nil)
	}
	if ps.layout != 0 do vk.DestroyPipelineLayout(ctx.device, ps.layout, nil)
	ps^ = {}
}
