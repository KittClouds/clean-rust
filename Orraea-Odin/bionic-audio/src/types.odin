package bionic_audio

// Core constants, enums, and scalar conversion helpers for bionic-audio.

SAMPLE_RATE        :: 24000
NUM_CODEBOOKS      :: 16
CODEBOOK_SIZE      :: 2048
HOP_LENGTH         :: 1920 // 24000 / 12.5 Hz (4x upsample * 8*5*4*3 DAC = 1920)
MAX_VOICE_FRAMES   :: 375
MAX_VOICE_TEXT     :: 16384
MAX_SPEAKER_DIM    :: 4096
MAX_VOICE_BYTES    :: 512 * 1024
MAX_CHUNK_FRAMES   :: 4
STAGING_RING_BYTES :: u64(64 * 1024 * 1024)
MAX_SLAB_BYTES     :: u64(1024 * 1024 * 1024)

Audio_Error :: enum u8 {
	None = 0,
	Io_Open,
	Io_Read,
	Io_Write,
	Bad_Voice,
	Voice_Hash_Mismatch,
	Bad_Gguf,
	Unsupported_Quant,
	Missing_Tensor,
	Vulkan_Load,
	Vulkan_Instance,
	Vulkan_Device,
	Vulkan_Missing_Feature,
	Vulkan_Alloc,
	Vulkan_Pipeline,
	Vulkan_Submit,
	Invalid_Arg,
	Wasapi_Error,
}

Voice_Engine :: enum u8 {
	Breeze_BRZV,
	Qwen_QWNV,
}

// GGML tensor type IDs (GGUF v2/v3 specification).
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
	Q8_K    = 15,
	IQ2_XXS = 16,
	IQ2_XS  = 17,
	IQ3_XXS = 18,
	IQ1_S   = 19,
	IQ4_NL  = 20,
	IQ3_S   = 21,
	IQ2_S   = 22,
	IQ4_XS  = 23,
	I8      = 24,
	I16     = 25,
	I32     = 26,
	I64     = 27,
	F64     = 28,
	IQ1_M   = 29,
	BF16    = 30,
}

ggml_type_name :: proc "contextless" (t: Ggml_Type) -> string {
	#partial switch t {
	case .F32:     return "F32"
	case .F16:     return "F16"
	case .Q4_0:    return "Q4_0"
	case .Q4_1:    return "Q4_1"
	case .Q5_0:    return "Q5_0"
	case .Q5_1:    return "Q5_1"
	case .Q8_0:    return "Q8_0"
	case .Q8_1:    return "Q8_1"
	case .Q2_K:    return "Q2_K"
	case .Q3_K:    return "Q3_K"
	case .Q4_K:    return "Q4_K"
	case .Q5_K:    return "Q5_K"
	case .Q6_K:    return "Q6_K"
	case .Q8_K:    return "Q8_K"
	case .IQ2_XXS: return "IQ2_XXS"
	case .IQ2_XS:  return "IQ2_XS"
	case .IQ3_XXS: return "IQ3_XXS"
	case .IQ1_S:   return "IQ1_S"
	case .IQ4_NL:  return "IQ4_NL"
	case .IQ3_S:   return "IQ3_S"
	case .IQ2_S:   return "IQ2_S"
	case .IQ4_XS:  return "IQ4_XS"
	case .I8:      return "I8"
	case .I16:     return "I16"
	case .I32:     return "I32"
	case .I64:     return "I64"
	case .F64:     return "F64"
	case .IQ1_M:   return "IQ1_M"
	case .BF16:    return "BF16"
	}
	return "UNKNOWN"
}

ggml_type_block_info :: proc "contextless" (t: Ggml_Type) -> (blk_elems: u64, blk_bytes: u64, ok: bool) {
	#partial switch t {
	case .F32:  return 1, 4, true
	case .F16:  return 1, 2, true
	case .BF16: return 1, 2, true
	case .I8:   return 1, 1, true
	case .I16:  return 1, 2, true
	case .I32:  return 1, 4, true
	case .I64:  return 1, 8, true
	case .F64:  return 1, 8, true
	case .Q4_0: return 32, 18, true
	case .Q4_1: return 32, 20, true
	case .Q5_0: return 32, 22, true
	case .Q5_1: return 32, 24, true
	case .Q8_0: return 32, 34, true
	case .Q8_1: return 32, 36, true
	case .Q2_K: return 256, 84, true
	case .Q3_K: return 256, 110, true
	case .Q4_K: return 256, 144, true
	case .Q5_K: return 256, 176, true
	case .Q6_K: return 256, 210, true
	case .Q8_K: return 256, 292, true
	}
	return 0, 0, false
}

ggml_tensor_bytes :: proc "contextless" (t: Ggml_Type, n_elems: u64) -> (u64, bool) {
	be, bb, ok := ggml_type_block_info(t)
	if !ok do return 0, false
	if (n_elems % be) != 0 do return 0, false
	return (n_elems / be) * bb, true
}

align_up :: proc "contextless" (v, a: u64) -> u64 {
	return (v + (a - 1)) & ~(a - 1)
}

load_u16_le :: proc "contextless" (b: []u8, off: int) -> u16 {
	return u16(b[off]) | (u16(b[off + 1]) << 8)
}

load_u32_le :: proc "contextless" (b: []u8, off: int) -> u32 {
	return u32(b[off]) | (u32(b[off + 1]) << 8) | (u32(b[off + 2]) << 16) | (u32(b[off + 3]) << 24)
}

store_u16_le :: proc "contextless" (b: []u8, off: int, v: u16) {
	b[off]     = u8(v)
	b[off + 1] = u8(v >> 8)
}

store_u32_le :: proc "contextless" (b: []u8, off: int, v: u32) {
	b[off]     = u8(v)
	b[off + 1] = u8(v >> 8)
	b[off + 2] = u8(v >> 16)
	b[off + 3] = u8(v >> 24)
}

f16_to_f32 :: proc "contextless" (h: u16) -> f32 {
	sign := u32(h & 0x8000) << 16
	exp  := u32((h >> 10) & 0x1F)
	mant := u32(h & 0x03FF)
	if exp == 0 {
		if mant == 0 do return transmute(f32)sign
		for (mant & 0x0400) == 0 {
			mant <<= 1
			exp -= 1
		}
		exp += 1
		mant &= ~u32(0x0400)
	} else if exp == 31 {
		return transmute(f32)(sign | 0x7F80_0000 | (mant << 13))
	}
	return transmute(f32)(sign | ((exp + 112) << 23) | (mant << 13))
}

bf16_to_f32 :: proc "contextless" (b: u16) -> f32 {
	return transmute(f32)(u32(b) << 16)
}

f32_to_f16 :: proc "contextless" (f: f32) -> u16 {
	bits := transmute(u32)f
	sign := u16((bits >> 16) & 0x8000)
	exp  := i32((bits >> 23) & 0xFF) - 127 + 15
	mant := bits & 0x007F_FFFF
	if exp <= 0 {
		if exp < -10 do return sign
		mant = (mant | 0x0080_0000) >> u32(1 - exp)
		return sign | u16((mant + 0x0000_1000) >> 13)
	}
	if exp >= 31 {
		if exp == 143 && mant != 0 do return sign | 0x7E00
		return sign | 0x7C00
	}
	return sign | u16(exp << 10) | u16((mant + 0x0000_1000) >> 13)
}

Gpu_Caps :: struct {
	device_name:         [256]u8,
	device_name_len:     int,
	api_version:         u32,
	driver_version:      u32,
	vendor_id:           u32,
	device_id:           u32,
	vram_bytes:          u64,
	max_storage_range:   u64,
	max_push_const_bytes: u32,
	subgroup_size:       u32,
	min_subgroup_size:   u32,
	max_subgroup_size:   u32,
	timestamp_period_ns: f32,
	bda:                 bool,
	float16:             bool,
	int8:                bool,
	storage_8bit:        bool,
	storage_16bit:       bool,
	scalar_block_layout: bool,
	sync2:               bool,
	dp4a:                bool,
	coop_matrix:         bool,
	coop_matrix2_enabled: bool, // always false in bionic-audio
	validation_enabled:  bool,
}

vk_caps_device_name :: proc "contextless" (c: ^Gpu_Caps) -> string {
	return string(c.device_name[:c.device_name_len])
}

Timing_Stage :: enum u8 {
	RVQ,
	Pre_Conv,
	Pre_Tfm,
	Upsample,
	DAC_Pre,
	DAC_Blocks,
	DAC_Post_PCM,
	Count,
}

TIMING_STAGE_NAMES := [Timing_Stage]string{
	.RVQ          = "rvq",
	.Pre_Conv     = "pre_conv",
	.Pre_Tfm      = "pre_tfm",
	.Upsample     = "upsample",
	.DAC_Pre      = "dac_pre",
	.DAC_Blocks   = "dac_blocks",
	.DAC_Post_PCM = "dac_post_pcm",
	.Count        = "count",
}

Chunk_Profile :: struct {
	stage_ms:     [Timing_Stage]f64,
	total_gpu_ms: f64,
}
