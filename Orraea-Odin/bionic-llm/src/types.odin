package bionic_llm

// Core types, GGML tensor layouts, model config, and telemetry for bionic-llm.

GGUF_MAGIC :: u32(0x4655_4747) // "GGUF" little-endian
STAGING_RING_BYTES :: u64(64 * 1024 * 1024)
VRAM_SLAB_BYTES :: u64(1024 * 1024 * 1024)
TENSOR_ALIGN :: u64(256)

Ggml_Type :: enum u32 {
	F32     = 0,
	F16     = 1,
	Q4_0    = 2,
	Q4_1    = 3,
	Q5_0    = 6,
	Q5_1    = 7,
	Q8_0    = 8,
	Q8_1    = 9,
	Q2_K    = 10,
	Q3_K    = 11,
	Q4_K    = 12,
	Q5_K    = 13,
	Q6_K    = 14,
	IQ4_XS  = 23,
	BF16    = 30,
}

ggml_block_info :: proc "contextless" (t: Ggml_Type) -> (block_elems: u64, block_bytes: u64, supported: bool) {
	#partial switch t {
	case .F32:  return 1, 4, true
	case .F16:  return 1, 2, true
	case .Q4_0: return 32, 18, true
	case .Q8_0: return 32, 34, true
	case .Q8_1: return 32, 36, true
	case .Q4_K: return 256, 144, true
	case .Q6_K: return 256, 210, true
	}
	return 0, 0, false
}

ggml_tensor_bytes :: proc "contextless" (t: Ggml_Type, elems: u64) -> (bytes: u64, ok: bool) {
	be, bb, sup := ggml_block_info(t)
	if !sup || be == 0 || (elems % be) != 0 do return 0, false
	return (elems / be) * bb, true
}

ggml_type_name :: proc "contextless" (t: Ggml_Type) -> string {
	#partial switch t {
	case .F32:    return "F32"
	case .F16:    return "F16"
	case .Q4_0:   return "Q4_0"
	case .Q4_1:   return "Q4_1"
	case .Q5_0:   return "Q5_0"
	case .Q5_1:   return "Q5_1"
	case .Q8_0:   return "Q8_0"
	case .Q8_1:   return "Q8_1"
	case .Q4_K:   return "Q4_K"
	case .Q5_K:   return "Q5_K"
	case .Q6_K:   return "Q6_K"
	case .IQ4_XS: return "IQ4_XS"
	case .BF16:   return "BF16"
	}
	return "UNKNOWN"
}

align_up :: #force_inline proc "contextless" (v, a: u64) -> u64 {
	return (v + a - 1) & ~(a - 1)
}

Rope_Mode :: enum u32 {
	NeoX_Half_Split = 0,
	Interleaved     = 1,
}

Model_Config :: struct {
	arch:             string, // owned
	name:             string, // owned
	n_layers:         u32,
	dim:              u32,
	ffn_dim:          u32,
	n_heads:          u32,
	n_kv_heads:       u32,
	head_dim:         u32,
	rope_dim:         u32,
	rope_mode:        Rope_Mode,
	rope_freq_base:   f32,
	rope_freq_scale:  f32,
	rms_eps:          f32,
	context_len:      u32,
	vocab_size:       u32,
	bos_token_id:     i32,
	eos_token_id:     i32,
	unk_token_id:     i32,
	pad_token_id:     i32,
	add_bos:          bool,
	add_eos:          bool,
	tokenizer_model:  string, // owned
	tokenizer_pre:    string, // owned
}

Tensor_Ref :: struct {
	name:    string, // owned
	qtype:   Ggml_Type,
	n_dims:  u32,
	dims:    [4]u64, // GGML order: dims[0] = ne0 (cols / fastest varying), dims[1] = ne1 (rows)
	elems:   u64,
	bytes:   u64,
	file_off: u64,   // relative to start of GGUF tensor data section
	gpu_addr: u64,   // 64-bit Vulkan BDA after upload
	slab_idx: i32,
	slab_off: u64,
}

Layer_Weights :: struct {
	attn_norm:   Tensor_Ref,
	attn_q:      Tensor_Ref,
	attn_k:      Tensor_Ref,
	attn_v:      Tensor_Ref,
	attn_q_norm: Tensor_Ref,
	attn_k_norm: Tensor_Ref,
	has_qk_norm: bool,
	attn_output: Tensor_Ref,
	ffn_norm:    Tensor_Ref,
	ffn_gate:    Tensor_Ref,
	ffn_up:      Tensor_Ref,
	ffn_down:    Tensor_Ref,
}

Gpu_Caps :: struct {
	device_name:          [256]u8,
	device_name_len:      int,
	api_version:          u32,
	driver_version:       u32,
	vendor_id:            u32,
	device_id:            u32,
	vram_bytes:           u64,
	max_storage_range:    u64,
	max_push_const_bytes: u32,
	timestamp_period_ns:  f32,
	subgroup_size:        u32,
	min_subgroup_size:    u32,
	max_subgroup_size:    u32,
	bda:                  bool,
	float16:              bool,
	int8:                 bool,
	storage_8bit:         bool,
	storage_16bit:        bool,
	scalar_block_layout:  bool,
	sync2:                bool,
	dp4a:                 bool,
	coop_matrix:          bool,
	validation_enabled:   bool,
}

Timing_Stage :: enum u8 {
	Embed = 0,
	Attn_Norm,
	QKV_Proj,
	QK_Norm,
	RoPE_KV,
	Attention,
	O_Proj_Add,
	FFN_Norm,
	FFN_Gate_Up_SwiGLU,
	FFN_Down_Add,
	Final_Norm,
	LM_Head,
	Argmax,
	Count,
}

TIMING_STAGE_NAMES := #partial [Timing_Stage]string{
	.Embed              = "embed",
	.Attn_Norm          = "attn_norm",
	.QKV_Proj           = "qkv_proj",
	.QK_Norm            = "qk_norm",
	.RoPE_KV            = "rope_kv",
	.Attention          = "attention",
	.O_Proj_Add         = "o_proj_add",
	.FFN_Norm           = "ffn_norm",
	.FFN_Gate_Up_SwiGLU = "ffn_gate_up_swiglu",
	.FFN_Down_Add       = "ffn_down_add",
	.Final_Norm         = "final_norm",
	.LM_Head            = "lm_head",
	.Argmax             = "argmax",
}

Decode_Profile :: struct {
	stage_ms: [Timing_Stage]f64,
	total_gpu_ms: f64,
}

Llm_Error :: enum u8 {
	None = 0,
	Vulkan_Load,
	Vulkan_Instance,
	Vulkan_Device,
	Vulkan_Missing_Feature,
	Vulkan_Alloc,
	Vulkan_Pipeline,
	Vulkan_Submit,
	Io_Open,
	Io_Read,
	Bad_Gguf,
	Unsupported_Quant,
	Missing_Tensor,
	Tokenizer,
	Context_Full,
}
