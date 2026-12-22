package bionic_audio

import vk "vendor:vulkan"

// Embedded SPIR-V shaders added for Step 3 (Bionic Breeze 2: T5Gemma2 + Backbone + 12L Depth + CFG).
// Kept separate from src/shaders.odin and src/qwen_tts_shaders.odin so all a001/a002 files remain untouched.
SPV_GEGLU             :: #load("../shaders/geglu.spv")
SPV_ROPE_EXT_RING     :: #load("../shaders/rope_ext_ring.spv")
SPV_BIDIR_ATTN        :: #load("../shaders/bidir_attn.spv")
SPV_BREEZE_SAMPLE_CFG :: #load("../shaders/breeze_sample_cfg.spv")

PC_GeGLU :: struct {
	gate_addr: u64,
	up_addr:   u64,
	out_addr:  u64,
	n:         u32,
	_pad:      u32,
}
#assert(size_of(PC_GeGLU) == 32)

PC_RoPE_Ext :: struct {
	q_addr:            u64,
	k_addr:            u64,
	v_addr:            u64,
	k_ring_addr:       u64,
	v_ring_addr:       u64,
	freq_factors_addr: u64,
	t_frames:          u32,
	n_heads:           u32,
	n_kv_heads:        u32,
	head_dim:          u32,
	pos0:              u32,
	ring:              u32,
	freq_base:         f32,
	freq_scale:        f32,
}
#assert(size_of(PC_RoPE_Ext) == 80)

PC_Bidir_Attn :: struct {
	q_addr:         u64,
	k_addr:         u64,
	v_addr:         u64,
	out_addr:       u64,
	t_frames:       u32,
	n_heads:        u32,
	n_kv_heads:     u32,
	head_dim:       u32,
	sliding_window: u32,
	scale:          f32,
}
#assert(size_of(PC_Bidir_Attn) == 56)

PC_Breeze_Sample_CFG :: struct {
	logits_c_addr: u64,
	logits_u_addr: u64,
	out_ids_addr:  u64,
	out_slot:      u32,
	vocab:         u32,
	cfg_scale:     f32,
	temperature:   f32,
	top_k:         u32,
	seed_lo:       u32,
	seed_hi:       u32,
	subseq:        u32,
}
#assert(size_of(PC_Breeze_Sample_CFG) == 56)

Breeze_Shader_Kind :: enum u8 {
	GeGLU,
	RoPE_Ext_Ring,
	Bidir_Attn,
	Sample_CFG,
	Count,
}

Breeze_Pipelines :: struct {
	base:      Pipeline_Set,
	embed_q8:  vk.Pipeline,
	pipelines: [Breeze_Shader_Kind]vk.Pipeline,
}

breeze_pipelines_init :: proc(ctx: ^Vk_Context, base: Pipeline_Set) -> (bp: Breeze_Pipelines, err: Audio_Error) {
	bp.base = base
	defer if err != .None do breeze_pipelines_destroy(ctx, &bp)

	mk :: proc(ctx: ^Vk_Context, layout: vk.PipelineLayout, code: []u8) -> (p: vk.Pipeline, e: Audio_Error) {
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

	if bp.embed_q8, err = mk(ctx, base.layout, SPV_EMBED_Q8_0); err != .None do return bp, err

	spvs := #partial [Breeze_Shader_Kind][]u8{
		.GeGLU         = SPV_GEGLU,
		.RoPE_Ext_Ring = SPV_ROPE_EXT_RING,
		.Bidir_Attn    = SPV_BIDIR_ATTN,
		.Sample_CFG    = SPV_BREEZE_SAMPLE_CFG,
	}
	for kind in Breeze_Shader_Kind {
		if kind == .Count do continue
		if bp.pipelines[kind], err = mk(ctx, base.layout, spvs[kind]); err != .None do return bp, err
	}
	return bp, .None
}

breeze_pipelines_destroy :: proc(ctx: ^Vk_Context, bp: ^Breeze_Pipelines) {
	if ctx == nil || ctx.device == nil do return
	if bp.embed_q8 != 0 do vk.DestroyPipeline(ctx.device, bp.embed_q8, nil)
	for kind in Breeze_Shader_Kind {
		if kind == .Count do continue
		if bp.pipelines[kind] != 0 do vk.DestroyPipeline(ctx.device, bp.pipelines[kind], nil)
	}
	bp^ = {}
}
