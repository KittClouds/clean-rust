package bionic_audio

import vk "vendor:vulkan"

// Embedded SPIR-V shaders added for Step 2 (Qwen3-TTS 0.6B Talker + Code Predictor).
// Kept separate from src/shaders.odin so all a001 files stay byte-for-byte untouched.
SPV_SILU       :: #load("../shaders/silu.spv")
SPV_EMBED_Q8_0 :: #load("../shaders/embed_q8_0.spv")
SPV_SAMPLE_GPU :: #load("../shaders/sample_gpu.spv")

PC_Silu :: struct {
	x_addr:   u64,
	out_addr: u64,
	n:        u32,
	_pad:     u32,
}
#assert(size_of(PC_Silu) == 24)

PC_Embed_Q8_0 :: struct {
	tables_addr:  u64,
	ids_addr:     u64,
	overlay_addr: u64,
	out_addr:     u64,
	dim:          u32,
	n_tables:     u32,
	id_stride:    u32,
	_pad:         u32,
}
#assert(size_of(PC_Embed_Q8_0) == 48)

PC_Sample_GPU :: struct {
	logits_addr:  u64,
	out_ids_addr: u64,
	out_slot:     u32,
	vocab:        u32,
	temperature:  f32,
	top_k:        u32,
	seed_lo:      u32,
	seed_hi:      u32,
	subseq:       u32,
	_pad:         u32,
}
#assert(size_of(PC_Sample_GPU) == 48)

Talker_Shader_Kind :: enum u8 {
	Silu,
	Embed_Q8_0,
	Sample_GPU,
	Count,
}

Talker_Pipelines :: struct {
	base:      Pipeline_Set,
	pipelines: [Talker_Shader_Kind]vk.Pipeline,
}

talker_pipelines_init :: proc(ctx: ^Vk_Context, base: Pipeline_Set) -> (tp: Talker_Pipelines, err: Audio_Error) {
	tp.base = base
	spvs := #partial [Talker_Shader_Kind][]u8{
		.Silu       = SPV_SILU,
		.Embed_Q8_0 = SPV_EMBED_Q8_0,
		.Sample_GPU = SPV_SAMPLE_GPU,
	}
	for kind in Talker_Shader_Kind {
		if kind == .Count do continue
		code := spvs[kind]
		sm_ci := vk.ShaderModuleCreateInfo{
			sType    = .SHADER_MODULE_CREATE_INFO,
			codeSize = len(code),
			pCode    = cast([^]u32)raw_data(code),
		}
		sm: vk.ShaderModule
		if vk.CreateShaderModule(ctx.device, &sm_ci, nil, &sm) != .SUCCESS {
			talker_pipelines_destroy(ctx, &tp)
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
			layout = base.layout,
		}
		res := vk.CreateComputePipelines(ctx.device, 0, 1, &cp_ci, nil, &tp.pipelines[kind])
		vk.DestroyShaderModule(ctx.device, sm, nil)
		if res != .SUCCESS {
			talker_pipelines_destroy(ctx, &tp)
			return {}, .Vulkan_Pipeline
		}
	}
	return tp, .None
}

talker_pipelines_destroy :: proc(ctx: ^Vk_Context, tp: ^Talker_Pipelines) {
	if ctx == nil || ctx.device == nil do return
	for kind in Talker_Shader_Kind {
		if kind == .Count do continue
		if tp.pipelines[kind] != 0 do vk.DestroyPipeline(ctx.device, tp.pipelines[kind], nil)
	}
	tp^ = {}
}
