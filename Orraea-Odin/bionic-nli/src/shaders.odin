package bionic_nli

import vk "vendor:vulkan"

// Embedded Vulkan 1.3 SPIR-V compute shaders (compiled offline via glslc, zero runtime shader files).
SPV_EMBED_RMSNORM_FWHT :: #load("../shaders/embed_rmsnorm_fwht.spv")
SPV_SKIP_RMSNORM_FWHT  :: #load("../shaders/skip_rmsnorm_fwht.spv")
SPV_FUSED_SWIGLU_FWHT  :: #load("../shaders/fused_swiglu_fwht.spv")
SPV_FWHT_256_INPLACE   :: #load("../shaders/fwht_256_inplace.spv")
SPV_ROPE_DUAL          :: #load("../shaders/rope_dual.spv")
SPV_GEMM_C6B_Q4_SIMT   :: #load("../shaders/gemm_c6b_q4_simt.spv")
SPV_GEMM_C6B_Q4_COOP   :: #load("../shaders/gemm_c6b_q4_coopmat.spv")
SPV_GEMM_Q8_0          :: #load("../shaders/gemm_q8_0.spv")
SPV_VARLEN_SLID_ATTN   :: #load("../shaders/varlen_sliding_flash_attn.spv")
SPV_NLI_HEAD_SOFTMAX   :: #load("../shaders/nli_head_softmax.spv")

PC_Embed_RMSNorm_FWHT :: struct {
	q8_rows_addr:   u64,
	q8_scales_addr: u64,
	norm_w_addr:    u64,
	signs_addr:     u64,
	x_out_addr:     u64,
	h_rot_addr:     u64,
	t_tokens:       u32,
	dim:            u32,
	eps:            f32,
}
#assert(size_of(PC_Embed_RMSNorm_FWHT) == 64)

PC_Skip_RMSNorm_FWHT :: struct {
	x_addr:      u64,
	add_addr:    u64,
	norm_w_addr: u64,
	signs_addr:  u64,
	h_rot_addr:  u64,
	t_tokens:    u32,
	dim:         u32,
	eps:         f32,
}
#assert(size_of(PC_Skip_RMSNorm_FWHT) == 56)

PC_Fused_SwiGLU_FWHT :: struct {
	gate_up_addr: u64,
	signs_addr:   u64,
	out_addr:     u64,
	t_tokens:     u32,
	f_dim:        u32,
}
#assert(size_of(PC_Fused_SwiGLU_FWHT) == 32)

PC_FWHT_256 :: struct {
	in_addr:    u64,
	signs_addr: u64,
	out_addr:   u64,
	t_tokens:   u32,
	dim:        u32,
}
#assert(size_of(PC_FWHT_256) == 32)

PC_RoPE_Dual :: struct {
	qkv_addr:     u64,
	cos_addr:     u64,
	sin_addr:     u64,
	pos_ids_addr: u64,
	t_tokens:     u32,
	n_heads:      u32,
	head_dim:     u32,
	_pad:         u32,
}
#assert(size_of(PC_RoPE_Dual) == 48)

PC_Gemm_C6B_Q4 :: struct {
	w_codes_addr:  u64,
	w_scales_addr: u64,
	codebk_addr:   u64,
	x_addr:        u64,
	out_addr:      u64,
	m_rows:        u32,
	n_cols:        u32,
	k_dim:         u32,
}
#assert(size_of(PC_Gemm_C6B_Q4) == 56)

PC_Gemm_Q8_0 :: struct {
	w_q8_addr: u64,
	x_addr:    u64,
	out_addr:  u64,
	m_rows:    u32,
	n_cols:    u32,
	k_dim:     u32,
}
#assert(size_of(PC_Gemm_Q8_0) == 40)

PC_Varlen_Attn :: struct {
	qkv_addr:        u64,
	out_addr:        u64,
	cu_seqlens_addr: u64,
	seq_of_tok_addr: u64,
	t_tokens:        u32,
	n_heads:         u32,
	head_dim:        u32,
	sliding_window:  u32,
	scale:           f32,
}
#assert(size_of(PC_Varlen_Attn) == 56)

PC_Nli_Head :: struct {
	x_addr:          u64,
	cu_seqlens_addr: u64,
	norm_w_addr:     u64,
	cls_w_addr:      u64,
	cls_b_addr:      u64,
	logits_out_addr: u64,
	probs_out_addr:  u64,
	batch_size:      u32,
	dim:             u32,
	eps:             f32,
	label_map:       u32,
}
#assert(size_of(PC_Nli_Head) == 72)

Shader_Kind :: enum u8 {
	Embed_RMSNorm_FWHT,
	Skip_RMSNorm_FWHT,
	Fused_SwiGLU_FWHT,
	FWHT_256,
	RoPE_Dual,
	Gemm_C6B_Q4_SIMT,
	Gemm_C6B_Q4_Coop,
	Gemm_Q8_0,
	Varlen_Attn,
	Nli_Head,
	Count,
}

Pipeline_Set :: struct {
	layout:    vk.PipelineLayout,
	pipelines: [Shader_Kind]vk.Pipeline,
}

pipelines_init :: proc(ctx: ^Vk_Context) -> (ps: Pipeline_Set, err: Nli_Error) {
	pcr := vk.PushConstantRange{
		stageFlags = {.COMPUTE},
		offset     = 0,
		size       = 128,
	}
	pl_ci := vk.PipelineLayoutCreateInfo{
		sType                  = .PIPELINE_LAYOUT_CREATE_INFO,
		pushConstantRangeCount = 1,
		pPushConstantRanges    = &pcr,
	}
	if vk.CreatePipelineLayout(ctx.device, &pl_ci, nil, &ps.layout) != .SUCCESS {
		return {}, .Vulkan_Pipeline
	}
	defer if err != .None do pipelines_destroy(ctx, &ps)

	mk :: proc(ctx: ^Vk_Context, layout: vk.PipelineLayout, code: []u8) -> (p: vk.Pipeline, e: Nli_Error) {
		sm_ci := vk.ShaderModuleCreateInfo{
			sType    = .SHADER_MODULE_CREATE_INFO,
			codeSize = len(code),
			pCode    = cast([^]u32)raw_data(code),
		}
		sm: vk.ShaderModule
		if vk.CreateShaderModule(ctx.device, &sm_ci, nil, &sm) != .SUCCESS do return 0, .Vulkan_Pipeline
		cp_ci := vk.ComputePipelineCreateInfo{
			sType = .COMPUTE_PIPELINE_CREATE_INFO,
			stage = vk.PipelineShaderStageCreateInfo{
				sType  = .PIPELINE_SHADER_STAGE_CREATE_INFO,
				stage  = {.COMPUTE},
				module = sm,
				pName  = "main",
			},
			layout = layout,
		}
		res := vk.CreateComputePipelines(ctx.device, 0, 1, &cp_ci, nil, &p)
		vk.DestroyShaderModule(ctx.device, sm, nil)
		if res != .SUCCESS do return 0, .Vulkan_Pipeline
		return p, .None
	}

	spvs := #partial [Shader_Kind][]u8{
		.Embed_RMSNorm_FWHT = SPV_EMBED_RMSNORM_FWHT,
		.Skip_RMSNorm_FWHT  = SPV_SKIP_RMSNORM_FWHT,
		.Fused_SwiGLU_FWHT  = SPV_FUSED_SWIGLU_FWHT,
		.FWHT_256           = SPV_FWHT_256_INPLACE,
		.RoPE_Dual          = SPV_ROPE_DUAL,
		.Gemm_C6B_Q4_SIMT   = SPV_GEMM_C6B_Q4_SIMT,
		.Gemm_C6B_Q4_Coop   = SPV_GEMM_C6B_Q4_COOP,
		.Gemm_Q8_0          = SPV_GEMM_Q8_0,
		.Varlen_Attn        = SPV_VARLEN_SLID_ATTN,
		.Nli_Head           = SPV_NLI_HEAD_SOFTMAX,
	}
	for kind in Shader_Kind {
		if kind == .Count do continue
		if kind == .Gemm_C6B_Q4_Coop && (!ctx.caps.coop_matrix_16x16x16 || ctx.caps.subgroup_size != 32) {
			continue
		}
		if ps.pipelines[kind], err = mk(ctx, ps.layout, spvs[kind]); err != .None do return ps, err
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
