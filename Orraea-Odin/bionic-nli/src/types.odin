package bionic_nli

// Exact audited UltraBERT-150M-nli constants & UBRT01 crystal contract.
// Verified against D:\phoenix-models\UltraBERT-150M-nli\{config.json,modeling_ultrabert.py,model.safetensors}.

NLI_VOCAB_SIZE       :: 49_152
NLI_HIDDEN_SIZE      :: 768
NLI_INTER_SIZE       :: 1024
NLI_NUM_LAYERS       :: 24
NLI_NUM_HEADS        :: 6
NLI_HEAD_DIM         :: 128
NLI_HALF_HEAD_DIM    :: 64
NLI_MAX_POSITIONS    :: 2048
NLI_SLIDING_WINDOW   :: 128 // inclusive radius: |q - k| <= 128 (tril(128).triu(-128))
NLI_ROT_BLOCK_SIZE   :: 256
NLI_DEFAULT_SEED     :: u64(0x4352_5953_5441_4C4C)
NLI_RMS_EPS          :: f32(1e-6)
NLI_LOCAL_ROPE_THETA :: f32(10_000.0)
NLI_GLOB_ROPE_THETA  :: f32(2_560_000.0)
NLI_GLOBAL_MASK      :: u32(0x0092_4924) // layers 2,5,8,11,14,17,20,23
NLI_CLS_TOKEN_ID     :: i32(0)           // <|endoftext|>
NLI_SEP_TOKEN_ID     :: i32(15)          // <|sep|>
NLI_PAD_TOKEN_ID     :: i32(0)           // <|endoftext|>

STAGING_RING_BYTES :: u64(32 * 1024 * 1024) // <= 32 MiB reusable host staging ring

UBRT_MAGIC_0        :: u32(0x54524255) // "UBRT"
UBRT_MAGIC_1        :: u32(0x00003130) // "01\0\0"
UBRT_VERSION        :: u32(1)
UBRT_HEADER_SIZE    :: 128
UBRT_TOC_ENTRY_SIZE :: 32

FLAG_VOCAB_Q8   :: u32(1 << 0)
FLAG_BOOKEND_Q8 :: u32(1 << 1)

Nli_Error :: enum u8 {
	None,
	File_Open,
	File_Read,
	Bad_Crystal,
	Custody_Mismatch,
	Bad_Tokenizer,
	Invalid_Arg,
	Vulkan_Load,
	Vulkan_Instance,
	Vulkan_Device,
	Vulkan_Missing_Feature,
	Vulkan_Alloc,
	Vulkan_Pipeline,
	Vulkan_Submit,
}

Ubrt_Header :: struct #packed {
	magic_0:                u32,
	magic_1:                u32,
	version:                u32,
	flags:                  u32,
	vocab_size:             u32,
	hidden_size:            u32,
	intermediate_size:      u32,
	num_layers:             u32,
	num_heads:              u32,
	head_dim:               u32,
	max_positions:          u32,
	sliding_window:         u32,
	cls_token_id:           u32,
	sep_token_id:           u32,
	pad_token_id:           u32,
	label_map_packed:       u32, // ent | (neu<<8) | (con<<16)
	global_layer_mask:      u32,
	rotation_seed:          u64,
	bookend_q8_mask:        u32,
	rms_eps_bits:           u32,
	local_rope_theta_bits:  u32,
	global_rope_theta_bits: u32,
	section_count:          u32,
	file_blake3:            [32]u8,
}
#assert(size_of(Ubrt_Header) == UBRT_HEADER_SIZE)

Toc_Entry :: struct #packed {
	tag:    [8]u8,
	offset: u64,
	size:   u64,
	meta0:  u32,
	meta1:  u32,
}
#assert(size_of(Toc_Entry) == UBRT_TOC_ENTRY_SIZE)

Tok_Section_Header :: struct #packed {
	vocab_count:      u32,
	merge_count:      u32,
	added_count:      u32,
	vocab_blob_bytes: u32,
	added_blob_bytes: u32,
	reserved:         [12]u8,
}
#assert(size_of(Tok_Section_Header) == 32)

Tok_Merge_Record :: struct #packed {
	left_id:   u32,
	right_id:  u32,
	merged_id: u32,
}
#assert(size_of(Tok_Merge_Record) == 12)

Tok_Added_Record :: struct #packed {
	id:       u32,
	str_off:  u32,
	str_len:  u16,
	flags:    u8, // bit 0: lstrip, bit 1: rstrip, bit 2: special
	reserved: u8,
}
#assert(size_of(Tok_Added_Record) == 12)

Slab_Kind :: enum int {
	QKV     = 0,
	O       = 1,
	Gate_Up = 2,
	Down    = 3,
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
	coop_matrix:          bool,
	coop_matrix_16x16x16: bool,
	coop_matrix2_enabled: bool, // ALWAYS false
	validation_enabled:   bool,
}

vk_caps_device_name :: proc "contextless" (c: ^Gpu_Caps) -> string {
	return string(c.device_name[:c.device_name_len])
}

// Canonical 3-way NLI probabilities mapped via header label_map_packed.
Nli_Scores :: struct {
	entailment:    f32,
	neutral:       f32,
	contradiction: f32,
}

Nli_Label :: enum u8 {
	Entailment    = 0,
	Neutral       = 1,
	Contradiction = 2,
}

nli_argmax_label :: proc "contextless" (s: Nli_Scores) -> Nli_Label {
	if s.entailment >= s.neutral && s.entailment >= s.contradiction do return .Entailment
	if s.neutral >= s.contradiction do return .Neutral
	return .Contradiction
}

Nli_Pair :: struct {
	premise:    string,
	hypothesis: string,
}

Nli_Timing :: struct {
	h2d_ms:          f64,
	embed_norm_ms:   f64,
	trunk_gpu_ms:    f64,
	head_gpu_ms:     f64,
	total_gpu_ms:    f64,
	total_wall_ms:   f64,
	tokens_processed: int,
}

f16_to_f32 :: #force_inline proc "contextless" (h: u16) -> f32 {
	sign := u32(h >> 15) & 1
	exp  := u32(h >> 10) & 0x1F
	mant := u32(h & 0x3FF)
	if exp == 0 {
		if mant == 0 do return transmute(f32)(sign << 31)
		e := u32(127 - 15 + 1)
		for (mant & 0x400) == 0 { mant <<= 1; e -= 1 }
		mant &= 0x3FF
		return transmute(f32)((sign << 31) | (e << 23) | (mant << 13))
	}
	if exp == 31 {
		return transmute(f32)((sign << 31) | 0x7F80_0000 | (mant << 13))
	}
	return transmute(f32)((sign << 31) | ((exp + 112) << 23) | (mant << 13))
}
